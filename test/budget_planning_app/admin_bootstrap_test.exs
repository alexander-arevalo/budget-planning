defmodule BudgetPlanningApp.AdminBootstrapTest do
  use BudgetPlanningAppWeb.ConnCase, async: true

  import BudgetPlanningApp.AccountsFixtures

  alias BudgetPlanningApp.{AdminBootstrap, Budgeting}
  alias BudgetPlanningApp.Accounts.Scope

  test "does nothing when ADMIN_EMAIL is not set" do
    assert AdminBootstrap.run(nil) == :skipped
  end

  # The whole point: on an empty database the owner can get in and reach
  # the admin page, with nobody approving them first.
  test "the created admin can sign in by emailed link and is sent to set a password",
       %{conn: conn} do
    email = unique_user_email()
    assert {:ok, {:created, user}} = AdminBootstrap.run(email)

    # same starting categories a normal sign-up gets
    assert length(Budgeting.list_categories(Scope.for_user(user))) == 6

    {token, _hashed} = generate_user_magic_link_token(user)
    conn = post(conn, ~p"/users/log-in", %{"user" => %{"token" => token}})

    # signed in, i.e. not turned away as "waiting for an administrator"
    assert get_session(conn, :user_token)
    refute Phoenix.Flash.get(conn.assigns.flash, :error)

    # every authenticated page, the admin page included, first asks for a password
    conn = get(recycle(conn), ~p"/admin/users")
    assert redirected_to(conn) == ~p"/users/set-password"
  end

  test "a second boot is a no-op" do
    email = unique_user_email()
    assert {:ok, {:created, _}} = AdminBootstrap.run(email)
    assert {:ok, :admin_exists} = AdminBootstrap.run(email)
  end
end
