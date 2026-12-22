defmodule TeiserverWeb.Plugs.OAuthAuthenticatedPlug do
  @moduledoc """
  Requires a valid OAuth access token in the `Authorization: Bearer` header.
  """
  alias Teiserver.OAuth

  import Plug.Conn

  @behaviour Plug

  def init(opts), do: opts

  def call(conn, opts) when is_map_key(conn.assigns, :token) do
    token = conn.assigns[:token]

    case has_all_scopes?(token, opts[:scopes]) do
      :ok -> conn
      err -> insufficient_scope(conn, opts[:scopes], err)
    end
  end

  def call(conn, opts) do
    case get_token(conn) do
      {:ok, raw_token} ->
        case OAuth.get_valid_token(raw_token) do
          {:ok, %{type: :access} = token} ->
            assign(conn, :token, token) |> call(opts)

          {:ok, _refresh_token} ->
            invalid_token(conn, "refresh token cannot be used as an access token")

          {:error, reason} ->
            invalid_token(conn, "invalid access token: #{inspect(reason)}")
        end

      :error ->
        conn
        |> put_resp_header("www-authenticate", "Bearer")
        |> json_error(401, "invalid_token", "missing bearer token")
    end
  end

  defp invalid_token(conn, description) do
    conn
    |> put_resp_header("www-authenticate", ~s(Bearer error="invalid_token"))
    |> json_error(401, "invalid_token", description)
  end

  defp insufficient_scope(conn, scopes, description) do
    scope = Enum.join(scopes, " ")

    conn
    |> put_resp_header(
      "www-authenticate",
      ~s(Bearer error="insufficient_scope", scope="#{scope}")
    )
    |> json_error(403, "insufficient_scope", description)
  end

  defp json_error(conn, status, error, description) do
    conn
    |> put_resp_header("content-type", "application/json")
    |> resp(status, Jason.encode!(%{error: error, error_description: description}))
    |> halt()
  end

  defp get_token(conn) do
    case get_req_header(conn, "authorization") do
      ["Bearer " <> raw_token] -> {:ok, raw_token}
      _other -> :error
    end
  end

  defp has_all_scopes?(_token, nil), do: :ok

  defp has_all_scopes?(token, requested_scopes) do
    diff = requested_scopes |> MapSet.new() |> MapSet.difference(MapSet.new(token.scopes))

    if Enum.empty?(diff) do
      :ok
    else
      missing = Enum.join(diff, ", ")

      if Enum.count(diff) == 1 do
        "Access denied, missing the following scope: #{missing}"
      else
        "Access denied, missing the following scopes: #{missing}"
      end
    end
  end
end
