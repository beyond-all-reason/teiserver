defmodule TeiserverWeb.Moderation.UserLive.ShowTest do
  alias Teiserver.Account
  alias Teiserver.AccountFixtures
  alias Teiserver.Helpers.GeneralTestLib

  use TeiserverWeb.ConnCase, async: true

  describe "access control" do
    test "cannot access show page without authenticating" do
      {:ok, kw} = GeneralTestLib.conn_setup([], [:no_login])
      {:ok, conn} = Keyword.fetch(kw, :conn)

      {:error, {:redirect, %{to: path}}} =
        live(conn, ~p"/moderation/users/123")

      assert path == ~p"/login"
    end

    test "cannot access show page when unauthorized" do
      {:ok, kw} = GeneralTestLib.conn_setup(["Overwatch"])
      {:ok, conn} = Keyword.fetch(kw, :conn)

      {:error, {:redirect, %{to: path}}} =
        live(conn, ~p"/moderation/users/123")

      assert path == ~p"/"
    end

    test "can access show page when authorized" do
      {:ok, kw} = GeneralTestLib.conn_setup(["Moderator"])
      {:ok, conn} = Keyword.fetch(kw, :conn)
      user = AccountFixtures.user_fixture()

      {:ok, _live, _html} = live(conn, ~p"/moderation/users/#{user.id}")
    end
  end

  describe "altering data" do
    setup [:auth]

    test "rename", %{conn: conn} do
      user = AccountFixtures.user_fixture()

      {:ok, live, _html} = live(conn, ~p"/moderation/users/#{user.id}/edit/name")

      live
      |> form("#user-rename-form", user: %{name: "Invalid name for a few reasons"})
      |> render_submit()

      html = live |> render()
      assert html =~ ~s(Max length 20 characters)

      # Ensure nothing changed
      assert Account.get_user_by_id!(user.id).name == user.name

      random_name = "renamed#{:rand.uniform(899_999_999) + 100_000_000}"

      live
      |> form("#user-rename-form", user: %{name: random_name})
      |> render_submit()

      assert_patch(live, "/moderation/users/#{user.id}")

      # Ensure it has changed over
      assert Account.get_user_by_id!(user.id).name == random_name
    end

    test "change email", %{conn: conn} do
      user = AccountFixtures.user_fixture()

      {:ok, live, _html} = live(conn, ~p"/moderation/users/#{user.id}/edit/email")

      live
      |> form("#user-email_change-form", user: %{email: "No at symbol"})
      |> render_submit()

      html = live |> render()
      assert html =~ ~s(invalid email)

      # Ensure nothing changed
      assert Account.get_user_by_id!(user.id).email == user.email

      new_email = "random_email@#{:rand.uniform(899_999_999) + 100_000_000}.com"

      live
      |> form("#user-email_change-form", user: %{email: new_email})
      |> render_submit()

      assert_patch(live, "/moderation/users/#{user.id}")

      # Ensure it has changed over
      assert Account.get_user_by_id!(user.id).email == new_email
    end

    test "change roles", %{conn: conn} do
      user = AccountFixtures.user_fixture(%{roles: ["Verified", "Bot", "Contributor"]})

      {:ok, live, _html} = live(conn, ~p"/moderation/users/#{user.id}/edit/roles")

      # We would like to use the `form` function for this submission but it doesn't work with
      # the checkboxes.
      # Here we:
      # - Cannot set Admin but try to, it should stay false
      # - Cannot set Bot but try to set it to false, it should stay true
      # - Do not alter Contributor, it should stay True
      # - Set trusted to true
      # - Remove Verified
      live
      |> element("#user-roles_change-form")
      |> render_submit(%{
        roles: %{Admin: "true", Trusted: "true", Verified: "false", Bot: "false"}
      })

      assert_patch(live, "/moderation/users/#{user.id}")

      # Ensure it has changed over
      assert Account.get_user_by_id!(user.id).roles == ["Bot", "Contributor", "Trusted"]
    end

    @tag :moderator
    test "moderator can change discord id", %{conn: conn} do
      discord_id = 12_345_678
      user = AccountFixtures.user_fixture(%{discord_id: discord_id})

      {:ok, live, _html} = live(conn, ~p"/moderation/users/#{user.id}/edit/discord")

      live
      |> form("#user-discord_change-form",
        user: %{
          discord_id: "w2c033"
        }
      )
      |> render_submit()

      html = live |> render()
      assert html =~ ~s(is invalid)

      assert Account.get_user_by_id!(user.id).discord_id == discord_id

      new_discord_id = 876_543_21

      live
      |> form("#user-discord_change-form", user: %{discord_id: new_discord_id})
      |> render_submit()

      assert Account.get_user_by_id!(user.id).discord_id == new_discord_id
    end

    test "clear smurf link - with smurf", %{conn: conn} do
      origin = AccountFixtures.user_fixture()
      smurf = AccountFixtures.user_fixture()

      {:ok, smurf} = Account.update_user_smurf(smurf, %{smurf_of_id: origin.id})
      assert smurf.smurf_of_id == origin.id

      {:ok, live, _html} = live(conn, ~p"/moderation/users/#{smurf.id}")

      live
      |> element("span", "Clear smurf link")
      |> render_click()

      assert_redirect(live, "/moderation/users/#{smurf.id}")

      # Ensure it has changed over
      assert Account.get_user_by_id!(smurf.id).smurf_of_id == nil
    end

    test "clear smurf link - no smurf", %{conn: conn} do
      not_smurf = AccountFixtures.user_fixture()
      assert is_nil(not_smurf.smurf_of_id)

      {:ok, live, _html} = live(conn, ~p"/moderation/users/#{not_smurf.id}")

      live
      |> element("span", "Clear smurf link")
      |> render_click()

      html = render(live)

      assert html =~ ~s(Unable to clear smurf link)

      # Ensure it stayed the same
      assert Account.get_user_by_id!(not_smurf.id).smurf_of_id == nil
    end
  end

  describe "rendering data" do
    setup [:auth]

    # For reasons unknown this test fails despite being made by the generator
    # at this stage I'm happy for it to fail and address it later, might be
    # the newer version of phoenix solves it and we're trying to do things
    # across two different versions
    @tag :needs_attention
    test "redirect on no ID", %{conn: conn} do
      {:error,
       {:redirect,
        %{
          status: 302,
          to: "/moderation/users/list",
          flash: _flash
        }}} =
        live(conn, ~p"/moderation/users/123456789")
    end

    test "render with ID", %{conn: conn} do
      user = AccountFixtures.user_fixture()

      {:ok, _live, html} = live(conn, ~p"/moderation/users/#{user.id}")

      # Strip out whitespace so it's on one line and easier to match correctly
      html = normalise_text(html)

      assert html =~ ~s(<dd class="list-content-item"> #{user.name} </dd>)
    end
  end

  defp auth(%{moderator: true}) do
    TeiserverTestLib.moderator_permissions()
    |> GeneralTestLib.conn_setup()
    |> TeiserverTestLib.conn_setup()
  end

  defp auth(_state) do
    TeiserverTestLib.senior_moderator_permissions()
    |> GeneralTestLib.conn_setup()
    |> TeiserverTestLib.conn_setup()
  end
end
