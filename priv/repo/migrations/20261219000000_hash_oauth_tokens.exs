defmodule Teiserver.Repo.Migrations.HashOauthTokens do
  use Ecto.Migration

  def up do
    for table_name <- [:oauth_tokens, :oauth_codes] do
      alter table(table_name) do
        add :selector, :text
        add :hashed_verifier, :text
      end
    end

    # Keep existing credentials usable without retaining their plaintext values.
    for table_name <- ~w(oauth_tokens oauth_codes) do
      execute """
      UPDATE #{table_name}
      SET selector = 'legacy:' || encode(sha256(convert_to(value, 'UTF8')), 'hex'),
          hashed_verifier = encode(sha256(convert_to(value, 'UTF8')), 'hex')
      """
    end

    for table_name <- [:oauth_tokens, :oauth_codes] do
      drop_if_exists index(table_name, [:value])

      alter table(table_name) do
        modify :selector, :text, null: false
        modify :hashed_verifier, :text, null: false
        remove :value
      end

      create unique_index(table_name, [:selector])
    end
  end

  def down do
    raise Ecto.MigrationError,
          "OAuth token hashes cannot be reversed; restoring plaintext requires a database backup"
  end
end
