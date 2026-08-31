defmodule BudgetPlanningApp.Budgeting do
  @moduledoc """
  The Budgeting context.
  """

  import Ecto.Query, warn: false
  alias BudgetPlanningApp.Repo

  alias BudgetPlanningApp.Budgeting.Category
  alias BudgetPlanningApp.Accounts.Scope

  @doc """
  Subscribes to scoped notifications about any category changes.

  The broadcasted messages match the pattern:

    * {:created, %Category{}}
    * {:updated, %Category{}}
    * {:deleted, %Category{}}

  """
  def subscribe_categories(%Scope{} = scope) do
    key = scope.user.id

    Phoenix.PubSub.subscribe(BudgetPlanningApp.PubSub, "user:#{key}:categories")
  end

  defp broadcast_category(%Scope{} = scope, message) do
    key = scope.user.id

    Phoenix.PubSub.broadcast(BudgetPlanningApp.PubSub, "user:#{key}:categories", message)
  end

  @doc """
  Returns the list of categories.

  ## Examples

      iex> list_categories(scope)
      [%Category{}, ...]

  """
  def list_categories(%Scope{} = scope) do
    Repo.all_by(Category, user_id: scope.user.id)
  end

  @doc """
  Gets a single category.

  Raises `Ecto.NoResultsError` if the Category does not exist.

  ## Examples

      iex> get_category!(scope, 123)
      %Category{}

      iex> get_category!(scope, 456)
      ** (Ecto.NoResultsError)

  """
  def get_category!(%Scope{} = scope, id) do
    Repo.get_by!(Category, id: id, user_id: scope.user.id)
  end

  @doc """
  Creates a category.

  ## Examples

      iex> create_category(scope, %{field: value})
      {:ok, %Category{}}

      iex> create_category(scope, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def create_category(%Scope{} = scope, attrs) do
    with {:ok, category = %Category{}} <-
           %Category{}
           |> Category.changeset(attrs, scope)
           |> Repo.insert() do
      broadcast_category(scope, {:created, category})
      {:ok, category}
    end
  end

  @doc """
  Updates a category.

  ## Examples

      iex> update_category(scope, category, %{field: new_value})
      {:ok, %Category{}}

      iex> update_category(scope, category, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_category(%Scope{} = scope, %Category{} = category, attrs) do
    true = category.user_id == scope.user.id

    with {:ok, category = %Category{}} <-
           category
           |> Category.changeset(attrs, scope)
           |> Repo.update() do
      broadcast_category(scope, {:updated, category})
      {:ok, category}
    end
  end

  @doc """
  Deletes a category.

  ## Examples

      iex> delete_category(scope, category)
      {:ok, %Category{}}

      iex> delete_category(scope, category)
      {:error, %Ecto.Changeset{}}

  """
  def delete_category(%Scope{} = scope, %Category{} = category) do
    true = category.user_id == scope.user.id

    with {:ok, category = %Category{}} <-
           Repo.delete(category) do
      broadcast_category(scope, {:deleted, category})
      {:ok, category}
    end
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking category changes.

  ## Examples

      iex> change_category(scope, category)
      %Ecto.Changeset{data: %Category{}}

  """
  def change_category(%Scope{} = scope, %Category{} = category, attrs \\ %{}) do
    true = category.user_id == scope.user.id

    Category.changeset(category, attrs, scope)
  end

  alias BudgetPlanningApp.Budgeting.Transaction

  @default_categories [
    {"Salary", :income, :salary},
    {"Other Income", :income, :other_income},
    {"Bills", :expense, :bills},
    {"Debt", :expense, :debt},
    {"Other Expenses", :expense, :other_expenses},
    {"Savings", :expense, :savings}
  ]

  @expense_groups [:bills, :debt, :other_expenses, :savings]

  @doc """
  Creates the default set of categories (Salary, Bills, Debt, Other Expenses,
  Savings, ...) for a newly registered user.
  """
  def seed_default_categories(%Scope{} = scope) do
    Enum.each(@default_categories, fn {name, kind, group} ->
      create_category(scope, %{name: name, kind: kind, group: group})
    end)
  end

  @doc """
  Returns all of a user's transactions, most-recent first, with their
  category preloaded. Used for the Transactions tab's full ledger view.
  """
  def list_transactions_for_all_time(%Scope{} = scope) do
    Transaction
    |> where([t], t.user_id == ^scope.user.id)
    |> order_by([t], desc: t.date, desc: t.id)
    |> preload(:category)
    |> Repo.all()
  end

  @doc """
  Returns the list of transactions for the given user, year, and month,
  ordered most-recent first, with their category preloaded.
  """
  def list_transactions_for_month(%Scope{} = scope, year, month) do
    {:ok, start_date} = Date.new(year, month, 1)
    end_date = Date.end_of_month(start_date)

    Transaction
    |> where([t], t.user_id == ^scope.user.id)
    |> where([t], t.date >= ^start_date and t.date <= ^end_date)
    |> order_by([t], desc: t.date, desc: t.id)
    |> preload(:category)
    |> Repo.all()
  end

  @doc """
  Returns a summary of income, expense, balance, and per-group/per-category
  breakdowns (budget vs actual) for the given user, year, and month.
  """
  def monthly_summary(%Scope{} = scope, year, month) do
    transactions = list_transactions_for_month(scope, year, month)
    categories = list_categories(scope)

    income_total =
      transactions |> Enum.filter(&(&1.type == :income)) |> sum_amounts()

    expense_total =
      transactions |> Enum.filter(&(&1.type == :expense)) |> sum_amounts()

    actual_by_category =
      transactions
      |> Enum.group_by(& &1.category_id, & &1.amount)
      |> Map.new(fn {category_id, amounts} ->
        {category_id, Enum.reduce(amounts, Decimal.new(0), &Decimal.add/2)}
      end)

    groups =
      Map.new(@expense_groups, fn group ->
        group_categories = Enum.filter(categories, &(&1.group == group))

        rows =
          Enum.map(group_categories, fn category ->
            actual = Map.get(actual_by_category, category.id, Decimal.new(0))

            %{
              category: category,
              budget: category.default_budget || Decimal.new(0),
              actual: actual
            }
          end)

        total_budget = Enum.reduce(rows, Decimal.new(0), &Decimal.add(&1.budget, &2))
        total_actual = Enum.reduce(rows, Decimal.new(0), &Decimal.add(&1.actual, &2))

        {group, %{rows: rows, total_budget: total_budget, total_actual: total_actual}}
      end)

    %{
      income_total: income_total,
      expense_total: expense_total,
      balance: Decimal.sub(income_total, expense_total),
      groups: groups
    }
  end

  defp sum_amounts(transactions) do
    Enum.reduce(transactions, Decimal.new(0), &Decimal.add(&1.amount, &2))
  end

  @doc """
  Subscribes to scoped notifications about any transaction changes.

  The broadcasted messages match the pattern:

    * {:created, %Transaction{}}
    * {:updated, %Transaction{}}
    * {:deleted, %Transaction{}}

  """
  def subscribe_transactions(%Scope{} = scope) do
    key = scope.user.id

    Phoenix.PubSub.subscribe(BudgetPlanningApp.PubSub, "user:#{key}:transactions")
  end

  defp broadcast_transaction(%Scope{} = scope, message) do
    key = scope.user.id

    Phoenix.PubSub.broadcast(BudgetPlanningApp.PubSub, "user:#{key}:transactions", message)
  end

  @doc """
  Returns the list of transactions.

  ## Examples

      iex> list_transactions(scope)
      [%Transaction{}, ...]

  """
  def list_transactions(%Scope{} = scope) do
    Repo.all_by(Transaction, user_id: scope.user.id)
  end

  @doc """
  Gets a single transaction.

  Raises `Ecto.NoResultsError` if the Transaction does not exist.

  ## Examples

      iex> get_transaction!(scope, 123)
      %Transaction{}

      iex> get_transaction!(scope, 456)
      ** (Ecto.NoResultsError)

  """
  def get_transaction!(%Scope{} = scope, id) do
    Repo.get_by!(Transaction, id: id, user_id: scope.user.id)
  end

  @doc """
  Creates a transaction.

  ## Examples

      iex> create_transaction(scope, %{field: value})
      {:ok, %Transaction{}}

      iex> create_transaction(scope, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def create_transaction(%Scope{} = scope, attrs) do
    with {:ok, transaction = %Transaction{}} <-
           %Transaction{}
           |> Transaction.changeset(attrs, scope)
           |> Repo.insert() do
      broadcast_transaction(scope, {:created, transaction})
      {:ok, transaction}
    end
  end

  @doc """
  Updates a transaction.

  ## Examples

      iex> update_transaction(scope, transaction, %{field: new_value})
      {:ok, %Transaction{}}

      iex> update_transaction(scope, transaction, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_transaction(%Scope{} = scope, %Transaction{} = transaction, attrs) do
    true = transaction.user_id == scope.user.id

    with {:ok, transaction = %Transaction{}} <-
           transaction
           |> Transaction.changeset(attrs, scope)
           |> Repo.update() do
      broadcast_transaction(scope, {:updated, transaction})
      {:ok, transaction}
    end
  end

  @doc """
  Deletes a transaction.

  ## Examples

      iex> delete_transaction(scope, transaction)
      {:ok, %Transaction{}}

      iex> delete_transaction(scope, transaction)
      {:error, %Ecto.Changeset{}}

  """
  def delete_transaction(%Scope{} = scope, %Transaction{} = transaction) do
    true = transaction.user_id == scope.user.id

    with {:ok, transaction = %Transaction{}} <-
           Repo.delete(transaction) do
      broadcast_transaction(scope, {:deleted, transaction})
      {:ok, transaction}
    end
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking transaction changes.

  ## Examples

      iex> change_transaction(scope, transaction)
      %Ecto.Changeset{data: %Transaction{}}

  """
  def change_transaction(%Scope{} = scope, %Transaction{} = transaction, attrs \\ %{}) do
    true = transaction.user_id == scope.user.id

    Transaction.changeset(transaction, attrs, scope)
  end
end
