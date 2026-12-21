defmodule TeiserverWeb.Hailstorm.AccountController do
  @moduledoc """
  Routes for use of Hailstorm. These are controlled through an environment variable
  and should not be enabled on a production server.
  """

  alias Teiserver.Account
  alias Teiserver.Helper.StringHelper
  alias Teiserver.Helpers.HailstormHelper
  alias Teiserver.OAuth
  alias Teiserver.OAuth.Tasks.GenToken

  use TeiserverWeb, :controller

  # This is to allow Hailstorm to check things are enabled and perform initial setup
  # so no special scripts need to be run to create the app etc
  def check(conn, _params) do
    if is_nil(OAuth.get_application_by_id("generic_lobby")) do
      # If we don't have a root user, we need to make one
      root =
        case Account.query_user(search: [email_lower: "root@teiserver.local"]) do
          nil ->
            {:ok, root} =
              Account.create_user(%{
                name: "hailstorm_root",
                email: "root@teiserver.local",
                password: Account.spring_md5_password("password"),
                roles: ["Verified"],
                icon: "fa-solid fa-power-off",
                colour: "#00AA00",
                data: %{
                  lobby_client: "Hailstorm"
                }
              })

            root

          root ->
            root
        end

      # Now create the app itself
      OAuth.create_application(%{
        name: "generic tachyon lobby",
        uid: "generic_lobby",
        owner_id: root.id,
        scopes: ["tachyon.lobby", "profile", "offline_access"],
        redirect_uris: [
          "http://localhost/oauth2callback"
        ],
        description: "To support autohost and players using tachyon."
      })
    end

    conn
    |> put_status(200)
    |> json(%{
      app: true
    })
  end

  def cluster(conn, _params) do
    # Request the Hailstorm ports from all other members of this cluster
    results =
      Node.list()
      |> :erpc.multicall(Teiserver.Helpers.HailstormHelper, :ports, [], 5_000)
      |> Enum.filter(fn
        {:ok, _result} -> true
        _any -> false
      end)
      |> Enum.map(fn {:ok, result} -> result end)

    # Now prepend the details for this node
    results = [HailstormHelper.ports() | results]

    conn
    |> put_status(200)
    |> json(results)
  end

  def create_user(conn, _params) do
    name = StringHelper.random_name()

    {:ok, user} =
      Account.create_user(%{
        name: name,
        email: "#{name}@hailstorm.bar",
        password: "hailstorm-password",
        roles: ["Hailstorm", "Verified"]
      })

    {:ok, token} = GenToken.create_token(user.email, "generic_lobby")

    resp = %{
      user: %{
        id: user.id
      },
      token: %{
        value: token.value
      }
    }

    conn
    |> put_status(201)
    |> json(resp)
  end
end
