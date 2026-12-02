defmodule TeiserverWeb.Hailstorm.HailstormControllerTest do
  use TeiserverWeb.ConnCase, async: true

  defp setup_hailstorm(%{conn: conn} = context) do
    TeiserverTestLib.put_in_env(:teiserver, Teiserver, :hailstorm, true)
    get(conn, "/hailstorm/check")

    context
  end

  describe "Hailstorm environment variable test" do
    test "variable is present", %{conn: conn} do
      TeiserverTestLib.put_in_env(:teiserver, Teiserver, :hailstorm, true)
      conn = get(conn, "/hailstorm/check")
      assert json_response(conn, 200) == %{"app" => true}
    end

    test "variable not present", %{conn: conn} do
      TeiserverTestLib.put_in_env(:teiserver, Teiserver, :hailstorm, false)
      conn = get(conn, "/hailstorm/check")
      assert response(conn, 401) == "Unauthorized"
    end
  end

  describe "controller routes" do
    # Given they are integration tests, if they don't work then the integration
    # test itself will fail. These unit tests are to ensure no obvious bugs
    setup [:setup_hailstorm]

    test "cluster", %{conn: conn} do
      conn = get(conn, "/hailstorm/cluster")
      assert response = json_response(conn, 200)

      [node] = response

      assert match?(
               %{
                 "http" => _http,
                 "https" => _https,
                 "name" => _node_name
               },
               node
             )
    end

    test "create_user", %{conn: conn} do
      conn = post(conn, "/hailstorm/create_user")
      assert response = json_response(conn, 201)

      assert match?(%{"user" => %{"id" => _id}, "token" => %{"value" => _value}}, response)
    end
  end
end
