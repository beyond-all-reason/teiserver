defmodule Teiserver.Logging.SensitiveDataTest do
  alias Plug.Conn
  alias Plug.Test
  alias Teiserver.Logging.Filter
  alias Teiserver.Protocols.SpringIn
  alias Teiserver.SpringTcpServer
  alias TeiserverWeb.Endpoint

  use ExUnit.Case, async: false

  require Logger
  import ExUnit.CaptureLog

  setup do
    level = Logger.level()
    Logger.configure(level: :info)
    on_exit(fn -> Logger.configure(level: level) end)
    :ok
  end

  test "malformed credentials are not included in logs or replies" do
    state = %{userid: nil, mock: true, test_pid: self(), last_message_invalid: false}

    log =
      capture_log([level: :info], fn ->
        SpringIn._no_match(state, "LOGIN", nil, "user password-secret")
        assert_receive reply when is_binary(reply)
        refute reply =~ "password-secret"
      end)

    assert log =~ "No incoming command match"
    refute log =~ "password-secret"
  end

  test "unauthenticated commands do not log client supplied data" do
    state = %{
      userid: nil,
      ip: "127.0.0.1",
      mock: true,
      test_pid: self(),
      last_message_invalid: false,
      last_msg: 0
    }

    log =
      capture_log([level: :info], fn ->
        SpringIn.handle("UNKNOWN password-secret", state)
        assert_receive "DENIED Unauthenticated\n"
      end)

    assert log =~ "Unauthenticated command"
    refute log =~ "password-secret"
  end

  test "connection crash reports do not include raw messages or buffered data" do
    log =
      capture_log(fn ->
        {:ok, pid} =
          GenServer.start_link(SpringTcpServer, %{userid: nil, message_part: "buffer-secret"})

        Process.unlink(pid)
        ref = Process.monitor(pid)
        send(pid, {:tcp, :socket, "LOGIN user password-secret\n"})
        assert_receive {:DOWN, ^ref, :process, ^pid, reason}, 5_000
        refute inspect(reason) =~ "password-secret"
        refute inspect(reason) =~ "buffer-secret"
      end)

    assert log =~ "terminating"
    refute log =~ "password-secret"
    refute log =~ "buffer-secret"
  end

  test "credential-bearing paths are excluded from endpoint logging" do
    for path <- ["/one_time_login/secret", "/password_reset/secret"] do
      conn = Test.conn(:get, path)
      assert Endpoint.request_log_level(conn) == false
    end

    conn = Test.conn(:get, "/")
    assert Endpoint.request_log_level(conn) == :info
  end

  test "HTTP error logs discard the connection and exception arguments" do
    conn =
      Test.conn(:get, "/") |> Conn.put_req_header("cookie", "session=cookie-secret")

    stack = [{__MODULE__, :example, [conn], [file: ~c"test.exs", line: 1]}]
    error = %RuntimeError{message: "token-secret"}

    event = %{
      msg: {:string, "cookie-secret token-secret"},
      meta: %{domain: [:bandit], conn: conn, crash_reason: {error, stack}}
    }

    filtered = Filter.redact_http_error(event, [])
    output = inspect(filtered)
    refute output =~ "cookie-secret"
    refute output =~ "token-secret"
    assert output =~ "RuntimeError"
    assert output =~ "example/1"

    log =
      capture_log(fn ->
        # Bandit's metadata is intentionally not part of the configured output metadata.
        # credo:disable-for-next-line Credo.Check.Warning.MissedMetadataKeyInLoggerConfig
        Logger.error("cookie-secret token-secret",
          domain: [:bandit],
          conn: conn,
          crash_reason: {error, stack}
        )
      end)

    refute log =~ "cookie-secret"
    refute log =~ "token-secret"
    assert log =~ "RuntimeError"
  end
end
