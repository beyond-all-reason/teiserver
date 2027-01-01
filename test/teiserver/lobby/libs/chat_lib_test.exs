defmodule Teiserver.Lobby.Libs.ChatLibTest do
  alias Phoenix.PubSub
  alias Teiserver.Account.ClientLib
  alias Teiserver.Battle
  alias Teiserver.Chat
  alias Teiserver.Chat.SpringLobbyMessage
  alias Teiserver.Coordinator.CoordinatorServer
  alias Teiserver.Lobby
  alias Teiserver.Lobby.ChatLib
  alias Teiserver.TeiserverTestLib

  use Teiserver.ServerCase

  setup do
    CoordinatorServer.make_and_cache_coordinator_account()
    :ok
  end

  describe "persist_system_message" do
    test "persists a system message" do
      lobby_id = TeiserverTestLib.make_lobby(%{name: "ExplainCommandTestText"})
      {:ok, msg} = ChatLib.persist_system_message("Test system message", lobby_id)
      assert match?(%SpringLobbyMessage{content: "system: Test system message"}, msg)
    end
  end

  describe "joinas votes" do
    setup do
      lobby_id = TeiserverTestLib.make_lobby()
      %{user: player} = TeiserverTestLib.async_auth_setup()
      Lobby.force_add_user_to_lobby(player.id, lobby_id)
      ClientLib.update_client(player.id, %{player: true, player_number: 1, team_number: 1})

      PubSub.subscribe(Teiserver.PubSub, "teiserver_lobby_chat:#{lobby_id}")
      PubSub.subscribe(Teiserver.PubSub, "teiserver_client_messages:#{player.id}")

      %{lobby_id: lobby_id, recipient: player.id, sender: TeiserverTestLib.new_user().id}
    end

    test "passes votes through for unranked games without bots", %{lobby_id: id} = ctx do
      Battle.set_modoption(id, "game/modoptions/ranked_game", "0")
      Battle.start_match(id)

      assert_vote(ctx, "!cv joinas Player", "!cv joinas Player")
      assert_vote(ctx, "!CALLVOTE  JoinAs Player", "!CALLVOTE  JoinAs Player")

      ChatLib.say(ctx.sender, "!joinas Player", id)
      assert_receive %{event: :say, message: "!joinas spec"}

      Chat.send_direct_message(ctx.sender, ctx.recipient, "!joinas Player")
      assert_receive %{event: :received_direct_message, message_content: ["!cv joinas Player"]}
    end

    test "changing the ranked setting does not affect a running game", %{lobby_id: id} = ctx do
      Battle.start_match(id)
      Battle.set_modoption(id, "game/modoptions/ranked_game", "0")

      assert_vote(ctx, "!CV JoinAs Player", "!cv joinas spec")
      assert_vote(ctx, "!callvote joinas Player", "!callvote joinas spec")
    end

    test "still allows votes in games with bots", %{lobby_id: id} = ctx do
      Battle.add_bot_to_lobby(id, %{name: "Bot"})
      Battle.start_match(id)

      assert_vote(ctx, "!cv joinas Player", "!cv joinas Player")
    end

    test "checks the current lobby bots even after game start", %{lobby_id: id} = ctx do
      Battle.start_match(id)
      assert_vote(ctx, "!cv joinas Player", "!cv joinas spec")

      Battle.add_bot_to_lobby(id, %{name: "Bot"})
      assert_vote(ctx, "!cv joinas Player", "!cv joinas Player")

      Battle.remove_bot(id, "Bot")
      assert_vote(ctx, "!cv joinas Player", "!cv joinas spec")
    end

    test "defaults to spectators without bots or a running match", ctx do
      assert_vote(ctx, "!cv joinas Player", "!cv joinas spec")
    end

    test "defaults to spectators when the ranked setting is missing", %{lobby_id: id} = ctx do
      Battle.remove_modoptions(id, ["game/modoptions/ranked_game"])
      Battle.start_match(id)

      assert_vote(ctx, "!cv joinas Player", "!cv joinas spec")
    end
  end

  defp assert_vote(ctx, command, expected) do
    ChatLib.say(ctx.sender, command, ctx.lobby_id)
    assert_receive %{event: :say, message: ^expected}

    Chat.send_direct_message(ctx.sender, ctx.recipient, command)
    assert_receive %{event: :received_direct_message, message_content: [^expected]}
  end
end
