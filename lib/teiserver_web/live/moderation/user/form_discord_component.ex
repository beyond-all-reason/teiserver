defmodule TeiserverWeb.ModerationLive.User.FormDiscordComponent do
  @moduledoc false
  alias Teiserver.Account
  alias Teiserver.Account.Scope
  alias Teiserver.Account.User
  alias Teiserver.Account.UserLib

  use TeiserverWeb, :live_component

  attr :action, :string, required: true
  attr :user, User, required: true
  attr :scope, Scope, required: true

  @impl LiveComponent
  def render(assigns) do
    assigns =
      assigns
      |> assign(changed?: not Enum.empty?(assigns.form.source.changes))

    ~H"""
    <div>
      <.header>
        User discord form
      </.header>
      <.simple_form
        for={@form}
        id="user-discord_change-form"
        phx-target={@myself}
        phx-change="validate"
        phx-submit="save"
      >
        <.input_tw
          field={@form[:discord_id]}
          type="text"
          label="New user discord ID"
          autocomplete="off"
        />

        <div class="flex space-x-2 mt-2">
          <div class="flex-1">
            <.link
              patch={~p"/moderation/users/#{@user.id}"}
              class="btn btn-neutral btn-soft w-full"
            >
              Cancel
            </.link>
          </div>
          <div class="flex-1">
            <.button
              phx-disable-with="Saving..."
              class={["w-full btn btn-primary", not @changed? && "btn-soft"]}
            >
              Change Discord ID
            </.button>
          </div>
        </div>
      </.simple_form>
    </div>
    """
  end

  @impl LiveComponent
  def update(%{user: user} = assigns, socket) do
    {:ok,
     socket |> assign(assigns) |> assign_new(:form, fn -> to_form(Account.change_user(user)) end)}
  end

  @impl LiveComponent
  def handle_event("validate", %{"user" => %{"discord_id" => discord_id}}, socket) do
    changeset = User.discord_id_changeset(socket.assigns.user, %{discord_id: discord_id})
    {:noreply, socket |> assign(form: to_form(changeset, action: :validate))}
  end

  def handle_event("save", %{"user" => %{"discord_id" => new_discord_id}}, socket) do
    %{user: %User{} = user, scope: scope} = socket.assigns

    result =
      Repo.transact(fn ->
        with true <- UserLib.can_access_user?(user, scope),
             true <- allow?(scope, "Senior moderator"),
             %Changeset{valid?: true} = changeset <-
               User.discord_id_changeset(user, %{discord_id: new_discord_id}),
             {:ok, %User{} = updated_user} <- Repo.update(changeset),
             %{} <-
               add_audit_log(scope, "Changed discord id", %{
                 user_id: user.id,
                 old_discord_id: user.discord_id,
                 new_discord_id: new_discord_id
               }) do
          Account.decache_user(user.id)
          {:ok, updated_user}
        else
          # We have a few things that don't return an error pair
          # this catches them for the transaction
          {:error, error} ->
            {:error, error}

          %Changeset{valid?: false} = changeset ->
            {:error, changeset}

          false ->
            # user requesting the action has insufficient permissions
            {:error, :not_allowed}
        end
      end)

    case result do
      {:ok, _updated_user} ->
        socket
        |> put_flash(:info, "User discord id changed successfully")
        |> push_patch(to: ~p"/moderation/users/#{user.id}")
        |> noreply()

      {:error, :not_allowed} ->
        notify_parent(:not_allowed)
        {:noreply, socket}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset, action: :validate))}
      {:error, _error} ->
        notify_parent(:something_went_wrong)
         {:noreply, socket}
    end
  end

  defp notify_parent(msg), do: send(self(), {__MODULE__, msg})
end
