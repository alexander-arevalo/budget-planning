defmodule BudgetPlanningApp.BudgetingTest do
  use BudgetPlanningApp.DataCase

  alias BudgetPlanningApp.Budgeting

  describe "categories" do
    alias BudgetPlanningApp.Budgeting.Category

    import BudgetPlanningApp.AccountsFixtures, only: [user_scope_fixture: 0]
    import BudgetPlanningApp.BudgetingFixtures

    @invalid_attrs %{name: nil, group: nil, kind: nil, default_budget: nil}

    test "list_categories/1 returns all scoped categories" do
      scope = user_scope_fixture()
      other_scope = user_scope_fixture()
      category = category_fixture(scope)
      other_category = category_fixture(other_scope)
      assert Budgeting.list_categories(scope) == [category]
      assert Budgeting.list_categories(other_scope) == [other_category]
    end

    test "get_category!/2 returns the category with given id" do
      scope = user_scope_fixture()
      category = category_fixture(scope)
      other_scope = user_scope_fixture()
      assert Budgeting.get_category!(scope, category.id) == category

      assert_raise Ecto.NoResultsError, fn ->
        Budgeting.get_category!(other_scope, category.id)
      end
    end

    test "create_category/2 with valid data creates a category" do
      valid_attrs = %{name: "some name", group: :salary, kind: :income, default_budget: "120.5"}
      scope = user_scope_fixture()

      assert {:ok, %Category{} = category} = Budgeting.create_category(scope, valid_attrs)
      assert category.name == "some name"
      assert category.group == :salary
      assert category.kind == :income
      assert category.default_budget == Decimal.new("120.5")
      assert category.user_id == scope.user.id
    end

    test "create_category/2 with invalid data returns error changeset" do
      scope = user_scope_fixture()
      assert {:error, %Ecto.Changeset{}} = Budgeting.create_category(scope, @invalid_attrs)
    end

    test "update_category/3 with valid data updates the category" do
      scope = user_scope_fixture()
      category = category_fixture(scope)

      update_attrs = %{
        name: "some updated name",
        group: :bills,
        kind: :expense,
        default_budget: "456.7"
      }

      assert {:ok, %Category{} = category} =
               Budgeting.update_category(scope, category, update_attrs)

      assert category.name == "some updated name"
      assert category.group == :bills
      assert category.kind == :expense
      assert category.default_budget == Decimal.new("456.7")
    end

    test "update_category/3 with invalid scope raises" do
      scope = user_scope_fixture()
      other_scope = user_scope_fixture()
      category = category_fixture(scope)

      assert_raise MatchError, fn ->
        Budgeting.update_category(other_scope, category, %{})
      end
    end

    test "update_category/3 with invalid data returns error changeset" do
      scope = user_scope_fixture()
      category = category_fixture(scope)

      assert {:error, %Ecto.Changeset{}} =
               Budgeting.update_category(scope, category, @invalid_attrs)

      assert category == Budgeting.get_category!(scope, category.id)
    end

    # W1: a negative budget can never be "over budget", so the dashboard's
    # over-budget flag silently stopped working for that category.
    test "create_category/2 rejects a negative default budget" do
      scope = user_scope_fixture()
      attrs = %{name: "Probe", kind: :expense, group: :bills, default_budget: "-250"}

      assert {:error, changeset} = Budgeting.create_category(scope, attrs)
      assert "must be greater than or equal to 0" in errors_on(changeset).default_budget
      assert Budgeting.list_categories(scope) == []
    end

    test "update_category/3 rejects a negative or sub-cent default budget, accepts zero" do
      scope = user_scope_fixture()
      category = category_fixture(scope)

      assert {:error, changeset} =
               Budgeting.update_category(scope, category, %{default_budget: "-0.01"})

      assert "must be greater than or equal to 0" in errors_on(changeset).default_budget

      assert {:error, changeset} =
               Budgeting.update_category(scope, category, %{default_budget: "10.999"})

      assert "must have at most 2 decimal places" in errors_on(changeset).default_budget

      assert {:ok, %Category{default_budget: zero}} =
               Budgeting.update_category(scope, category, %{default_budget: "0"})

      assert Decimal.eq?(zero, 0)
    end

    # F2: flipping the type of a category that already has transactions left
    # those transactions on the wrong side of the dashboard.
    test "update_category/3 refuses changing the type of a category that has transactions" do
      scope = user_scope_fixture()
      category = category_fixture(scope, %{name: "Electricity", kind: :expense, group: :bills})
      transaction_fixture(scope, %{type: :expense, category_id: category.id})

      assert {:error, changeset} =
               Budgeting.update_category(scope, category, %{kind: :income, group: :salary})

      assert "can't be changed while the category has transactions" in errors_on(changeset).kind
      assert Budgeting.get_category!(scope, category.id).kind == :expense
    end

    test "change_category/3 flags that type change while the form is being edited" do
      scope = user_scope_fixture()
      category = category_fixture(scope, %{kind: :expense, group: :bills})
      transaction_fixture(scope, %{type: :expense, category_id: category.id})

      changeset = Budgeting.change_category(scope, category, %{kind: :income, group: :salary})
      assert "can't be changed while the category has transactions" in errors_on(changeset).kind
    end

    test "update_category/3 still renames, regroups and re-budgets a category that has transactions" do
      scope = user_scope_fixture()
      category = category_fixture(scope, %{kind: :expense, group: :bills})
      transaction_fixture(scope, %{type: :expense, category_id: category.id})

      assert {:ok, %Category{name: "Power", group: :debt, kind: :expense}} =
               Budgeting.update_category(scope, category, %{
                 name: "Power",
                 group: :debt,
                 default_budget: "10"
               })
    end

    test "delete_category/2 deletes the category" do
      scope = user_scope_fixture()
      category = category_fixture(scope)
      assert {:ok, %Category{}} = Budgeting.delete_category(scope, category)
      assert_raise Ecto.NoResultsError, fn -> Budgeting.get_category!(scope, category.id) end
    end

    test "delete_category/2 with invalid scope raises" do
      scope = user_scope_fixture()
      other_scope = user_scope_fixture()
      category = category_fixture(scope)
      assert_raise MatchError, fn -> Budgeting.delete_category(other_scope, category) end
    end

    test "change_category/2 returns a category changeset" do
      scope = user_scope_fixture()
      category = category_fixture(scope)
      assert %Ecto.Changeset{} = Budgeting.change_category(scope, category)
    end
  end

  describe "transactions" do
    alias BudgetPlanningApp.Budgeting.Transaction

    import BudgetPlanningApp.AccountsFixtures, only: [user_scope_fixture: 0]
    import BudgetPlanningApp.BudgetingFixtures

    @invalid_attrs %{type: nil, date: nil, description: nil, amount: nil}

    test "list_transactions/1 returns all scoped transactions" do
      scope = user_scope_fixture()
      other_scope = user_scope_fixture()
      transaction = transaction_fixture(scope)
      other_transaction = transaction_fixture(other_scope)
      assert Budgeting.list_transactions(scope) == [transaction]
      assert Budgeting.list_transactions(other_scope) == [other_transaction]
    end

    test "get_transaction!/2 returns the transaction with given id" do
      scope = user_scope_fixture()
      transaction = transaction_fixture(scope)
      other_scope = user_scope_fixture()
      assert Budgeting.get_transaction!(scope, transaction.id) == transaction

      assert_raise Ecto.NoResultsError, fn ->
        Budgeting.get_transaction!(other_scope, transaction.id)
      end
    end

    test "create_transaction/2 with valid data creates a transaction" do
      scope = user_scope_fixture()
      category = category_fixture(scope, %{kind: :income, group: :salary})

      valid_attrs = %{
        type: :income,
        date: ~D[2026-08-29],
        description: "some description",
        amount: "120.5",
        category_id: category.id
      }

      assert {:ok, %Transaction{} = transaction} =
               Budgeting.create_transaction(scope, valid_attrs)

      assert transaction.type == :income
      assert transaction.date == ~D[2026-08-29]
      assert transaction.description == "some description"
      assert transaction.amount == Decimal.new("120.5")
      assert transaction.user_id == scope.user.id
    end

    test "create_transaction/2 with invalid data returns error changeset" do
      scope = user_scope_fixture()
      assert {:error, %Ecto.Changeset{}} = Budgeting.create_transaction(scope, @invalid_attrs)
    end

    test "create_transaction/2 refuses another account's category" do
      scope = user_scope_fixture()
      other_scope = user_scope_fixture()
      foreign = category_fixture(other_scope, %{kind: :expense, group: :bills})

      attrs = %{
        type: :expense,
        date: ~D[2026-08-29],
        amount: "1",
        category_id: foreign.id
      }

      assert {:error, changeset} = Budgeting.create_transaction(scope, attrs)
      assert %{category_id: ["is invalid"]} = errors_on(changeset)
      assert Budgeting.list_transactions(scope) == []
      # nothing points at the other account's category, so its owner can still delete it
      refute Budgeting.category_in_use?(other_scope, foreign)
    end

    test "update_transaction/3 refuses moving a transaction into another account's category" do
      scope = user_scope_fixture()
      other_scope = user_scope_fixture()
      transaction = transaction_fixture(scope)
      foreign = category_fixture(other_scope)

      assert {:error, changeset} =
               Budgeting.update_transaction(scope, transaction, %{category_id: foreign.id})

      assert %{category_id: ["is invalid"]} = errors_on(changeset)
      assert Budgeting.get_transaction!(scope, transaction.id) == transaction
    end

    test "change_transaction/3 flags another account's category while the form is edited" do
      scope = user_scope_fixture()
      foreign = category_fixture(user_scope_fixture())

      changeset =
        Budgeting.change_transaction(scope, %Transaction{user_id: scope.user.id}, %{
          category_id: foreign.id
        })

      assert "is invalid" in errors_on(changeset).category_id
    end

    # F2 (same defect, transaction side): a transaction's type has to match
    # its category's kind, or the dashboard's type totals and its
    # per-category tables stop adding up.
    test "create_transaction/2 refuses a category of the other type" do
      scope = user_scope_fixture()
      salary = category_fixture(scope, %{kind: :income, group: :salary})
      attrs = %{type: :expense, date: ~D[2026-08-29], amount: "1", category_id: salary.id}

      assert {:error, changeset} = Budgeting.create_transaction(scope, attrs)
      assert "doesn't match the transaction type" in errors_on(changeset).category_id
      assert Budgeting.list_transactions(scope) == []
    end

    test "update_transaction/3 refuses switching the type while keeping a category of the old type" do
      scope = user_scope_fixture()
      transaction = transaction_fixture(scope, %{type: :income})

      assert {:error, changeset} =
               Budgeting.update_transaction(scope, transaction, %{type: :expense})

      assert "doesn't match the transaction type" in errors_on(changeset).category_id
      assert Budgeting.get_transaction!(scope, transaction.id) == transaction
    end

    test "update_transaction/3 with valid data updates the transaction" do
      scope = user_scope_fixture()
      transaction = transaction_fixture(scope)
      expense_category = category_fixture(scope, %{kind: :expense, group: :bills})

      update_attrs = %{
        type: :expense,
        category_id: expense_category.id,
        date: ~D[2026-08-30],
        description: "some updated description",
        amount: "456.7"
      }

      assert {:ok, %Transaction{} = transaction} =
               Budgeting.update_transaction(scope, transaction, update_attrs)

      assert transaction.type == :expense
      assert transaction.date == ~D[2026-08-30]
      assert transaction.description == "some updated description"
      assert transaction.amount == Decimal.new("456.7")
    end

    test "update_transaction/3 with invalid scope raises" do
      scope = user_scope_fixture()
      other_scope = user_scope_fixture()
      transaction = transaction_fixture(scope)

      assert_raise MatchError, fn ->
        Budgeting.update_transaction(other_scope, transaction, %{})
      end
    end

    test "update_transaction/3 with invalid data returns error changeset" do
      scope = user_scope_fixture()
      transaction = transaction_fixture(scope)

      assert {:error, %Ecto.Changeset{}} =
               Budgeting.update_transaction(scope, transaction, @invalid_attrs)

      assert transaction == Budgeting.get_transaction!(scope, transaction.id)
    end

    test "delete_transaction/2 deletes the transaction" do
      scope = user_scope_fixture()
      transaction = transaction_fixture(scope)
      assert {:ok, %Transaction{}} = Budgeting.delete_transaction(scope, transaction)

      assert_raise Ecto.NoResultsError, fn ->
        Budgeting.get_transaction!(scope, transaction.id)
      end
    end

    test "delete_transaction/2 with invalid scope raises" do
      scope = user_scope_fixture()
      other_scope = user_scope_fixture()
      transaction = transaction_fixture(scope)
      assert_raise MatchError, fn -> Budgeting.delete_transaction(other_scope, transaction) end
    end

    test "change_transaction/2 returns a transaction changeset" do
      scope = user_scope_fixture()
      transaction = transaction_fixture(scope)
      assert %Ecto.Changeset{} = Budgeting.change_transaction(scope, transaction)
    end
  end
end
