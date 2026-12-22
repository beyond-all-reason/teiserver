defmodule Teiserver.Account.LinkLib do
  @moduledoc """
  Handling which data is kept when a Steam account is linked with an existing BAR account:

  Account categories:

  Steam - an account created through Steam token exchange, has Steam ID but not email and password
  BAR - a manually registered account either through Spring protocol or the website, doesn't have Steam ID, has email and password.
  Linked - an account that has gone through linking process, has Steam ID, email and password

  A request to link will be rejected:
  - between 2 Steam accounts
  - between 2 BAR accounts
  - if either account is already linked
  - if either account is marked for GDPR deletion
  - if either account is unverified (only BAR can be unverified)

  When two accounts are linked, the older one is kept and relevant data is merged into it according to the following rules, the newer account is then deleted:
  (Merge - keep both, IDs pointing to the new account are changed to the older one, deduplicated)

  - ID: older
  - Steam ID: Steam (no other option)
  - Username: Steam
  - Email: BAR (no other option)
  - Previous emails: BAR (no other option)
  - Password: BAR (no other option)
  - Roles: merge
  - Rating: take highest rating per game type and season
  - Matches: merge
  - Match memberships: merge
  - Rating logs: merge, an additional log may be added at the end to explain the rating change due to linking
  - Restrictions: merge (linking to restricted account may then result in getting restricted or banned)
  - Reports: merge
  - Actions: merge
  - Last login/played/logout: latest
  - Discord ID: BAR (no other option, Steam accounts can't log in to website to link)
  - Play/spec/menu/lobby time: sum (some not tracked for Tachyon clients)
  - Smurf/hardware hashes and keys: merge
  - User stat hashes: newer
  - Smurf links: BAR
  - User configs: BAR (no other option)
  - Notes: merge
  - IP: from the link request
  - Country: BAR if overrides exist (e.g. Contributor), otherwise from IP
  - Relationships: merge, if conflicting (e.g. one account is blocking a target the other friending, then by priority block > avoid > friend)
  - Telemetry: merge
  - Chat messages: merge
  - Microblog: merge
  """

  alias Ecto.Adapters.SQL
  alias Teiserver.Account
  alias Teiserver.Account.RoleLib
  alias Teiserver.Account.User
  alias Teiserver.Admin.DeleteUserTask
  alias Teiserver.Game
  alias Teiserver.Geoip
  alias Teiserver.Logging
  alias Teiserver.Player.Session
  alias Teiserver.Player.SessionRegistry
  alias Teiserver.Repo

  require Logger

  # $1 is the older, surviving account
  # $2 is the newer, to be deleted account
  @merge_sql [
    # Account fields, some more complex update are also done in update_survivor
    """
    UPDATE account_users s SET
      password = COALESCE(s.password, r.password),
      previous_emails = COALESCE(s.previous_emails, '{}') || COALESCE(r.previous_emails, '{}'),
      email_last_changed_at = GREATEST(s.email_last_changed_at, r.email_last_changed_at),
      discord_id = COALESCE(s.discord_id, r.discord_id),
      smurf_of_id = COALESCE(NULLIF(s.smurf_of_id, $2), NULLIF(r.smurf_of_id, $1)),
      restrictions = ARRAY(SELECT DISTINCT unnest(s.restrictions || r.restrictions)),
      restricted_until = GREATEST(s.restricted_until, r.restricted_until),
      last_login = GREATEST(s.last_login, r.last_login),
      last_played = GREATEST(s.last_played, r.last_played),
      last_logout = GREATEST(s.last_logout, r.last_logout)
      FROM account_users r WHERE s.id = $1 AND r.id = $2
    """,

    # Tokens of both accounts are revoked
    "DELETE FROM oauth_tokens WHERE owner_id IN ($1, $2)",
    "DELETE FROM oauth_codes WHERE owner_id IN ($1, $2)",
    "DELETE FROM account_user_tokens WHERE user_id IN ($1, $2)",

    # Moderation
    "UPDATE moderation_actions SET target_id = $1 WHERE target_id = $2",
    "UPDATE moderation_reports SET target_id = $1 WHERE target_id = $2",
    "UPDATE moderation_reports SET reporter_id = $1 WHERE reporter_id = $2",
    "UPDATE moderation_bans SET source_id = $1 WHERE source_id = $2",
    "UPDATE moderation_bans SET added_by_id = $1 WHERE added_by_id = $2",
    "UPDATE moderation_responses r SET user_id = $1 WHERE user_id = $2",
    "UPDATE moderation_appeals_messages SET user_id = $1 WHERE user_id = $2",
    "UPDATE moderation_anti_abuse_records SET user_id = $1 WHERE user_id = $2",
    "UPDATE moderation_anti_abuse_records SET restored_by_id = $1 WHERE restored_by_id = $2",
    "UPDATE user_notes SET user_id = $1 WHERE user_id = $2",
    "UPDATE user_notes SET creator_id = $1 WHERE creator_id = $2",
    """
    UPDATE teiserver_account_smurf_keys k SET user_id = $1 WHERE user_id = $2 AND NOT EXISTS
      (SELECT 1 FROM teiserver_account_smurf_keys s
       WHERE s.user_id = $1 AND s.type_id = k.type_id AND s.value = k.value)
    """,
    "UPDATE account_users SET smurf_of_id = $1 WHERE smurf_of_id = $2 AND id <> $1",
    "UPDATE audit_logs SET user_id = $1 WHERE user_id = $2",

    # Matches and rating logs
    """
    UPDATE teiserver_battle_match_memberships m SET user_id = $1 WHERE user_id = $2 AND NOT EXISTS
      (SELECT 1 FROM teiserver_battle_match_memberships s
       WHERE s.user_id = $1 AND s.match_id = m.match_id)
    """,
    "UPDATE teiserver_game_rating_logs SET user_id = $1 WHERE user_id = $2",

    # Accolades
    """
    DELETE FROM teiserver_account_accolades
      WHERE (recipient_id = $1 AND giver_id = $2) OR (recipient_id = $2 AND giver_id = $1)
    """,
    "UPDATE teiserver_account_accolades SET recipient_id = $1 WHERE recipient_id = $2",
    "UPDATE teiserver_account_accolades SET giver_id = $1 WHERE giver_id = $2",

    # Chat
    "UPDATE lobby_messages SET user_id = $1 WHERE user_id = $2",
    "UPDATE party_messages SET user_id = $1 WHERE user_id = $2",
    "UPDATE direct_messages SET from_id = $1 WHERE from_id = $2",
    "UPDATE direct_messages SET to_id = $1 WHERE to_id = $2",
    "UPDATE battle_messages SET from_id = $1 WHERE from_id = $2",
    "UPDATE battle_messages SET to_id = $1 WHERE to_id = $2",
    "UPDATE lobby_logs SET user_id = $1 WHERE user_id = $2",
    "UPDATE lobby_logs SET target_id = $1 WHERE target_id = $2",

    # Telemetry
    "UPDATE telemetry_complex_client_events SET user_id = $1 WHERE user_id = $2",
    "UPDATE telemetry_simple_client_events SET user_id = $1 WHERE user_id = $2",
    "UPDATE telemetry_complex_match_events SET user_id = $1 WHERE user_id = $2",
    "UPDATE telemetry_simple_match_events SET user_id = $1 WHERE user_id = $2",
    "UPDATE telemetry_complex_lobby_events SET user_id = $1 WHERE user_id = $2",
    "UPDATE telemetry_simple_lobby_events SET user_id = $1 WHERE user_id = $2",
    "UPDATE telemetry_complex_server_events SET user_id = $1 WHERE user_id = $2",
    "UPDATE telemetry_simple_server_events SET user_id = $1 WHERE user_id = $2",
    """
    UPDATE telemetry_user_properties p SET user_id = $1 WHERE user_id = $2 AND NOT EXISTS
      (SELECT 1 FROM telemetry_user_properties s
       WHERE s.user_id = $1 AND s.property_type_id = p.property_type_id)
    """,
    "UPDATE telemetry_infologs SET user_id = $1 WHERE user_id = $2",
    "UPDATE page_view_logs SET user_id = $1 WHERE user_id = $2",

    # Playtime
    # Needed so RecalculateUserDailyStatTask keeps correctly calculating playtime stats
    """
    UPDATE telemetry_user_activity_day_logs l SET data =
      (SELECT jsonb_object_agg(state,
         CASE WHEN users ? $2::bigint::text
           THEN users - $2::bigint::text || jsonb_build_object($1::bigint::text,
             COALESCE((users->>$1::bigint::text)::int, 0) + (users->>$2::bigint::text)::int)
           ELSE users END)
       FROM jsonb_each(l.data) AS d(state, users))
      WHERE l.data->'total' ? $2::bigint::text
    """,

    # MFA
    "UPDATE teiserver_account_user_totps SET user_id = $1 WHERE user_id = $2",

    # User configs and microblog preferences come from the BAR account
    """
    DELETE FROM config_user c USING account_users u
      WHERE c.user_id = u.id AND u.id IN ($1, $2) AND u.steam_id IS NOT NULL
    """,
    "UPDATE config_user SET user_id = $1 WHERE user_id = $2",
    """
    DELETE FROM microblog_user_preferences p USING account_users u
      WHERE p.user_id = u.id AND u.id IN ($1, $2) AND u.steam_id IS NOT NULL
    """,
    "UPDATE microblog_user_preferences SET user_id = $1 WHERE user_id = $2",

    # Microblog
    "UPDATE microblog_posts SET poster_id = $1 WHERE poster_id = $2",
    "UPDATE microblog_uploads SET uploader_id = $1 WHERE uploader_id = $2",
    """
    UPDATE microblog_poll_responses r SET user_id = $1 WHERE user_id = $2 AND NOT EXISTS
      (SELECT 1 FROM microblog_poll_responses s WHERE s.user_id = $1 AND s.post_id = r.post_id)
    """,

    # OAuth
    "UPDATE oauth_applications SET owner_id = $1 WHERE owner_id = $2"
  ]

  @doc """
  Merges `steam_user` and `other_user` into one account and returns the
  surviving account
  `ip` is the address the link was requested from.
  """
  @spec link_accounts(steam_user :: User.t(), other_user :: User.t(), ip :: String.t() | nil) ::
          {:ok, User.t()} | {:error, term()}
  def link_accounts(%User{} = steam_user, %User{} = other_user, ip) do
    if SessionRegistry.lookup(steam_user.id), do: Session.disconnect(steam_user.id)
    if SessionRegistry.lookup(other_user.id), do: Session.disconnect(other_user.id)

    case Repo.transact(fn -> merge(steam_user, other_user, ip) end) do
      {:ok, survivor} ->
        clear_caches(survivor)
        {:ok, survivor}

      {:error, reason} ->
        Logger.error(
          "Linking users #{steam_user.id} and #{other_user.id} failed: #{inspect(reason)}"
        )

        {:error, reason}
    end
  end

  defp merge(steam_user, other_user, ip) do
    {survivor, retired} = get_survivor(steam_user, other_user)

    Enum.each(@merge_sql, &SQL.query!(Repo, &1, [survivor.id, retired.id]))

    merge_stats(survivor, retired, ip)
    merge_relationships(survivor, retired)
    merge_ratings(survivor, retired)

    DeleteUserTask.delete_users([retired.id])

    with {:ok, updated_survivor} <- update_survivor(survivor, retired) do
      {:ok, _log} =
        Logging.create_audit_log(%{
          action: "Account.link",
          user_id: survivor.id,
          details: %{
            deleted_user_id: retired.id
          }
        })

      {:ok, updated_survivor}
    end
  end

  # Returns {older = survivor, newer = to be deleted}
  defp get_survivor(a, b) do
    case NaiveDateTime.compare(a.inserted_at, b.inserted_at) do
      :lt -> {a, b}
      :gt -> {b, a}
      :eq -> if a.id < b.id, do: {a, b}, else: {b, a}
    end
  end

  defp merge_stats(survivor, retired, ip) do
    survivor_stats = Account.get_user_stat_data(survivor.id)
    retired_stats = Account.get_user_stat_data(retired.id)

    flag = retired_stats["bar_plus.flag"] || survivor_stats["bar_plus.flag"]
    country_override = retired_stats["country_override"] || survivor_stats["country_override"]

    # Respect country override otherwise get from IP
    country =
      cond do
        flag != nil -> flag
        country_override != nil -> country_override
        ip == nil -> survivor_stats["country"]
        true -> Geoip.get_flag(ip, survivor_stats["country"])
      end

    # Won't be in order anymore but that's not a problem for now
    previous_names =
      Enum.uniq(
        [survivor.name, retired.name] ++
          Map.get(survivor_stats, "previous_names", []) ++
          Map.get(retired_stats, "previous_names", [])
      )

    play_time =
      ~w(player_minutes spectator_minutes lobby_minutes menu_minutes total_minutes)
      |> Map.new(fn key -> {key, (survivor_stats[key] || 0) + (retired_stats[key] || 0)} end)

    # Anything not handled above is kept from both, preferring the survivor's
    stats =
      retired_stats
      |> Map.merge(survivor_stats)
      |> Map.merge(play_time)
      |> Map.merge(%{
        "previous_names" => previous_names,
        "last_ip" => ip,
        "country" => country,
        "country_override" => country_override,
        "bar_plus.flag" => flag
      })

    Account.update_user_stat(survivor.id, stats)
  end

  defp merge_relationships(survivor, retired) do
    # $1 is the older, surviving account
    # $2 is the newer, to be deleted account

    [
      # Copy the retired account's relationships, with its ID
      # replaced by the survivor's. Relationships between the two accounts are skipped.
      # If the survivor already has one with the same user (handled by ON CONFLICT and is in EXCLUDED)
      # they are updated by priority
      """
      INSERT INTO account_relationships AS s
        (from_user_id, to_user_id, state, ignore, inserted_at, updated_at)
        SELECT
          CASE from_user_id WHEN $2 THEN $1 ELSE from_user_id END,
          CASE to_user_id WHEN $2 THEN $1 ELSE to_user_id END,
          state, ignore, inserted_at, updated_at
        FROM account_relationships
        WHERE $2 IN (from_user_id, to_user_id) AND $1 NOT IN (from_user_id, to_user_id)
      ON CONFLICT (from_user_id, to_user_id) DO UPDATE SET
        state = CASE
          WHEN 'block' IN (s.state, EXCLUDED.state) THEN 'block'
          WHEN 'avoid' IN (s.state, EXCLUDED.state) THEN 'avoid'
          ELSE COALESCE(s.state, EXCLUDED.state) END,
        ignore = COALESCE(s.ignore, false) OR COALESCE(EXCLUDED.ignore, false)
      """,

      # Friend requests
      """
      INSERT INTO account_friend_requests (from_user_id, to_user_id, inserted_at, updated_at)
        SELECT
          CASE from_user_id WHEN $2 THEN $1 ELSE from_user_id END,
          CASE to_user_id WHEN $2 THEN $1 ELSE to_user_id END,
          inserted_at, updated_at
        FROM account_friend_requests
        WHERE $2 IN (from_user_id, to_user_id) AND $1 NOT IN (from_user_id, to_user_id)
      ON CONFLICT DO NOTHING
      """,

      # Friends, the lower ID is always user1
      """
      WITH friends AS (
        SELECT CASE user1_id WHEN $2 THEN user2_id ELSE user1_id END AS id, inserted_at, updated_at
          FROM account_friends
          WHERE $2 IN (user1_id, user2_id) AND $1 NOT IN (user1_id, user2_id))
      INSERT INTO account_friends (user1_id, user2_id, inserted_at, updated_at)
        SELECT LEAST($1, id), GREATEST($1, id), inserted_at, updated_at FROM friends
      ON CONFLICT DO NOTHING
      """
    ]
    |> Enum.each(&SQL.query!(Repo, &1, [survivor.id, retired.id]))

    # A block or avoid, in either direction, deletes the friendship and friend requests
    SQL.query!(
      Repo,
      """
      WITH unfriendly AS (
        SELECT to_user_id AS id FROM account_relationships
          WHERE from_user_id = $1 AND state IN ('block', 'avoid')
        UNION SELECT from_user_id FROM account_relationships
          WHERE to_user_id = $1 AND state IN ('block', 'avoid')),
      deleted_requests AS (
        DELETE FROM account_friend_requests
          WHERE (from_user_id = $1 AND to_user_id IN (SELECT id FROM unfriendly))
          OR (to_user_id = $1 AND from_user_id IN (SELECT id FROM unfriendly)))
      DELETE FROM account_friends
        WHERE (user1_id = $1 AND user2_id IN (SELECT id FROM unfriendly))
        OR (user2_id = $1 AND user1_id IN (SELECT id FROM unfriendly))
      """,
      [survivor.id]
    )
  end

  defp merge_ratings(survivor, retired) do
    survivor_ratings =
      Account.list_ratings(search: [user_id: survivor.id], limit: :infinity)

    # Take the higher rating per rating type and season
    Account.list_ratings(search: [user_id: retired.id], limit: :infinity)
    |> Enum.each(fn new ->
      old =
        Enum.find(survivor_ratings, fn rating ->
          rating.rating_type_id == new.rating_type_id and rating.season == new.season
        end)

      attrs =
        new
        |> Map.from_struct()
        |> Map.merge(%{
          user_id: survivor.id,
          num_matches: (new.num_matches || 0) + ((old && old.num_matches) || 0),
          num_wins: (new.num_wins || 0) + ((old && old.num_wins) || 0)
        })

      cond do
        # Survivor doesn't have rating in this type or season so one is created
        old == nil ->
          {:ok, _rating} = Account.create_rating(attrs)

        # If both have a rating in the type and season the higher one is kept
        # and a log is created for the change
        new.rating_value > old.rating_value ->
          {:ok, _rating} = Account.update_rating(old, attrs)

          {:ok, _log} =
            Game.create_rating_log(%{
              user_id: survivor.id,
              rating_type_id: new.rating_type_id,
              season: new.season,
              inserted_at: DateTime.utc_now(),
              value: %{
                reason: "Account link",
                rating_value: new.rating_value,
                skill: new.skill,
                uncertainty: new.uncertainty,
                rating_value_change: new.rating_value - old.rating_value,
                skill_change: new.skill - old.skill,
                uncertainty_change: new.uncertainty - old.uncertainty
              }
            })

        true ->
          {:ok, _rating} =
            Account.update_rating(old, Map.take(attrs, [:num_matches, :num_wins]))
      end
    end)
  end

  defp update_survivor(survivor, retired) do
    roles = Enum.uniq((survivor.roles || []) ++ (retired.roles || []))

    survivor.id
    |> Account.get_user!()
    |> Account.script_update_user(%{
      name: if(survivor.steam_id, do: survivor.name, else: retired.name),
      steam_id: survivor.steam_id || retired.steam_id,
      email: survivor.email || retired.email,
      roles: roles,
      permissions: RoleLib.calculate_permissions(roles)
    })
  end

  defp clear_caches(survivor) do
    Account.recache_user(survivor.id)
    Teiserver.cache_delete(:teiserver_user_stat_cache, survivor.id)
    Teiserver.cache_delete(:account_friend_cache, survivor.id)
  end
end
