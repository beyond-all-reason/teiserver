defmodule TeiserverWeb.ModerationLive.User.Show do
  @moduledoc false
  alias Teiserver.Account
  alias Teiserver.Account.Auth
  alias Teiserver.Account.RoleLib
  alias Teiserver.Account.TOTPLib
  alias Teiserver.Account.UserLib
  alias Teiserver.Account.UserNote
  alias Teiserver.Account.UserNoteQueries
  alias Teiserver.Account.UserQueries
  alias Teiserver.EmailHelper
  alias Teiserver.Helper.QueryHelpers
  alias Teiserver.Logging.AuditLogQueries
  alias Teiserver.Moderation.RefreshUserRestrictionsTask
  alias TeiserverWeb.ModerationLive.User.FormDiscordComponent
  alias TeiserverWeb.ModerationLive.User.FormEmailComponent
  alias TeiserverWeb.ModerationLive.User.FormNameComponent
  alias TeiserverWeb.ModerationLive.User.FormRolesComponent
  alias TeiserverWeb.ModerationLive.User.UserNoteFormComponent
  alias TeiserverWeb.ModerationLive.UserComponents

  use TeiserverWeb, :live_view

  require Logger

  import Teiserver.Logging.Helpers, only: [add_audit_log: 3]

  @tab1_default "details"
  @tab2_default "actions"

  @impl LiveView
  def mount(_params, _session, socket) do
    {:ok, socket}
  end

  @impl LiveView
  def handle_params(%{"id" => id} = params, _url, socket) when is_connected?(socket) do
    user =
      UserQueries.users()
      |> UserQueries.where_id(id)
      |> UserQueries.load_user_stat()
      |> Repo.one()

    if UserLib.can_access_user?(user, socket.assigns.scope) do
      user
      |> UserLib.make_favourite()
      |> insert_recently(socket)

      # Allows us to redirect to this page with a specific tab selected
      tab1 = Map.get(params, "tab", @tab1_default)

      user_stats = Account.get_user_stat_data(user.id)
      client = Account.get_client_by_id(user.id)
      user_notes_count = get_user_notes_count(user.id)

      socket
      |> assign(
        user: user,
        user_stats: user_stats,
        client: client,
        page_title: "User details: #{user.name}",
        user_id: id,
        has_active_mfa?: has_active_mfa?(user.id),
        has_mfa_role?: Auth.contains_mfa_role?(user.roles),
        role_data: RoleLib.grouped_role_data(),
        user_notes_count: user_notes_count
      )
      |> switch_tab(tab1, "1")
      |> switch_tab(@tab2_default, "2")
      |> set_user_alerts()
      |> apply_action(socket.assigns.live_action, params)
      |> noreply()
    else
      if user do
        add_audit_log(socket.assigns.scope, "User access attempt", %{
          user_id: user && user.id,
          page: "moderation/users/#{user.id}"
        })
      end

      socket
      |> put_flash(:error, "Unable to access this user")
      |> redirect(to: ~p"/moderation/users")
      |> noreply()
    end
  end

  def handle_params(%{"id" => id}, _url, socket) do
    socket
    |> assign(
      user_notes_count: 0,
      user: nil,
      page_title: "User details",
      alerts: [],
      tab1: "details",
      tab2: "actions",
      user_id: id
    )
    |> noreply()
  end

  @impl LiveView
  def handle_event("switch-tab", %{"tab" => tab, "tabset" => tabset}, %Socket{} = socket) do
    socket
    |> switch_tab(tab, tabset)
    |> noreply()
  end

  def handle_event("refresh-user", _params, %Socket{} = socket) do
    %{user: user} = socket.assigns

    Teiserver.cache_put(:teiserver_login_count, user.id, 0)
    RefreshUserRestrictionsTask.refresh_user(user.id)

    socket
    |> noreply()
  end

  def handle_event(
        "delete-user_note",
        %{"user_note_id" => user_note_id},
        %Socket{assigns: assigns} = socket
      ) do
    %{scope: scope} = assigns
    user_note = Account.get_user_note!(user_note_id)

    allowed? = user_note.creator_id == assigns.scope.user.id or allow?(assigns.scope, "Admin")

    result =
      Repo.transact(fn ->
        with true <- allowed?,
             {:ok, _user_note} <- Account.delete_user_note(user_note),
             %{} <-
               add_audit_log(scope, "Delete UserNote", %{
                 user_note_id: user_note.id,
                 user_id: user_note.user_id
               }) do
          {:ok, :success}
        else
          _error -> {:error, :error}
        end
      end)

    case result do
      {:ok, :success} ->
        socket
        |> redirect(to: ~p"/moderation/users/#{user_note.user_id}")
        |> put_flash(:success, "User note deleted")
        |> switch_tab("notes", nil)
        |> noreply()

      {:error, _error} ->
        socket
        |> put_flash(:error, "Unable to delete user note")
        |> noreply()
    end
  end

  def handle_event(
        "cancel-smurf-mark",
        _params,
        %Socket{assigns: assigns} = socket
      ) do
    %{scope: scope, user: user} = assigns
    origin_user_id = user.smurf_of_id

    result =
      Repo.transact(fn ->
        with true <- origin_user_id != nil,
             {:ok, _user_note} <- Account.update_user_smurf(user, %{smurf_of_id: nil}),
             %{} <-
               add_audit_log(scope, "Moderation:Cancel smurf mark", %{
                 smurf_userid: user.id,
                 origin_id: origin_user_id
               }) do
          # Now we update stats for the origin
          smurf_count =
            UserQueries.users()
            |> UserQueries.where_smurf_of(origin_user_id)
            |> QueryHelpers.count()

          # And potentially remove their smurfer role
          if smurf_count == 0 do
            Auth.remove_roles(origin_user_id, ["Smurfer"])
          end

          Account.update_user_stat(origin_user_id, %{"smurf_count" => smurf_count})

          {:ok, :success}
        else
          _error -> {:error, :error}
        end
      end)

    case result do
      {:ok, :success} ->
        socket
        |> redirect(to: ~p"/moderation/users/#{user.id}")
        |> put_flash(:success, "Smurf link cleared")
        |> switch_tab("notes", nil)
        |> noreply()

      {:error, _error} ->
        socket
        |> put_flash(:error, "Unable to clear smurf link")
        |> noreply()
    end
  end

  def handle_event(
        "disable-mfa",
        _params,
        %Socket{assigns: assigns} = socket
      ) do
    %{scope: scope, user: user} = assigns

    result =
      Repo.transact(fn ->
        with :ok <- TOTPLib.disable_totp(user.id),
             %{} <-
               add_audit_log(scope, "Disable MFA", %{
                 user_id: user.id
               }) do
          {:ok, :success}
        else
          _error -> {:error, :error}
        end
      end)

    case result do
      {:ok, :success} ->
        socket
        |> redirect(to: ~p"/moderation/users/#{user.id}")
        |> put_flash(:success, "User MFA disabled")
        |> noreply()

      {:error, _error} ->
        socket
        |> put_flash(:error, "Unable to disable user MFA")
        |> noreply()
    end
  end

  def handle_event(
        "send-password-reset-email",
        _params,
        %Socket{assigns: assigns} = socket
      ) do
    %{scope: scope, user: user} = assigns

    result =
      Repo.transact(fn ->
        with :ok <- EmailHelper.send_password_reset(user),
             %{} <-
               add_audit_log(scope, "Sent password reset email", %{
                 user_id: user.id
               }) do
          {:ok, :success}
        else
          error ->
            Logger.error(
              "Failed to send password reset email to user at #{user.email}: #{inspect(error)}"
            )

            {:error, :error}
        end
      end)

    case result do
      {:ok, :success} ->
        socket
        |> put_flash(:success, "Password reset email sent")
        |> noreply()

      {:error, _error} ->
        socket
        |> put_flash(:error, "Unable to send password reset email")
        |> noreply()
    end
  end

  @impl LiveView
  def handle_info({_module, :not_allowed}, socket) do
    {:noreply,
     socket
     |> clear_flash(:error)
     |> put_flash(:error, "You are not allowed to perform this action.")}
  end

  def handle_info({_module, :something_went_wrong}, socket) do
    {:noreply,
     socket
     |> clear_flash(:error)
     |> put_flash(:error, "Something went wrong, try again later.")}
  end

  def handle_info(_msg, socket) do
    {:noreply, socket}
  end

  defp get_user_notes_count(nil), do: 0

  defp get_user_notes_count(user_id) do
    UserNoteQueries.user_notes()
    |> UserNoteQueries.where_user_id(user_id)
    |> Repo.aggregate(:count)
  end

  defp set_user_alerts(%Socket{assigns: %{user: nil}} = socket), do: socket

  defp set_user_alerts(%Socket{assigns: %{user: user, has_mfa_role?: has_mfa_role?}} = socket) do
    mfa_warning? =
      Auth.mfa_required?() and has_mfa_role? and
        not has_active_mfa?(user.id)

    restriction_alert =
      cond do
        # If they are anonymised then we will not alert for any restrictions
        Enum.member?(user.roles, "GDPR forgotten") ->
          nil

        Enum.member?(user.restrictions, "Permanently banned") ->
          {"alert-error", "This user is permanently banned"}

        Enum.member?(user.restrictions, "Login") ->
          {"alert-error", "This user is restricted from logging in"}

        Enum.member?(user.restrictions, "All lobbies") ->
          {"alert-error", "This user is restricted from all lobbies"}

        Enum.member?(user.restrictions, "All chat") ->
          {"alert-warning", "This user is restricted from chatting"}

        not Enum.empty?(user.restrictions) ->
          {"alert-warning alert-soft", "This user has a minor restriction of some sort"}

        true ->
          nil
      end

    email_alert =
      if UserLib.days_since_last_email_change(user) < 14 do
        {"alert-warning", "Email changed within the last 14 days"}
      end

    alerts =
      [
        Enum.member?(user.roles, "GDPR forgotten") &&
          {"alert-error", "This user has been GDPR anonymised"},
        not is_nil(user.gdpr_forget_after) &&
          {"alert-error", "This user is set to be forgotten under the GDPR right to be forgotten"},
        mfa_warning? &&
          {"alert-warning", "User has an MFA blocked role but no active MFA"},
        restriction_alert,
        email_alert
      ]
      |> Enum.reject(&is_nil/1)

    socket
    |> assign(alerts: alerts)
  end

  defp switch_tab(socket, "details", tabset) do
    socket
    |> assign_tabset("details", tabset)
  end

  defp switch_tab(socket, "actions", tabset) do
    socket
    |> assign_tabset("actions", tabset)
  end

  defp switch_tab(socket, "extra_data", tabset) do
    socket
    |> assign_tabset("extra_data", tabset)
  end

  defp switch_tab(socket, "raw", tabset) do
    socket
    |> assign_tabset("raw", tabset)
  end

  defp switch_tab(%Socket{assigns: %{user: user}} = socket, "audit", tabset) do
    audit_logs =
      AuditLogQueries.audit_logs()
      |> AuditLogQueries.where_subject_or_user_id(user.id)
      |> AuditLogQueries.load_user()
      |> AuditLogQueries.order_by_inserted_at(:desc)
      |> QueryHelpers.limit_query(50)
      |> Repo.all()

    socket
    |> assign_tabset("audit", tabset)
    |> stream(:audit_logs, audit_logs, reset: true)
  end

  defp switch_tab(%Socket{assigns: %{user: user}} = socket, "notes", tabset) do
    user_notes =
      UserNoteQueries.user_notes()
      |> UserNoteQueries.where_user_id(user.id)
      |> UserNoteQueries.load_creator()
      |> UserNoteQueries.order_by_inserted_at(:desc)
      |> QueryHelpers.limit_query(100)
      |> Repo.all()

    socket
    |> assign_tabset("notes", tabset)
    |> stream(:user_notes, user_notes, reset: true)
  end

  defp assign_tabset(socket, tab, "1") do
    socket
    |> assign(tab1: tab)
  end

  defp assign_tabset(socket, tab, "2") do
    socket
    |> assign(tab2: tab)
  end

  defp assign_tabset(socket, _tab, nil) do
    socket
  end

  defp apply_action(%Socket{} = socket, :edit_note, %{"user_note_id" => user_note_id}) do
    user_note = Account.get_user_note!(user_note_id)
    %{user: user, scope: scope} = socket.assigns

    cond do
      user_note.user_id != user.id ->
        socket
        |> redirect(to: ~p"/moderation/users/#{user.id}")

      user_note.creator_id != scope.user.id and not allow?(scope, "Admin") ->
        socket
        |> redirect(to: ~p"/moderation/users/#{user.id}")

      true ->
        socket
        |> assign(:page_title, "Edit user note")
        |> assign(:user_note, user_note)
    end
  end

  defp apply_action(%Socket{} = socket, :new_note, _params) do
    socket
    |> assign(:page_title, "New user note")
    |> assign(:user_note, %UserNote{})
  end

  defp apply_action(%Socket{} = socket, :edit_name, _params) do
    socket
    |> assign(:page_title, "Change user name")
  end

  defp apply_action(%Socket{} = socket, :edit_email, _params) do
    socket
    |> assign(:page_title, "Change user email")
  end

  defp apply_action(%Socket{} = socket, :edit_roles, _params) do
    socket
    |> assign(:page_title, "Change user roles")
  end

  defp apply_action(%Socket{} = socket, :edit_discord, _params) do
    socket
    |> assign(:page_title, "Change user discord id")
  end

  defp apply_action(%Socket{} = socket, _any, _params), do: socket
end
