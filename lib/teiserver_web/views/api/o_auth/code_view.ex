defmodule TeiserverWeb.OAuth.CodeView do
  alias Teiserver.OAuth
  alias Teiserver.Steam
  alias TeiserverWeb.Endpoint

  use TeiserverWeb, :view

  def token(%{token: token} = assigns) do
    expires_in = DateTime.diff(token.expires_at, DateTime.utc_now(), :second)

    %{
      access_token: token.value,
      expires_in: expires_in,
      token_type: "Bearer"
    }
    # Only set for token exchanges (RFC 8693)
    |> Map.merge(Map.take(assigns, [:issued_token_type, :scope]))
    |> then(fn res ->
      case Map.get(token, :refresh_token) do
        nil -> res
        refresh_token -> Map.put(res, :refresh_token, refresh_token.value)
      end
    end)
  end

  def error(conn) do
    error_code = Map.get(conn, :error, "invalid_request")
    Map.take(conn, [:error_description]) |> Map.put("error", error_code)
  end

  def metadata(_conn) do
    base =
      Application.get_env(:teiserver, OAuth)[:issuer] ||
        Endpoint.static_url()

    %{
      issuer: base,
      authorization_endpoint: base <> ~p"/oauth/authorize",
      token_endpoint: base <> ~p"/oauth/token",
      token_endpoint_auth_methods_supported: ["none", "client_secret_post", "client_secret_basic"],
      userinfo_endpoint: base <> ~p"/oauth/userinfo",
      tachyon_account_link_endpoint: base <> ~p"/oauth/link",
      grant_types_supported: [
        "authorization_code",
        "refresh_token",
        "client_credentials",
        "urn:ietf:params:oauth:grant-type:token-exchange"
      ],
      code_challenge_methods_supported: ["S256"],
      response_types_supported: ["code", "token"],
      scopes_supported: OAuth.allowed_scopes()
    }
    |> put_steam_metadata()
  end

  defp put_steam_metadata(metadata) do
    identity = Steam.ticket_identity()

    if Steam.enabled?(),
      do: Map.put(metadata, :tachyon_steam_ticket_identity, identity),
      else: metadata
  end
end
