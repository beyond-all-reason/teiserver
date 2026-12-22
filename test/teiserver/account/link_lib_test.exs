defmodule Teiserver.Account.LinkLibTest do
  alias Teiserver.Account
  alias Teiserver.Account.AccountTestLib
  alias Teiserver.Account.Friend
  alias Teiserver.Game

  use Teiserver.DataCase

  @moduletag :tachyon

  defp steam_user_fixture do
    id = :rand.uniform(999_999_999)

    {:ok, user} =
      Account.register_steam_user(
        %{steam_id: id, name: "Steam#{id}"},
        "127.0.0.1"
      )

    user
  end

  defp rating_type_fixture(name) do
    {:ok, type} = Game.create_rating_type(%{name: name, icon: "icon", colour: "colour"})
    type.id
  end

  defp rating_fixture(user, rating_type_id, season, rating, num_matches) do
    # Rating is calculated different but for simplicty just using rating as value for
    # skill, rating and leaderboard rating, doesn't matter for tests here
    {:ok, _rating} =
      Account.create_rating(%{
        user_id: user.id,
        rating_type_id: rating_type_id,
        season: season,
        rating_value: rating,
        skill: rating,
        uncertainty: 3.0,
        leaderboard_rating: rating,
        last_updated: DateTime.utc_now(),
        num_matches: num_matches,
        num_wins: 1
      })
  end

  defp relationship_fixture(from, to, state) do
    {:ok, _relationship} =
      Account.create_relationship(%{from_user_id: from.id, to_user_id: to.id, state: state})
  end

  test "older account remains" do
    # BAR older
    bar = AccountTestLib.user_fixture()
    steam = steam_user_fixture()

    assert {:ok, linked} = Account.link_accounts(steam, bar, "127.0.0.1")
    assert linked.id == bar.id
    assert linked.name == steam.name
    assert linked.steam_id == steam.steam_id
    assert linked.email == bar.email
    assert Account.get_user(steam.id) == nil

    # Steam older
    steam = steam_user_fixture()
    bar = AccountTestLib.user_fixture()

    assert {:ok, linked} = Account.link_accounts(steam, bar, "127.0.0.1")
    assert linked.id == steam.id
    assert linked.name == steam.name
    assert linked.steam_id == steam.steam_id
    assert linked.email == bar.email
    assert linked.password == bar.password
    assert Account.get_user(bar.id) == nil
  end

  test "playtime summed" do
    bar = AccountTestLib.user_fixture()
    steam = steam_user_fixture()

    Account.update_user_stat(bar.id, %{player_minutes: 100, total_minutes: 100})
    Account.update_user_stat(steam.id, %{player_minutes: 50, total_minutes: 50})

    assert {:ok, linked} = Account.link_accounts(steam, bar, "127.0.0.1")

    assert %{"player_minutes" => 150, "total_minutes" => 150} =
             Account.get_user_stat_data(linked.id)
  end

  test "higher rating kept, matches summed" do
    bar = AccountTestLib.user_fixture()
    steam = steam_user_fixture()
    duel = rating_type_fixture("Duel")
    team = rating_type_fixture("Large Team")

    rating_fixture(bar, duel, 1, 10.0, 10)
    rating_fixture(steam, duel, 1, 20.0, 20)

    rating_fixture(bar, team, 1, 30.0, 30)
    rating_fixture(steam, team, 1, 15.0, 15)

    rating_fixture(steam, duel, 2, 5.0, 5)

    assert {:ok, linked} = Account.link_accounts(steam, bar, "127.0.0.1")

    # Higher rating is kept per season and per rating type, num wins and matches summed
    assert %{rating_value: 20.0, num_matches: 30, num_wins: 2} =
             Account.get_rating(linked.id, duel, 1)

    assert %{rating_value: 30.0, num_matches: 45, num_wins: 2} =
             Account.get_rating(linked.id, team, 1)

    assert %{rating_value: 5.0, num_matches: 5, num_wins: 1} =
             Account.get_rating(linked.id, duel, 2)
  end

  test "moves friends and friend requests" do
    bar = AccountTestLib.user_fixture()
    friend = AccountTestLib.user_fixture()
    steam = steam_user_fixture()
    shared_friend = AccountTestLib.user_fixture()
    requested = AccountTestLib.user_fixture()

    {:ok, _friend} = Account.create_friend(steam.id, friend.id)
    {:ok, _friend} = Account.create_friend(steam.id, shared_friend.id)
    {:ok, _friend} = Account.create_friend(bar.id, shared_friend.id)
    {:ok, _friend} = Account.create_friend(bar.id, steam.id)
    {:ok, _request} = Account.create_friend_request(steam.id, requested.id)

    assert length(Account.list_friend_ids_of_user(bar.id)) == 2

    assert {:ok, linked} = Account.link_accounts(steam, bar, "127.0.0.1")

    friend_ids = Account.list_friend_ids_of_user(linked.id)
    assert friend.id in friend_ids
    assert shared_friend.id in friend_ids
    assert %Friend{} = Account.get_friend(linked.id, friend.id)

    assert [request] = Account.list_friend_requests(where: [from_user_id: linked.id])
    assert request.to_user_id == requested.id
  end

  test "relationship conflict resolution" do
    bar = AccountTestLib.user_fixture()
    steam = steam_user_fixture()
    blocked = AccountTestLib.user_fixture()
    avoided = AccountTestLib.user_fixture()

    relationship_fixture(bar, blocked, "avoid")
    relationship_fixture(steam, blocked, "block")

    relationship_fixture(bar, avoided, "avoid")
    {:ok, _friend} = Account.create_friend(steam.id, avoided.id)

    assert {:ok, linked} = Account.link_accounts(steam, bar, "127.0.0.1")

    # Higher priority gets applied (block > avoid > friend)
    assert Account.get_relationship(linked.id, blocked.id).state == "block"
    assert Account.get_relationship(linked.id, avoided.id).state == "avoid"
    assert Account.get_friend(linked.id, avoided.id) == nil
  end
end
