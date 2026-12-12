defmodule TeiserverWeb.ModerationLive.User.SmurfSearch do
  @moduledoc false
  alias Teiserver.Account
  alias Teiserver.Account.UserLib
  alias Teiserver.Account.UserQueries
  alias Teiserver.Battle
  alias TeiserverWeb.ModerationLive.UserComponents

  use TeiserverWeb, :live_view

  import Teiserver.Logging.Helpers, only: [add_audit_log: 3]

  @stat_occurrence_keys ~w(last_ip country lobby_client lobby_hash)

  @impl LiveView
  def mount(_params, _session, socket) do
    {:ok, socket}
  end

  @impl LiveView
  def handle_params(%{"id" => id}, _url, socket) when is_connected?(socket) do
    %{scope: scope} = socket.assigns

    user =
      UserQueries.users()
      |> UserQueries.where_id(id)
      |> UserQueries.load_user_stat()
      |> Repo.one()

    if UserLib.can_access_user?(user, scope) do
      user_stats = (user.user_stat && user.user_stat.data) || %{}

      stat_keys =
        user_stats
        |> Enum.filter(fn {key, _val} ->
          String.contains?(key, "hardware") or key in @stat_occurrence_keys
        end)
        |> Enum.sort_by(&elem(&1, 0))

      socket
      |> assign(
        user: user,
        user_stats: user_stats,
        stat_keys: stat_keys,
        moderator?: allow?(scope, "Moderator")
      )
      |> assign_async(:stat_occurrences, fn ->
        {:ok, %{stat_occurrences: Account.count_user_stat_occurrences(stat_keys)}}
      end)
      |> get_smurf_data()
      |> noreply()
    else
      if user do
        add_audit_log(scope, "User access attempt", %{
          user_id: user && user.id,
          page: "moderation/users/#{user.id}/smurf_search"
        })
      end

      socket
      |> put_flash(:error, "Unable to access this user")
      |> redirect(to: ~p"/moderation/users/#{user.id}/smurf_search")
      |> noreply()
    end
  end

  def handle_params(%{"id" => id}, _url, socket) do
    socket
    |> assign(
      user: nil,
      user_id: id
    )
    |> noreply()
  end

  defp get_smurf_data(%Socket{assigns: assigns} = socket) do
    %{user: user} = assigns

    all_user_keys =
      Account.list_smurf_keys(
        search: [
          user_id: user.id
        ],
        limit: :infinity,
        preload: [:type],
        order_by: "Newest first"
      )

    key_count_by_type_name =
      all_user_keys
      |> Enum.frequencies_by(& &1.type.name)
      |> Enum.sort()

    user_key_lookup = Map.new(all_user_keys, fn k -> {k.value, k} end)
    key_values = Enum.map(all_user_keys, & &1.value)

    matching_keys = Account.smurf_search(user, key_values)

    key_types =
      matching_keys
      |> Enum.map(fn {{type, _value}, _matches} -> type end)
      |> Enum.uniq()
      |> Enum.sort()

    users =
      matching_keys
      |> Enum.flat_map(fn {{_type, _value}, matches} -> Enum.map(matches, & &1.user) end)
      |> Map.new(fn matched_user -> {matched_user.id, matched_user} end)
      |> Map.values()
      |> Enum.sort_by(& &1.last_login, &>=/2)

    # Next we want to know the date of the key we matched against for that user
    key_lookup =
      matching_keys
      |> Enum.flat_map(fn {{matched_type, _matched_value}, matches} ->
        Enum.map(matches, fn match -> {{matched_type, match.user_id}, match} end)
      end)
      |> Enum.sort_by(fn {_k, v} -> v.last_updated end, &<=/2)
      |> Map.new()

    matched_ids = Enum.map(users, & &1.id)
    stats_map = Account.get_user_stat_data_batch(matched_ids)
    match_counts = Battle.count_matches_with_users(user.id, matched_ids)

    match_rows =
      Enum.map(users, fn matched_user ->
        {allied, vs} = Map.get(match_counts, matched_user.id, {0, 0})

        matched_keys =
          Map.new(key_types, fn type ->
            entry =
              case Map.get(key_lookup, {type, matched_user.id}) do
                nil -> nil
                match -> %{match: match, user_key: user_key_lookup[match.value]}
              end

            {type, entry}
          end)

        %{
          id: matched_user.id,
          user: matched_user,
          user_stats: Map.get(stats_map, matched_user.id, %{}),
          games_allied: allied,
          games_vs: vs,
          matched_keys: matched_keys
        }
      end)

    socket
    |> assign(
      key_types: key_types,
      key_count_by_type_name: key_count_by_type_name
    )
    |> stream(:matches, match_rows, reset: true)
    |> stream(:all_user_keys, all_user_keys, reset: true)
  end
end
