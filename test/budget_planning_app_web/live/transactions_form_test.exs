defmodule BudgetPlanningAppWeb.TransactionsFormTest do
  use BudgetPlanningAppWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import BudgetPlanningApp.AccountsFixtures
  import BudgetPlanningApp.BudgetingFixtures

  alias BudgetPlanningApp.Budgeting

  setup %{conn: conn} do
    user = user_fixture()
    scope = user_scope_fixture(user)

    %{
      conn: log_in_user(conn, user),
      scope: scope,
      bills: category_fixture(scope, %{name: "Bills", kind: :expense, group: :bills}),
      salary: category_fixture(scope, %{name: "Salary", kind: :income, group: :salary})
    }
  end

  # Regression (F3): the new-transaction form used to open with no type, so
  # the browser showed the Type select's first option (Income) next to a list
  # of expense categories — and submitted Income.
  describe "new transaction form" do
    test "opens with Expense selected, matching the expense categories it offers", %{
      conn: conn,
      bills: bills,
      salary: salary
    } do
      {:ok, lv, _html} = live(conn, ~p"/transactions")
      lv |> element("button[phx-click=new]") |> render_click()

      assert has_element?(
               lv,
               "#transaction-form select[name='transaction[type]'] option[value=expense][selected]"
             )

      assert has_element?(
               lv,
               "#transaction-form select[name='transaction[category_id]'] option[value='#{bills.id}']"
             )

      refute has_element?(
               lv,
               "#transaction-form select[name='transaction[category_id]'] option[value='#{salary.id}']"
             )
    end

    test "saved without touching Type, an expense category gives an expense", %{
      conn: conn,
      scope: scope,
      bills: bills
    } do
      {:ok, lv, _html} = live(conn, ~p"/transactions")
      lv |> element("button[phx-click=new]") |> render_click()

      lv
      |> form("#transaction-form",
        transaction: %{category_id: bills.id, amount: "12.50", description: "Power"}
      )
      |> render_submit()

      assert [transaction] = Budgeting.list_transactions(scope)
      assert transaction.type == :expense
      assert transaction.category_id == bills.id
    end
  end
end
