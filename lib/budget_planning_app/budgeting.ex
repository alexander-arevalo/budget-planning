defmodule BudgetPlanningApp.Budgeting do
  @moduledoc """
  The Budgeting context.
  """

  import Ecto.Query, warn: false
  alias BudgetPlanningApp.Repo

  alias BudgetPlanningApp.Budgeting.Category
  alias BudgetPlanningApp.Budgeting.Transaction
  alias BudgetPlanningApp.Accounts.Scope

  # Broadcasts {:created | :updated | :deleted, %Category{}} on
  # "user:#{id}:categories". Nothing subscribes to this yet — no LiveView
  # calls Phoenix.PubSub.subscribe/2 for it, so today it's a no-op message
  # to an empty topic. Left in place (rather than removed as dead code)
  # because it's real, in-use infrastructure: a future multi-tab live-sync
  # feature would only need to add the subscribe + handle_info side.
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
           |> lock_kind_while_in_use(scope, category)
           |> Repo.update() do
      broadcast_category(scope, {:updated, category})
      {:ok, category}
    end
  end

  @doc """
  Deletes a category.

  Refuses with `{:error, :category_in_use}` while any transaction still
  references it — this is the last line of defense, not the primary UX (the
  Categories page checks `category_in_use?/2` up front to grey the button
  out), but a delete request racing a transaction created in another tab
  must not orphan that transaction's `category_id`.

  ## Examples

      iex> delete_category(scope, category)
      {:ok, %Category{}}

      iex> delete_category(scope, category_in_use)
      {:error, :category_in_use}

      iex> delete_category(scope, category)
      {:error, %Ecto.Changeset{}}

  """
  def delete_category(%Scope{} = scope, %Category{} = category) do
    true = category.user_id == scope.user.id

    if category_in_use?(scope, category) do
      {:error, :category_in_use}
    else
      with {:ok, category = %Category{}} <-
             Repo.delete(category) do
        broadcast_category(scope, {:deleted, category})
        {:ok, category}
      end
    end
  end

  @doc """
  Returns true if any transaction still references this category.
  """
  def category_in_use?(%Scope{} = scope, %Category{} = category) do
    true = category.user_id == scope.user.id

    Transaction
    |> where([t], t.category_id == ^category.id)
    |> Repo.exists?()
  end

  @doc """
  Returns the set of category ids that have at least one transaction, for
  this user. Used by the Categories page to grey out delete for every row in
  one query instead of one `category_in_use?/2` call per row.
  """
  def category_ids_in_use(%Scope{} = scope) do
    Transaction
    |> where([t], t.user_id == ^scope.user.id)
    |> distinct(true)
    |> select([t], t.category_id)
    |> Repo.all()
    |> MapSet.new()
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking category changes.

  ## Examples

      iex> change_category(scope, category)
      %Ecto.Changeset{data: %Category{}}

  """
  def change_category(%Scope{} = scope, %Category{} = category, attrs \\ %{}) do
    true = category.user_id == scope.user.id

    category
    |> Category.changeset(attrs, scope)
    |> lock_kind_while_in_use(scope, category)
  end

  # Each transaction stores its own type. The dashboard totals income and
  # expense by that type, but breaks expenses down by the category's kind
  # and group. Flipping the kind of a category that already has transactions
  # puts them on the wrong side, and the two views stop adding up. Renaming,
  # regrouping within the kind and changing the budget are all still fine.
  # A new category (no id yet) can't have transactions, so it's skipped.
  defp lock_kind_while_in_use(changeset, _scope, %Category{id: nil}), do: changeset

  defp lock_kind_while_in_use(changeset, scope, %Category{} = category) do
    if Ecto.Changeset.changed?(changeset, :kind) and category_in_use?(scope, category) do
      Ecto.Changeset.add_error(
        changeset,
        :kind,
        "can't be changed while the category has transactions"
      )
    else
      changeset
    end
  end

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

  @transactions_per_page 30

  @doc """
  The default number of transactions per page, exposed so callers (e.g. the
  Transactions LiveView) never need to hardcode it themselves.
  """
  def transactions_per_page, do: @transactions_per_page

  @doc """
  Returns one page of a user's transactions, most-recent first, with their
  category preloaded, plus the pagination info needed to render Prev/Next
  controls and a "Showing X-Y of Z" range. `page` is 1-indexed and clamped
  into `1..total_pages`, so an out-of-range page (e.g. a stale `?page=` in
  the URL) still returns a valid page rather than an empty result. Pass
  `:all` as `per_page` to bypass pagination and return every transaction.

  `filters` is an optional map of raw string values straight off `?query=`
  params (see `TransactionsLive`) — `"type"`, `"category_id"`, `"date_from"`,
  `"date_to"`, `"search"` (a case-insensitive description substring match).
  Any key that's missing, blank, or fails to parse is simply not applied
  rather than raising, since these come straight from the URL and a stale or
  hand-edited query string is expected to degrade to "no filter", not 500.

  ## Examples

      iex> list_transactions_page(scope, 1)
      %{transactions: [%Transaction{}, ...], page: 1, total_pages: 3,
        total_count: 62, per_page: 30, range_start: 1, range_end: 30}

      iex> list_transactions_page(scope, 1, :all)
      %{transactions: [%Transaction{}, ...], page: 1, total_pages: 1,
        total_count: 62, per_page: :all, range_start: 1, range_end: 62}

      iex> list_transactions_page(scope, 1, :all, %{"type" => "expense"})
      %{transactions: [%Transaction{type: :expense}, ...], ...}

  """
  def list_transactions_page(scope, page, per_page \\ @transactions_per_page, filters \\ %{})

  def list_transactions_page(%Scope{} = scope, _page, :all, filters) do
    # Fine at real-world scale for this app today: "View all" means one
    # query pulling every row for this user into memory. If this ledger
    # ever grew into the thousands of transactions, that stops being free.
    # Not wiring in a cap now since nothing needs it yet, but if it ever
    # does, the fix is a hard ceiling here rather than turning "View all"
    # into real streaming pagination (overkill for a personal ledger):
    #
    #   @view_all_cap 500
    #   if total_count > @view_all_cap do
    #     # either raise the per-page limit to @view_all_cap instead of
    #     # unlimited, or keep per_page: :all but slice `transactions` to
    #     # @view_all_cap and surface a flash/warning that it's truncated.
    #   end
    total_count = count_transactions(scope, filters)

    transactions =
      Transaction
      |> where([t], t.user_id == ^scope.user.id)
      |> apply_transaction_filters(filters)
      |> order_by([t], desc: t.date, desc: t.id)
      |> preload(:category)
      |> Repo.all()

    %{
      transactions: transactions,
      page: 1,
      total_pages: 1,
      total_count: total_count,
      per_page: :all,
      range_start: if(total_count > 0, do: 1, else: 0),
      range_end: total_count
    }
  end

  def list_transactions_page(%Scope{} = scope, page, per_page, filters)
      when is_integer(page) and is_integer(per_page) do
    total_count = count_transactions(scope, filters)
    total_pages = max(ceil(total_count / per_page), 1)
    page = page |> max(1) |> min(total_pages)

    transactions =
      Transaction
      |> where([t], t.user_id == ^scope.user.id)
      |> apply_transaction_filters(filters)
      |> order_by([t], desc: t.date, desc: t.id)
      |> limit(^per_page)
      |> offset(^((page - 1) * per_page))
      |> preload(:category)
      |> Repo.all()

    %{
      transactions: transactions,
      page: page,
      total_pages: total_pages,
      total_count: total_count,
      per_page: per_page,
      range_start: if(total_count > 0, do: (page - 1) * per_page + 1, else: 0),
      range_end: min(page * per_page, total_count)
    }
  end

  defp count_transactions(%Scope{} = scope, filters) do
    Transaction
    |> where([t], t.user_id == ^scope.user.id)
    |> apply_transaction_filters(filters)
    |> Repo.aggregate(:count)
  end

  @transaction_types ["income", "expense"]

  defp apply_transaction_filters(query, filters) do
    query
    |> filter_by_type(Map.get(filters, "type"))
    |> filter_by_category(Map.get(filters, "category_id"))
    |> filter_by_date_from(Map.get(filters, "date_from"))
    |> filter_by_date_to(Map.get(filters, "date_to"))
    |> filter_by_search(Map.get(filters, "search"))
  end

  defp filter_by_type(query, type) when type in @transaction_types do
    where(query, [t], t.type == ^String.to_existing_atom(type))
  end

  defp filter_by_type(query, _type), do: query

  defp filter_by_category(query, category_id) when is_binary(category_id) do
    case Integer.parse(category_id) do
      {id, ""} -> where(query, [t], t.category_id == ^id)
      _ -> query
    end
  end

  defp filter_by_category(query, _category_id), do: query

  defp filter_by_date_from(query, date) when is_binary(date) do
    case Date.from_iso8601(date) do
      {:ok, parsed} -> where(query, [t], t.date >= ^parsed)
      _ -> query
    end
  end

  defp filter_by_date_from(query, _date), do: query

  defp filter_by_date_to(query, date) when is_binary(date) do
    case Date.from_iso8601(date) do
      {:ok, parsed} -> where(query, [t], t.date <= ^parsed)
      _ -> query
    end
  end

  defp filter_by_date_to(query, _date), do: query

  defp filter_by_search(query, search) when is_binary(search) do
    case String.trim(search) do
      "" -> query
      trimmed -> where(query, [t], ilike(t.description, ^"%#{trimmed}%"))
    end
  end

  defp filter_by_search(query, _search), do: query

  @doc """
  Returns the list of transactions for the given user between `start_date`
  and `end_date` (inclusive), ordered most-recent first, with their category
  preloaded. Used for the dashboard calendar's date/range selection.
  """
  def list_transactions_for_range(%Scope{} = scope, %Date{} = start_date, %Date{} = end_date) do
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
    {:ok, start_date} = Date.new(year, month, 1)
    end_date = Date.end_of_month(start_date)
    summary_for_range(scope, start_date, end_date)
  end

  @doc """
  Returns the same income/expense/balance/group summary as
  `monthly_summary/3`, but scoped to an arbitrary inclusive date range
  instead of a calendar month. Budget figures still reflect each category's
  full monthly `default_budget` — only the actual (transaction-sourced)
  totals are scoped to the range. Used by the dashboard's calendar
  date/range selection.
  """
  def summary_for_range(%Scope{} = scope, %Date{} = start_date, %Date{} = end_date) do
    transactions = list_transactions_for_range(scope, start_date, end_date)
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

  # See the comment on broadcast_category/2 above — same situation:
  # {:created | :updated | :deleted, %Transaction{}} on
  # "user:#{id}:transactions", with nothing subscribed yet.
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
