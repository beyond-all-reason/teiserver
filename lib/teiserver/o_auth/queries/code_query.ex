defmodule Teiserver.OAuth.CodeQueries do
  @moduledoc false
  alias Teiserver.OAuth.Application
  alias Teiserver.OAuth.Code
  alias Teiserver.OAuth.TokenHash
  use TeiserverWeb, :queries

  @doc """
  Return the db object corresponding to the given code.
  This doesn't validate anything, use the context function instead
  """
  @spec get_code(String.t() | nil) :: Code.t() | nil
  def get_code(code) do
    code
    |> TokenHash.candidates()
    |> Enum.find_value(fn {selector, verifier} ->
      found =
        base_query()
        |> where_selector(selector)
        |> preload([:owner, :application])
        |> Repo.one()

      if found && TokenHash.valid_verifier?(verifier, found.hashed_verifier), do: found
    end)
  end

  def base_query do
    from code in Code, as: :code
  end

  def where_selector(query, selector) do
    from e in query,
      where: e.selector == ^selector
  end

  def where_app_ids(query, app_ids) do
    from [code: code] in query,
      where: code.application_id in ^app_ids
  end

  def not_expired(query, as_at \\ nil) do
    as_at = as_at || DateTime.utc_now()

    from [code: code] in query,
      where: code.expires_at > ^as_at
  end

  def expired(query, as_at \\ nil) do
    as_at = as_at || DateTime.utc_now()

    from [code: code] in query,
      where: code.expires_at <= ^as_at
  end

  @spec count_per_apps([Application.id()], DateTime.t() | nil) :: %{
          Application.id() => non_neg_integer()
        }
  def count_per_apps(app_ids, as_at \\ nil) do
    query =
      base_query()
      |> not_expired(as_at)
      |> where_app_ids(app_ids)

    from([code: code] in query,
      group_by: code.application_id,
      select: {code.application_id, count(code.id)}
    )
    |> Repo.all()
    |> Enum.into(%{})
  end
end
