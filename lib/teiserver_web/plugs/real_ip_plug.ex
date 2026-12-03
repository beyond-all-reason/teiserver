defmodule TeiserverWeb.Plugs.RealIpPlug do
  @moduledoc """
  In prod the server is behind a reverse proxy (nginx), so `conn.remote_ip` is
  the proxy's address (localhost)
  This plug replaces it with the client's actual IP from the `x-real-ip` header set by the proxy.

  If the header is missing or can't be parsed, `conn.remote_ip` is left as is.
  """

  import Plug.Conn

  def init(opts), do: opts

  def call(conn, _opts) do
    with [ip | _rest] <- get_req_header(conn, "x-real-ip"),
         {:ok, address} <- ip |> String.trim() |> String.to_charlist() |> :inet.parse_address() do
      %{conn | remote_ip: address}
    else
      _other -> conn
    end
  end
end
