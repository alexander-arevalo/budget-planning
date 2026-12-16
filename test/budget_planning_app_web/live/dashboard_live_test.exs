defmodule BudgetPlanningAppWeb.DashboardLiveTest do
  use BudgetPlanningAppWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import BudgetPlanningApp.AccountsFixtures
  import BudgetPlanningApp.BudgetingFixtures

  alias BudgetPlanningApp.Accounts.User

  setup %{conn: conn} do
    user = user_fixture()
    scope = user_scope_fixture(user)

    expense_category =
      category_fixture(scope, %{name: "Groceries", kind: :expense, group: :other_expenses})

    income_category = category_fixture(scope, %{name: "Salary", kind: :income, group: :salary})

    %{
      conn: log_in_user(conn, user),
      user: user,
      scope: scope,
      expense_category: expense_category,
      income_category: income_category
    }
  end

  describe "Dashboard page" do
    test "redirects if user is not logged in" do
      assert {:error, redirect} = live(build_conn(), ~p"/dashboard")
      assert {:redirect, %{to: path, flash: flash}} = redirect
      assert path == ~p"/users/log-in"
      assert %{"error" => "You must log in to access this page."} = flash
    end

    test "renders the current month's name and year, with zeroed totals when empty", %{
      conn: conn,
      user: user
    } do
      today = User.local_today(user)
      month_name = Calendar.strftime(today, "%B")

      {:ok, _lv, html} = live(conn, ~p"/dashboard")

      assert html =~ month_name
      assert html =~ to_string(today.year)
      assert html =~ "No categories yet"
    end

    test "shows income/expense/balance totals for the month's transactions", %{
      conn: conn,
      user: user,
      scope: scope,
      expense_category: expense_category,
      income_category: income_category
    } do
      today = User.local_today(user)

      transaction_fixture(scope, %{
        type: :income,
        category_id: income_category.id,
        amount: "1000.00",
        date: today
      })

      transaction_fixture(scope, %{
        type: :expense,
        category_id: expense_category.id,
        amount: "400.00",
        date: today
      })

      {:ok, _lv, html} = live(conn, ~p"/dashboard")

      assert html =~ "1,000.00" or html =~ "1000.00" or html =~ "1000.0"
      assert html =~ "400.00" or html =~ "400.0"
    end

    test "a transaction outside the displayed month is not counted", %{
      conn: conn,
      user: user,
      scope: scope,
      expense_category: category
    } do
      today = User.local_today(user)
      last_month = Date.shift(today, month: -1)

      transaction_fixture(scope, %{
        type: :expense,
        category_id: category.id,
        amount: "999.00",
        date: last_month
      })

      {:ok, _lv, html} = live(conn, ~p"/dashboard")
      refute html =~ "999.00"
    end
  end

  describe "month navigation" do
    test "'Previous month' and 'Next month' change the displayed month", %{
      conn: conn,
      user: user
    } do
      today = User.local_today(user)
      {:ok, lv, _html} = live(conn, ~p"/dashboard")

      prev = Date.shift(today, month: -1)
      html = lv |> element("button[aria-label='Previous month']") |> render_click()
      assert html =~ Calendar.strftime(prev, "%B")
      assert html =~ to_string(prev.year)

      html = lv |> element("button[aria-label='Next month']") |> render_click()
      assert html =~ Calendar.strftime(today, "%B")
      assert html =~ to_string(today.year)
    end

    test "navigating months clears any active calendar selection", %{
      conn: conn,
      user: user,
      scope: scope,
      expense_category: category
    } do
      today = User.local_today(user)

      transaction_fixture(scope, %{
        type: :expense,
        category_id: category.id,
        amount: "10.00",
        date: today
      })

      {:ok, lv, _html} = live(conn, ~p"/dashboard")

      html =
        lv
        |> element("button[phx-click=select_date][phx-value-day='#{today.day}']")
        |> render_click()

      assert html =~ "Clear"

      html = lv |> element("button[aria-label='Next month']") |> render_click()
      refute html =~ "Showing totals for"
    end

    # Regression: months starting on a Sunday used to render two days late
    # (1..0 is a descending range in Elixir, so "no lead blanks" became two).
    # 14 consecutive months always include at least one Sunday start.
    test "day 1 sits under its real weekday every month, including Sunday starts", %{
      conn: conn,
      user: user
    } do
      first = user |> User.local_today() |> Date.beginning_of_month()
      months = Enum.map(0..13, &Date.shift(first, month: &1))
      assert Enum.any?(months, &(Date.day_of_week(&1) == 7))

      {:ok, lv, html} = live(conn, ~p"/dashboard")

      Enum.reduce(months, html, fn month, html ->
        assert calendar_column_of_day_one(html) == Date.day_of_week(month, :sunday) - 1,
               "#{Calendar.strftime(month, "%B %Y")}: day 1 is under the wrong weekday"

        lv |> element("button[aria-label='Next month']") |> render_click()
      end)
    end
  end

  # 0 = Sun .. 6 = Sat: which column of #calendar-grid holds day 1 (the first
  # 7 children are the weekday headers).
  defp calendar_column_of_day_one(html) do
    html
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#calendar-grid > div")
    |> Enum.drop(7)
    |> Enum.find_index(&(Enum.count(LazyHTML.query(&1, "button[phx-value-day='1']")) == 1))
  end

  describe "calendar selection" do
    test "clicking a day shows that day's transactions and scopes the totals", %{
      conn: conn,
      user: user,
      scope: scope,
      expense_category: category
    } do
      today = User.local_today(user)

      transaction_fixture(scope, %{
        type: :expense,
        category_id: category.id,
        amount: "25.00",
        description: "Todays coffee",
        date: today
      })

      other_day = if today.day == 1, do: Date.add(today, 1), else: Date.add(today, -1)

      transaction_fixture(scope, %{
        type: :expense,
        category_id: category.id,
        amount: "999.00",
        description: "Different day",
        date: other_day
      })

      {:ok, lv, _html} = live(conn, ~p"/dashboard")

      html =
        lv
        |> element("button[phx-click=select_date][phx-value-day='#{today.day}']")
        |> render_click()

      assert html =~ "Todays coffee"
      refute html =~ "Different day"
    end

    test "clicking the same selected day again clears the selection", %{
      conn: conn,
      user: user
    } do
      today = User.local_today(user)
      {:ok, lv, _html} = live(conn, ~p"/dashboard")

      lv
      |> element("button[phx-click=select_date][phx-value-day='#{today.day}']")
      |> render_click()

      html =
        lv
        |> element("button[phx-click=select_date][phx-value-day='#{today.day}']")
        |> render_click()

      refute html =~ "Showing totals for"
    end

    test "clicking a second day completes a range and scopes totals to it", %{
      conn: conn,
      user: user,
      scope: scope,
      expense_category: category
    } do
      today = User.local_today(user)
      {:ok, first_of_month} = Date.new(today.year, today.month, 1)
      day_in_range = Date.add(first_of_month, 2)
      day_outside_range = Date.add(first_of_month, 10)

      transaction_fixture(scope, %{
        type: :expense,
        category_id: category.id,
        amount: "15.00",
        description: "In range",
        date: day_in_range
      })

      transaction_fixture(scope, %{
        type: :expense,
        category_id: category.id,
        amount: "888.00",
        description: "Outside range",
        date: day_outside_range
      })

      {:ok, lv, _html} = live(conn, ~p"/dashboard")

      lv
      |> element("button[phx-click=select_date][phx-value-day='#{first_of_month.day}']")
      |> render_click()

      html =
        lv
        |> element("button[phx-click=select_date][phx-value-day='#{day_in_range.day}']")
        |> render_click()

      assert html =~ "In range"
      refute html =~ "Outside range"
    end

    test "'Clear' removes the selection and shows the whole month again", %{
      conn: conn,
      user: user,
      scope: scope,
      expense_category: category
    } do
      today = User.local_today(user)

      transaction_fixture(scope, %{
        type: :expense,
        category_id: category.id,
        amount: "10.00",
        date: today
      })

      {:ok, lv, _html} = live(conn, ~p"/dashboard")

      lv
      |> element("button[phx-click=select_date][phx-value-day='#{today.day}']")
      |> render_click()

      html = lv |> element("button[phx-click=clear_selection]") |> render_click()
      refute html =~ "Showing totals for"
    end
  end

  describe "over-budget signal" do
    test "flags a category whose actual spend exceeds its budget", %{
      conn: conn,
      user: user,
      scope: scope
    } do
      today = User.local_today(user)

      category =
        category_fixture(scope, %{
          name: "Tight Budget",
          kind: :expense,
          group: :bills,
          default_budget: "50.00"
        })

      transaction_fixture(scope, %{
        type: :expense,
        category_id: category.id,
        amount: "75.00",
        date: today
      })

      {:ok, _lv, html} = live(conn, ~p"/dashboard")

      assert html =~ "Tight Budget"
      assert html =~ "text-error"
    end

    test "does not flag a category with no budget set even if it has spend", %{
      conn: conn,
      user: user,
      scope: scope
    } do
      today = User.local_today(user)

      category =
        category_fixture(scope, %{
          name: "No Budget",
          kind: :expense,
          group: :bills,
          default_budget: "0"
        })

      transaction_fixture(scope, %{
        type: :expense,
        category_id: category.id,
        amount: "75.00",
        date: today
      })

      {:ok, _lv, html} = live(conn, ~p"/dashboard")

      refute html =~ "text-error"
    end
  end
end
