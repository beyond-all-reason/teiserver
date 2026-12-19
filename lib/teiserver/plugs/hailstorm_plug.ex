defmodule Teiserver.Plugs.HailstormPlug do
  @moduledoc """
  Ensures hailstorm routes only work when the corresponding environment variable is set.
  """

  import Plug.Conn

  def init(opts), do: opts

  def call(conn, _opts) do
    if Application.get_env(:teiserver, Teiserver)[:hailstorm] do
      conn
    else
      conn
      |> send_resp(401, "Unauthorized")
      |> halt()
    end
  end
end
