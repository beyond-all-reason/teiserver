defmodule TeiserverWeb.ModerationLive.ReportUser.Index do
  @moduledoc false
  alias Teiserver.Account
  alias Teiserver.Battle
  alias Teiserver.Helper.DateHelper
  alias Teiserver.Moderation
  alias Teiserver.Moderation.ReportLib

  use TeiserverWeb, :live_view

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    socket
    |> assign(report: %{}, user: nil, stage: :loading, extra_text: "")
    |> apply_structure()
    |> ok()
  end

  @impl Phoenix.LiveView
  def handle_params(%{"id" => id}, _url, socket) do
    user = Account.get_user_by_id(id)

    socket
    |> assign(
      user: user,
      stage: :in_progress,
      type: nil,
      sub_type: nil,
      match_id: nil,
      show_matches: false,
      result: nil,
      report: %{
        user_id: user.id
      }
    )
    |> allowed_to_use_form()
    |> get_user_matches()
    |> get_relationship()
    |> noreply()
  end

  def handle_params(_params, _url, socket) do
    socket
    |> assign(stage: :user, result: nil)
    |> noreply()
  end

  @impl Phoenix.LiveView
  def handle_event(
        "submit-extra-text",
        _event,
        %{assigns: assigns} = socket
      ) do
    match_id =
      case assigns.match_id do
        :no_match -> nil
        _any -> assigns.match_id
      end

    report_params = %{
      reporter_id: assigns.current_user.id,
      target_id: assigns.user.id,
      type: assigns.type,
      sub_type: assigns.sub_type,
      extra_text: assigns.extra_text,
      match_id: match_id
    }

    case Moderation.create_report(report_params) do
      {:ok, _report} ->
        socket
        |> assign(result: :success, stage: :completed)
        |> noreply()

      {:error, _changeset} ->
        socket
        |> put_flash(:error, "Could not submit your report. Check your selections and try again.")
        |> noreply()
    end
  end

  def handle_event(
        "update-extra-text",
        %{"value" => value},
        socket
      ) do
    socket
    |> assign(extra_text: value)
    |> noreply()
  end

  def handle_event(
        "select-match-" <> match_id_str,
        _params,
        socket
      ) do
    socket
    |> assign(match_id: String.to_integer(match_id_str))
    |> noreply()
  end

  def handle_event("select-no-match", _params, socket) do
    socket
    |> assign(match_id: :no_match)
    |> noreply()
  end

  def handle_event(
        "select-sub_type",
        %{"sub_type" => sub_type},
        socket
      ) do
    socket
    |> assign(sub_type: sub_type)
    |> noreply()
  end

  def handle_event("select-type", %{"type" => type}, socket) do
    type = if List.keymember?(socket.assigns.types, type, 1), do: type

    socket
    |> assign(type: type, sub_type: nil)
    |> noreply()
  end

  def handle_event(
        "ignore-user",
        _event,
        %{assigns: %{current_user: current_user, user: user}} = socket
      ) do
    socket =
      case Account.ignore_user(current_user.id, user.id) do
        {:ok, _result} ->
          socket
          |> put_flash(:success, "You are now ignoring #{user.name}")
          |> get_relationship()

        {:error, reason} ->
          socket
          |> put_flash(:warning, "Failed to ignore user: #{reason}")
          |> get_relationship()
      end

    {:noreply, socket}
  end

  def handle_event(
        "unignore-user",
        _event,
        %{assigns: %{current_user: current_user, user: user}} = socket
      ) do
    case Account.unignore_user(current_user.id, user.id) do
      {:ok, _result} ->
        socket
        |> put_flash(:success, "You are no longer ignoring #{user.name}")
        |> get_relationship()
        |> noreply()

      {:error, reason} ->
        socket
        |> put_flash(:warning, "Failed to ignore user: #{reason}")
        |> get_relationship()
        |> noreply()
    end
  end

  def handle_event(
        "avoid-user",
        _event,
        %{assigns: %{current_user: current_user, user: user}} = socket
      ) do
    case Account.avoid_user(current_user.id, user.id) do
      {:ok, _result} ->
        socket
        |> put_flash(:success, "You are now avoiding #{user.name}")
        |> get_relationship()
        |> noreply()

      {:error, reason} ->
        socket
        |> put_flash(:warning, "Failed to avoid user: #{reason}")
        |> get_relationship()
        |> noreply()
    end
  end

  def handle_event(
        "block-user",
        _event,
        %{assigns: %{current_user: current_user, user: user}} = socket
      ) do
    case Account.block_user(current_user.id, user.id) do
      {:ok, _result} ->
        socket
        |> put_flash(:success, "You are now blocking #{user.name}")
        |> get_relationship()
        |> noreply()

      {:error, reason} ->
        socket
        |> put_flash(:warning, "Failed to block user: #{reason}")
        |> get_relationship()
        |> noreply()
    end
  end

  def handle_event(_text, _event, socket) do
    {:noreply, socket}
  end

  defp apply_structure(socket) do
    socket
    |> assign(:types, ReportLib.types())
    |> assign(:sub_types, ReportLib.sub_types())
  end

  defp get_user_matches(%{assigns: %{stage: :not_allowed}} = socket) do
    socket
  end

  defp get_user_matches(%{assigns: %{user: user}} = socket) do
    # For testing, change the days to a large number to see more matches
    cutoff = DateTime.utc_now() |> DateTime.shift(day: -1) |> DateTime.shift(hour: -12)
    tz = socket.assigns[:tz]

    matches =
      Battle.list_matches(
        search: [
          started_after: cutoff,
          user_id: user.id
        ],
        order_by: "Newest first",
        select: [:id, :game_type, :team_size, :team_count, :finished, :map, :game_duration]
      )
      |> Enum.map(fn match ->
        label =
          case match.game_type do
            type when type in ["Small Team", "Large Team"] ->
              "#{match.team_size} vs #{match.team_size} on #{match.map}"

            "FFA" ->
              "#{match.team_count} way FFA on #{match.map}"

            v ->
              v
          end

        time_ago =
          if match.finished do
            DateHelper.date_to_str(match.finished, format: :hms_or_ymd, until: true, tz: tz)
          else
            "In progress now"
          end

        Map.merge(match, %{
          label: label,
          time_ago: time_ago
        })
      end)

    socket
    |> assign(:matches, matches)
  end

  defp allowed_to_use_form(
         %{assigns: %{current_user: current_user, user: target_user}} =
           socket
       ) do
    {allowed, failure_reason} =
      cond do
        current_user == nil ->
          {false, "You must be logged in to report someone"}

        current_user.id == target_user.id ->
          {false, "You cannot report yourself"}

        Account.restricted?(current_user.id, "Reporting") ->
          {false, "You are currently restricted from submitting new reports"}

        true ->
          {true, nil}
      end

    if allowed do
      socket
    else
      socket
      |> assign(failure_reason: failure_reason, stage: :not_allowed)
    end
  end

  defp get_relationship(%{assigns: %{stage: :not_allowed}} = socket) do
    socket
    |> assign(relationship: nil)
  end

  defp get_relationship(%{assigns: %{current_user: current_user, user: user}} = socket) do
    relationship = Account.get_relationship(current_user.id, user.id)

    socket
    |> assign(:relationship, relationship)
  end
end
