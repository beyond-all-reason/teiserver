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
  @data_form_types %{time_unit: :string, log_count: :integer}
  @render_form_types %{chart_type: :string}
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
    {data_changeset, render_changeset} = prep_initial()

    {date_keys, chart_series} =
      GrowthReport.build_series(
        get_field(data_changeset, :time_unit),
        get_field(data_changeset, :log_count)
      )

    charts =
      Enum.map(chart_series, fn %{title: title, series: series} ->
        LiveChartsHelper.generate_multi_series_maps_chart(
          series,
          date_keys,
          LiveChartsHelper.to_chart_type(get_field(render_changeset, :chart_type)),
          title
        )
      end)

    {:noreply,
     socket
     |> assign(
       connected?: true,
       data_form: to_form(data_changeset, as: :data_form),
       render_form: to_form(render_changeset, as: :render_form),
       time_units: @time_units,
       chart_types: @chart_types,
       charts: charts
     )}
  end

  def handle_params(_params, _uri, socket) do
    {:noreply, socket |> assign(connected?: false, data_form: nil, render_form: nil)}
  end

  @impl LiveView
  def handle_event(
        "validate_data",
        %{"data_form" => data_form},
        socket
      ) do
    changeset =
      {%{}, @data_form_types}
      |> validate_data(data_form)

    {:noreply, socket |> assign(:data_form, to_form(changeset, as: :data_form))}
  end

  def handle_event(
        "update_render",
        %{"render_form" => render_form},
        socket
      ) do
    changeset =
      {%{}, @render_form_types}
      |> validate_render(render_form)

    {:noreply, socket |> assign(:render_form, to_form(changeset, as: :render_form))}
  end

  def handle_event("update_data", %{"data_form" => data_form}, socket) do
    %{render_form: render_form} = socket.assigns

    changeset =
      {%{}, @data_form_types}
      |> validate_data(data_form)

    if changeset.valid? do
      time_unit = get_field(changeset, :time_unit)
      log_count = get_field(changeset, :log_count)
      chart_type = render_form[:chart_type].value

      {date_keys, chart_series} =
        GrowthReport.build_series(time_unit, log_count)

      charts =
        Enum.map(chart_series, fn %{title: title, series: series} ->
          LiveChartsHelper.generate_multi_series_maps_chart(
            series,
            date_keys,
            LiveChartsHelper.to_chart_type(chart_type),
            title
          )
        end)

      {:noreply, socket |> assign(charts: charts, data_form: to_form(changeset, as: :data_form))}
    else
      {:noreply, socket |> assign(data_form: to_form(changeset, as: :data_form))}
    end
  end

  def handle_event("reset-search", _unsigned_params, socket) do
    {data_changeset, render_changeset} = prep_initial()

    {date_keys, chart_series} =
      GrowthReport.build_series(
        get_field(data_changeset, :time_unit),
        get_field(data_changeset, :log_count)
      )

    charts =
      Enum.map(chart_series, fn %{title: title, series: series} ->
        LiveChartsHelper.generate_multi_series_maps_chart(
          series,
          date_keys,
          LiveChartsHelper.to_chart_type(get_field(render_changeset, :chart_type)),
          title
        )
      end)

    {:noreply,
     socket
     |> assign(
       data_form: to_form(data_changeset, as: :data_form),
       render_form: to_form(render_changeset, as: :render_form),
       charts: charts
     )}
  end

  defp prep_data_params do
    %{
      "time_unit" => Enum.at(@time_units, 0),
      "log_count" => 31
    }
  end

  defp prep_render_params do
    %{"chart_type" => "line"}
  end

  defp prep_initial do
    data_changeset =
      {%{}, @data_form_types}
      |> cast(prep_data_params(), [:time_unit, :log_count])

    render_changeset =
      {%{}, @render_form_types}
      |> cast(prep_render_params(), [:chart_type])

    {data_changeset, render_changeset}
  end

  defp validate_data(changeset, attrs) do
    changeset
    |> cast(attrs, [:time_unit, :log_count])
    |> validate_required([:time_unit, :log_count])
    |> validate_number(:log_count, greater_than: 0)
    |> validate_inclusion(:time_unit, @time_units)
    |> Map.put(:action, :validate)
  end

  defp validate_render(changeset, attrs) do
    changeset
    |> cast(attrs, [:chart_type])
    |> validate_required([:chart_type])
    |> validate_inclusion(:chart_type, Enum.map(@chart_types, &Atom.to_string/1))
    |> Map.put(:action, :validate)
  end
end
