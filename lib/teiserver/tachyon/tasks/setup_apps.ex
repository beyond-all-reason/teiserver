defmodule Teiserver.Tachyon.Tasks.SetupApps do
  @moduledoc """
  Ensure the database has the required OAuth applications for tachyon lobby
  and asset managements
  This tasks requires the root user to be setup (root@teiserver.local)
  """

  alias Teiserver.Account
  alias Teiserver.OAuth
  alias Teiserver.OAuth.Application, as: OAuthApplication
  alias Teiserver.OAuth.ApplicationQueries

  require Logger

  def ensure_lobby_app do
    root = find_root_user!()

    ensure_app(%{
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

  def ensure_asset_admin_app do
    root = find_root_user!()

    ensure_app(%{
      name: "asset admin",
      uid: "asset_admin",
      owner_id: root.id,
      scopes: ["admin.map", "admin.engine"],
      description: "To automate asset management like maps and engines."
    })
  end

  def ensure_user_admin_app do
    root = find_root_user!()

    ensure_app(%{
      name: "user admin",
      uid: "user_admin",
      owner_id: root.id,
      scopes: ["admin.user"],
      description: "To automate user creation for testing"
    })
  end

  defp ensure_app(app_attrs) do
    case ApplicationQueries.get_application_by_uid(app_attrs.uid) do
      %OAuthApplication{} = app ->
        Logger.info("#{app_attrs.name} app already setup")
        app

      nil ->
        res =
          OAuth.create_application(app_attrs)

        case res do
          {:error, changeset} ->
            raise "Error trying to #{app_attrs.uid}: #{changeset}"

          {:ok, app} ->
            Logger.info("New #{app_attrs.uid} OAuth app created: #{app.id}")
            app
        end
    end
  end

  defp find_root_user! do
    case Account.query_user(search: [email_lower: "root@teiserver.local"]) do
      nil -> raise "Cannot find root user root@teiserver.local, set it up first"
      root -> root
    end
  end
end
