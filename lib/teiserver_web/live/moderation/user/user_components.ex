defmodule TeiserverWeb.ModerationLive.UserComponents do
  @moduledoc false
  alias Teiserver.Account.Auth
  alias Teiserver.Account.Scope
  alias Teiserver.Account.User
  alias Teiserver.Account.UserStat
  alias Teiserver.Client
  alias Teiserver.Helper.DateHelper
  alias Teiserver.Moderation.ActionLib

  use TeiserverWeb, :component

  import TeiserverWeb.CoreComponents,
    only: [simple_form: 1, input_tw: 1, list: 1, table: 1, button: 1]

  import TeiserverWeb.NavComponents, only: [section_menu_link: 1]

  @doc """
  <TeiserverWeb.Moderation.UserComponents.search_form
    :if={assigns[:search]}
    params={@search}
  />

  You will need to implement the following event handlers:

  handle_event("update-search", params, %Socket{} = socket)
  handle_event("validate-search", params, %Socket{} = socket)
  handle_event("reset-search", _params, %Socket{} = socket)
  """
  attr :params, :map, required: true
  attr :changed?, :boolean, default: false
  attr :preferences, :map, required: true

  def search_form(%{params: params, preferences: preferences} = assigns) do
    form = to_form(params)

    search_mode =
      case preferences do
        %{search_mode: search_mode} -> search_mode
        _any -> "Basic"
      end

    assigns =
      assigns
      |> assign(form: form, search_mode: search_mode)

    ~H"""
    <.simple_form
      for={@form}
      phx-change="validate-search"
      phx-submit="update-search"
      id="user-search-form"
    >
      <div class="form-input-grid">
        <div class="m-2">
          <.input_tw
            type="text"
            field={@form[:name]}
            label="Name (contains) / ID"
          />
        </div>

        <div class="m-2">
          <.input_tw
            type="text"
            field={@form[:email]}
            label="Email (contains)"
          />
        </div>

        <div class="m-2">
          <.input_tw
            type="text"
            field={@form[:role]}
            label="Role"
          />
        </div>

        <div class="m-2">
          <.input_tw
            type="text"
            field={@form[:without_role]}
            label="Without role"
          />
        </div>

        <div class="m-2">
          <.input_tw
            type="select"
            field={@form[:restriction]}
            label="Has restriction"
            options={[
              {"Any user", ""},
              {"Warned", "Warning reminder"},
              {"Boss mode", "Boss"},
              {"Reporting", "Reporting"},
              {"Bridging", "Bridging"},
              {"Renaming", "Renaming"},
              {"Muted", "All chat"},
              {"Playing", "All lobbies"},
              {"Banned", "Login"}
            ]}
          />
        </div>

        <div class="m-2">
          <.input_tw
            type="date"
            field={@form[:last_login]}
            label="Logged in on/after"
          />
        </div>

        <div :if={@search_mode == "advanced"} class="m-2">
          <.input_tw
            type="text"
            field={@form[:cpu]}
            label="CPU"
          />
        </div>

        <div :if={@search_mode == "advanced"} class="m-2">
          <.input_tw
            type="text"
            field={@form[:gpu]}
            label="GPU"
          />
        </div>

        <div :if={@search_mode == "advanced"} class="m-2">
          <.input_tw
            type="text"
            field={@form[:ram]}
            label="RAM"
          />
        </div>

        <div :if={@search_mode == "advanced"} class="m-2">
          <.input_tw
            type="text"
            field={@form[:operating_system]}
            label="Operating system (case sensitive)"
          />
        </div>

        <div :if={@search_mode == "advanced"} class="m-2">
          <.input_tw
            type="text"
            field={@form[:screen]}
            label="Screen"
          />
        </div>

        <div :if={@search_mode == "advanced"} class="m-2">
          <.input_tw
            type="text"
            field={@form[:ip]}
            label="IP (contains)"
          />
        </div>

        <div :if={@search_mode == "advanced"} class="m-2">
          <.input_tw
            type="text"
            field={@form[:custom_key]}
            label="Custom data key"
          />
        </div>

        <div :if={@search_mode == "advanced"} class="m-2">
          <.input_tw
            type="text"
            field={@form[:custom_value]}
            label="Custom data value"
          />
        </div>

        <div class="m-2">
          <.input_tw
            type="select"
            field={@form[:order_by]}
            label="Order by"
            options={[
              "Newest first",
              "Oldest first",
              "Alphabetical (A-Z)",
              "Alphabetical (Z-A)",
              "Most recent login first",
              "Oldest login first"
            ]}
          />
        </div>

        <div class="m-2">
          <.input_tw
            type="select"
            field={@form[:page_size]}
            label="Records per page"
            options={[5, 10, 25, 50, 100]}
          />
        </div>
      </div>

      <div class="float-right">
        <div phx-click="reset-search" class="btn-reset-form">
          <Fontawesome.icon icon="rotate-left" style="regular" /> Reset
        </div>
        <button class={["btn btn-primary", not @changed? && "btn-soft"]}>
          <Fontawesome.icon icon="search" style="regular" /> Update results
        </button>
      </div>
    </.simple_form>
    """
  end

  @doc """
  <UserComponents.section_menu
    active="some-link"
    scope={@scope}
  />

  <UserComponents.section_menu
    active="some-link"
    scope={@scope}
  >
    <:left_links>
      <li>Link goes here</li>
    </:left_links>
    <:right_links>
      <li>Link goes here</li>
    </:right_links>
  </UserComponents.section_menu>
  """
  attr :scope, Scope, required: true
  attr :active, :string, required: true
  attr :user, User, default: nil
  slot :extra_links, doc: "Slot for extra links for the left side of the menu bar"
  slot :inner_block, doc: "Slot for content for the right side of the menu bar"

  def section_menu(assigns) do
    ~H"""
    <div class="section-menu-bar">
      <ul class="menu menu-horizontal">
        <.section_menu_link
          icon="fa-arrow-left"
          url={~p"/moderation"}
        >
          Moderation
        </.section_menu_link>

        <.section_menu_link
          icon={StylingHelper.icon(:list)}
          url={~p"/moderation/users"}
          active={@active == "list"}
        >
          List
        </.section_menu_link>

        <.section_menu_link
          :if={@user}
          icon={StylingHelper.icon(:show)}
          url={~p"/moderation/users/#{@user.id}"}
          active={@active == "show"}
        >
          Show
        </.section_menu_link>

        <.section_menu_link
          :if={@active == "relationships"}
          icon="fa-users"
          url="#"
          active={true}
        >
          Relationships
        </.section_menu_link>

        <.section_menu_link
          :if={@active == "list"}
          icon={StylingHelper.icon(:list)}
          url={~p"/teiserver/admin/user"}
          active={false}
        >
          Old list
        </.section_menu_link>

        <.section_menu_link
          :if={@active == "action"}
          icon="bolt-lightning"
          url="#"
          active={true}
        >
          Action
        </.section_menu_link>

        {render_slot(@extra_links)}
      </ul>

      <div class="section-menu-bar-inner_block">
        <ul class="menu menu-horizontal">
          {render_slot(@inner_block)}
        </ul>
      </div>
    </div>
    """
  end

  @doc """
  <TeiserverWeb.Moderation.UserComponents.status_icon user={user} />
  """
  attr :user, User, required: true

  def status_icon(%{user: %User{} = user} = assigns) do
    restrictions = user.restrictions || []

    ban_status =
      cond do
        Enum.member?(restrictions, "Permanently banned") -> "banned"
        Enum.member?(restrictions, "Login") -> "suspended"
        true -> ""
      end

    icons =
      [
        if(assigns.user.smurf_of_id != nil,
          do: {"primary", ActionLib.action_icon("Smurf")}
        ),
        if(Enum.member?(user.roles, "Smurfer"),
          do: {"info2", "fa-solid fa-arrows-split-up-and-left"}
        ),
        if(ban_status == "banned",
          do: {"danger2", ActionLib.action_icon("Ban")}
        ),
        if(ban_status == "suspended",
          do: {"danger", ActionLib.action_icon("Suspend")}
        ),
        if(Enum.member?(restrictions, "All chat"),
          do: {"danger", ActionLib.action_icon("Mute")}
        ),
        if(Enum.member?(restrictions, "Warning reminder"),
          do: {"warning", ActionLib.action_icon("Warn")}
        ),
        if(Auth.trusted?(user), do: {"", "fa-solid fa-check"}),
        if(not Enum.member?(user.roles, "Verified"),
          do: {"info", "fa-solid fa-user-secret"}
        )
      ]
      |> Enum.reject(&(&1 == nil))

    status_icon_list(%{icons: icons})
  end

  defp status_icon_list(assigns) do
    ~H"""
    <div :for={{colour, icon} <- @icons} class="d-inline-block">
      <i class={"fa-fw text-#{colour} #{icon}"}></i>
    </div>
    """
  end

  @doc """
  <UserComponents.show_tabset tab={@tab} set="1" />
  """

  attr :tab, :string
  attr :set, :string
  attr :user_notes_count, :integer
  attr :scope, Scope

  def show_tabset(assigns) do
    ~H"""
    <div role="tablist" class="tabs tabs-border">
      <a
        role="tab"
        class={["tab", @tab == "details" && "tab-active"]}
        phx-click="switch-tab"
        phx-value-tab="details"
        phx-value-tabset={@set}
      >
        Details
      </a>

      <a
        role="tab"
        class={["tab", @tab == "notes" && "tab-active"]}
        phx-click="switch-tab"
        phx-value-tab="notes"
        phx-value-tabset={@set}
      >
        Notes ({@user_notes_count})
      </a>

      <a
        role="tab"
        class={["tab", @tab == "audit" && "tab-active"]}
        phx-click="switch-tab"
        phx-value-tab="audit"
        phx-value-tabset={@set}
      >
        Audit
      </a>

      <a
        role="tab"
        class={["tab", @tab == "extra_data" && "tab-active"]}
        phx-click="switch-tab"
        phx-value-tab="extra_data"
        phx-value-tabset={@set}
      >
        Extra data
      </a>

      <a
        role="tab"
        class={["tab", @tab == "actions" && "tab-active"]}
        phx-click="switch-tab"
        phx-value-tab="actions"
        phx-value-tabset={@set}
      >
        Actions
      </a>

      <a
        :if={allow?(@scope, "Server")}
        role="tab"
        class={["tab", @tab == "raw" && "tab-active"]}
        phx-click="switch-tab"
        phx-value-tab="raw"
        phx-value-tabset={@set}
      >
        Raw
      </a>
    </div>
    """
  end

  @doc """
  <UserComponents.show_details user={@user} />
  """
  attr :user, User
  attr :user_stats, :map, default: %{}

  def show_details(assigns) do
    ~H"""
    <.list>
      <:item title="Name">{@user.name}</:item>
      <:item title="Email">{@user.email}</:item>
      <:item :if={@user.email_last_changed_at} title="Email last changed">
        {Calendar.strftime(@user.email_last_changed_at, "%Y-%m-%d %H:%M:%S")}
      </:item>
      <:item :if={(@user.previous_emails || []) != []} title="Previous emails">
        <div :for={email <- @user.previous_emails} title="Most recent first">{email}</div>
      </:item>
      <:item :if={@user.discord_id} title="Discord ID"><pre>{@user.discord_id}</pre></:item>
      <:item :if={@user.steam_id} title="Steam ID"><pre>{@user.steam_id}</pre></:item>
      <:item title="Roles">
        <div :for={role <- @user.roles} class="badge badge-soft badge-primary mx-1">{role}</div>
      </:item>
      <:item title="Restrictions">
        <div :for={restriction <- @user.restrictions} class="badge badge-soft badge-error mx-1">
          {restriction}
        </div>
      </:item>
      <:item title="Registered">
        {@user.inserted_at && Calendar.strftime(@user.inserted_at, "%Y-%m-%d %H:%M:%S")}
      </:item>
      <:item title="Last login">
        {@user.last_login && Calendar.strftime(@user.last_login, "%Y-%m-%d %H:%M:%S")}
      </:item>
      <:item title="Last played">
        {@user.last_played && Calendar.strftime(@user.last_played, "%Y-%m-%d %H:%M:%S")}
      </:item>
      <:item title="Last logout">
        {@user.last_logout && Calendar.strftime(@user.last_logout, "%Y-%m-%d %H:%M:%S")}
      </:item>
      <:item title="Player time">{DateHelper.minutes_to_str(@user_stats["player_minutes"])}</:item>
      <:item title="Spectator time">
        {DateHelper.minutes_to_str(@user_stats["spectator_minutes"])}
      </:item>
    </.list>
    """
  end

  @doc """
  <UserComponents.show_audit audit_logs={@streams.audit_logs} />
  """
  attr :audit_logs, :list

  def show_audit(assigns) do
    ~H"""
    <.table
      id="audit_logs-table"
      rows={@audit_logs}
      table_class="table-sm table-hover"
    >
      <:col :let={{_id, audit_log}} label="Date">
        {Calendar.strftime(audit_log.inserted_at, "%Y-%m-%d %H:%M:%S")}
      </:col>
      <:col :let={{_id, audit_log}} label="Action">{audit_log.action}</:col>
      <:col :let={{_id, audit_log}} label="User">{audit_log.user_id && audit_log.user.name}</:col>
    </.table>
    """
  end

  @doc """
  <UserComponents.show_notes user_notes={@streams.user_notes} scope={@scope} />
  """
  attr :user_id, :any
  attr :scope, Scope
  attr :user_notes, :list

  def show_notes(assigns) do
    ~H"""
    <div class="">
      <.link
        navigate={~p"/moderation/users/#{@user_id}/new/note"}
        phx-click={JS.push_focus()}
        class="float-right"
      >
        <.button class="btn btn-sm btn-primary btn-soft" style="margin-top: -20px;">
          <Fontawesome.icon icon="fa-file-lines" style="solid" /> New note
        </.button>
      </.link>

      <div class="clear-both"></div>
      <div
        :for={{_id, user_note} <- @user_notes}
        class="w-full mt-2 pt-2 border-t border-t-1 border-t-primary/20"
      >
        <div class="float-right">
          <.link
            :if={@scope.user.id == user_note.creator_id}
            navigate={~p"/moderation/users/#{user_note.user_id}/edit/note/#{user_note.id}"}
            class="btn btn-xs btn-info"
          >
            Edit
          </.link>
          <span
            :if={@scope.user.id == user_note.creator_id or allow?(@scope, "Admin")}
            class="btn btn-xs btn-error"
            phx-click="delete-user_note"
            phx-value-user_note_id={user_note.id}
            data-confirm="Are you sure you want to delete this user note?"
          >
            Delete
          </span>
        </div>
        <span class="font-bold">{user_note.creator_id && user_note.creator.name}</span>
        <span class="ml-4 text-sm">
          {Calendar.strftime(user_note.inserted_at, "%Y-%m-%d %H:%M:%S")}

          <span :if={user_note.inserted_at != user_note.updated_at} class="ml-4">
            Edited at: {Calendar.strftime(user_note.updated_at, "%Y-%m-%d %H:%M:%S")}
          </span>

          <span class="ml-4">
            ({user_note.permission})
          </span>
        </span>
        <div :if={allow?(@scope, user_note.permission)} class="user-note-contents mt-2">
          {Phoenix.HTML.raw(MDEx.to_html!(user_note.contents))}
        </div>
      </div>
    </div>
    """
  end

  @doc """
  <UserComponents.show_actions user={@user} />
  """
  attr :user, User
  attr :client, Client
  attr :scope, Scope
  attr :has_active_mfa?, :boolean

  def show_actions(assigns) do
    ~H"""
    <div :if={not Enum.member?(@user.roles, "GDPR forgotten")}>
      <h3 class="font-bold text-lg">Links</h3>
      <.link
        navigate={~p"/admin/chat?userid=#{@user.id}"}
        phx-click={JS.push_focus()}
      >
        <.button class="m-1 btn btn-primary btn-soft">
          <Fontawesome.icon icon={Teiserver.Chat.SpringLobbyMessageLib.icon()} style="solid" /> Chat
        </.button>
      </.link>

      <.link
        navigate={~p"/teiserver/admin/users/ratings/#{@user.id}"}
        phx-click={JS.push_focus()}
      >
        <.button class="m-1 btn btn-primary btn-soft">
          <Fontawesome.icon icon={Teiserver.Account.RatingLib.icon()} style="solid" /> Ratings
        </.button>
      </.link>

      <.link
        navigate={~p"/moderation/users/#{@user.id}/relationships"}
        phx-click={JS.push_focus()}
      >
        <.button class="m-1 btn btn-primary btn-soft">
          <Fontawesome.icon icon={Teiserver.icon(:relationship)} style="solid" /> Relationships
        </.button>
      </.link>

      <.link
        navigate={~p"/teiserver/admin/matches/user/#{@user.id}"}
        phx-click={JS.push_focus()}
      >
        <.button class="m-1 btn btn-primary btn-soft">
          <Fontawesome.icon icon={Teiserver.Battle.MatchLib.icon()} style="solid" /> Matches
        </.button>
      </.link>

      <.link
        navigate={~p"/moderation/report/user/#{@user}"}
        phx-click={JS.push_focus()}
      >
        <.button class="m-1 btn btn-primary btn-soft">
          <Fontawesome.icon icon={Teiserver.Moderation.ReportLib.icon()} style="solid" /> Reports
        </.button>
      </.link>

      <.link
        navigate={~p"/moderation/users/#{@user.id}/smurf_search"}
        phx-click={JS.push_focus()}
      >
        <.button class="m-1 btn btn-primary btn-soft">
          <Fontawesome.icon icon="fa-face-angry" style="solid" /> Smurf search
        </.button>
      </.link>

      <.link :if={allow?(@scope, "Admin")} href={~p"/teiserver/admin/client/#{@user.id}"}>
        <.button class={["m-1 btn btn-primary btn-soft ", is_nil(@client) && "btn-disabled"]}>
          <Fontawesome.icon icon={Teiserver.Account.ClientLib.icon()} style="solid" /> Client view
        </.button>
      </.link>

      <.link :if={@user.smurf_of_id} href={~p"/moderation/users/#{@user.smurf_of_id}"}>
        <.button class="m-1 btn btn-primary btn-soft ">
          <Fontawesome.icon icon="fa-copy" style="solid" /> See origin
        </.button>
      </.link>
      <br /><br />

      <h3 class="font-bold text-lg">Edit details</h3>
      <.link
        navigate={~p"/moderation/users/#{@user.id}/edit/name"}
        phx-click={JS.push_focus()}
      >
        <.button class="m-1 btn btn-primary">
          <Fontawesome.icon icon="fa-address-card" style="solid" /> Name
        </.button>
      </.link>

      <.link
        :if={allow?(@scope, "Senior moderator")}
        navigate={~p"/moderation/users/#{@user.id}/edit/email"}
        phx-click={JS.push_focus()}
      >
        <.button class="m-1 btn btn-primary">
          <Fontawesome.icon icon="fa-envelope" style="solid" /> Email
        </.button>
      </.link>

      <.link
        navigate={~p"/moderation/users/#{@user.id}/edit/roles"}
        phx-click={JS.push_focus()}
      >
        <.button class="m-1 btn btn-primary">
          <Fontawesome.icon icon="fa-users" style="solid" /> Roles
        </.button>
      </.link>

      <.link
        :if={allow?(@scope, "Senior moderator")}
        navigate={~p"/moderation/users/#{@user.id}/edit/discord"}
        phx-click={JS.push_focus()}
      >
        <.button class="m-1 btn btn-primary">
          <Fontawesome.icon icon="fa-brands fa-discord" style="solid" /> Discord ID
        </.button>
      </.link>

      <br /><br />
      <h3 class="font-bold text-lg">Actions</h3>
      <.button class="m-1 btn btn-primary" phx-click="refresh-user">
        <Fontawesome.icon icon="fa-sync" style="solid" /> Refresh user
      </.button>

      <span
        navigate={~p"/moderation/users/#{@user.id}"}
        phx-click="send-password-reset-email"
        data-confirm="Are you sure you want to send a password reset email?"
      >
        <.button class="m-1 btn btn-primary">
          <Fontawesome.icon icon="fa-shield-alt" style="solid" /> Send password reset email
        </.button>
      </span>

      <span
        phx-click="cancel-smurf-mark"
        data-confirm="Are you sure you want to clear the smurf link?"
      >
        <.button class={["m-1 btn btn-primary", is_nil(assigns[:user].smurf_of_id) && " btn-disabled"]}>
          <Fontawesome.icon icon="fa-link-slash" style="solid" /> Clear smurf link
        </.button>
      </span>

      <.link
        navigate={~p"/moderation/ban/new_with_user?teiserver_user=#{@user.id}"}
        phx-click={JS.push_focus()}
      >
        <.button class="m-1 btn btn-primary">
          <Fontawesome.icon icon="fa-gavel" style="solid" /> Ban
        </.button>
      </.link>

      <.link
        navigate={~p"/moderation/report_user/#{@user.id}"}
        phx-click={JS.push_focus()}
      >
        <.button class="m-1 btn btn-primary">
          <Fontawesome.icon icon={Teiserver.Moderation.ReportLib.icon()} style="solid" /> Report form
        </.button>
      </.link>

      <span
        phx-click="disable-mfa"
        data-confirm="Are you sure you want to disable this user's MFA?"
      >
        <.button class={["m-1 btn btn-primary ", not @has_active_mfa? && "btn-disabled"]}>
          <Fontawesome.icon icon="fa-broom" style="solid" /> Deactivate MFA
        </.button>
      </span>

      <.link
        navigate={~p"/moderation/users/#{@user.id}/smurf_link"}
        phx-click={JS.push_focus()}
      >
        <.button class="m-1 btn btn-primary">
          <Fontawesome.icon icon="fa-link" style="solid" /> Mark as smurf of
        </.button>
      </.link>

      <.link
        :if={not is_nil(@user.gdpr_forget_after)}
        navigate={~p"/moderation/users/#{@user.id}/clear_gdpr_forget"}
        phx-click={JS.push_focus()}
      >
        <.button class="m-1 btn btn-primary">
          <Fontawesome.icon icon="circle-question" /> Clear GDPR forget
        </.button>
      </.link>

      <.link
        :if={is_nil(@user.gdpr_forget_after)}
        navigate={~p"/moderation/users/#{@user.id}/set_gdpr_forget"}
        phx-click={JS.push_focus()}
      >
        <.button class="m-1 btn btn-primary">
          <Fontawesome.icon icon="question" /> Set GDPR forget
        </.button>
      </.link>
    </div>

    <div :if={Enum.member?(@user.roles, "GDPR forgotten")} class="mt-4">
      This user has been GDPR anonymised, you cannot perform any actions on their account.
    </div>
    """
  end

  @doc """
  <UserComponents.show_raw user={@user} />
  """
  attr :user, User
  attr :user_stats, UserStat

  def show_extra_data(assigns) do
    rows = assigns[:user_stats] |> Enum.sort()

    assigns = assign(assigns, rows: rows)

    ~H"""
    <div class="flex">
      <div class="flex-1">
        <.table id="user_stat-table" rows={@rows} table_class="table-sm table-hover">
          <:col :let={{key, _value}} label="">{key}</:col>
          <:col :let={{_key, value}} label="">{inspect(value)}</:col>
        </.table>
      </div>
    </div>
    """
  end

  @doc """
  <UserComponents.show_raw user={@user} />
  """
  attr :user, User

  def show_raw(assigns) do
    json_user =
      assigns[:user]
      |> Map.drop([
        :__struct__,
        :__meta__,
        :user_configs,
        :smurf_of,
        :user_stat,
        :data,
        :password,
        :notes
      ])
      |> Jason.encode!(pretty: true)

    assigns =
      assigns
      |> assign(json_user: json_user)

    ~H"""
    <div class="flex">
      <div class="flex-1">
        <h4>User JSON struct</h4>
        <textarea name="" id="" rows="40" class="form-control font-mono w-full">{@json_user}</textarea>
      </div>
    </div>
    """
  end

  @doc """
  <UserComponents.quick_search />
  """
  def quick_search(assigns) do
    ~H"""
    <form action={~p"/moderation/users"} method="GET" class="inline-block">
      <.input_tw
        type="text"
        value=""
        name="name_or_email"
        placeholder="Search by id/username"
        class="input input-sm"
        fieldset?={false}
      />
    </form>
    """
  end
end
