defmodule Teiserver.OAuth.TokenMigrationTest do
  alias Ecto.Adapters.SQL
  alias Ecto.Migrator
  alias Teiserver.OAuth.TokenHash
  alias Teiserver.Repo
  alias Teiserver.Repo.Migrations.HashOauthTokens

  use ExUnit.Case, async: false

  defmodule MigrationRepo do
    use Ecto.Repo, otp_app: :teiserver, adapter: Ecto.Adapters.Postgres
  end

  test "migration preserves existing codes and tokens without storing their values" do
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
          value varchar(255) NOT NULL,
          refresh_token_id integer REFERENCES oauth_tokens(id)
        )
        """)

        SQL.query!(
          MigrationRepo,
          "CREATE TABLE oauth_codes (id serial PRIMARY KEY, value varchar(255) NOT NULL)"
        )

        SQL.query!(
          MigrationRepo,
          "CREATE UNIQUE INDEX oauth_tokens_value_index ON oauth_tokens (value)"
        )

        SQL.query!(
          MigrationRepo,
          "CREATE UNIQUE INDEX oauth_codes_value_index ON oauth_codes (value)"
        )

        # Exercise both the original schema and a database with draft columns.
        SQL.query!(
          MigrationRepo,
          "ALTER TABLE oauth_codes ADD selector text, ADD hashed_verifier text"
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
            "../../../priv/repo/migrations/20270101000000_hash_oauth_tokens.exs",
            __DIR__
          )
        end

        assert :ok =
                 Migrator.up(MigrationRepo, 20_270_101_000_000, HashOauthTokens, log: false)

        for {table, id, value} <- [
              {"oauth_tokens", refresh_id, "existing-refresh"},
              {"oauth_tokens", access_id, "existing-access"},
              {"oauth_codes", code_id, "old.code"}
            ] do
          %{rows: [[hash]]} =
            SQL.query!(
              MigrationRepo,
              "SELECT value_hash FROM #{table} WHERE id = $1",
              [id]
            )

          assert hash == TokenHash.hash_value(value)
        end

        for table <- ["oauth_tokens", "oauth_codes"] do
          assert %{rows: [["value_hash", "bytea", "NO"]]} =
                   SQL.query!(
                     MigrationRepo,
                     """
                     SELECT column_name, data_type, is_nullable FROM information_schema.columns
                     WHERE table_schema = $1 AND table_name = $2
                       AND column_name IN ('value', 'selector', 'hashed_verifier', 'value_hash')
                     """,
                     [schema, table]
                   )

          assert %{rows: [[1]]} =
                   SQL.query!(
                     MigrationRepo,
                     """
                     SELECT count(*) FROM pg_indexes
                     WHERE schemaname = $1 AND tablename = $2
                       AND indexdef LIKE 'CREATE UNIQUE INDEX % (value_hash)'
                     """,
                     [schema, table]
                   )
        end

        assert %{rows: [[^refresh_id]]} =
                 SQL.query!(
                   MigrationRepo,
                   "SELECT refresh_token_id FROM oauth_tokens WHERE id = $1",
                   [access_id]
                 )

        assert_raise Ecto.MigrationError, ~r/cannot be reversed/, fn ->
          Migrator.down(MigrationRepo, 20_270_101_000_000, HashOauthTokens, log: false)
        end
      after
        Supervisor.stop(repo)
      end
    after
      Postgrex.query!(connection, "DROP SCHEMA #{schema} CASCADE", [])
      GenServer.stop(connection)
    end
  end
end
