defmodule Teiserver.OAuth.Tasks.BackfillTokenHashes do
  @moduledoc """
  Backfills OAuth token hashes in small batches during the compatibility release.
  The plaintext values remain in place so the previous release can still run.
  """

  alias Ecto.Adapters.SQL
  alias Teiserver.Repo

  use Oban.Worker,
    queue: :processing,
    max_attempts: 20,
    unique: [period: :infinity, fields: [:worker], states: :incomplete]

  require Logger

  @batch_size 500
  @batch_delay_ms 1_000

  @doc false
  def enqueue do
    case %{} |> new() |> Oban.insert() do
      {:ok, _job} -> :ok
      {:error, _reason} -> Logger.warning("Could not schedule the OAuth hash backfill")
    end
  end

  @impl Oban.Worker
  def perform(_job), do: backfill(0, 0)

  defp backfill(token_cursor, code_cursor) do
    with {:ok, {next_token, token_count}} <-
           backfill_batch(:oauth_tokens, token_cursor, @batch_size),
         {:ok, {next_code, code_count}} <- backfill_batch(:oauth_codes, code_cursor, @batch_size) do
      if token_count == 0 and code_count == 0 do
        if pending?() do
          # Rows skipped because they were locked need another pass from the start.
          {:snooze, 60}
        else
          Logger.info("OAuth credential hash backfill completed")
          :ok
        end
      else
        Process.sleep(@batch_delay_ms)
        backfill(next_token, next_code)
      end
    end
  end

  @doc false
  def backfill_batch(table_name, cursor, batch_size)
      when table_name in [:oauth_tokens, :oauth_codes] and is_integer(cursor) and cursor >= 0 and
             is_integer(batch_size) and batch_size > 0 do
    sql = """
    WITH batch AS (
      SELECT id FROM #{table_name}
      WHERE id > $1 AND (selector IS NULL OR hashed_verifier IS NULL)
      ORDER BY id LIMIT $2 FOR UPDATE SKIP LOCKED
    ), updated AS (
      UPDATE #{table_name} AS item
      SET selector = 'legacy:' || encode(sha256(convert_to(item.value, 'UTF8')), 'hex'),
          hashed_verifier = encode(sha256(convert_to(item.value, 'UTF8')), 'hex')
      FROM batch WHERE item.id = batch.id
      RETURNING item.id
    )
    SELECT COALESCE(MAX(id), $1), COUNT(*) FROM updated
    """

    case SQL.query(Repo, sql, [cursor, batch_size], log: false) do
      {:ok, %{rows: [[last_id, count]]}} -> {:ok, {last_id, count}}
      {:error, error} -> {:error, error}
    end
  end

  defp pending? do
    %{rows: [[pending]]} =
      SQL.query!(
        Repo,
        """
        SELECT EXISTS (SELECT 1 FROM oauth_tokens WHERE selector IS NULL OR hashed_verifier IS NULL)
            OR EXISTS (SELECT 1 FROM oauth_codes WHERE selector IS NULL OR hashed_verifier IS NULL)
        """,
        [],
        log: false
      )

    pending
  end
end
