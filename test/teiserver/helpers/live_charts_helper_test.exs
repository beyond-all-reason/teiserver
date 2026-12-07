defmodule Teiserver.Helpers.LiveChartsHelperTest do
  alias LiveCharts.Chart
  alias Teiserver.Helpers.LiveChartsHelper
  use ExUnit.Case

  @single_series [20, 40, 10, 20, 50, 5, 15]
  @single_series2 [30, 40, 50, 60, 40, 10, 25]
  @labels ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

  describe "to_chart_type!/1" do
    test "returns the corresponding atom for a supported chart type" do
      assert LiveChartsHelper.to_chart_type!("line") == :line
    end

    test "raises when chart type is not supported" do
      assert_raise ArgumentError, "some_value is not a supported chart type.", fn ->
        LiveChartsHelper.to_chart_type!("some_value")
      end
    end
  end

  describe "generate_single_series_chart/4" do
    test "generates a `%LiveCharts.Chart{}` struct for given series, labels, chart type and title" do
      chart_type = :pie
      title = "Minutes Jogging"

      chart =
        LiveChartsHelper.generate_single_series_chart(@single_series, @labels, chart_type, title)

      assert %Chart{} = chart
      assert chart.id == "chart-minutes-jogging-pie"
      assert chart.adapter == LiveCharts.Adapter.ApexCharts
      assert chart.type == :pie
      assert chart.series == @single_series
      assert chart.options.labels == @labels
    end

    test "raises when provided with incorrect chart type" do
      chart_type = :echo
      title = "Minutes Jogging"

      assert_raise ArgumentError, ":echo is not a supported chart type.", fn ->
        LiveChartsHelper.generate_single_series_chart(@single_series, @labels, chart_type, title)
      end
    end
  end

  describe "generate_proportional_stage_chart/4" do
    test "generates a `%LiveCharts.Chart{}` struct for given series, labels, chart type and title" do
      chart_type = :funnel
      title = "Daily Income"
      series = %{name: "Currency", data: @single_series}

      chart =
        LiveChartsHelper.generate_proportional_stage_chart(series, @labels, chart_type, title)

      assert %Chart{} = chart
      assert chart.id == "chart-daily-income-funnel"
      assert chart.adapter == LiveCharts.Adapter.ApexCharts
      assert chart.type == :funnel
      assert chart.series == [%{name: "Currency", data: @single_series}]
      assert chart.options.xaxis.categories == @labels
    end

    test "raises when provided with incorrect chart type" do
      chart_type = :rodeo
      title = "Daily Income"
      series = %{name: "Currency", data: @single_series}

      assert_raise ArgumentError, ":rodeo is not a supported chart type.", fn ->
        LiveChartsHelper.generate_proportional_stage_chart(
          series,
          @labels,
          chart_type,
          title
        )
      end
    end
  end

  describe "generate_multi_series_maps_chart/4" do
    test "generates a `%LiveCharts.Chart{}` struct for given series, labels, chart type and title" do
      chart_type = :bar
      title = "User Activity"

      series = [
        %{name: "Comments", data: @single_series},
        %{name: "Likes", data: @single_series2}
      ]

      chart =
        LiveChartsHelper.generate_multi_series_maps_chart(series, @labels, chart_type, title)

      assert %Chart{} = chart
      assert chart.id == "chart-user-activity-bar"
      assert chart.adapter == LiveCharts.Adapter.ApexCharts
      assert chart.type == :bar

      assert chart.series == [
               %{name: "Comments", data: @single_series},
               %{name: "Likes", data: @single_series2}
             ]

      assert chart.options.xaxis.categories == @labels
    end

    test "raises when provided with incorrect chart type" do
      chart_type = :beam
      title = "User Activity"

      series = [
        %{name: "Comments", data: @single_series},
        %{name: "Likes", data: @single_series2}
      ]

      assert_raise ArgumentError, ":beam is not a supported chart type.", fn ->
        LiveChartsHelper.generate_multi_series_maps_chart(series, @labels, chart_type, title)
      end
    end
  end

  describe "validate_single_series/1" do
    test "when passed series is valid returns :ok" do
      assert :ok = LiveChartsHelper.validate_single_series(@single_series)
    end

    test "when passed series is not a list returns {:error, reason}" do
      series = %{}

      assert {:error, "series must be a list"} =
               LiveChartsHelper.validate_single_series(series)
    end

    test "when passed series do not contain numbers returns {:error, reason}" do
      series = ["a", "b"]

      assert {:error, "series must contain numbers"} =
               LiveChartsHelper.validate_single_series(series)
    end

  end

  describe "validate_proportional_stage_series/1" do
    test "when provided with valid series returns :ok" do
      series = %{name: "Currency", data: @single_series}
      assert :ok = LiveChartsHelper.validate_proportional_stage_series(series)
    end

    test "when provided series is not a map returns {:error, reason}" do
      series = []

      assert {:error, "series must be a map"} =
               LiveChartsHelper.validate_proportional_stage_series(series)
    end

    test "when series data is not a list returns {:error, reason}" do
      series = %{name: "Comments", data: 123}

      assert {:error, "data field must be a list"} =
               LiveChartsHelper.validate_proportional_stage_series(series)
    end

    test "when provided series map does not contain data key returns {:error, reason}" do
      series = %{name: "Currency"}

      assert {:error, "series map must contain :data field"} =
               LiveChartsHelper.validate_proportional_stage_series(series)
    end

    test "when provided series map does not contain name key returns {:error, reason}" do
      series = %{data: [1, 2, 3, 4]}

      assert {:error, "series map must contain :name field"} =
               LiveChartsHelper.validate_proportional_stage_series(series)
    end

    test "when provided series data field does not contain numbers returns {:error, reason}" do
      series = %{name: "Currency", data: [:a, :b]}

      assert {:error, "data field must contain numbers"} =
               LiveChartsHelper.validate_proportional_stage_series(series)
    end
  end

  describe "validate_multi_series_maps/1" do
    test "when provided with valid series returns :ok" do
      series = [
        %{name: "Comments", data: @single_series},
        %{name: "Likes", data: @single_series2}
      ]

      assert :ok = LiveChartsHelper.validate_multi_series_maps(series)
    end

    test "when provided series is not a list returns {:error, reason}" do
      series = %{}

      assert {:error, "series must be a list"} =
               LiveChartsHelper.validate_multi_series_maps(series)
    end

    test "when provided series does not contain a map returns {:error, reason}" do
      series = [[]]

      assert {:error, "each series entry must be a map"} =
               LiveChartsHelper.validate_multi_series_maps(series)
    end

    test "when provided series maps do not contain name key returns {:error, reason}" do
      series = [
        %{data: @single_series},
        %{neme: "Likes", data: @single_series}
      ]

      assert {:error, "each series map must contain :name field"} =
               LiveChartsHelper.validate_multi_series_maps(series)
    end

    test "when provided series maps do not contain data key returns {:error, reason}" do
      series = [
        %{name: "Dislikes", dota: @single_series},
        %{name: "Likes", data: @single_series}
      ]

      assert {:error, "each series map must contain :data field"} =
               LiveChartsHelper.validate_multi_series_maps(series)
    end

    test "when provided data fields are not lists returns {:error, reason}" do
      series = [
        %{name: "Comments", data: 123},
        %{name: "Likes", data: @single_series}
      ]

      assert {:error, "each series map data field must be a list"} =
               LiveChartsHelper.validate_multi_series_maps(series)
    end

    test "when provided data fields do not contain numbers returns {:error, reason}" do
      series = [
        %{name: "Dislikes", data: [:a, :b, :c]},
        %{name: "Likes", data: @single_series}
      ]

      assert {:error, "each series map data field must contain numbers"} =
               LiveChartsHelper.validate_multi_series_maps(series)
    end
  end
end
