defmodule Teiserver.OAuth.TokenMigrationTest do
  alias Ecto.Adapters.SQL
  alias Ecto.Migrator
  alias Teiserver.Repo
  alias Teiserver.Repo.Migrations.HashOauthTokens

  use ExUnit.Case, async: false

  defmodule MigrationRepo do
    use Ecto.Repo, otp_app: :teiserver, adapter: Ecto.Adapters.Postgres
  end

  test "migration and rollback preserve old and new credential values" do
    schema = "oauth_migration_#{System.unique_integer([:positive])}"

    config =
      Repo.config()
      |> Keyword.take([
        :hostname,
        :port,
        :database,
        :username,
        :password,
        :socket,
        :socket_dir,
        :ssl,
        :ssl_opts,
        :parameters,
        :socket_options
      ])

    {:ok, connection} = Postgrex.start_link(config)
    Postgrex.query!(connection, "CREATE SCHEMA #{schema}", [])

    try do
      after_connect = fn conn -> Postgrex.query!(conn, "SET search_path TO #{schema}", []) end

      {:ok, repo} =
        MigrationRepo.start_link(config ++ [pool_size: 2, after_connect: after_connect])

      try do
        SQL.query!(MigrationRepo, """
        CREATE TABLE oauth_tokens (
          id serial PRIMARY KEY,
          value text NOT NULL,
          refresh_token_id integer REFERENCES oauth_tokens(id)
        )
        """)

        SQL.query!(
          MigrationRepo,
          "CREATE TABLE oauth_codes (id serial PRIMARY KEY, value text NOT NULL)"
        )

        SQL.query!(
          MigrationRepo,
          "CREATE UNIQUE INDEX oauth_tokens_value_index ON oauth_tokens (value)"
        )

        SQL.query!(
          MigrationRepo,
          "CREATE UNIQUE INDEX oauth_codes_value_index ON oauth_codes (value)"
        )

        %{rows: [[refresh_id]]} =
          SQL.query!(MigrationRepo, "INSERT INTO oauth_tokens (value) VALUES ($1) RETURNING id", [
            "existing-refresh"
          ])

        %{rows: [[access_id]]} =
          SQL.query!(
            MigrationRepo,
            "INSERT INTO oauth_tokens (value, refresh_token_id) VALUES ($1, $2) RETURNING id",
            ["existing-access", refresh_id]
          )

        %{rows: [[code_id]]} =
          SQL.query!(MigrationRepo, "INSERT INTO oauth_codes (value) VALUES ($1) RETURNING id", [
            "old.code"
          ])

        unless Code.ensure_loaded?(HashOauthTokens) do
          Code.require_file(
            "../../../priv/repo/migrations/20261219000000_hash_oauth_tokens.exs",
            __DIR__
          )
        end

        assert :ok =
                 Migrator.up(MigrationRepo, 20_261_219_000_000, HashOauthTokens, log: false)

        for {table, id, value} <- [
              {"oauth_tokens", refresh_id, "existing-refresh"},
              {"oauth_tokens", access_id, "existing-access"},
              {"oauth_codes", code_id, "old.code"}
            ] do
          assert %{rows: [[^value, nil, nil]]} =
                   SQL.query!(
                     MigrationRepo,
                     "SELECT value, selector, hashed_verifier FROM #{table} WHERE id = $1",
                     [id]
                   )
        end

        for table <- ["oauth_tokens", "oauth_codes"] do
          SQL.query!(MigrationRepo, "INSERT INTO #{table} (value) VALUES ($1)", ["old-writer"])

          SQL.query!(
            MigrationRepo,
            "INSERT INTO #{table} (value, selector, hashed_verifier) VALUES ($1, $2, $3)",
            ["new-writer", "selector", "hash"]
          )
        end

        assert :ok = Migrator.down(MigrationRepo, 20_261_219_000_000, HashOauthTokens, log: false)

        for table <- ["oauth_tokens", "oauth_codes"], value <- ["old-writer", "new-writer"] do
          assert %{rows: [[^value]]} =
                   SQL.query!(MigrationRepo, "SELECT value FROM #{table} WHERE value = $1", [
                     value
                   ])
        end

        assert %{rows: [[2]]} =
                 SQL.query!(
                   MigrationRepo,
                   """
                   SELECT count(*) FROM pg_indexes
                   WHERE schemaname = $1 AND indexname IN ('oauth_tokens_value_index', 'oauth_codes_value_index')
                   """,
                   [schema]
                 )

        assert %{rows: [[^refresh_id]]} =
                 SQL.query!(
                   MigrationRepo,
                   "SELECT refresh_token_id FROM oauth_tokens WHERE id = $1",
                   [access_id]
                 )

        assert %{rows: [[0]]} =
                 SQL.query!(
                   MigrationRepo,
                   """
                   SELECT count(*) FROM information_schema.columns
                   WHERE table_schema = $1 AND table_name IN ('oauth_tokens', 'oauth_codes')
                     AND column_name IN ('selector', 'hashed_verifier')
                   """,
                   [schema]
                 )
      after
        Supervisor.stop(repo)
      end
    after
      Postgrex.query!(connection, "DROP SCHEMA #{schema} CASCADE", [])
      GenServer.stop(connection)
    end
  end
end
