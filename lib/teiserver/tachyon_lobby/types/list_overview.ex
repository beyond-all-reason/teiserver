defmodule Teiserver.TachyonLobby.Types.ListOverview do
  @moduledoc """
  Subset of a lobby overview used for listing.
  This data is sent to any client that subscribe to lobby updates so it's
  important to keep it as lean as possible.
  Any property there should be directly used by clients and otherwise culled
  """

  alias Jason.Fragment
  alias Teiserver.TachyonLobby.Types, as: LT

  @enforce_keys [
    :counter,
    :name,
    :player_count,
    :max_player_count,
    :map_name,
    :engine_version,
    :game_version,
    :boss_enabled?
  ]
  defstruct [
    :counter,
    :name,
    :player_count,
    :max_player_count,
    :map_name,
    :engine_version,
    :game_version,
    :boss_enabled?,
    current_battle: nil,
    tags: %{}
  ]

  @type t() :: %__MODULE__{
          counter: integer(),
          name: String.t(),
          player_count: non_neg_integer(),
          max_player_count: non_neg_integer(),
          map_name: String.t(),
          engine_version: String.t(),
          game_version: String.t(),
          boss_enabled?: boolean(),
          current_battle: %{started_at: DateTime.t()} | nil,
          tags: %{String.t() => map()}
        }

  @spec to_tachyon(LT.Types.id(), t() | map() | nil) :: map() | nil
  def to_tachyon(_lobby_id, nil), do: nil

  def to_tachyon(lobby_id, %__MODULE__{} = ov) do
    %{
      id: lobby_id,
      name: ov.name,
      playerCount: ov.player_count,
      maxPlayerCount: ov.max_player_count,
      mapName: ov.map_name,
      engineVersion: ov.engine_version,
      gameVersion: ov.game_version,
      areBossesEnabled: ov.boss_enabled?,
      tags: ov.tags,
      currentBattle: format_battle(ov.current_battle)
    }
  end

  def to_tachyon(lobby_id, changes) when is_map(changes) do
    # Matches the wire shape asserted by lobby_test.exs: partial updates include
    # `id` and default `currentBattle: nil` unless overridden by `:current_battle`.
    Enum.reduce(changes, %{id: lobby_id, currentBattle: nil}, fn
      {:name, v}, acc -> Map.put(acc, :name, v)
      {:player_count, v}, acc -> Map.put(acc, :playerCount, v)
      {:max_player_count, v}, acc -> Map.put(acc, :maxPlayerCount, v)
      {:map_name, v}, acc -> Map.put(acc, :mapName, v)
      {:engine_version, v}, acc -> Map.put(acc, :engineVersion, v)
      {:game_version, v}, acc -> Map.put(acc, :gameVersion, v)
      {:boss_enabled?, v}, acc -> Map.put(acc, :areBossesEnabled, v)
      {:tags, v}, acc -> Map.put(acc, :tags, v)
      {:current_battle, v}, acc -> Map.put(acc, :currentBattle, format_battle(v))
      _other, acc -> acc
    end)
  end

  @spec to_json_fragment(LT.Types.id(), t()) :: struct()
  def to_json_fragment(lobby_id, %__MODULE__{} = overview) do
    lobby_id
    |> to_tachyon(overview)
    |> Jason.encode!()
    |> Fragment.new()
  end

  defp format_battle(nil), do: nil

  defp format_battle(%{started_at: dt} = battle) do
    base = %{startedAt: DateTime.to_unix(dt, :microsecond)}
    if is_map_key(battle, :id), do: Map.put(base, :id, battle.id), else: base
  end
end
