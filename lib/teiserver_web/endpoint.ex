defmodule TeiserverWeb.Endpoint do
  use Phoenix.Endpoint, otp_app: :teiserver

  if Application.compile_env(:teiserver, [Teiserver.Repo, :use_sql_sandbox?], false) do
    plug Phoenix.Ecto.SQL.Sandbox
  end

  @session_options [
    store: :cookie,
    key: "_teiserver_key",
    signing_salt: "zv0zamJX",
    same_site: "Lax",
    max_age: 1_814_400
  ]

  socket("/live", Phoenix.LiveView.Socket,
    websocket: [
      connect_info: [
        :peer_data,
        :x_headers,
        :user_agent,
        session: @session_options
      ]
    ]
  )

  # Socket connection parameters may contain credentials, even at debug level.
  socket("/socket", TeiserverWeb.UserSocket,
    websocket: [log: false],
    longpoll: false
  )

  # Serve at "/" the static files from "priv/static" directory.
  #
  # You should set gzip to true if you are running phx.digest
  # when deploying your static files in production.
  plug(Plug.Static,
    at: "/",
    from: :teiserver,
    gzip: not code_reloading?,
    only: TeiserverWeb.static_paths(),
    raise_on_missing_only: code_reloading?
  )

  # Code reloading can be explicitly enabled under the
  # :code_reloader configuration of your endpoint.
  if code_reloading? do
    socket("/phoenix/live_reload/socket", Phoenix.LiveReloader.Socket)
    plug(Phoenix.LiveReloader)
    plug(Phoenix.CodeReloader)
    plug(Phoenix.Ecto.CheckRepoStatus, otp_app: :teiserver)
  end

  plug(Phoenix.LiveDashboard.RequestLogger,
    param_key: "request_logger",
    cookie_key: "request_logger"
  )

  plug(Plug.RequestId)
  plug(TeiserverWeb.Plugs.RealIpPlug)

  plug(Plug.Telemetry,
    event_prefix: [:phoenix, :endpoint],
    log: {TeiserverWeb.Endpoint, :request_log_level, []}
  )

  plug(Plug.Parsers,
    parsers: [:urlencoded, {:multipart, length: 500_000_000}, :json],
    pass: ["*/*"],
    json_decoder: Phoenix.json_library()
  )

  plug(Plug.MethodOverride)
  plug(Plug.Head)

  # The session will be stored in the cookie and signed,
  # this means its contents can be read but not tampered with.
  # Set :encryption_salt if you would also like to encrypt it.
  plug(Plug.Session, @session_options)

  plug(TeiserverWeb.Router)

  # These routes contain bearer credentials in the path, not just in params.
  def request_log_level(%{path_info: [path | _rest]})
      when path in ["one_time_login", "password_reset"],
      do: false

  def request_log_level(_conn), do: :info
end
