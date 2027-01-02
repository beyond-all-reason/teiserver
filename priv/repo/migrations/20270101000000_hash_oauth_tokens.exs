defmodule Teiserver.Repo.Migrations.HashOauthTokens do
  use Ecto.Migration

  def up do
    execute "SET LOCAL lock_timeout = '5s'"

    for table_name <- ~w(oauth_tokens oauth_codes) do
      # Convert in place to retain NOT NULL, uniqueness and refresh token links.
      # The two optional columns only exist on databases that ran the draft PR.
      execute """
      ALTER TABLE #{table_name}
        DROP COLUMN IF EXISTS selector,
        DROP COLUMN IF EXISTS hashed_verifier,
        ALTER COLUMN value TYPE bytea USING sha256(convert_to(value, 'UTF8'))
      """

      execute "ALTER TABLE #{table_name} RENAME COLUMN value TO value_hash"
      execute "ALTER INDEX #{table_name}_value_index RENAME TO #{table_name}_value_hash_index"
    end
  end

  def down do
    raise Ecto.MigrationError,
          "OAuth token hashes cannot be reversed; restoring plaintext requires a database backup"
  end
end
