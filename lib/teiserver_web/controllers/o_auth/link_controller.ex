defmodule TeiserverWeb.OAuth.LinkController do
  @moduledoc """
  Steam and BAR account link linking

  The Bearer token is an access token of an account with a Steam ID, the
  `link_token` parameter is an access token for the other account.
  Both must carry the `tachyon.lobby` scope.

  A request to link will be rejected:
  - between 2 Steam accounts
  - between 2 BAR accounts
  - if either account is already linked
  - if either account is marked for GDPR deletion
  - if either account is unverified (only BAR can be unverified)
  """
  alias Teiserver.Account
  alias Teiserver.Account.Auth
  alias Teiserver.OAuth

  use TeiserverWeb, :controller

  require Logger

  @scope "tachyon.lobby"

  # Plug checks Bearer / Steam user's token scope
  plug TeiserverWeb.Plugs.OAuthAuthenticatedPlug, scopes: [@scope]

  @spec link(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def link(conn, params) do
    with {:ok, steam_user} <- get_steam_user(conn.assigns.token),
         {:ok, bar_user} <- get_link_user(params),
         :ok <- linkable?(steam_user, bar_user),
         {:ok, _linked_user} <- Account.link_accounts(steam_user, bar_user, remote_ip(conn)) do
      conn |> put_status(200) |> json(%{})
    else
      {:error, status, error, description} ->
        Logger.info("Account link rejected: #{status} #{error} #{inspect(description)}")
        conn |> put_status(status) |> json(%{error: error, error_description: description})

      {:error, reason} ->
        Logger.error("Account link failed: #{inspect(reason)}")

        conn
        |> put_status(503)
        |> json(%{error: "temporarily_unavailable", error_description: "please try again later"})
    end
  end

  defp get_steam_user(%{owner_id: user_id}) do
    case Account.get_user_by_id(user_id) do
      %{steam_id: steam_id} = user when steam_id != nil ->
        {:ok, user}

      _other ->
        {:error, 400, "invalid_request", "the Bearer token's account has no Steam ID"}
    end
  end

  defp get_steam_user(_bot_token),
    do: {:error, 400, "invalid_request", "the Bearer token's account has no Steam ID"}

  defp get_link_user(%{"link_token" => value}) when is_binary(value) do
    with {:ok, %{type: :access, owner_id: user_id} = token} when user_id != nil <-
           OAuth.get_valid_token(value),
         true <- @scope in token.scopes,
         %Account.User{} = user <- Account.get_user_by_id(user_id) do
      {:ok, user}
    else
      _invalid ->
        {:error, 400, "tachyon_invalid_link_token", "the link token is invalid or expired"}
    end
  end

  defp get_link_user(_params), do: {:error, 400, "invalid_request", "missing link_token"}

  defp linkable?(steam_user, bar_user) do
    cond do
      steam_user.id == bar_user.id ->
        {:error, 400, "tachyon_same_account", "both tokens belong to the same account"}

      bar_user.steam_id != nil ->
        {:error, 400, "tachyon_account_already_linked",
         "the link token's account is already linked"}

      steam_user.email != nil or steam_user.password != nil ->
        {:error, 400, "tachyon_account_already_linked",
         "the bearer token's account is already linked"}

      steam_user.gdpr_forget_after != nil or bar_user.gdpr_forget_after != nil ->
        {:error, 403, "tachyon_link_refused", "an account is marked for GDPR deletion"}

      # Steam accounts are verified on creation by default
      # leaving this case anyway in case we change it in the future
      # or unverify the account for some reason
      not Auth.verified?(steam_user) or not Auth.verified?(bar_user) ->
        {:error, 403, "tachyon_link_refused", "an account is not verified"}

      true ->
        :ok
    end
  end

  defp remote_ip(conn) do
    case :inet.ntoa(conn.remote_ip) do
      addr when is_list(addr) -> to_string(addr)
      {:error, :einval} -> nil
    end
  end
end
