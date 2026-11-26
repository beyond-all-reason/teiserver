defmodule TeiserverWeb.Router do
  alias TeiserverWeb.UserAuthentication

  use TeiserverWeb, :router

  pipeline :logging_live_auth do
    plug Bodyguard.Plug.Authorize,
      fallback: TeiserverWeb.Controllers.BodyguardFallback,
      policy: Teiserver.Logging.LiveLib,
      action: :live,
      user: {Teiserver.Account.Auth, :current_user}
  end

  pipeline :browser do
    plug(:accepts, ["html"])
    plug(:fetch_session)
    plug(:fetch_live_flash)
    plug :put_root_layout, {TeiserverWeb.Layouts, :root_bs}
    plug(:protect_from_forgery)
    plug(:put_secure_browser_headers)
    plug(Teiserver.Account.DefaultsPlug)
    plug(Teiserver.Logging.LoggingPlug)
    plug(Teiserver.Account.AuthPipeline)
    plug(Teiserver.Account.AuthPlug)
    plug(Teiserver.Plugs.CachePlug)
  end

  pipeline :live_browser do
    plug(:accepts, ["html"])
    plug(:fetch_session)
    plug(:fetch_live_flash)
    plug :put_root_layout, {TeiserverWeb.Layouts, :root_bs}
    plug(:protect_from_forgery)
    plug(:put_secure_browser_headers)
    plug(Teiserver.Account.DefaultsPlug)
    plug(Teiserver.Account.AuthPipeline)
    plug(Teiserver.Account.AuthPlug)
    plug(Teiserver.Plugs.CachePlug)
  end

  pipeline :tailwind do
    plug :put_root_layout, {TeiserverWeb.Layouts, :root_tw}
  end

  pipeline :app_layout do
    plug(:put_layout, {TeiserverWeb.Layouts, :app})
  end

  pipeline :nomenu_layout do
    plug(:put_layout, {TeiserverWeb.Layouts, :root_bs})
  end

  pipeline :protected do
    plug(Guardian.Plug.EnsureAuthenticated)
  end

  pipeline :api do
    plug(:accepts, ["json"])
  end

  pipeline :spads_api do
    plug(:accepts, ["json"])
    plug(Teiserver.Plugs.BasicAuthBotPlug)
  end

  pipeline :token_api do
    plug(:accepts, ["json"])
    plug(:put_secure_browser_headers)
    plug(Teiserver.Logging.LoggingPlug)
    plug(Teiserver.Account.AuthPipeline)
    plug(Teiserver.Account.AuthPlug)
    plug(Teiserver.Plugs.CachePlug)
    plug(Guardian.Plug.EnsureAuthenticated)
  end

  # a pipeline to use for any api endpoint consuming json and expecting
  # authenticated access with an OAuth bearer token
  pipeline :oauth_api do
    plug(:accepts, ["json"])
    plug(Teiserver.Logging.LoggingPlug)
    plug(TeiserverWeb.Plugs.OAuthAuthenticatedPlug)
  end

  scope "/", TeiserverWeb.GeneralLive do
    pipe_through([:live_browser, :app_layout, :protected, :tailwind])

    live_session :general_index,
      layout: {TeiserverWeb.Layouts, :public_tw},
      on_mount: [
        {Teiserver.Account.DefaultsPlug, {:set, %{site_menu_active: "home"}}},
        {UserAuthentication, :ensure_authenticated}
      ] do
      live "/", Menu, :index
    end
  end

  scope "/account", TeiserverWeb.AccountLive do
    pipe_through([:live_browser, :app_layout, :protected, :tailwind])

    live_session :gdpr_self_service,
      layout: {TeiserverWeb.Layouts, :public_tw},
      on_mount: [
        {Teiserver.Account.DefaultsPlug, {:set, %{site_menu_active: "account"}}},
        {UserAuthentication, :ensure_authenticated}
      ] do
      live "/gdpr-self-service", Manage.GDPRPseudoAnonymise
    end
  end

  scope "/microblog", TeiserverWeb.Microblog do
    pipe_through([:live_browser, :app_layout])

    get "/upload/:upload_id", UploadController, :get_upload

    live_session :microblog_root,
      on_mount: [
        {UserAuthentication, :mount_current_user}
      ] do
      live "/", BlogLive.Index, :index
      live "/all", BlogLive.Index, :all
      live "/show/:post_id", BlogLive.Show, :index
    end
  end

  scope "/microblog", TeiserverWeb.Microblog do
    pipe_through([:live_browser, :app_layout, :protected])

    live_session :microblog_user,
      on_mount: [
        {UserAuthentication, :ensure_authenticated}
      ] do
      live "/preferences", BlogLive.Preferences, :index
    end

    live_session :microblog_admin,
      on_mount: [
        {UserAuthentication, :ensure_authenticated},
        {UserAuthentication, {:authorise, "Contributor"}}
      ] do
      live "/admin/posts", Admin.PostLive.Index, :index
      live "/admin/posts/:id", Admin.PostLive.Show, :show

      live "/admin/tags", Admin.TagLive.Index, :index
      live "/admin/tags/:id", Admin.TagLive.Show, :show

      live "/admin/uploads", Admin.UploadLive.Index
    end
  end

  scope "/microblog", TeiserverWeb.Microblog do
    get "/rss", RssController, :index
    get "/rss/html", RssController, :html_mode
  end

  scope "/", TeiserverWeb.Account do
    pipe_through([:browser, :nomenu_layout, :tailwind])

    get("/gdpr_forget", SessionController, :gdpr_forget_warning)
    post("/gdpr_forget", SessionController, :gdpr_forget_cancel_confirm)
  end

  scope "/", TeiserverWeb do
    pipe_through([:live_browser, :app_layout, :tailwind])

    live_session :redirect_if_user_is_authenticated,
      layout: {TeiserverWeb.Layouts, :public_tw},
      on_mount: [
        {UserAuthentication, :redirect_if_user_is_authenticated}
      ] do
      live "/login", Account.SessionLive.UserLogin, :new
    end

    post "/login", Account.SessionController, :create

    get("/otp", Account.SessionController, :otp)
    post("/otp", Account.SessionController, :verify_totp)
  end

  scope "/", TeiserverWeb.Account, as: :account do
    pipe_through([:browser, :nomenu_layout, :tailwind])

    post("/refresh_otp", SessionController, :refresh_totp)

    get("/logout", SessionController, :logout)
    post("/logout", SessionController, :logout)
    delete("/logout", SessionController, :logout)

    get("/forgot_password", SessionController, :forgot_password)
    post("/send_password_reset", SessionController, :send_password_reset)
    get("/password_reset/:value", SessionController, :password_reset_form)
    put("/password_reset/:value", SessionController, :update_password)
    get("/one_time_login/:value", SessionController, :one_time_login)

    get("/register", RegistrationController, :new)
    post("/register", RegistrationController, :create)

    get("/initial_setup/:key", SetupController, :setup)
  end

  scope "/logging", TeiserverWeb.Logging, as: :logging do
    pipe_through([:browser, :protected, :app_layout])

    get("/page_views/report", PageViewLogController, :report)
    post("/page_views/report", PageViewLogController, :report)
    get("/page_views/search", PageViewLogController, :index)
    post("/page_views/search", PageViewLogController, :search)
    resources("/page_views", PageViewLogController, only: [:index, :show, :delete])

    # Aggregate
    get("/aggregate_views", AggregateViewLogController, :index)
    get("/aggregate_views/show/:date", AggregateViewLogController, :show)
    get("/aggregate_views/perform", AggregateViewLogController, :perform_form)
    post("/aggregate_views/perform", AggregateViewLogController, :perform_post)

    # Game server logs
    get("/server/now", ServerLogController, :now)
    get("/server/load", ServerLogController, :load)
    get("/server/user_cost", ServerLogController, :user_cost)

    get("/server", ServerLogController, :metric_list)
    get("/server/:unit", ServerLogController, :metric_list)
    get("/server/show/:unit/today", ServerLogController, :metric_show_today)
    get("/server/show/:unit/:date", ServerLogController, :metric_show)

    # Match logs
    get("/match/day_metrics/today", MatchLogController, :day_metrics_today)
    get("/match/day_metrics/show/:date", MatchLogController, :day_metrics_show)
    get("/match/day_metrics/graph", MatchLogController, :day_metrics_graph)
    post("/match/day_metrics/graph", MatchLogController, :day_metrics_graph)
    get("/match/day_metrics", MatchLogController, :day_metrics_list)
    post("/match/day_metrics", MatchLogController, :day_metrics_list)
    get("/match/export_form", MatchLogController, :export_form)
    post("/match/export_post", MatchLogController, :export_post)

    get("/match/month_metrics/today", MatchLogController, :month_metrics_today)
    get("/match/month_metrics/show/:year/:month", MatchLogController, :month_metrics_show)
    get("/match/month_metrics/graph", MatchLogController, :month_metrics_graph)
    post("/match/month_metrics/graph", MatchLogController, :month_metrics_graph)
    get("/match/month_metrics", MatchLogController, :month_metrics_list)
    post("/match/month_metrics", MatchLogController, :month_metrics_list)
  end

  # Live dashboard
  import Phoenix.LiveDashboard.Router

  scope "/logging/live", TeiserverWeb, as: :logging_live do
    pipe_through([:browser, :protected, :app_layout, :logging_live_auth])

    live_dashboard("/dashboard",
      metrics: TeiserverWeb.Telemetry,
      ecto_repos: [Teiserver.Repo],
      additional_pages: [
        # live_dashboard_additional_pages
      ]
    )
  end

  scope "/account", TeiserverWeb.Account do
    pipe_through([:live_browser, :app_layout, :protected])

    live_session :relationships,
      on_mount: [
        {UserAuthentication, :ensure_authenticated}
      ] do
      live "/relationship", RelationshipLive.Index, :friend
      live "/relationship/friend", RelationshipLive.Index, :friend
      live "/relationship/follow", RelationshipLive.Index, :follow
      live "/relationship/avoid", RelationshipLive.Index, :avoid
      live "/relationship/search", RelationshipLive.Index, :search
      live "/relationship/clean", RelationshipLive.Index, :clean
    end

    live_session :account_settings,
      on_mount: [
        {UserAuthentication, :ensure_authenticated}
      ] do
      live "/settings", SettingsLive.Index, :index
      live "/settings/:key", SettingsLive.Index, :selected
    end
  end

  scope "/profile", TeiserverWeb.Account do
    pipe_through([:browser, :app_layout])

    live_session :profiles,
      on_mount: [
        {UserAuthentication, :mount_current_user}
      ] do
      live "/", ProfileLive.Self, :index
      live "/name/:username", ProfileLive.Username, :index

      live "/:userid", ProfileLive.Overview, :overview
      live "/:userid/overview", ProfileLive.Overview, :overview
      live "/:userid/accolades", ProfileLive.Accolades, :accolades
      live "/:userid/matches", ProfileLive.Matches, :matches
      live "/:userid/playtime", ProfileLive.Playtime, :playtime
    end

    live_session :authed_profiles,
      on_mount: [
        {UserAuthentication, :mount_current_user},
        {UserAuthentication, :ensure_authenticated}
      ] do
      live "/:userid/appearance", ProfileLive.Appearance, :appearance
      live "/:userid/relationships", ProfileLive.Relationships, :relationships
      live "/:userid/contributor", ProfileLive.Contributor, :contributor
    end
  end

  scope "/maps", TeiserverWeb.MapsLive, as: :maps do
    pipe_through([:live_browser, :app_layout])

    live_session :maps,
      on_mount: [
        {UserAuthentication, :mount_current_user}
      ] do
      live "/", Index, :index
    end
  end

  scope "/teiserver/account", TeiserverWeb.Account, as: :ts_account do
    pipe_through([:browser, :app_layout, :protected])

    get("/details", GeneralController, :edit_details)
    put("/update_details", GeneralController, :update_details)

    get("/security", SecurityController, :index)
    get("/security/edit_password", SecurityController, :edit_password)
    get("/security/totp", SecurityController, :totp)
    get("/security/totp/edit", SecurityController, :edit_totp)
    post("/security/totp/update", SecurityController, :update_totp)
    get("/security/totp/reset", SecurityController, :reset_totp)
    post("/security/totp/disable", SecurityController, :disable_totp)
    put("/security/update_password", SecurityController, :update_password)
    delete("/security/delete_token/:id", SecurityController, :delete_token)
    delete("/security/revoke_oauth/:id", SecurityController, :revoke_oauth_application)
    post("/security/discord/generate_code", SecurityController, :generate_discord_link_code)
    delete("/security/discord/unlink", SecurityController, :unlink_discord)
  end

  scope "/battle", TeiserverWeb.Battle.LobbyLive, as: :ts_battle do
    pipe_through([:browser, :app_layout, :protected])

    live("/lobbies", Index, :index)
    live("/lobbies/show/:id", Show, :show)
    live("/lobbies/chat/:id", Chat, :chat)
  end

  scope "/battle", TeiserverWeb.Battle, as: :ts_battle do
    pipe_through([:browser, :app_layout, :protected])

    live_session :board_view,
      on_mount: [
        {UserAuthentication, :ensure_authenticated}
      ] do
      live "/ratings", MatchLive.Ratings, :index
      live "/ratings/:rating_type", MatchLive.Ratings, :index

      live "/chat/:id", MatchLive.Chat, :index
      live "/chat/:id/*userids", MatchLive.Chat, :index

      live "/", MatchLive.Index, :index
      live "/:id", MatchLive.Show, :players
      live "/:id/overview", MatchLive.Show, :overview
      live "/:id/players", MatchLive.Show, :players
      live "/:id/ratings", MatchLive.Show, :ratings
      live "/:id/balance", MatchLive.Show, :balance
      live "/:id/events", MatchLive.Show, :events
    end
  end

  scope "/telemetry", TeiserverWeb.Telemetry do
    pipe_through([:browser, :app_layout, :protected])

    get("/", GeneralController, :index)

    # Properties
    get("/properties/export/form", PropertyController, :export_form)
    post("/properties/export/post", PropertyController, :export_post)
    get("/properties/summary", PropertyController, :summary)
    get("/properties/:property_name/detail", PropertyController, :detail)

    # Client events
    get("/simple_client_events/export/form", SimpleClientEventController, :export_form)
    post("/simple_client_events/export/post", SimpleClientEventController, :export_post)
    get("/simple_client_events/summary", SimpleClientEventController, :summary)
    get("/simple_client_events/:event_name/detail", SimpleClientEventController, :detail)

    get("/complex_client_events/export/form", ComplexClientEventController, :export_form)
    post("/complex_client_events/export/post", ComplexClientEventController, :export_post)
    get("/complex_client_events/summary", ComplexClientEventController, :summary)
    get("/complex_client_events/:event_name/detail", ComplexClientEventController, :detail)

    # Server events
    get("/simple_server_events/export/form", SimpleServerEventController, :export_form)
    post("/simple_server_events/export/post", SimpleServerEventController, :export_post)
    get("/simple_server_events/summary", SimpleServerEventController, :summary)
    get("/simple_server_events/:event_name/detail", SimpleServerEventController, :detail)

    get("/complex_server_events/export/form", ComplexServerEventController, :export_form)
    post("/complex_server_events/export/post", ComplexServerEventController, :export_post)
    get("/complex_server_events/summary", ComplexServerEventController, :summary)
    get("/complex_server_events/:event_name/detail", ComplexServerEventController, :detail)

    # Match events
    get("/simple_match_events/export/form", SimpleMatchEventController, :export_form)
    post("/simple_match_events/export/post", SimpleMatchEventController, :export_post)
    get("/simple_match_events/summary", SimpleMatchEventController, :summary)
    get("/simple_match_events/:event_name/detail", SimpleMatchEventController, :detail)

    get("/complex_match_events/export/form", ComplexMatchEventController, :export_form)
    post("/complex_match_events/export/post", ComplexMatchEventController, :export_post)
    get("/complex_match_events/summary", ComplexMatchEventController, :summary)
    get("/complex_match_events/:event_name/detail", ComplexMatchEventController, :detail)

    # Lobby events
    get("/simple_lobby_events/export/form", SimpleLobbyEventController, :export_form)
    post("/simple_lobby_events/export/post", SimpleLobbyEventController, :export_post)
    get("/simple_lobby_events/summary", SimpleLobbyEventController, :summary)
    get("/simple_lobby_events/:event_name/detail", SimpleLobbyEventController, :detail)

    get("/complex_lobby_events/export/form", ComplexLobbyEventController, :export_form)
    post("/complex_lobby_events/export/post", ComplexLobbyEventController, :export_post)
    get("/complex_lobby_events/summary", ComplexLobbyEventController, :summary)
    get("/complex_lobby_events/:event_name/detail", ComplexLobbyEventController, :detail)

    # Infologs
    get("/infolog/download/:id", InfologController, :download)
    resources("/infolog", InfologController, only: [:index, :show, :delete])
  end

  scope "/teiserver/reports", TeiserverWeb.Report, as: :ts_reports do
    pipe_through([:browser, :app_layout, :protected])

    get("/", GeneralController, :index)

    post("/exports/:id", ExportsController, :download)
    resources("/exports", ExportsController, only: [:index, :show])

    get("/show/:name", ReportController, :show)
    post("/show/:name", ReportController, :show)
  end

  scope "/teiserver/api/spads", TeiserverWeb.API, as: :ts do
    pipe_through([:spads_api])
    get "/get_rating/:target_id/:type", SpadsController, :get_rating
    get "/get_rating/:caller_id/:target_id/:type", SpadsController, :get_rating

    get "/balance_battle", SpadsController, :balance_battle
    post "/balance_battle", SpadsController, :balance_battle
    post "/end_game_data", SpadsController, :end_game_data
  end

  scope "/teiserver/api/public", TeiserverWeb.API, as: :ts do
    pipe_through([:api])
    get "/leaderboard", PublicController, :leaderboard
    get "/leaderboard/:season", PublicController, :leaderboard
  end

  scope "/teiserver/api", TeiserverWeb.API do
    pipe_through([:token_api])

    post "/battle/create", BattleController, :create
  end

  scope "/teiserver/api/admin", TeiserverWeb.API.Admin do
    pipe_through([:oauth_api])

    post "/assets/update_maps", AssetController, :update_maps
    post "/users", UserController, :create
    post "/users/refresh_token", UserController, :refresh_token
  end

  # Staff
  scope "/staff", TeiserverWeb.StaffLive do
    pipe_through([:live_browser, :app_layout, :protected, :tailwind])

    live_session :staff_menu,
      layout: {TeiserverWeb.Layouts, :public_tw},
      on_mount: [
        {Teiserver.Account.DefaultsPlug, {:set, %{site_menu_active: "staff"}}},
        {UserAuthentication, :ensure_authenticated},
        {UserAuthentication, {:authorise, "Staff"}}
      ] do
      live "/", Menu, :menu
    end

    live_session :staff_text_callbacks,
      layout: {TeiserverWeb.Layouts, :public_tw},
      on_mount: [
        {Teiserver.Account.DefaultsPlug, {:set, %{site_menu_active: "staff"}}},
        {UserAuthentication, :ensure_authenticated},
        {UserAuthentication, {:authorise, "Staff"}}
      ] do
      live "/text_callbacks", TextCallback.List, :list
      live "/text_callbacks/new", TextCallback.List, :new
      live "/text_callbacks/:id/edit", TextCallback.List, :edit

      live "/text_callbacks/:id", TextCallback.Show, :show
      live "/text_callbacks/:id/show/edit", TextCallback.Show, :edit
    end
  end

  # ADMIN
  scope "/admin", TeiserverWeb.AdminDashLive, as: :ts do
    pipe_through([:browser, :app_layout, :protected])

    live("/dashboard", Index, :index)
    live("/dashboard/login_throttle", LoginThrottle, :index)
  end

  scope "/teiserver/admin", TeiserverWeb.ClientLive, as: :ts_admin do
    pipe_through([:browser, :app_layout, :protected])

    live("/client", Index, :index)
    live("/client/:id", Show, :show)
  end

  # MODERATION
  scope "/moderation", TeiserverWeb.Moderation, as: :moderation do
    pipe_through([:browser, :app_layout, :protected])

    get("/report/user/:id", ReportController, :user)
    resources("/report", ReportController, only: [:index, :show, :delete])
    post("/report/:id/respond", ReportController, :respond)
    put("/report/:id/respond", ReportController, :respond)
    put("/report/:id/close", ReportController, :close)
    put("/report/:id/open", ReportController, :open)

    get("/action/search", ActionController, :search)
    post("/action/search", ActionController, :search)
    get("/action/new_with_user", ActionController, :new_with_user)
    put("/action/halt/:id", ActionController, :halt)
    put("/action/re-post/:id", ActionController, :re_post)

    resources("/action", ActionController,
      only: [:index, :show, :new, :create, :edit, :update, :delete]
    )

    put("/ban/:id/disable", BanController, :disable)
    put("/ban/:id/enable", BanController, :enable)
    get("/ban/new_with_user", BanController, :new_with_user)
    resources("/ban", BanController, only: [:index, :show, :new, :create, :edit, :update])
  end

  scope "/moderation", TeiserverWeb.ModerationLive do
    pipe_through([:live_browser, :app_layout, :protected, :tailwind])

    live_session :report_user,
      layout: {TeiserverWeb.Layouts, :public_tw},
      on_mount: [
        {Teiserver.Account.DefaultsPlug, {:set, %{site_menu_active: ""}}},
        {UserAuthentication, :ensure_authenticated}
      ] do
      live "/report_user", ReportUser.Index, :index
      live "/report_user/:id", ReportUser.Index, :selected
    end
  end

  scope "/moderation", TeiserverWeb.ModerationLive do
    pipe_through([:live_browser, :app_layout, :protected, :tailwind])

    live_session :moderation_menu,
      layout: {TeiserverWeb.Layouts, :moderation_tw},
      on_mount: [
        {Teiserver.Account.DefaultsPlug, {:set, %{site_menu_active: "moderation"}}},
        {UserAuthentication, :ensure_authenticated},
        {UserAuthentication, {:authorise, "Overwatch"}}
      ] do
      live "/", Menu, :menu
    end

    live_session :account_moderation,
      layout: {TeiserverWeb.Layouts, :moderation_tw},
      on_mount: [
        {Teiserver.Account.DefaultsPlug,
         {:set, %{site_menu_active: "users", sensitive_data: true}}},
        {UserAuthentication, :ensure_authenticated},
        {UserAuthentication, {:authorise, "Moderator"}}
      ] do
      live "/users", User.List, :list

      live "/users/:id/smurf_search", User.SmurfSearch, :search
      live "/users/:id/clear_gdpr_forget", User.ClearGDPRForget
      live "/users/:id/set_gdpr_forget", User.SetGDPRForget
      live "/users/:id/smurf_link", User.SmurfLink, :show
      live "/users/:id/relationships", User.Relationships, :show

      live "/users/:id/edit/name", User.Show, :edit_name
      live "/users/:id/edit/email", User.Show, :edit_email
      live "/users/:id/edit/roles", User.Show, :edit_roles
      live "/users/:id/new/note", User.Show, :new_note
      live "/users/:id/edit/note/:user_note_id", User.Show, :edit_note
      live "/users/:id", User.Show, :show
      live "/users/:id/:tab", User.Show, :show
    end

    live_session :banned_ips,
      layout: {TeiserverWeb.Layouts, :moderation_tw},
      on_mount: [
        {Teiserver.Account.DefaultsPlug, {:set, %{site_menu_active: "moderation"}}},
        {UserAuthentication, :ensure_authenticated},
        {UserAuthentication, {:authorise, "Moderator"}}
      ] do
      # Banned ips
      live "/banned_ips", BannedIP.List, :list
      live "/banned_ips/new", BannedIP.List, :new
      live "/banned_ips/:id/edit", BannedIP.List, :edit

      live "/banned_ips/:id", BannedIP.Show, :show
      live "/banned_ips/:id/show/edit", BannedIP.Show, :edit
    end

    live_session :banned_phrases,
      layout: {TeiserverWeb.Layouts, :moderation_tw},
      on_mount: [
        {Teiserver.Account.DefaultsPlug, {:set, %{site_menu_active: "moderation"}}},
        {UserAuthentication, :ensure_authenticated},
        {UserAuthentication, {:authorise, "Moderator"}}
      ] do
      # Banned phrases
      live "/banned_phrases", BannedPhrase.List, :list
      live "/banned_phrases/new", BannedPhrase.List, :new
      live "/banned_phrases/:id/edit", BannedPhrase.List, :edit

      live "/banned_phrases/:id", BannedPhrase.Show, :show
      live "/banned_phrases/:id/show/edit", BannedPhrase.Show, :edit
    end

    live_session :banned_domains,
      layout: {TeiserverWeb.Layouts, :moderation_tw},
      on_mount: [
        {Teiserver.Account.DefaultsPlug, {:set, %{site_menu_active: "moderation"}}},
        {UserAuthentication, :ensure_authenticated},
        {UserAuthentication, {:authorise, "Moderator"}}
      ] do
      live "/banned_domains", BannedDomain.List, :list
      live "/banned_domains/new", BannedDomain.List, :new
      live "/banned_domains/:id/edit", BannedDomain.List, :edit

      live "/banned_domains/:id", BannedDomain.Show, :show
      live "/banned_domains/:id/show/edit", BannedDomain.Show, :edit
    end

    live_session :moderation_antiabuse,
      layout: {TeiserverWeb.Layouts, :moderation_tw},
      on_mount: [
        {Teiserver.Account.DefaultsPlug,
         {:set, %{site_menu_active: "moderation", sensitive_data: true}}},
        {UserAuthentication, :ensure_authenticated},
        {UserAuthentication, {:authorise, "Senior moderator"}}
      ] do
      live "/anti-abuse-records", AntiAbuseRecord.Warning, :warning
      live "/anti-abuse-records/list", AntiAbuseRecord.List, :list
      live "/anti-abuse-records/:id", AntiAbuseRecord.Show, :show
    end

    live_session :moderation_tools,
      layout: {TeiserverWeb.Layouts, :moderation_tw},
      on_mount: [
        {Teiserver.Account.DefaultsPlug, {:set, %{site_menu_active: "moderation"}}},
        {UserAuthentication, :ensure_authenticated},
        {UserAuthentication, {:authorise, "Moderator"}}
      ] do
      live "/tools/time_compare", Tools.TimeCompare, :show
      live "/tools/volume_chart", Tools.ModerationVolumeChart, :show
      live "/tools/gdpr_restore", Tools.GDPRRestoreWarning
      live "/tools/gdpr_restore/perform", Tools.GDPRRestorePerform
      live "/tools/gdpr_restore/success/:user_id", Tools.GDPRRestoreSuccess
    end

    live_session :lobby_logs,
      layout: {TeiserverWeb.Layouts, :moderation_tw},
      on_mount: [
        {Teiserver.Account.DefaultsPlug, {:set, %{site_menu_active: "moderation"}}},
        {UserAuthentication, :ensure_authenticated},
        {UserAuthentication, {:authorise, "Moderator"}}
      ] do
      live "/lobby_logs", LobbyLog.List, :list
    end
  end

  scope "/teiserver/admin", TeiserverWeb.Admin, as: :admin do
    pipe_through([:browser, :app_layout, :protected])

    # Codes
    resources("/codes", CodeController)
    put("/codes/extend/:id/:hours", CodeController, :extend)
  end

  scope "/chat", TeiserverWeb.Communication do
    pipe_through([:live_browser, :protected])

    live_session :chat_liveview,
      on_mount: [
        {UserAuthentication, :ensure_authenticated}
      ] do
      live "/", ChatLive.Index, :index
      live "/room", ChatLive.Room, :index
      live "/room/:room_name", ChatLive.Room, :index
    end
  end

  scope "/oauth/", TeiserverWeb.OAuth do
    pipe_through([:browser, :app_layout, :protected])
    get("/authorize", AuthorizeController, :authorize)
    post("/authorize", AuthorizeController, :generate_code)
  end

  # it's slightly weird to mix html and json api endpoints under the same prefix
  # but I'd rather have all of the oauth stuff contained
  scope "/oauth/", TeiserverWeb.OAuth do
    pipe_through(:api)
    post("/token", CodeController, :token)
    get("/userinfo", UserinfoController, :get)
  end

  scope "/", TeiserverWeb.OAuth do
    pipe_through(:api)
    # https://datatracker.ietf.org/doc/html/rfc8414
    get("/.well-known/oauth-authorization-server", CodeController, :metadata)
  end

  get("/tachyon", TeiserverWeb.TachyonController, :connect)

  scope "/admin", TeiserverWeb.Admin do
    pipe_through([:live_browser, :protected])

    live_session :admin_chat_liveview,
      on_mount: [
        {UserAuthentication, :ensure_authenticated},
        {UserAuthentication, {:authorise, "Reviewer"}}
      ] do
      live "/chat", ChatLive.Index, :index
    end

    live_session :admin_matchmaking_liveview,
      on_mount: [
        {UserAuthentication, :ensure_authenticated},
        {UserAuthentication, {:authorise, "Admin"}}
      ] do
      live "/matchmaking", MatchmakingLive.Index, :index
    end
  end

  scope "/admin", TeiserverWeb.AdminLive do
    pipe_through([:live_browser, :app_layout, :protected, :tailwind])

    live_session :admin_menu,
      layout: {TeiserverWeb.Layouts, :admin_tw},
      on_mount: [
        {Teiserver.Account.DefaultsPlug, {:set, %{site_menu_active: "admin"}}},
        {UserAuthentication, :ensure_authenticated},
        {UserAuthentication, {:authorise_any, ["Contributor", "Overwatch"]}}
      ] do
      live "/", Menu, :show
    end

    live_session :admin_tools,
      layout: {TeiserverWeb.Layouts, :admin_tw},
      on_mount: [
        {Teiserver.Account.DefaultsPlug, {:set, %{site_menu_active: "admin"}}},
        {UserAuthentication, :ensure_authenticated},
        {UserAuthentication, {:authorise, "Admin"}}
      ] do
      live "/tools/mfa_usage", Tools.MFAUsage, :show
      live "/tools/blog_activity", Tools.BlogActivity, :show
      live "/tools/population_report", Tools.PopulationReport, :show
      live "/tools/retention_report", Tools.RetentionReport, :show
    end

    live_session :admin_discord_channels,
      layout: {TeiserverWeb.Layouts, :admin_tw},
      on_mount: [
        {Teiserver.Account.DefaultsPlug, {:set, %{site_menu_active: "admin"}}},
        {UserAuthentication, :ensure_authenticated},
        {UserAuthentication, {:authorise, "Admin"}}
      ] do
      live "/discord_channels", DiscordChannel.List, :list
      live "/discord_channels/new", DiscordChannel.List, :new
      live "/discord_channels/:id/edit", DiscordChannel.List, :edit

      live "/discord_channels/:id", DiscordChannel.Show, :show
      live "/discord_channels/:id/show/edit", DiscordChannel.Show, :edit
    end

    live_session :admin_oauth_applications,
      layout: {TeiserverWeb.Layouts, :admin_tw},
      on_mount: [
        {Teiserver.Account.DefaultsPlug,
         {:set, %{site_menu_active: "admin", sensitive_data: true}}},
        {UserAuthentication, :ensure_authenticated},
        {UserAuthentication, {:authorise, "Admin"}}
      ] do
      live "/oauth_applications", OAuthApplication.List, :list
      live "/oauth_applications/new", OAuthApplication.List, :new
      live "/oauth_applications/:id/edit", OAuthApplication.List, :edit

      live "/oauth_applications/:id", OAuthApplication.Show, :show
      live "/oauth_applications/:id/show/edit", OAuthApplication.Show, :edit
      live "/oauth_applications/:id/show/:key", OAuthApplication.Show, :show
    end

    live_session :admin_site_configs,
      layout: {TeiserverWeb.Layouts, :admin_tw},
      on_mount: [
        {Teiserver.Account.DefaultsPlug, {:set, %{site_menu_active: "admin"}}},
        {UserAuthentication, :ensure_authenticated},
        {UserAuthentication, {:authorise, "Admin"}}
      ] do
      live "/site_config", SiteConfig.List, :list
      live "/site_config/:key/edit", SiteConfig.List, :edit

      live "/site_config/:key/history", SiteConfig.Show, :show
    end
  end

  scope "/logging", TeiserverWeb.LoggingLive do
    pipe_through([:live_browser, :app_layout, :protected, :tailwind])

    live_session :logging,
      layout: {TeiserverWeb.Layouts, :admin_tw},
      on_mount: [
        {Teiserver.Account.DefaultsPlug, {:set, %{site_menu_active: "logging"}}},
        {UserAuthentication, :ensure_authenticated},
        {UserAuthentication, {:authorise, "Admin"}}
      ] do
      live "/", Menu, :show
    end

    live_session :audit_logs,
      layout: {TeiserverWeb.Layouts, :admin_tw},
      on_mount: [
        {Teiserver.Account.DefaultsPlug,
         {:set, %{site_menu_active: "logging", sensitive_data: true}}},
        {UserAuthentication, :ensure_authenticated},
        {UserAuthentication, {:authorise, "Admin"}}
      ] do
      live "/audit_logs", AuditLog.List, :list
      live "/audit_logs/:id", AuditLog.Show, :show
    end
  end

  scope "/teiserver/admin", TeiserverWeb.Admin, as: :ts_admin do
    pipe_through([:browser, :app_layout, :protected])

    get("/metrics", GeneralController, :metrics)

    get("/users/smurf_search/:id", UserController, :smurf_search)
    post("/users/create_smurf_key/:userid", UserController, :create_smurf_key)

    put("/users/mark_as_smurf_of/:smurf_id/:origin_id", UserController, :mark_as_smurf_of)

    get("/users/smurf_merge_form/:from_id/:to_id", UserController, :smurf_merge_form)
    post("/users/smurf_merge_post/:from_id/:to_id", UserController, :smurf_merge_post)
    delete("/users/delete_smurf_key/:id", UserController, :delete_smurf_key)
    get("/users/search", UserController, :index)
    post("/users/set_stat", UserController, :set_stat)
    post("/users/search", UserController, :search)
    get("/users/applying/:id", UserController, :applying)
    get("/users/ratings_form/:id", UserController, :ratings_form)
    post("/users/ratings_post/:id", UserController, :ratings_post)
    get("/users/ratings/:id", UserController, :ratings)
    resources("/user", UserController, only: [:index, :show])

    resources("/badge_types", BadgeTypeController)
    get("/accolades/user/:user_id", AccoladeController, :user_show)

    get("/matches/by_server/:uuid", MatchController, :server_index)
    get("/matches/user/:user_id", MatchController, :user_show)
    resources("/matches", MatchController, only: [:index, :show, :delete])

    get("/lobbies/:id/server_chat/download", LobbyController, :server_chat_download)
    get("/lobbies/:id/server_chat", LobbyController, :server_chat)
    get("/lobbies/:id/server_chat/:page", LobbyController, :server_chat)
    get("/lobbies/:id/lobby_chat/download", LobbyController, :lobby_chat_download)
    get("/lobbies/:id/lobby_chat", LobbyController, :lobby_chat)
    get("/lobbies/:id/lobby_chat/:page", LobbyController, :lobby_chat)

    resources("/oauth_application", OAuthApplicationController)

    live_session :admin_bot_liveview,
      on_mount: [
        {UserAuthentication, :ensure_authenticated},
        {UserAuthentication, {:authorise, "Admin"}}
      ] do
      live "/bot", BotLive.Index, :index
      live "/bot/new", BotLive.Index, :new
      live "/bot/:id/delete", BotLive.Index, :delete
      live "/bot/:id", BotLive.Show, :show
      live "/bot/:id/edit", BotLive.Show, :edit
    end

    get("/asset", AssetController, :index)
    get("/asset/engine/new", AssetController, :new_engine)
    post("/asset/engine", AssetController, :create_engine)
    delete("/asset/engine/:id", AssetController, :delete_engine)
    post("/asset/engine/:id/set_matchmaking", AssetController, :set_engine_matchmaking)
    get("/asset/game/new", AssetController, :new_game)
    post("/asset/game", AssetController, :create_game)
    delete("/asset/game/:id", AssetController, :delete_game)
    post("/asset/game/:id/set_matchmaking", AssetController, :set_game_matchmaking)
  end

  # Hailstorm is used for integration testing of Teiserver. It should _never_
  # be enabled in a production environment.
  # Note, if making changes to the hailstorm controller you may need to force this to
  # true as the live-reload can see it as false on reload
  if true or Application.compile_env(:teiserver, Teiserver)[:hailstorm] do
    scope "/hailstorm", TeiserverWeb.Hailstorm do
      pipe_through(:api)
      get("/check", AccountController, :check)
      post("/create_user", AccountController, :create_user)
    end
  end
end
