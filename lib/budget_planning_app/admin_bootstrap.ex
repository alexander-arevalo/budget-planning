defmodule BudgetPlanningApp.AdminBootstrap do
  @moduledoc """
  Sets up the first administrator of a fresh installation from the
  `ADMIN_EMAIL` setting (read in `config/runtime.exs`).

  Started once at boot as a temporary task in the application's supervision
  tree. The rules live in `BudgetPlanningApp.Accounts.ensure_first_admin/1`:
  it only does anything while the database has no admin, so it is a no-op on
  every boot after the first admin exists.

  The owner then signs in on the log-in page with "Log in with email" (the
  account has no password yet), and the app asks them to set one.
  """

  require Logger

  alias BudgetPlanningApp.{Accounts, Budgeting}
  alias BudgetPlanningApp.Accounts.Scope

  def run, do: run(Application.get_env(:budget_planning_app, :admin_email))

  def run(email) do
    case Accounts.ensure_first_admin(email) do
      {:ok, {:created, user}} ->
        # Same starting categories a normal sign-up gets.
        Budgeting.seed_default_categories(Scope.for_user(user))

        Logger.info(
          "ADMIN_EMAIL: created the first admin account (#{user.email}). " <>
            "Sign in with \"Log in with email\" to set its password."
        )

        {:ok, {:created, user}}

      {:ok, {:promoted, user}} ->
        Logger.info("ADMIN_EMAIL: approved #{user.email} and made it the first admin.")
        {:ok, {:promoted, user}}

      {:error, changeset} ->
        Logger.error(
          "ADMIN_EMAIL: could not set up the first admin: #{inspect(changeset.errors)}"
        )

        {:error, changeset}

      other ->
        other
    end
  rescue
    # Booting against a database that hasn't been migrated yet.
    error in Postgrex.Error ->
      Logger.error(
        "ADMIN_EMAIL: could not set up the first admin (#{Exception.message(error)}). " <>
          "Run the migrations (bin/migrate), then restart the app."
      )

      {:error, error}
  end
end
