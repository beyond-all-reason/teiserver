defmodule Teiserver.Battle.BalanceLibInternalTest do
  @moduledoc """
  Can run all balance tests via
  mix test --only balance_test
  """

  alias Teiserver.Battle.BalanceLib
  alias Teiserver.TeiserverTestLib

  use Teiserver.DataCase, async: true

  require Logger

  @moduletag :balance_test

  test "Able to standardise groups with incomplete data" do
    [user1, user2, user3, user4, user5] = create_test_users()

    groups = [
      %{user1.id => 19, user2.id => 20},
      %{user3.id => 18},
      %{user4.id => 15},
      %{user5.id => 11}
    ]

    fixed_groups = BalanceLib.standardise_groups(groups)

    assert fixed_groups == [
             %{
               user1.id => %{name: user1.name, rank: 0, rating: 19, uncertainty: 0},
               user2.id => %{name: user2.name, rank: 0, rating: 20, uncertainty: 0}
             },
             %{user3.id => %{name: user3.name, rank: 0, rating: 18, uncertainty: 0}},
             %{user4.id => %{name: user4.name, rank: 0, rating: 15, uncertainty: 0}},
             %{user5.id => %{name: user5.name, rank: 0, rating: 11, uncertainty: 0}}
           ]
  end

  test "Handle groups with incomplete data in create_balance loser_picks" do
    [user1, user2, user3, user4, user5] = create_test_users()

    groups = [
      %{user1.id => 19, user2.id => 20},
      %{user3.id => 18},
      %{user4.id => 15},
      %{user5.id => 11}
    ]

    result = BalanceLib.create_balance(groups, 2, algorithm: "loser_picks")
    assert %{has_parties?: false} = result
  end

  test "does team have parties" do
    team = [
      %{count: 2, group_rating: 13, members: [1, 4], ratings: [8, 5]}
    ]

    assert BalanceLib.team_has_parties?(team)

    team = [
      %{count: 1, group_rating: 8, members: [2], ratings: [8]}
    ]

    refute BalanceLib.team_has_parties?(team)
  end

  test "does team_groups in balance result have parties" do
    team_groups = %{
      1 => [
        %{count: 2, group_rating: 13, members: [1, 4], ratings: [8, 5]}
      ],
      2 => [
        %{count: 1, group_rating: 6, members: [2], ratings: [6]}
      ]
    }

    assert BalanceLib.balanced_teams_has_parties?(team_groups)

    team_groups = %{
      1 => [
        %{count: 1, group_rating: 8, members: [1], ratings: [8]},
        %{count: 1, group_rating: 8, members: [2], ratings: [8]}
      ],
      2 => [
        %{count: 1, group_rating: 6, members: [3], ratings: [6]},
        %{count: 1, group_rating: 8, members: [4], ratings: [8]}
      ]
    }

    refute BalanceLib.balanced_teams_has_parties?(team_groups)

    team_groups = %{
      1 => [
        %{count: 1, group_rating: 8, members: [1], ratings: [8]},
        %{count: 1, group_rating: 8, members: [2], ratings: [8]}
      ],
      2 => [
        %{count: 1, group_rating: 13, members: [3], ratings: [6]},
        %{count: 2, group_rating: 8, members: [4, 5], ratings: [8, 0]}
      ]
    }

    assert BalanceLib.balanced_teams_has_parties?(team_groups)
  end

  test "Allowed algorithms" do
    is_moderator = true
    result = BalanceLib.get_allowed_algorithms(is_moderator)

    assert MapSet.new(result) ==
             MapSet.new([
               "default",
               "auto",
               "brute_force",
               "force_party",
               "loser_picks",
               "respect_avoids",
               "split_noobs",
               "linear_solver"
             ])

    is_moderator = false
    result = BalanceLib.get_allowed_algorithms(is_moderator)

    assert MapSet.new(result) ==
             MapSet.new([
               "default",
               "auto",
               "loser_picks",
               "respect_avoids",
               "split_noobs",
               "linear_solver"
             ])
  end

  describe "get the deviation by comparing the best team against the worst team" do
    test "with no teams" do
      assert BalanceLib.get_deviation(%{}) == 0
    end

    test "with one team" do
      assert BalanceLib.get_deviation(%{1 => 50}) == 0
    end

    test "with two teams" do
      ratings = %{1 => 100, 2 => 75}

      assert BalanceLib.get_deviation(ratings) == 25
    end

    test "with three teams" do
      ratings = %{1 => 100, 2 => 70, 3 => 40}

      assert BalanceLib.get_deviation(ratings) == 60
    end
  end

  defp create_test_users do
    Enum.map(1..5, fn k ->
      TeiserverTestLib.new_user("User_#{k}")
    end)
  end
end
