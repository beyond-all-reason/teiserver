defmodule TeiserverWeb.Moderation.ReportUser.IndexLiveTest do
  @moduledoc false

  alias Teiserver.Helpers.GeneralTestLib
  alias Teiserver.Moderation
  alias Teiserver.TeiserverTestLib

  use TeiserverWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  defp auth_setup(_context) do
    GeneralTestLib.conn_setup(TeiserverTestLib.player_permissions())
    |> TeiserverTestLib.conn_setup()
  end

  defp anon_setup(_context) do
    GeneralTestLib.conn_setup([], [:no_login])
  end

  describe "Anon" do
    setup [:anon_setup]

    test "index", %{conn: conn} do
      user = TeiserverTestLib.new_user()

      {:error, {:redirect, %{to: "/login", flash: %{"error" => "Invalid credentials"}}}} =
        live(conn, ~p"/moderation/report_user/#{user.id}")
    end
  end

  describe "Index" do
    setup [:auth_setup]

    test "rejects an unknown type and keeps the form usable", %{conn: conn} do
      user = TeiserverTestLib.new_user()
      {:ok, view, _html} = live(conn, ~p"/moderation/report_user/#{user.id}")

      render_click(view, "select-type", %{"type" => "Manual"})
      render_click(view, "select-sub_type", %{"sub_type" => "other"})
      assert render_click(view, "submit-extra-text") =~ "Could not submit your report."

      assert Moderation.list_reports(search: [target_id: user.id]) == []
      assert view |> element("#type-chat") |> render_click() =~ "Type of chat"
    end

    test "anon index", %{conn: conn, user: conn_user} do
      user = TeiserverTestLib.new_user()

      # Ensure no existing groups
      assert Moderation.list_reports(where: [target_id: user.id]) |> Enum.empty?()

      {:ok, index_live, html} = live(conn, ~p"/moderation/report_user/#{user.id}")

      assert html =~ "Reporting user: #{user.name}"
      assert html =~ "Chat / Communication"
      refute html =~ "Type of chat"
      refute html =~ "Which match?"
      refute html =~ "select-no-match"
      refute html =~ "Extra info:"

      # Select type of chat
      html = index_live |> element("#type-chat") |> render_click()
      assert html =~ "Chat / Communication"
      assert html =~ "Type of chat"
      refute html =~ "Which match?"
      refute html =~ "select-no-match"
      refute html =~ "Extra info:"

      # Select sub-type of Hate speech, should reveal a lot more
      html = index_live |> element("#sub_type-hate") |> render_click()
      assert html =~ "Chat / Communication"
      assert html =~ "Type of chat"
      assert html =~ "Which match?"
      assert html =~ "select-no-match"
      assert html =~ "Extra info:"

      # Select no match, no changes to content
      html = index_live |> element("#select-no-match-btn") |> render_click()
      assert html =~ "Chat / Communication"
      assert html =~ "Type of chat"
      assert html =~ "Which match?"
      assert html =~ "select-no-match"
      assert html =~ "Extra info:"

      # Insert extra info

      html =
        index_live
        |> element("#report_extra_text")
        |> render_keyup(%{"value" => "The extra text in my report"})

      assert html =~ "Extra info:"
      # assert html =~ "The extra text in my report"

      html = index_live |> element("#submit-report-btn") |> render_click()
      refute html =~ "Chat / Communication"
      refute html =~ "Type of chat"
      refute html =~ "Which match?"
      refute html =~ "select-no-match"
      refute html =~ "Extra info:"
      assert html =~ "Your report has been submitted"

      # Lets see if the report has come through!
      [report] = Moderation.list_reports(where: [target_id: user.id])
      assert report.extra_text == "The extra text in my report"
      assert report.target_id == user.id
      assert report.reporter_id == conn_user.id
    end
  end
end
