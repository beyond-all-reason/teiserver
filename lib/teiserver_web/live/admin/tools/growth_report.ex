defmodule TeiserverWeb.AdminLive.Tools.GrowthReport do
  @moduledoc false

  alias Teiserver.Account.GrowthReport
  alias Teiserver.Helpers.LiveChartsHelper

  alias TeiserverWeb.AdminLive.ToolsComponents
  use TeiserverWeb, :live_view
  import Ecto.Changeset

  @time_units [
    "Day",
    "Week",
    "Month",
    "Quarter",
    "Year"
  ]

  @chart_types LiveChartsHelper.get_multi_series_maps_chart_types()
  @form_types %{time_unit: :string, log_count: :integer, chart_type: :string}
  @impl LiveView
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(
       charts: nil,
       page_title: "Growth report"
     )}
  end

  @impl LiveView
  def handle_params(_params, _uri, socket) when is_connected?(socket) do
    changeset = prep_initial()
    charts = build_charts(changeset)

    {:noreply,
     socket
     |> assign(
       connected?: true,
       form: to_form(changeset, as: :form),
       time_units: @time_units,
       chart_types: @chart_types,
       charts: charts
     )}
  end

  def handle_params(_params, _uri, socket) do
    {:noreply, socket |> assign(connected?: false)}
  end

  @impl LiveView
  def handle_event(
        "validate",
        %{"form" => form},
        socket
      ) do
    changeset =
      {%{}, @form_types}
      |> validate_form(form)

    {:noreply, socket |> assign(:form, to_form(changeset, as: :form))}
  end

  def handle_event("update", %{"form" => form}, socket) do
    changeset =
      {%{}, @form_types}
      |> validate_form(form)

    if changeset.valid? do
      charts = build_charts(changeset)

      {:noreply, socket |> assign(charts: charts, form: to_form(changeset, as: :form))}
    else
      {:noreply, socket |> assign(form: to_form(changeset, as: :form))}
    end
  end

  def handle_event("reset-search", _unsigned_params, socket) do
    changeset = prep_initial()
    charts = build_charts(changeset)

    {:noreply,
     socket
     |> assign(
       form: to_form(changeset, as: :form),
       charts: charts
     )}
  end

  defp prep_params do
    %{
      "time_unit" => Enum.at(@time_units, 0),
      "log_count" => 31,
      "chart_type" => "line"
    }
  end

  defp prep_initial do
    {%{}, @form_types}
    |> cast(prep_params(), [:time_unit, :log_count, :chart_type])
  end

  defp validate_form(changeset, attrs) do
    changeset
    |> cast(attrs, [:time_unit, :log_count, :chart_type])
    |> validate_required([:time_unit, :log_count, :chart_type])
    |> validate_number(:log_count, greater_than: 0)
    |> validate_inclusion(:time_unit, @time_units)
    |> validate_inclusion(:chart_type, Enum.map(@chart_types, &Atom.to_string/1))
    |> Map.put(:action, :validate)
  end

  defp build_charts(changeset) do
    time_unit = get_field(changeset, :time_unit)
    log_count = get_field(changeset, :log_count)
    chart_type = get_field(changeset, :chart_type)

    {date_keys, chart_series} =
      GrowthReport.build_series(time_unit, log_count)

    Enum.map(chart_series, fn %{title: title, series: series} ->
      LiveChartsHelper.generate_multi_series_maps_chart(
        series,
        date_keys,
        LiveChartsHelper.to_chart_type!(chart_type),
        title
      )
    end)
  end
end
