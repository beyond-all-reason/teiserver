defmodule Teiserver.Bridge.DiscordReportTest do
  alias Teiserver.Bridge.Commands.FindreportsCommand
  alias Teiserver.Bridge.Commands.PostCommand
  alias Teiserver.Bridge.DiscordBridgeBot
  alias Teiserver.Communication
  alias Teiserver.Communication.DiscordChannelLib

  use Teiserver.DataCase, async: false

  import Mock
  import Teiserver.Moderation.ModerationTestLib

  test "findreports and post keep valid links and omit legacy report links" do
    action = action_fixture(%{discord_message_id: 987, notes: "Moderator note"})
    attrs = %{result_id: action.id, target_id: action.target_id, discord_message_id: 111}
    chat = report_fixture(attrs)
    game = report_fixture(Map.merge(attrs, %{type: "actions", discord_message_id: 222}))

    legacy =
      report_fixture(%{attrs | discord_message_id: 333})
      |> change(type: "Manual")
      |> Repo.update!()

    channels = %{
      "Moderation reports" => %{channel_id: 42},
      "Overwatch reports" => %{channel_id: 43}
    }

    with_mock Communication,
      get_discord_channel: &Map.get(channels, &1),
      get_guild_id: fn -> 7 end,
      new_interaction_response: &DiscordChannelLib.new_interaction_response/1 do
      mixed = FindreportsCommand.execute(nil, %{"id" => "987"}).data.content
      assert mixed =~ "Moderator note"
      refute mixed =~ "/333"

      for {report, suffix} <- [{chat, "42/111"}, {game, "43/222"}] do
        url = "https://discord.com/channels/7/" <> suffix
        assert mixed =~ url
        assert find(report) == "**Report Link:**\n- " <> url
        assert preview(report) =~ "**Original:** " <> url
      end

      assert find(legacy) == "No Report Link available"
      message = preview(legacy)
      assert message =~ "**Status:** Actioned"
      refute message =~ "discord.com/channels/"
    end
  end

  test "unknown report types skip automatic Discord posts and updates" do
    report = %Teiserver.Moderation.Report{type: "Manual", discord_message_id: 333}

    with_mock Communication, [] do
      assert is_nil(DiscordBridgeBot.new_report(report))
      assert is_nil(DiscordBridgeBot.update_report(report))
    end
  end

  defp find(report) do
    options = %{"mode" => "report_id", "id" => to_string(report.id)}
    %{data: %{flags: 64, content: text}} = FindreportsCommand.execute(nil, options)
    text
  end

  defp preview(report) do
    input = %{data: %{options: [%{name: "report", options: [%{value: report.id}]}]}}
    %{data: %{flags: 64, content: text, components: [_row]}} = PostCommand.execute(input, %{})
    text
  end
end
