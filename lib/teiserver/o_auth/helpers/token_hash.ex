defmodule Teiserver.OAuth.TokenHash do
  @moduledoc false

  alias Ecto.Changeset
  alias Plug.Crypto

  @spec hash_verifier(String.t()) :: String.t()
  def hash_verifier(verifier) do
    :crypto.hash(:sha256, verifier) |> Base.encode16(case: :lower)
  end

  @spec valid_verifier?(String.t(), String.t()) :: boolean()
  def valid_verifier?(verifier, stored_hash) do
    verifier |> hash_verifier() |> Crypto.secure_compare(stored_hash)
  end

  @spec generate_token() :: String.t()
  def generate_token do
    selector = :crypto.strong_rand_bytes(16) |> Base.encode16(case: :lower)
    verifier = :crypto.strong_rand_bytes(32) |> Base.encode16(case: :lower)
    "#{selector}.#{verifier}"
  end

  # Existing tokens have no selector. Their full value is hashed during the
  # migration so that they can still be used without storing the raw value.
  @spec candidates(term()) :: [{String.t(), String.t()}]
  def candidates(value) when is_binary(value) and byte_size(value) > 0 do
    legacy = {"legacy:" <> hash_verifier(value), value}

    case String.split(value, ".", parts: 2) do
      [selector, verifier] when byte_size(selector) > 0 and byte_size(verifier) > 0 ->
        [{selector, verifier}, legacy]

      _other ->
        [legacy]
    end
  end

  def candidates(_value), do: []

  @doc false
  def put_hash(changeset) do
    case Changeset.get_change(changeset, :value) do
      value when is_binary(value) and byte_size(value) > 0 ->
        [{selector, verifier} | _rest] = candidates(value)

        changeset
        |> Changeset.put_change(:selector, selector)
        |> Changeset.put_change(:hashed_verifier, hash_verifier(verifier))

      _value ->
        changeset
    end
  end
end
