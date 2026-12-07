defmodule Teiserver.Helpers.LiveChartsHelper do
  @moduledoc """
  Helper functions for constructing charts using `LiveCharts` and [ApexCharts](https://apexcharts.com/docs) adapter.

  Handles chart construction and input validation, allowing callers to prepare datasets without having to construct a `LiveCharts.Chart` struct or configure the chart library directly.

  When rendering multiple charts make sure to pass unique titles as they are used to generate ids, otherwise DOM id collisions will occur.

  Validators are optional and can be composed using `with/1` expression.
  """
  alias LiveCharts.Chart

  # taken from https://apexcharts.com/docs/chart-types/
  @single_series_types [:pie, :donut, :radialBar, :gauge]
  @single_series_maps_types [:funnel, :pyramid]
  @multi_series_maps_types [:line, :area, :bar, :radar, :heatmap]
  @chart_type_map Map.new(
                    @single_series_types ++ @single_series_maps_types ++ @multi_series_maps_types,
                    fn type ->
                      {Atom.to_string(type), type}
                    end
                  )

  def get_single_series_chart_types, do: @single_series_types
  def get_single_series_maps_chart_types, do: @single_series_maps_types
  def get_multi_series_maps_chart_types, do: @multi_series_maps_types

  @doc """
    Returns an atom representing a chart type. Supported types:
        `:area`,
        `:bar`,
        `:pie`,
        `:donut`,
        `:radialBar`,
        `:heatmap`,
        `:radar`,
        `:funnel`,
        `:pyramid`,
        `:gauge`,
        `:line`.
  """
  @spec to_chart_type!(String.t()) :: atom()
  def to_chart_type!(type) do
    chart_type = Map.get(@chart_type_map, type)

    if chart_type do
      chart_type
    else
      raise ArgumentError, "#{type} is not a supported chart type."
    end
  end

  @doc """
    Generates a `%LiveCharts.Chart{}` for `LiveCharts.chart/1`.
    Expects `series` as a list of numbers.
    Supported types: `:pie`, `:donut`, `:radialBar`, `:gauge`.

    ## Examples:
      iex: series = [30, 40, 50, 60, 40, 10, 25]
      iex: labels = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
      iex: Teiserver.Helpers.LiveChartsHelper.generate_single_series_chart(series, labels, :donut, "Minutes Jogging")


      %LiveCharts.Chart{
        id: "Minutes Jogging donut",
        type: :donut,
        series: [30, 40, 50, 60, 40, 10, 25],
        options: %{
          title: %{text: "Minutes Jogging", style: %{}, align: "center"},
          labels: ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday",
            "Saturday", "Sunday"],
          chart: %{width: 500},
          legend: %{position: "bottom", show: true}
        },
        adapter: LiveCharts.Adapter.ApexCharts
      }

  """
  @spec generate_single_series_chart(list(number()), list(String.t()), atom(), String.t()) ::
          Chart.t()
  def generate_single_series_chart(series, labels, type, title) do
    cond do
      type in [:gauge, :radialBar] ->
        generate_gauge_radialbar_chart(series, labels, type, title)

      type in [:donut, :pie] ->
        generate_donut_pie_chart(series, labels, type, title)

      true ->
        raise ArgumentError, "#{inspect(type)} is not a supported chart type."
    end
  end

  @doc """
    Generates a `%LiveCharts.Chart{}` for `LiveCharts.chart/1`.
    Expects `series` as a map with `:name` and `:data` keys.
    Supported types: `:funnel`, `:pyramid`.
    [Funnel type docs](https://apexcharts.com/docs/chart-types/funnel-chart/).


  ## Examples:

      iex: series = %{name: "Income", data: [5,10,15,20]}
      iex: labels = ["week 1", "week 2", "week 3", "week 4"]
      iex: Teiserver.Helpers.LiveChartsHelper.generate_proportional_stage_chart(series, labels, :funnel, "Income")


      %LiveCharts.Chart{
        id: "Income funnel",
        type: :funnel,
        series: [%{data: [5, 10, 15, 20], name: "Currency"}],
        options: %{
          title: %{text: "Income", align: "center"},
          legend: %{position: "bottom", show: true},
          xaxis: %{categories: ["week 1", "week 2", "week 3", "week 4"]}
        },
        adapter: LiveCharts.Adapter.ApexCharts
      }


  """
  @spec generate_proportional_stage_chart(map(), list(String.t()), atom(), String.t()) ::
          Chart.t()
  def generate_proportional_stage_chart(series, labels, type, title) do
    if type in @single_series_maps_types do
      generate_series_maps_chart([series], labels, type, title)
    else
      raise ArgumentError, "#{inspect(type)} is not a supported chart type."
    end
  end

  @doc """
    Generates a `%LiveCharts.Chart{}` for `LiveCharts.chart/1`.
    Expects `series` as a list of maps with `:name` and `:data` keys.
    Lists provided in `data` are allowed to vary in length.
    Supported types: `:line`, `:area`, `:bar`, `:radar`, `:heatmap`.

  ## Examples:
      iex: series = [%{name: "Accepted", data: [30, 40, 50, 60, 40, 10, 25]},%{name: "Rejected", data: [0, 4, 0, 2, 12, 5, 0]},%{name: "Postponed", data: [3, 6 ,0, 0, 2, 4, 2]}]
      iex: labels = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
      iex: Teiserver.Helpers.LiveChartsHelper.generate_multi_series_maps_chart(series, labels, :bar, "Inquiries")


      %LiveCharts.Chart{
        id: "Inquiries bar",
        type: :bar,
        series: [
          %{data: [30, 40, 50, 60, 40, 10, 25], name: "Accepted"},
          %{data: [0, 4, 0, 2, 12, 5, 0], name: "Rejected"},
          %{data: [3, 6, 0, 0, 2, 4, 2], name: "Postponed"}
        ],
        options: %{
          title: %{text: "Inquiries", align: "center"},
          legend: %{position: "bottom", show: true},
          xaxis: %{
            categories: ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday",
              "Saturday", "Sunday"]
          }
        },
        adapter: LiveCharts.Adapter.ApexCharts
      }

  """
  @spec generate_multi_series_maps_chart(list(map()), list(String.t()), atom(), String.t()) ::
          Chart.t()
  def generate_multi_series_maps_chart(series, labels, type, title) do
    if type in @multi_series_maps_types do
      generate_series_maps_chart(series, labels, type, title)
    else
      raise ArgumentError, "#{inspect(type)} is not a supported chart type."
    end
  end

  @doc """
    Validates the data structure for single series chart.
  """
  @spec validate_single_series(term()) :: :ok | {:error, String.t()}
  def validate_single_series(series) do
    cond do
      not is_list(series) ->
        {:error, "series must be a list"}

      not Enum.all?(series, &is_number/1) ->
        {:error, "series must contain numbers"}

      true ->
        :ok
    end
  end

  @doc """
    Validates the data structure for proportional stage series chart.
  """
  @spec validate_proportional_stage_series(term()) :: :ok | {:error, String.t()}
  def validate_proportional_stage_series(series) do
    validate(series)
  end

  @doc """
    Validates the data structure for multi series maps chart.
  """
  @spec validate_multi_series_maps(term()) :: :ok | {:error, String.t()}
  def validate_multi_series_maps(series) when not is_list(series),
    do: {:error, "series must be a list"}

  def validate_multi_series_maps(series) do
    Enum.reduce_while(series, :ok, fn entry, :ok ->
      case validate(entry) do
        :ok ->
          {:cont, :ok}

        {:error, "series must be a map"} ->
          {:halt, {:error, "each series entry must be a map"}}

        {:error, "series map must contain :name field"} ->
          {:halt, {:error, "each series map must contain :name field"}}

        {:error, "series map must contain :data field"} ->
          {:halt, {:error, "each series map must contain :data field"}}

        {:error, "data field must be a list"} ->
          {:halt, {:error, "each series map data field must be a list"}}

        {:error, "data field must contain numbers"} ->
          {:halt, {:error, "each series map data field must contain numbers"}}

        error ->
          {:halt, error}
      end
    end)
  end

  defp validate(series) when not is_map(series) do
    {:error, "series must be a map"}
  end

  defp validate(%{data: data, name: _name}) when is_list(data) do
    if Enum.all?(data, &is_number/1) do
      :ok
    else
      {:error, "data field must contain numbers"}
    end
  end

  defp validate(%{data: _data, name: _name}) do
    {:error, "data field must be a list"}
  end

  defp validate(%{data: _data}) do
    {:error, "series map must contain :name field"}
  end

  defp validate(_serie) do
    {:error, "series map must contain :data field"}
  end

  defp generate_series_maps_chart(series, labels, type, title) do
    LiveCharts.build(%{
      id: construct_id(title, type),
      type: type,
      series: series,
      options: %{
        title: %{text: title, align: "center"},
        xaxis: %{
          categories: labels
        }
      },
      adapter: LiveCharts.Adapter.ApexCharts
    })
  end

  defp generate_gauge_radialbar_chart(series, labels, type, title)
       when type in [:gauge, :radialBar] do
    LiveCharts.build(%{
      id: construct_id(title, type),
      type: type,
      series: series,
      options: %{
        title: %{text: title, align: "center"},
        labels: labels
      },
      adapter: LiveCharts.Adapter.ApexCharts
    })
  end

  defp generate_donut_pie_chart(series, labels, type, title) when type in [:donut, :pie] do
    LiveCharts.build(%{
      id: construct_id(title, type),
      type: type,
      series: series,
      options: %{
        title: %{text: title, align: "center", style: %{}},
        labels: labels
      },
      adapter: LiveCharts.Adapter.ApexCharts
    })
  end

  defp construct_id(title, type) do
    title
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9]+/, "-")
    |> String.trim("-")
    |> then(&"chart-#{&1}-#{type}")
  end
end
