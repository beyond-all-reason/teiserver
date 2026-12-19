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
          value text NOT NULL,
          refresh_token_id integer REFERENCES oauth_tokens(id)
        )
        """)

        SQL.query!(
          MigrationRepo,
          "CREATE TABLE oauth_codes (id serial PRIMARY KEY, value text NOT NULL)"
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
          %{rows: [[selector, hash]]} =
            SQL.query!(
              MigrationRepo,
              "SELECT selector, hashed_verifier FROM #{table} WHERE id = $1",
              [id]
            )

          candidates = TokenHash.candidates(value)

          assert Enum.any?(candidates, fn {candidate, verifier} ->
                   candidate == selector and TokenHash.valid_verifier?(verifier, hash)
                 end)

          refute selector =~ value
          refute hash =~ value

          %{rows: [[count]]} =
            SQL.query!(
              MigrationRepo,
              """
              SELECT count(*) FROM information_schema.columns
              WHERE table_schema = $1 AND table_name = $2 AND column_name = 'value'
              """,
              [schema, table]
            )

          assert count == 0
        end

        assert %{rows: [[^refresh_id]]} =
                 SQL.query!(
                   MigrationRepo,
                   "SELECT refresh_token_id FROM oauth_tokens WHERE id = $1",
                   [access_id]
                 )

        assert_raise Ecto.MigrationError, ~r/cannot be reversed/, fn ->
          Migrator.down(MigrationRepo, 20_261_219_000_000, HashOauthTokens, log: false)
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
