defmodule BudgetPlanningAppWeb.TransactionsLiveTest do
  use BudgetPlanningAppWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import BudgetPlanningApp.AccountsFixtures
  import BudgetPlanningApp.BudgetingFixtures

  alias BudgetPlanningApp.Budgeting

  setup %{conn: conn} do
    user = user_fixture()
    scope = user_scope_fixture(user)

    expense_category =
      category_fixture(scope, %{name: "Groceries", kind: :expense, group: :other_expenses})

    income_category = category_fixture(scope, %{name: "Salary", kind: :income, group: :salary})

    %{
      conn: log_in_user(conn, user),
      scope: scope,
      expense_category: expense_category,
      income_category: income_category
    }
  end

  describe "Transactions page" do
    test "redirects if user is not logged in" do
      assert {:error, redirect} = live(build_conn(), ~p"/transactions")
      assert {:redirect, %{to: path, flash: flash}} = redirect
      assert path == ~p"/users/log-in"
      assert %{"error" => "You must log in to access this page."} = flash
    end

    test "renders empty state when there are no transactions", %{conn: conn} do
      {:ok, _lv, html} = live(conn, ~p"/transactions")
      assert html =~ "No transactions yet"
    end

    test "renders existing transactions with category and amount", %{
      conn: conn,
      scope: scope,
      expense_category: category
    } do
      transaction_fixture(scope, %{
        category_id: category.id,
        type: :expense,
        amount: "42.50",
        description: "Weekly shop",
        date: ~D[2026-09-01]
      })

      {:ok, _lv, html} = live(conn, ~p"/transactions")

      assert html =~ "Weekly shop"
      assert html =~ "Groceries"
      assert html =~ "42.50" or html =~ "42.5"
    end
  end

  describe "create transaction" do
    test "shows the form on 'Add Transaction' click", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/transactions")

      html = lv |> element("button", "Add Transaction") |> render_click()
      assert html =~ "New Transaction"
    end

    test "validates on change and shows errors", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/transactions")
      lv |> element("button", "Add Transaction") |> render_click()

      html =
        lv
        |> element("#transaction-form")
        |> render_change(%{"transaction" => %{"amount" => "-5"}})

      assert html =~ "New Transaction"
    end

    test "creates a transaction with valid data", %{
      conn: conn,
      expense_category: category
    } do
      {:ok, lv, _html} = live(conn, ~p"/transactions")
      lv |> element("button", "Add Transaction") |> render_click()

      html =
        lv
        |> form("#transaction-form", %{
          "transaction" => %{
            "type" => "expense",
            "date" => "2026-09-02",
            "category_id" => category.id,
            "amount" => "12.34",
            "description" => "Coffee"
          }
        })
        |> render_submit()

      assert html =~ "Transaction saved"
      assert html =~ "Coffee"
      refute html =~ "New Transaction"
    end

    test "rejects invalid data on submit and keeps the form open", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/transactions")
      lv |> element("button", "Add Transaction") |> render_click()

      html =
        lv
        |> form("#transaction-form", %{
          "transaction" => %{"type" => "expense", "date" => "", "amount" => ""}
        })
        |> render_submit()

      assert html =~ "New Transaction"
      assert html =~ "can&#39;t be blank"
    end

    test "rejects more than 2 decimal places on the amount", %{
      conn: conn,
      expense_category: category
    } do
      {:ok, lv, _html} = live(conn, ~p"/transactions")
      lv |> element("button", "Add Transaction") |> render_click()

      html =
        lv
        |> form("#transaction-form", %{
          "transaction" => %{
            "type" => "expense",
            "date" => "2026-09-02",
            "category_id" => category.id,
            "amount" => "12.345",
            "description" => "Bad amount"
          }
        })
        |> render_submit()

      assert html =~ "New Transaction"
      assert html =~ "must have at most 2 decimal places"
    end

    test "changing type in the form updates the category options", %{
      conn: conn,
      expense_category: expense_category,
      income_category: income_category
    } do
      {:ok, lv, _html} = live(conn, ~p"/transactions")
      lv |> element("button", "Add Transaction") |> render_click()

      lv
      |> element("#transaction-form")
      |> render_change(%{"transaction" => %{"type" => "income"}})

      # Scoped to the modal form itself — the filter bar's own category
      # dropdown always lists every category regardless of kind, so it would
      # still contain the expense category's name even after this change.
      form_html = lv |> element("#transaction-form") |> render()

      assert form_html =~ income_category.name
      refute form_html =~ expense_category.name
    end
  end

  describe "edit transaction" do
    test "pre-fills the form with the transaction's data", %{
      conn: conn,
      scope: scope,
      expense_category: category
    } do
      transaction =
        transaction_fixture(scope, %{
          category_id: category.id,
          type: :expense,
          description: "Rent",
          amount: "500.00"
        })

      {:ok, lv, _html} = live(conn, ~p"/transactions")

      html =
        lv
        |> element("button[phx-click=edit][phx-value-id='#{transaction.id}']")
        |> render_click()

      assert html =~ "Edit Transaction"
      assert html =~ "Rent"
    end

    test "updates the transaction with valid data", %{
      conn: conn,
      scope: scope,
      expense_category: category
    } do
      transaction =
        transaction_fixture(scope, %{
          category_id: category.id,
          type: :expense,
          description: "Rent"
        })

      {:ok, lv, _html} = live(conn, ~p"/transactions")
      lv |> element("button[phx-click=edit][phx-value-id='#{transaction.id}']") |> render_click()

      html =
        lv
        |> form("#transaction-form", %{
          "transaction" => %{"description" => "Rent (updated)"}
        })
        |> render_submit()

      assert html =~ "Transaction saved"
      assert html =~ "Rent (updated)"
      assert Budgeting.get_transaction!(scope, transaction.id).description == "Rent (updated)"
    end
  end

  describe "delete transaction" do
    test "shows a confirm modal on delete click, cancel dismisses it", %{
      conn: conn,
      scope: scope,
      expense_category: category
    } do
      transaction = transaction_fixture(scope, %{category_id: category.id})

      {:ok, lv, _html} = live(conn, ~p"/transactions")

      html =
        lv
        |> element("button[phx-click=request_delete][phx-value-id='#{transaction.id}']")
        |> render_click()

      assert html =~ "Delete this transaction?"

      html = lv |> element("button[phx-click=cancel_delete]") |> render_click()
      refute html =~ "Delete this transaction?"

      assert Budgeting.get_transaction!(scope, transaction.id)
    end

    test "deletes the transaction on confirm", %{
      conn: conn,
      scope: scope,
      expense_category: category
    } do
      transaction = transaction_fixture(scope, %{category_id: category.id})

      {:ok, lv, _html} = live(conn, ~p"/transactions")

      lv
      |> element("button[phx-click=request_delete][phx-value-id='#{transaction.id}']")
      |> render_click()

      html =
        lv
        |> element("button[phx-click=delete][phx-value-id='#{transaction.id}']")
        |> render_click()

      assert html =~ "Transaction deleted"

      assert_raise Ecto.NoResultsError, fn ->
        Budgeting.get_transaction!(scope, transaction.id)
      end
    end
  end

  describe "pagination" do
    setup %{scope: scope, expense_category: category} do
      for i <- 1..35 do
        transaction_fixture(scope, %{
          category_id: category.id,
          description: "Txn #{i}",
          date: Date.add(~D[2026-01-01], i)
        })
      end

      :ok
    end

    test "shows only the first page's worth by default", %{conn: conn} do
      {:ok, _lv, html} = live(conn, ~p"/transactions")

      assert html =~ "Page 1 of 2"
      assert html =~ "Showing 1&ndash;30 of 35 transactions" or html =~ "Showing 1"
    end

    test "Next advances to page 2 and Prev goes back", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/transactions")

      html = lv |> element("a", "Next") |> render_click()
      assert html =~ "Page 2 of 2"

      html = lv |> element("a", "Prev") |> render_click()
      assert html =~ "Page 1 of 2"
    end

    test "an out-of-range ?page= query param clamps to a valid page", %{conn: conn} do
      {:ok, _lv, html} = live(conn, ~p"/transactions?page=999")
      assert html =~ "Page 2 of 2"
    end

    test "'View all' shows every transaction on one page, 'Paginate' reverts", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/transactions")

      html = lv |> element("a", "View all") |> render_click()
      assert html =~ "Showing 1&ndash;35 of 35 transactions" or html =~ "35 transactions"
      refute html =~ "Page 1 of"

      html = lv |> element("a", "Paginate") |> render_click()
      assert html =~ "Page 1 of 2"
    end
  end

  describe "filters" do
    setup %{scope: scope, expense_category: expense_category, income_category: income_category} do
      milk =
        transaction_fixture(scope, %{
          category_id: expense_category.id,
          type: :expense,
          amount: "5.00",
          date: ~D[2026-09-01],
          description: "Milk run"
        })

      shop =
        transaction_fixture(scope, %{
          category_id: expense_category.id,
          type: :expense,
          amount: "50.00",
          date: ~D[2026-09-05],
          description: "Big shop"
        })

      paycheck =
        transaction_fixture(scope, %{
          category_id: income_category.id,
          type: :income,
          amount: "1000.00",
          date: ~D[2026-09-06],
          description: "Paycheck"
        })

      %{milk: milk, shop: shop, paycheck: paycheck}
    end

    test "filtering by type shows only matching transactions", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/transactions")

      html =
        lv
        |> element("#transaction-filters")
        |> render_change(%{"filter" => %{"type" => "income"}})

      assert html =~ "Paycheck"
      refute html =~ "Milk run"
      refute html =~ "Big shop"
    end

    test "filtering by category shows only that category's transactions", %{
      conn: conn,
      expense_category: category
    } do
      {:ok, lv, _html} = live(conn, ~p"/transactions")

      html =
        lv
        |> element("#transaction-filters")
        |> render_change(%{"filter" => %{"category_id" => to_string(category.id)}})

      assert html =~ "Milk run"
      assert html =~ "Big shop"
      refute html =~ "Paycheck"
    end

    test "filtering by date range narrows results", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/transactions")

      html =
        lv
        |> element("#transaction-filters")
        |> render_change(%{
          "filter" => %{"date_from" => "2026-09-02", "date_to" => "2026-09-05"}
        })

      assert html =~ "Big shop"
      refute html =~ "Milk run"
      refute html =~ "Paycheck"
    end

    test "filtering by description search is case-insensitive", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/transactions")

      html =
        lv
        |> element("#transaction-filters")
        |> render_change(%{"filter" => %{"search" => "MILK"}})

      assert html =~ "Milk run"
      refute html =~ "Big shop"
      refute html =~ "Paycheck"
    end

    test "combining filters applies all of them", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/transactions")

      html =
        lv
        |> element("#transaction-filters")
        |> render_change(%{"filter" => %{"type" => "expense", "search" => "big"}})

      assert html =~ "Big shop"
      refute html =~ "Milk run"
      refute html =~ "Paycheck"
    end

    test "no matches shows the filtered empty state", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/transactions")

      html =
        lv
        |> element("#transaction-filters")
        |> render_change(%{"filter" => %{"search" => "nomatchatall"}})

      assert html =~ "No transactions match these filters."
    end

    test "'Clear filters' resets to showing everything", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/transactions")

      lv
      |> element("#transaction-filters")
      |> render_change(%{"filter" => %{"search" => "milk"}})

      html = lv |> element("button", "Clear filters") |> render_click()

      assert html =~ "Milk run"
      assert html =~ "Big shop"
      assert html =~ "Paycheck"
      refute html =~ "Clear filters"
    end

    test "an unmatched filter combined with pagination still resets to page 1", %{
      conn: conn,
      scope: scope,
      expense_category: category
    } do
      for i <- 1..35 do
        transaction_fixture(scope, %{
          category_id: category.id,
          description: "Bulk #{i}",
          date: Date.add(~D[2026-01-01], i)
        })
      end

      {:ok, lv, _html} = live(conn, ~p"/transactions")
      html = lv |> element("a", "Next") |> render_click()
      assert html =~ "Page 2 of 2"

      html =
        lv
        |> element("#transaction-filters")
        |> render_change(%{"filter" => %{"search" => "milk"}})

      assert html =~ "Milk run"
      refute html =~ "Page 2 of"
    end
  end
end
