defmodule Teiserver.OAuth.TokenHash do
  @moduledoc false

  alias Ecto.Changeset

  # Both codes and tokens are generated from 32 cryptographically random bytes.
  @spec hash_value(String.t()) :: binary()
  def hash_value(value), do: :crypto.hash(:sha256, value)

  def put_hash(changeset) do
    case Changeset.get_change(changeset, :value) do
      value when is_binary(value) and byte_size(value) > 0 ->
        Changeset.put_change(changeset, :value_hash, hash_value(value))

      _value ->
        changeset
    end
  end
end
