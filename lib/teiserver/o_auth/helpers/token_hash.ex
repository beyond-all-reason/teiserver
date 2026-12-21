defmodule Teiserver.OAuth.TokenHash do
  @moduledoc false

  alias Ecto.Changeset

  @spec hash_value(String.t()) :: String.t()
  def hash_value(value) do
    :crypto.hash(:sha256, value) |> Base.encode16(case: :lower)
  end

  # During the compatibility release the existing value remains available to
  # older nodes. A later release can use these hashes and remove the value.
  @doc false
  def put_hash(changeset) do
    case Changeset.get_change(changeset, :value) do
      value when is_binary(value) and byte_size(value) > 0 ->
        hash = hash_value(value)

        changeset
        |> Changeset.put_change(:selector, "legacy:" <> hash)
        |> Changeset.put_change(:hashed_verifier, hash)

      _value ->
        changeset
    end
  end
end
