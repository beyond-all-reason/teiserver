defmodule Teiserver.OAuth.BackfillTokenHashesTest do
  alias Teiserver.Account.Auth
  alias Teiserver.OAuth
  alias Teiserver.OAuth.Code
  alias Teiserver.OAuth.Tasks.BackfillTokenHashes
  alias Teiserver.OAuth.Token
  alias Teiserver.OAuth.TokenHash
  alias Teiserver.OAuthFixtures
  alias Teiserver.Repo
  alias Teiserver.TeiserverTestLib

  use Teiserver.DataCase, async: true

  import Ecto.Query

  test "new tokens retain their value and hashes, and old tokens can be backfilled in batches" do
    {:ok, user} = Auth.add_roles(TeiserverTestLib.new_user().id, ["Admin"])

    {:ok, app} =
      OAuth.create_application(%{
        name: "Testing app",
        uid: "backfill_test",
        owner_id: user.id,
        scopes: ["tachyon.lobby"]
      })

    {:ok, first} = OAuth.create_token(user, app, create_refresh: false, scopes: app.scopes)
    {:ok, second} = OAuth.create_token(user, app, create_refresh: false, scopes: app.scopes)
    {:ok, third} = OAuth.create_token(user, app, create_refresh: false, scopes: app.scopes)

    assert first.hashed_verifier == TokenHash.hash_value(first.value)
    assert first.selector == "legacy:" <> first.hashed_verifier

    ids = [first.id, second.id, third.id]

    from(t in Token, where: t.id in ^ids)
    |> Repo.update_all(set: [selector: nil, hashed_verifier: nil])

    assert {:ok, {cursor, 2}} = BackfillTokenHashes.backfill_batch(:oauth_tokens, 0, 2)
    assert {:ok, {_cursor, 1}} = BackfillTokenHashes.backfill_batch(:oauth_tokens, cursor, 2)
    assert {:ok, {0, 0}} = BackfillTokenHashes.backfill_batch(:oauth_tokens, 0, 2)

    {:ok, pending} = OAuth.create_token(user, app, create_refresh: false, scopes: app.scopes)

    from(t in Token, where: t.id == ^pending.id)
    |> Repo.update_all(set: [selector: nil, hashed_verifier: nil])

    assert :ok = BackfillTokenHashes.perform(%Oban.Job{})
    assert {:ok, valid} = OAuth.get_valid_token(pending.value)
    assert valid.hashed_verifier == TokenHash.hash_value(pending.value)

    for token <- [first, second, third] do
      saved = from(t in Token, where: t.id == ^token.id) |> Repo.one!()
      assert saved.value == token.value
      assert saved.hashed_verifier == TokenHash.hash_value(token.value)
      assert saved.selector == "legacy:" <> saved.hashed_verifier
      assert {:ok, valid} = OAuth.get_valid_token(token.value)
      assert valid.id == token.id
    end
  end

  test "authorization codes remain usable after backfill" do
    user = TeiserverTestLib.new_user()

    {:ok, app} =
      OAuth.create_application(%{
        name: "Code app",
        uid: "backfill_code",
        owner_id: user.id,
        scopes: ["tachyon.lobby"],
        redirect_uris: ["http://localhost/foo"]
      })

    code = OAuthFixtures.code_attrs(user, app) |> OAuthFixtures.create_code()

    from(c in Code, where: c.id == ^code.id)
    |> Repo.update_all(set: [selector: nil, hashed_verifier: nil])

    assert {:ok, {_cursor, 1}} = BackfillTokenHashes.backfill_batch(:oauth_codes, 0, 500)
    saved = from(c in Code, where: c.id == ^code.id) |> Repo.one!()
    assert saved.value == code.value
    assert saved.hashed_verifier == TokenHash.hash_value(code.value)
    assert {:ok, valid} = OAuth.get_valid_code(code.value)
    assert valid.id == code.id
  end
end
