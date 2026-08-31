defmodule BudgetPlanningAppWeb.PageControllerTest do
  use BudgetPlanningAppWeb.ConnCase

  test "GET / redirects to login when logged out", %{conn: conn} do
    conn = get(conn, ~p"/")
    assert redirected_to(conn) == ~p"/users/log-in"
  end
end
