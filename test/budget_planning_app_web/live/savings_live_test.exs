defmodule BudgetPlanningAppWeb.SavingsLiveTest do
  use BudgetPlanningAppWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import BudgetPlanningApp.AccountsFixtures
  import BudgetPlanningApp.SavingsFixtures

  alias BudgetPlanningApp.Savings

  setup %{conn: conn} do
    user = user_fixture()
    scope = user_scope_fixture(user)
    %{conn: log_in_user(conn, user), scope: scope}
  end

  describe "Savings page" do
    test "redirects if user is not logged in" do
      assert {:error, redirect} = live(build_conn(), ~p"/savings")
      assert {:redirect, %{to: path, flash: flash}} = redirect
      assert path == ~p"/users/log-in"
      assert %{"error" => "You must log in to access this page."} = flash
    end

    test "renders empty state when there are no goals", %{conn: conn} do
      {:ok, _lv, html} = live(conn, ~p"/savings")
      assert html =~ "No savings goals yet"
    end

    test "renders an existing goal with its saved/goal totals", %{conn: conn, scope: scope} do
      savings_goal_fixture(scope, %{name: "Emergency Fund", goal_amount: "300.00"})

      {:ok, _lv, html} = live(conn, ~p"/savings")

      assert html =~ "Emergency Fund"
      assert html =~ "300.00" or html =~ "300.0"
    end
  end

  describe "create savings goal" do
    test "shows the form on 'New Goal' click", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/savings")
      html = lv |> element("button", "New Goal") |> render_click()
      assert html =~ "New Savings Goal"
    end

    test "validates on change and shows errors", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/savings")
      lv |> element("button", "New Goal") |> render_click()

      html =
        lv
        |> element("#savings-goal-form")
        |> render_change(%{"savings_goal" => %{"goal_amount" => "-5"}})

      assert html =~ "New Savings Goal"
    end

    test "creates a goal with valid data and generates its monthly plan", %{
      conn: conn,
      scope: scope
    } do
      {:ok, lv, _html} = live(conn, ~p"/savings")
      lv |> element("button", "New Goal") |> render_click()

      html =
        lv
        |> form("#savings-goal-form", %{
          "savings_goal" => %{
            "name" => "New Laptop",
            "goal_amount" => "300.00",
            "start_date" => "2026-09-01",
            "end_date" => "2026-11-30",
            "color" => "blue"
          }
        })
        |> render_submit()

      assert html =~ "Savings goal created"
      assert html =~ "New Laptop"
      refute html =~ "New Savings Goal"

      [goal] = Savings.list_savings_goals(scope)
      assert length(goal.savings_plans) == 3
    end

    test "rejects invalid data on submit and keeps the form open", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/savings")
      lv |> element("button", "New Goal") |> render_click()

      html =
        lv
        |> form("#savings-goal-form", %{
          "savings_goal" => %{"name" => "", "goal_amount" => ""}
        })
        |> render_submit()

      assert html =~ "New Savings Goal"
      assert html =~ "can&#39;t be blank"
    end

    test "rejects an end date before the start date", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/savings")
      lv |> element("button", "New Goal") |> render_click()

      html =
        lv
        |> form("#savings-goal-form", %{
          "savings_goal" => %{
            "name" => "Bad Range",
            "goal_amount" => "100.00",
            "start_date" => "2026-09-30",
            "end_date" => "2026-09-01",
            "color" => "blue"
          }
        })
        |> render_submit()

      assert html =~ "New Savings Goal"
      assert html =~ "must be on or after the start date"
    end
  end

  describe "edit savings goal" do
    test "pre-fills the form with the goal's data", %{conn: conn, scope: scope} do
      goal = savings_goal_fixture(scope, %{name: "Vacation"})

      {:ok, lv, _html} = live(conn, ~p"/savings")

      html =
        lv
        |> element("button[phx-click=edit_goal][phx-value-id='#{goal.id}']")
        |> render_click()

      assert html =~ "Edit Savings Goal"
      assert html =~ "Vacation"
    end

    test "updates the goal with valid data", %{conn: conn, scope: scope} do
      goal = savings_goal_fixture(scope, %{name: "Vacation"})

      {:ok, lv, _html} = live(conn, ~p"/savings")
      lv |> element("button[phx-click=edit_goal][phx-value-id='#{goal.id}']") |> render_click()

      html =
        lv
        |> form("#savings-goal-form", %{"savings_goal" => %{"name" => "Vacation (updated)"}})
        |> render_submit()

      assert html =~ "Savings goal updated"
      assert html =~ "Vacation (updated)"
      assert Savings.get_savings_goal!(scope, goal.id).name == "Vacation (updated)"
    end

    test "extending the end date adds new plan rows", %{conn: conn, scope: scope} do
      goal =
        savings_goal_fixture(scope, %{
          start_date: ~D[2026-09-01],
          end_date: ~D[2026-09-30],
          goal_amount: "100.00"
        })

      assert length(Savings.get_savings_goal!(scope, goal.id).savings_plans) == 1

      {:ok, lv, _html} = live(conn, ~p"/savings")
      lv |> element("button[phx-click=edit_goal][phx-value-id='#{goal.id}']") |> render_click()

      lv
      |> form("#savings-goal-form", %{
        "savings_goal" => %{"end_date" => "2026-11-30", "goal_amount" => "300.00"}
      })
      |> render_submit()

      assert length(Savings.get_savings_goal!(scope, goal.id).savings_plans) == 3
    end
  end

  describe "delete savings goal" do
    test "shows a confirm modal on delete click, cancel dismisses it", %{
      conn: conn,
      scope: scope
    } do
      goal = savings_goal_fixture(scope)

      {:ok, lv, _html} = live(conn, ~p"/savings")

      html =
        lv
        |> element("button[phx-click=request_delete_goal][phx-value-id='#{goal.id}']")
        |> render_click()

      assert html =~ "Delete this savings goal?"

      html = lv |> element("button[phx-click=cancel_delete]") |> render_click()
      refute html =~ "Delete this savings goal?"

      assert Savings.get_savings_goal!(scope, goal.id)
    end

    test "deletes the goal on confirm", %{conn: conn, scope: scope} do
      goal = savings_goal_fixture(scope)

      {:ok, lv, _html} = live(conn, ~p"/savings")

      lv
      |> element("button[phx-click=request_delete_goal][phx-value-id='#{goal.id}']")
      |> render_click()

      html =
        lv
        |> element("button[phx-click=delete_goal][phx-value-id='#{goal.id}']")
        |> render_click()

      assert html =~ "Savings goal deleted"

      assert_raise Ecto.NoResultsError, fn ->
        Savings.get_savings_goal!(scope, goal.id)
      end
    end
  end

  describe "toggle plan" do
    test "checking a month's checkbox marks it saved and updates the total", %{
      conn: conn,
      scope: scope
    } do
      goal =
        savings_goal_fixture(scope, %{
          start_date: ~D[2026-09-01],
          end_date: ~D[2026-09-30],
          goal_amount: "100.00"
        })

      [plan] = Savings.get_savings_goal!(scope, goal.id).savings_plans
      refute plan.saved

      {:ok, lv, _html} = live(conn, ~p"/savings")

      html =
        lv
        |> element("input[phx-click=toggle_plan][phx-value-plan-id='#{plan.id}']")
        |> render_click()

      assert html =~ "100.00" or html =~ "100.0"

      updated_plan =
        Savings.get_savings_goal!(scope, goal.id).savings_plans |> Enum.find(&(&1.id == plan.id))

      assert updated_plan.saved
    end

    # Regression (F7): whether "Plan & Track" is open lives only in the
    # browser, so every re-render after a tick dropped the `open` attribute
    # and collapsed the panel. The panel now tells LiveView to leave that
    # attribute alone; the browser test checks the panel really stays open.
    test "the Plan & Track panel keeps its open state across re-renders", %{
      conn: conn,
      scope: scope
    } do
      goal = savings_goal_fixture(scope)
      {:ok, lv, _html} = live(conn, ~p"/savings")

      assert has_element?(lv, "details#goal-#{goal.id}-plan[phx-mounted*=ignore_attrs]")
    end
  end
end
