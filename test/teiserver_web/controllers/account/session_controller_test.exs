defmodule TeiserverWeb.Account.SessionControllerTest do
  alias ExUnit.Callbacks
  alias Swoosh.Adapters.Sandbox, as: EmailSandbox
  alias Swoosh.TestAssertions
  alias Teiserver.Account
  alias Teiserver.Account.Guardian.Plug
  alias Teiserver.Config
  alias Teiserver.Helpers.GeneralTestLib
  alias Teiserver.TeiserverTestLib

  use TeiserverWeb.ConnCase, async: false

  setup_all do
    mailer = Application.get_env(:teiserver, Teiserver.Mailer)
    api_client = Application.get_env(:swoosh, :api_client)

    Application.put_env(
      :teiserver,
      Teiserver.Mailer,
      Keyword.put(mailer, :adapter, Swoosh.Adapters.Sandbox)
    )

    Application.put_env(:swoosh, :api_client, false)

    Callbacks.on_exit(fn ->
      Application.put_env(:teiserver, Teiserver.Mailer, mailer)
      Application.put_env(:swoosh, :api_client, api_client)
    end)
  end

  describe "login" do
    setup do
      GeneralTestLib.conn_setup(TeiserverTestLib.player_permissions(), [:no_login])
      |> TeiserverTestLib.conn_setup()
    end

    test "no OTP check when no secret", %{conn: conn, user: user} do
      conn = GeneralTestLib.login(conn, user.email)

      assert Plug.current_resource(conn).id == user.id
    end

    test "OTP check when secret set", %{conn: conn, user: user} do
      {_status, secret} = Account.get_or_generate_secret(user.id)
      Account.set_secret(user.id, secret)
      conn = GeneralTestLib.login(conn, user.email)

      assert is_nil(Plug.current_resource(conn))
      assert get_session(conn, :pending_mfa_user_id) == user.id
    end

    test "successful OTP verification clears the challenge", %{conn: conn, user: user} do
      {_status, secret} = Account.get_or_generate_secret(user.id)
      Account.set_secret(user.id, secret)
      conn = GeneralTestLib.login(conn, user.email)
      assert redirected_to(conn) == ~p"/otp"
      conn = get(conn, ~p"/otp")
      assert html_response(conn, 200) =~ "One time code"

      otp = NimbleTOTP.verification_code(secret)
      conn = GeneralTestLib.login_opt(conn, user, otp)

      assert Plug.current_resource(conn).id == user.id
      assert redirected_to(get(conn, ~p"/otp")) == ~p"/"
      assert is_nil(get_session(conn, :pending_mfa_user_id))
    end

    test "signed-in users with stale MFA are redirected", %{conn: conn, user: user} do
      conn = GeneralTestLib.login(conn, user.email)
      conn = conn |> recycle() |> init_test_session(pending_mfa_user_id: user.id)

      assert redirected_to(get(conn, ~p"/otp")) == ~p"/"
      assert redirected_to(GeneralTestLib.login_opt(conn, user, "123456")) == ~p"/"
    end
  end

  describe "one time codes" do
    setup do
      Config.update_site_config("user.Enable one time links", true)

      GeneralTestLib.conn_setup(TeiserverTestLib.player_permissions(), [:no_login])
      |> TeiserverTestLib.conn_setup()
    end

    test "Valid code", %{conn: conn, user: user} do
      rdr = ~p"/profile/" <> Integer.to_string(user.id)

      {:ok, _code} =
        Account.create_code(%{
          value: "test_code_valid_value",
          purpose: "one_time_login",
          expires: DateTime.shift(DateTime.utc_now(), day: 5_000),
          user_id: user.id,
          metadata: %{
            ip: "127.0.0.1",
            redirect: rdr
          }
        })

      conn = get(conn, ~p"/one_time_login/test_code_valid_value")
      assert Plug.current_resource(conn).id == user.id
    end

    test "Valid code without IP", %{conn: conn, user: user} do
      rdr = ~p"/profile/" <> Integer.to_string(user.id)

      {:ok, _code} =
        Account.create_code(%{
          value: "test_code_valid_value",
          purpose: "one_time_login",
          expires: DateTime.shift(DateTime.utc_now(), day: 5_000),
          user_id: user.id,
          metadata: %{
            redirect: rdr
          }
        })

      conn = get(conn, ~p"/one_time_login/test_code_valid_value")
      assert Plug.current_resource(conn).id == user.id
    end

    test "Unknown one_time_code invalid", %{conn: conn} do
      conn = get(conn, ~p"/one_time_login/some_invalid_code")
      assert Plug.current_resource(conn) == nil
    end

    test "bad ip", %{conn: conn, user: user} do
      {:ok, _code} =
        Account.create_code(%{
          value: "test_code_valid_value",
          purpose: "one_time_login",
          expires: DateTime.shift(DateTime.utc_now(), day: 5_000),
          user_id: user.id,
          metadata: %{
            ip: "1.1.1.1",
            redirect: ~p"/profile/" <> Integer.to_string(user.id)
          }
        })

      conn = get(conn, ~p"/one_time_login/test_code_valid_value")
      assert Plug.current_resource(conn) == nil
    end

    test "expired code", %{conn: conn, user: user} do
      {:ok, _code} =
        Account.create_code(%{
          value: "test_code_valid_value",
          purpose: "one_time_login",
          expires: DateTime.shift(DateTime.utc_now(), day: -5_000),
          user_id: user.id,
          metadata: %{
            redirect: ~p"/profile/" <> Integer.to_string(user.id)
          }
        })

      conn = get(conn, ~p"/one_time_login/test_code_valid_value")
      assert Plug.current_resource(conn) == nil
    end

    test "disabled via site config", %{conn: conn, user: user} do
      Config.update_site_config("user.Enable one time links", false)

      {:ok, _code} =
        Account.create_code(%{
          value: "test_code_valid_value",
          purpose: "one_time_login",
          expires: DateTime.shift(DateTime.utc_now(), day: 5_000),
          user_id: user.id,
          metadata: %{
            ip: "127.0.0.1",
            redirect: ~p"/profile/" <> Integer.to_string(user.id)
          }
        })

      conn = get(conn, ~p"/one_time_login/test_code_valid_value")
      assert Plug.current_resource(conn) == nil
    end
  end

  describe "password reset" do
    setup do
      :ok = EmailSandbox.checkout()
      Callbacks.on_exit(&EmailSandbox.checkin/0)

      GeneralTestLib.conn_setup(TeiserverTestLib.player_permissions(), [:no_login])
      |> TeiserverTestLib.conn_setup()
    end

    test "works", %{conn: conn, user: user} do
      resp = post(conn, ~p"/send_password_reset", %{"email" => user.email, "email2" => ""})
      assert redirected_to(resp) =~ ~p"/"
      [%Account.Code{}] = Account.list_codes(search: [user_id: user.id])

      TestAssertions.assert_email_sent(fn email ->
        [{name, address}] = email.to
        assert name == user.name
        assert address == user.email
      end)
    end
  end
end
