defmodule Teiserver.TachyonLobby.ListBroadcasterTest do
  alias Teiserver.Helpers.PubSubHelper
  alias Teiserver.TachyonLobby.ListBroadcaster
  alias Teiserver.TachyonLobby.Types, as: LT

  use ExUnit.Case, async: true

  @moduletag :tachyon

  setup do
    id = System.unique_integer([:positive])
    list_topic = "test_lobby_list_#{id}"
    batched_topic = "test_lobby_list_batched_#{id}"

    pid =
      start_supervised!(
        {ListBroadcaster,
         name: nil,
         list_topic: list_topic,
         batched_topic: batched_topic,
         flush_interval_ms: :manual}
      )

    :ok = ListBroadcaster.subscribe(batched_topic)
    on_exit(fn -> ListBroadcaster.unsubscribe(batched_topic) end)

    {:ok, broadcaster: pid, list_topic: list_topic, batched_topic: batched_topic}
  end

  test "broadcasts new lobby as pre-encoded lobby/listUpdated frame", ctx do
    PubSubHelper.broadcast(ctx.list_topic, %{
      event: :add_lobby,
      counter: 0,
      lobby_id: "lobby-id",
      overview: lobby_overview()
    })

    :ok = ListBroadcaster.flush(ctx.broadcaster)
    assert_receive {:lobby_list_updated, flushed_at, frame}
    assert is_integer(flushed_at)

    decoded = Jason.decode!(frame)
    assert decoded["commandId"] == "lobby/listUpdated"

    assert decoded["data"]["lobbies"]["lobby-id"] == %{
             "id" => "lobby-id",
             "name" => "lobby-name",
             "tags" => %{},
             "mapName" => "map_name",
             "gameVersion" => "game_version",
             "engineVersion" => "engine_version",
             "areBossesEnabled" => true,
             "currentBattle" => nil,
             "playerCount" => 2,
             "maxPlayerCount" => 10
           }
  end

  test "sends incremental update for existing lobby", ctx do
    PubSubHelper.broadcast(ctx.list_topic, %{
      event: :add_lobby,
      counter: 0,
      lobby_id: "lobby-id",
      overview: lobby_overview()
    })

    :ok = ListBroadcaster.flush(ctx.broadcaster)
    assert_receive {:lobby_list_updated, _ts, _frame}

    PubSubHelper.broadcast(ctx.list_topic, %{
      event: :update_lobby,
      counter: 1,
      lobby_id: "lobby-id",
      changes: %{name: "new name"}
    })

    :ok = ListBroadcaster.flush(ctx.broadcaster)
    assert_receive {:lobby_list_updated, _ts, frame}

    assert Jason.decode!(frame)["data"]["lobbies"]["lobby-id"] == %{
             "id" => "lobby-id",
             "name" => "new name",
             "currentBattle" => nil
           }
  end

  test "coalesces updates until flush", ctx do
    PubSubHelper.broadcast(ctx.list_topic, %{
      event: :add_lobby,
      counter: 0,
      lobby_id: "lobby-id",
      overview: lobby_overview()
    })

    refute_receive {:lobby_list_updated, _, _}

    PubSubHelper.broadcast(ctx.list_topic, %{
      event: :update_lobby,
      counter: 1,
      lobby_id: "lobby-id",
      changes: %{name: "new name", player_count: 4}
    })

    :ok = ListBroadcaster.flush(ctx.broadcaster)
    assert_receive {:lobby_list_updated, _ts, frame}

    lobby = Jason.decode!(frame)["data"]["lobbies"]["lobby-id"]
    assert lobby["name"] == "new name"
    assert lobby["playerCount"] == 4
    assert lobby["mapName"] == "map_name"
  end

  test "batches updates across different lobbies", ctx do
    PubSubHelper.broadcast(ctx.list_topic, %{
      event: :add_lobby,
      counter: 0,
      lobby_id: "lobby1",
      overview: lobby_overview()
    })

    PubSubHelper.broadcast(ctx.list_topic, %{
      event: :add_lobby,
      counter: 0,
      lobby_id: "lobby2",
      overview: lobby_overview()
    })

    PubSubHelper.broadcast(ctx.list_topic, %{
      event: :update_lobby,
      counter: 1,
      lobby_id: "lobby1",
      changes: %{name: "new name"}
    })

    :ok = ListBroadcaster.flush(ctx.broadcaster)
    assert_receive {:lobby_list_updated, _ts, frame}

    lobbies = Jason.decode!(frame)["data"]["lobbies"]
    assert lobbies["lobby1"]["name"] == "new name"
    assert lobbies["lobby2"]["name"] == "lobby-name"
  end

  test "drops stale add and update events using counter", ctx do
    PubSubHelper.broadcast(ctx.list_topic, %{
      event: :add_lobby,
      counter: 10,
      lobby_id: "lobby1",
      overview: lobby_overview()
    })

    PubSubHelper.broadcast(ctx.list_topic, %{
      event: :add_lobby,
      counter: 10,
      lobby_id: "lobby1",
      overview: %{lobby_overview() | name: "duplicate"}
    })

    PubSubHelper.broadcast(ctx.list_topic, %{
      event: :update_lobby,
      counter: 5,
      lobby_id: "lobby1",
      changes: %{name: "stale"}
    })

    :ok = ListBroadcaster.flush(ctx.broadcaster)
    assert_receive {:lobby_list_updated, _ts, frame}

    assert Jason.decode!(frame)["data"]["lobbies"]["lobby1"]["name"] == "lobby-name"
  end

  test "broadcasts nothing when no changes are pending", ctx do
    :ok = ListBroadcaster.flush(ctx.broadcaster)
    refute_receive {:lobby_list_updated, _, _}
  end

  test "removes lobby and cleans up its counter", ctx do
    PubSubHelper.broadcast(ctx.list_topic, %{
      event: :add_lobby,
      counter: 10,
      lobby_id: "lobby1",
      overview: lobby_overview()
    })

    :ok = ListBroadcaster.flush(ctx.broadcaster)
    assert_receive {:lobby_list_updated, _ts, _frame}

    PubSubHelper.broadcast(ctx.list_topic, %{event: :remove_lobby, lobby_id: "lobby1"})
    :ok = ListBroadcaster.flush(ctx.broadcaster)
    assert_receive {:lobby_list_updated, _ts, frame}

    assert Jason.decode!(frame)["data"]["lobbies"] == %{"lobby1" => nil}

    # Counter was deleted, so a fresh add with counter 0 is accepted
    PubSubHelper.broadcast(ctx.list_topic, %{
      event: :add_lobby,
      counter: 0,
      lobby_id: "lobby1",
      overview: lobby_overview()
    })

    :ok = ListBroadcaster.flush(ctx.broadcaster)
    assert_receive {:lobby_list_updated, _ts, frame2}
    assert Jason.decode!(frame2)["data"]["lobbies"]["lobby1"]["name"] == "lobby-name"
  end

  test "stops receiving messages after unsubscribe", ctx do
    PubSubHelper.broadcast(ctx.list_topic, %{
      event: :add_lobby,
      counter: 0,
      lobby_id: "lobby1",
      overview: lobby_overview()
    })

    :ok = ListBroadcaster.unsubscribe(ctx.batched_topic)
    :ok = ListBroadcaster.flush(ctx.broadcaster)

    refute_receive {:lobby_list_updated, _, _}
  end

  defp lobby_overview do
    %LT.ListOverview{
      counter: 0,
      name: "lobby-name",
      player_count: 2,
      max_player_count: 10,
      map_name: "map_name",
      engine_version: "engine_version",
      game_version: "game_version",
      boss_enabled?: true
    }
  end
end
