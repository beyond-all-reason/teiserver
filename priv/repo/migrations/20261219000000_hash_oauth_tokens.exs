defmodule Teiserver.Repo.Migrations.HashOauthTokens do
  use Ecto.Migration

  def up do
    execute "SET LOCAL lock_timeout = '5s'"

    for table_name <- [:oauth_tokens, :oauth_codes] do
      alter table(table_name) do
        add :selector, :text
        add :hashed_verifier, :text
      end
    end
  end

  def down do
    execute "SET LOCAL lock_timeout = '5s'"

    for table_name <- [:oauth_tokens, :oauth_codes] do
      alter table(table_name) do
        remove :selector
        remove :hashed_verifier
      end
    end
  end
end
