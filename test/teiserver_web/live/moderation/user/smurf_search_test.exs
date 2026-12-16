defmodule TeiserverWeb.ModerationLive.User.SmurfSearchTest do
  alias Ecto.UUID
  alias Teiserver.Account
  alias Teiserver.Battle
  alias Teiserver.Helpers.GeneralTestLib
  alias Teiserver.TeiserverTestLib

  use TeiserverWeb.ConnCase

  import Phoenix.LiveViewTest

  describe "SmurfSearch LiveView" do
    setup [:auth]

    test "renders streamed matches, match counts, and async stat occurrences", %{conn: conn} do
      target = GeneralTestLib.make_user(%{"name" => "smurf_target_user"})
      matched = GeneralTestLib.make_user(%{"name" => "smurf_matched_user"})
      unrelated = GeneralTestLib.make_user(%{"name" => "smurf_unrelated_user"})

      Teiserver.cache_delete(:teiserver_account_smurf_key_types, "hw1")
      on_exit(fn -> Teiserver.cache_delete(:teiserver_account_smurf_key_types, "hw1") end)
      {:ok, _key} = Account.create_smurf_key(target.id, "hw1", "shared-hw-key-1")
      {:ok, _key} = Account.create_smurf_key(matched.id, "hw1", "shared-hw-key-1")
      {:ok, _key} = Account.create_smurf_key(unrelated.id, "hw1", "other-hw-key-99")

      Account.update_user_stat(target.id, %{
        "hardware:cpuinfo" => "Ryzen-Unique-Test",
        "hardware:gpuinfo" => "",
        "country" => "XX",
        "player_minutes" => 120
      })

      Account.update_user_stat(matched.id, %{
        "hardware:cpuinfo" => "Ryzen-Unique-Test",
        "country" => "XX",
        "player_minutes" => 180,
        "win_rate.team" => 55
      })

      Account.update_user_stat(unrelated.id, %{
        "country" => "XX"
      })

      create_match_with_members(target, [
        {target.id, 0},
        {matched.id, 0}
      ])

      create_match_with_members(target, [
        {target.id, 0},
        {matched.id, 1}
      ])

      create_match_with_members(target, [
        {target.id, 1},
        {matched.id, 0}
      ])

      {:ok, view, _html} = live(conn, ~p"/moderation/users/#{target.id}/smurf_search")

      assert has_element?(view, "#smurf-matches")
      assert has_element?(view, "#user-smurf-keys")

      html = render_async(view)

      assert html =~ target.name
      assert html =~ matched.name
      refute html =~ unrelated.name

      matched_row = view |> element("#smurf-matches tr") |> render()
      assert matched_row =~ "3h"
      assert matched_row =~ "<td>1</td>"
      assert matched_row =~ "<td>2</td>"

      # "hardware:cpuinfo" matches target + matched (2), "country" matches all 3,
      # and empty-string "hardware:gpuinfo" is safely counted as 0.
      {:ok, occ_table} =
        view
        |> element("#stat-occurrences-table")
        |> render()
        |> table_to_map()

      occ_by_key =
        Map.new(occ_table.rows, fn row ->
          {row["Type"], row["Occurrences in playerbase"]}
        end)

      assert occ_by_key["hardware:cpuinfo"] == "2"
      assert occ_by_key["country"] == "3"
      assert occ_by_key["hardware:gpuinfo"] == "0"
    end

    test "renders cleanly when user has no smurf keys or stats", %{conn: conn} do
      target = GeneralTestLib.make_user(%{"name" => "CleanUserNoKeys"})

      {:ok, view, _html} = live(conn, ~p"/moderation/users/#{target.id}/smurf_search")
      html = render_async(view)

      assert html =~ target.name
      assert has_element?(view, "#smurf-matches")
      refute has_element?(view, "#smurf-matches tr")
    end
  end

  describe "query helpers" do
    test "Battle.count_matches_with_users/2 counts allied and opponent games in one query" do
      u1 = GeneralTestLib.make_user()
      u2 = GeneralTestLib.make_user()
      u3 = GeneralTestLib.make_user()

      create_match_with_members(u1, [{u1.id, 0}, {u2.id, 0}, {u3.id, 1}])
      create_match_with_members(u1, [{u1.id, 1}, {u2.id, 1}])
      create_match_with_members(u1, [{u1.id, 0}, {u2.id, 1}])

      assert Battle.count_matches_with_users(u1.id, []) == %{}

      counts = Battle.count_matches_with_users(u1.id, [u2.id, u3.id])
      assert counts[u2.id] == {2, 1}
      assert counts[u3.id] == {0, 1}
    end

    test "Account.count_user_stat_occurrences/1 counts matching values and skips empty or non-scalar values" do
      u1 = GeneralTestLib.make_user()
      u2 = GeneralTestLib.make_user()

      Account.update_user_stat(u1.id, %{
        "hardware:cpuinfo" => "CPU-Batch-Test",
        "hardware:raminfo" => 32,
        "hardware:gpuinfo" => ""
      })

      Account.update_user_stat(u2.id, %{
        "hardware:cpuinfo" => "CPU-Batch-Test",
        "hardware:raminfo" => 16
      })

      assert Account.count_user_stat_occurrences([]) == %{}

      counts =
        Account.count_user_stat_occurrences([
          {"hardware:cpuinfo", "CPU-Batch-Test"},
          {"hardware:raminfo", 32},
          {"hardware:gpuinfo", ""},
          {"previous_names", ["a", "b"]},
          {"missing_key", nil}
        ])

      assert counts == %{"hardware:cpuinfo" => 2, "hardware:raminfo" => 1}
    end

    test "Account.get_user_stat_data_batch/1 loads stats for requested users" do
      u1 = GeneralTestLib.make_user()
      u2 = GeneralTestLib.make_user()

      Account.update_user_stat(u1.id, %{"country" => "DE"})

      assert Account.get_user_stat_data_batch([]) == %{}

      batch = Account.get_user_stat_data_batch([u1.id, u2.id])
      assert batch[u1.id]["country"] == "DE"
      assert Map.get(batch, u2.id) == nil
    end
  end

  defp create_match_with_members(founder, user_teams) do
    now = DateTime.utc_now()

    {:ok, match} =
      Battle.create_match(%{
        uuid: UUID.generate(),
        server_uuid: UUID.generate(),
        map: "Comet Catcher",
        tags: %{},
        team_count: 2,
        team_size: 2,
        passworded: false,
        game_type: "Small Team",
        founder_id: founder.id,
        bots: %{},
        started: now,
        finished: now
      })

    Enum.each(user_teams, fn {user_id, team_id} ->
      {:ok, _membership} =
        Battle.create_match_membership(%{
          match_id: match.id,
          user_id: user_id,
          team_id: team_id,
          win: team_id == 0
        })
    end)

    match
  end

  defp auth(_state) do
    TeiserverTestLib.moderator_permissions()
    |> GeneralTestLib.conn_setup()
    |> TeiserverTestLib.conn_setup()
  end
end
