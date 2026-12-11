defmodule Teiserver.Helper.ChartHelperTest do
  alias Teiserver.Helper.ChartHelper

  use ExUnit.Case, async: true

  describe "build_lines/2" do
    test "sums values across logs and multiple paths" do
      logs = [
        %{data: %{"matches" => %{"counts" => %{"duel" => 3, "team" => 5}}}},
        %{data: %{"matches" => %{"counts" => %{"duel" => 7, "team" => 2}}}}
      ]

      result =
        ChartHelper.build_lines(logs, [
          %{name: "Duels", paths: [~w"matches counts duel"]},
          %{name: "All", paths: [~w"matches counts duel", ~w"matches counts team"]}
        ])

      assert result == [
               ["Duels", 3, 7],
               ["All", 8, 9]
             ]
    end

    test "ignores missing and nil values in the default sum aggregator" do
      logs = [
        %{data: %{"matches" => %{"counts" => %{"duel" => 4}}}},
        %{data: %{"matches" => %{"counts" => %{"duel" => nil}}}},
        %{data: %{}}
      ]

      result =
        ChartHelper.build_lines(logs, [
          %{name: "Duels", paths: [~w"matches counts duel"]},
          %{name: "Small Team", paths: [~w"matches counts small_team"]},
          %{
            name: "Combined",
            paths: [~w"matches counts duel", ~w"matches counts small_team"]
          },
          %{
            name: "Minutes",
            paths: [~w"aggregates minutes player"],
            post_processor: fn x -> round(x / 60 / 24) end
          }
        ])

      assert result == [
               ["Duels", 4, 0, 0],
               ["Small Team", 0, 0, 0],
               ["Combined", 4, 0, 0],
               ["Minutes", 0, 0, 0]
             ]
    end
  end
end
