defmodule Teiserver.Helpers.BurstyRateLimiter do
  @moduledoc """
  A bursty rate limiter that can grants permits that replenish over time.
  This rate limiter favours utilization, which means that even if it only
  has partially enough permit to grant a request, it will still grant it
  and delay further requests.

  `max_permits`: the burst capacity when refilling permits.
  `stored_permits`: how many permits are currently available
  `replenish_interval_ms`: milliseconds to replenish one permit, or `:infinity` for a fixed stock
  `last_granted_ts`: a monotonic timestamp in millisecond to track when the last request
  for permit(s) was granted

  The design is inspired from the guava SmoothRateLimiter
  https://github.com/google/guava/blob/master/guava/src/com/google/common/util/concurrent/SmoothRateLimiter.java
  but with a simplification around the utilisation function.
  """

  defstruct [:max_permits, :stored_permits, :replenish_interval_ms, :last_granted_ts]

  @type ms :: non_neg_integer()
  @type t :: %__MODULE__{
          max_permits: number(),
          stored_permits: number(),
          replenish_interval_ms: number() | :infinity,
          last_granted_ts: ms()
        }

  @type acquire_result ::
          {:ok, updated_rate_limiter :: t()}
          | {:error, :request_too_big}
          | {:error, wait_at_least :: ms()}

  def new(
        max_permits,
        replenish_interval_ms,
        stored_permits \\ nil,
        now \\ :erlang.monotonic_time(:millisecond)
      ) do
    unless is_number(max_permits) and max_permits >= 0 do
      raise ArgumentError,
            "max_permits must be a non-negative number, got #{inspect(max_permits)}"
    end

    stored_permits = if is_nil(stored_permits), do: max_permits, else: stored_permits

    %__MODULE__{
      max_permits: max_permits,
      stored_permits: stored_permits,
      replenish_interval_ms: replenish_interval_ms,
      last_granted_ts: now
    }
  end

  @doc """
  Starts full and replenishes `rate` permits per second. By default, the burst
  capacity is one second's worth of permits, with room for at least one at
  any positive rate. For example, `per_second(2)` can grant two permits
  immediately and refills one every 500 ms. A zero rate starts and stays empty.
  """
  @spec per_second(number(), ms()) :: t()
  def per_second(rate, now \\ :erlang.monotonic_time(:millisecond)) do
    per_period(rate, 1_000, now)
  end

  @doc """
  Uses one minute for the rate and burst capacity. For example, `per_minute(60)`
  starts with 60 permits and refills one every second.
  """
  @spec per_minute(number(), ms()) :: t()
  def per_minute(rate, now \\ :erlang.monotonic_time(:millisecond)) do
    per_period(rate, 60_000, now)
  end

  defp per_period(rate, _period_ms, now) when rate == 0, do: new(0, :infinity, 0, now)

  defp per_period(rate, period_ms, now) when is_number(rate) and rate > 0 do
    new(max(1, rate), period_ms / rate, nil, now)
  end

  def set_full(%__MODULE__{} = rl), do: %{rl | stored_permits: rl.max_permits}
  def set_empty(%__MODULE__{} = rl), do: %{rl | stored_permits: 0}
  def with_burst(%__MODULE__{} = rl, burst), do: %{rl | max_permits: burst}

  @doc """
  Attempts to acquire `n` permits. A replenishing limiter rejects requests
  larger than its burst capacity. Within that capacity it can grant a request
  as soon as any credit is available, borrowing the rest from future refills.
  When out of credit it returns the wait in milliseconds for `n` permits.

  A limiter with a refill interval of `:infinity` spends only its stored permits.
  Any request exceeding the remaining stock returns `{:error, :request_too_big}`.
  """
  @spec try_acquire(t(), non_neg_integer(), ms()) :: acquire_result()
  def try_acquire(rl, n \\ 1, now \\ :erlang.monotonic_time(:millisecond))

  def try_acquire(%__MODULE__{replenish_interval_ms: :infinity} = rl, n, now) do
    if rl.stored_permits > 0 and n <= rl.stored_permits do
      {:ok, %{rl | stored_permits: rl.stored_permits - n, last_granted_ts: now}}
    else
      {:error, :request_too_big}
    end
  end

  def try_acquire(%__MODULE__{} = rl, n, now) do
    if n > rl.max_permits do
      {:error, :request_too_big}
    else
      available_permits =
        min(
          rl.stored_permits + (now - rl.last_granted_ts) / rl.replenish_interval_ms,
          rl.max_permits
        )

      if available_permits > 0 do
        {:ok, %{rl | stored_permits: available_permits - n, last_granted_ts: now}}
      else
        time_to_wait_ms = (n - available_permits) * rl.replenish_interval_ms
        {:error, time_to_wait_ms}
      end
    end
  end
end
