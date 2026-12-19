defmodule Teiserver.Helpers.HailstormHelper do
  @moduledoc """
  A set of functions for assisting with Hailstorm usage.
  """

  def ports do
    %{
      name: Node.self(),
      http: Application.get_env(:teiserver, TeiserverWeb.Endpoint)[:http][:port],
      https: Application.get_env(:teiserver, TeiserverWeb.Endpoint)[:https][:port]
    }
  end
end
