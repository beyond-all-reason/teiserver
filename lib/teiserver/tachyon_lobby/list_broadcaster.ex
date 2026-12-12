defmodule Teiserver.TachyonLobby.ListBroadcaster do
  @moduledoc """
  Coalesces raw Tachyon lobby list events (`Lobby.list_topic/0`) on a single
  timer, pre-encodes `lobby/listUpdated` once per flush into a shared refc
  binary, and broadcasts it locally via `Phoenix.PubSub.local_broadcast/3`.
  """

  alias Phoenix.PubSub
  alias Teiserver.Helpers.PubSubHelper
  alias Teiserver.Tachyon.Schema
  alias Teiserver.TachyonLobby
  alias Teiserver.TachyonLobby.Lobby
  alias Teiserver.TachyonLobby.Types.ListOverview

  use GenServer

  require Logger

  @batched_topic "teiserver_tachyonlobby_list_batched"
  @flush_interval_ms 5_000

  @spec batched_topic() :: String.t()
  def batched_topic, do: @batched_topic

  @spec subscribe(String.t()) :: :ok | {:error, term()}
  def subscribe(topic \\ @batched_topic), do: PubSub.subscribe(Teiserver.PubSub, topic)

  @spec unsubscribe(String.t()) :: :ok
  def unsubscribe(topic \\ @batched_topic), do: PubSub.unsubscribe(Teiserver.PubSub, topic)

  @doc """
  Synchronously flushes pending lobby list updates. Used in tests.
  """
  @spec flush(GenServer.server()) :: :ok
  def flush(server \\ __MODULE__), do: GenServer.call(server, :flush)

  def start_link(opts \\ []) do
    name = Keyword.get(opts, :name, __MODULE__)
    gen_opts = if name == nil, do: [], else: [name: name]
    GenServer.start_link(__MODULE__, opts, gen_opts)
  end

  @impl GenServer
  def init(opts) do
    Logger.metadata(actor_type: :lobby_list_broadcaster)

    list_topic = Keyword.get(opts, :list_topic, Lobby.list_topic())
    batched_topic = Keyword.get(opts, :batched_topic, @batched_topic)
    flush_interval_ms = Keyword.get(opts, :flush_interval_ms, @flush_interval_ms)

    counters =
      if list_topic == Lobby.list_topic() do
        TachyonLobby.subscribe_updates()
        |> Map.new(fn {id, %ListOverview{counter: c}} -> {id, c} end)
      else
        :ok = PubSubHelper.subscribe(list_topic)
        %{}
      end

    schedule_flush(flush_interval_ms)

    {:ok,
     %{
       list_topic: list_topic,
       batched_topic: batched_topic,
       flush_interval_ms: flush_interval_ms,
       counters: counters,
       pending: %{}
     }}
  end

  @impl GenServer
  def handle_call(:flush, _from, state) do
    {:reply, :ok, do_flush(state)}
  end

  @impl GenServer
  def handle_info(:flush, state) do
    schedule_flush(state.flush_interval_ms)
    {:noreply, do_flush(state)}
  end

  def handle_info(%{topic: topic, event: :add_lobby} = ev, %{list_topic: topic} = state) do
    case Map.get(state.counters, ev.lobby_id) do
      c when is_integer(c) and c >= ev.counter ->
        {:noreply, state}

      _missing_or_older ->
        counters = Map.put(state.counters, ev.lobby_id, ev.counter)
        pending = Map.put(state.pending, ev.lobby_id, Map.from_struct(ev.overview))
        {:noreply, %{state | counters: counters, pending: pending}}
    end
  end

  def handle_info(%{topic: topic, event: :update_lobby} = ev, %{list_topic: topic} = state) do
    case Map.get(state.counters, ev.lobby_id) do
      c when is_integer(c) and c >= ev.counter ->
        {:noreply, state}

      _missing_or_older ->
        counters = Map.put(state.counters, ev.lobby_id, ev.counter)

        pending =
          Map.update(state.pending, ev.lobby_id, ev.changes, fn
            existing when is_map(existing) -> Map.merge(existing, ev.changes)
            _removed -> ev.changes
          end)

        {:noreply, %{state | counters: counters, pending: pending}}
    end
  end

  def handle_info(%{topic: topic, event: :remove_lobby} = ev, %{list_topic: topic} = state) do
    counters = Map.delete(state.counters, ev.lobby_id)
    pending = Map.put(state.pending, ev.lobby_id, nil)
    {:noreply, %{state | counters: counters, pending: pending}}
  end

  def handle_info(%{topic: topic} = ev, %{list_topic: topic} = state) do
    Logger.warning("Unknown lobby_list event: #{inspect(ev)}")
    {:noreply, state}
  end

  defp do_flush(%{pending: pending} = state) when map_size(pending) == 0, do: state

  defp do_flush(%{pending: pending} = state) do
    flushed_at = System.monotonic_time()

    tachyon_lobbies =
      Map.new(pending, fn {id, change} -> {id, ListOverview.to_tachyon(id, change)} end)

    encoded_frame =
      Schema.event("lobby/listUpdated", %{lobbies: tachyon_lobbies})
      |> Jason.encode!()

    PubSub.local_broadcast(
      Teiserver.PubSub,
      state.batched_topic,
      {:lobby_list_updated, flushed_at, encoded_frame}
    )

    %{state | pending: %{}}
  end

  defp schedule_flush(:manual), do: :ok

  defp schedule_flush(interval_ms) do
    Process.send_after(self(), :flush, interval_ms)
  end
end
