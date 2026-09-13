defmodule BudgetPlanningApp.Savings do
  @moduledoc """
  The Savings context.
  """

  import Ecto.Query, warn: false
  alias BudgetPlanningApp.Repo

  alias BudgetPlanningApp.Savings.SavingsGoal
  alias BudgetPlanningApp.Savings.SavingsPlan
  alias BudgetPlanningApp.Accounts.Scope

  # See the comment on Budgeting.broadcast_category/2 — same situation:
  # {:created | :updated | :deleted, %SavingsGoal{}} on
  # "user:#{id}:savings_goals", with nothing subscribed yet.
  defp broadcast_savings_goal(%Scope{} = scope, message) do
    key = scope.user.id

    Phoenix.PubSub.broadcast(BudgetPlanningApp.PubSub, "user:#{key}:savings_goals", message)
  end

  @doc """
  Returns the list of savings_goals.

  ## Examples

      iex> list_savings_goals(scope)
      [%SavingsGoal{}, ...]

  """
  def list_savings_goals(%Scope{} = scope) do
    plans_query = from(p in SavingsPlan, order_by: p.month)

    SavingsGoal
    |> where(user_id: ^scope.user.id)
    |> order_by(:inserted_at)
    |> preload(savings_plans: ^plans_query)
    |> Repo.all()
  end

  @doc """
  Gets a single savings_goal.

  Raises `Ecto.NoResultsError` if the Savings goal does not exist.

  ## Examples

      iex> get_savings_goal!(scope, 123)
      %SavingsGoal{}

      iex> get_savings_goal!(scope, 456)
      ** (Ecto.NoResultsError)

  """
  def get_savings_goal!(%Scope{} = scope, id) do
    plans_query = from(p in SavingsPlan, order_by: p.month)

    SavingsGoal
    |> where(id: ^id, user_id: ^scope.user.id)
    |> preload(savings_plans: ^plans_query)
    |> Repo.one!()
  end

  @doc """
  Returns the total amount saved so far for a goal (sum of planned amounts
  marked as saved). Expects `savings_plans` to be preloaded.
  """
  def goal_saved_total(%SavingsGoal{savings_plans: plans}) when is_list(plans) do
    plans
    |> Enum.filter(& &1.saved)
    |> Enum.reduce(Decimal.new(0), &Decimal.add(&1.planned_amount, &2))
  end

  @doc """
  Returns the percentage (0-100, integer) of a goal that has been saved so
  far. Expects `savings_plans` to be preloaded.
  """
  def goal_percentage(%SavingsGoal{goal_amount: goal_amount} = savings_goal) do
    if Decimal.compare(goal_amount, 0) == :gt do
      savings_goal
      |> goal_saved_total()
      |> Decimal.div(goal_amount)
      |> Decimal.mult(100)
      |> Decimal.round()
      |> Decimal.to_integer()
    else
      0
    end
  end

  @doc """
  Creates a savings_goal.

  ## Examples

      iex> create_savings_goal(scope, %{field: value})
      {:ok, %SavingsGoal{}}

      iex> create_savings_goal(scope, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def create_savings_goal(%Scope{} = scope, attrs) do
    Repo.transact(fn ->
      with {:ok, savings_goal = %SavingsGoal{}} <-
             %SavingsGoal{}
             |> SavingsGoal.changeset(attrs, scope)
             |> Repo.insert() do
        reconcile_savings_plans!(savings_goal)
        plans_query = from(p in SavingsPlan, order_by: p.month)
        savings_goal = Repo.preload(savings_goal, savings_plans: plans_query)
        broadcast_savings_goal(scope, {:created, savings_goal})
        {:ok, savings_goal}
      end
    end)
  end

  @doc """
  Brings a goal's month-by-month savings plan in line with its current
  goal_amount/start_date/end_date. Used both when a goal is first created
  (no existing plan rows, so every month is "new") and when one is edited:
  months that fall outside the (possibly changed) date range are dropped;
  months already in the plan get their planned_amount recalculated but keep
  whatever `saved` flag they already had; newly-added months are inserted
  fresh. This is what lets editing a goal's amount or dates happen without
  wiping out a user's already-checked-off "saved" progress — the naive
  alternative (regenerate every row from scratch) would silently do that.
  """
  def reconcile_savings_plans!(%SavingsGoal{} = savings_goal) do
    start_month = Date.beginning_of_month(savings_goal.start_date)
    end_month = Date.beginning_of_month(savings_goal.end_date)

    month_count =
      (end_month.year - start_month.year) * 12 + (end_month.month - start_month.month) + 1

    months = Enum.map(0..(month_count - 1), &Date.shift(start_month, month: &1))
    months_set = MapSet.new(months)
    last_month = List.last(months)

    # Round down for every month except the last, then have the last month
    # absorb whatever's left over. Rounding each month independently would
    # let the total drift from goal_amount (100 / 3 -> 33.33 x 3 = 99.99,
    # a cent short); this way the sum is exact by construction.
    base_amount =
      savings_goal.goal_amount
      |> Decimal.div(Decimal.new(month_count))
      |> Decimal.round(2, :floor)

    last_month_amount =
      Decimal.sub(
        savings_goal.goal_amount,
        Decimal.mult(base_amount, Decimal.new(month_count - 1))
      )

    planned_amount_for = fn month ->
      if month == last_month, do: last_month_amount, else: base_amount
    end

    existing_plans_by_month =
      SavingsPlan
      |> where(savings_goal_id: ^savings_goal.id)
      |> Repo.all()
      |> Map.new(&{&1.month, &1})

    # Months that used to be in the plan but no longer are (the range
    # shrank) — drop them, along with whatever `saved` state they carried.
    existing_plans_by_month
    |> Enum.reject(fn {month, _plan} -> MapSet.member?(months_set, month) end)
    |> Enum.each(fn {_month, plan} -> Repo.delete!(plan) end)

    # Every month still (or newly) in range: recompute planned_amount on the
    # existing row if there is one (preserving `saved`), or insert a fresh,
    # unsaved row if this month is new to the plan.
    Enum.each(months, fn month ->
      planned_amount = planned_amount_for.(month)

      case Map.get(existing_plans_by_month, month) do
        nil ->
          %SavingsPlan{}
          |> SavingsPlan.changeset(%{
            savings_goal_id: savings_goal.id,
            month: month,
            planned_amount: planned_amount
          })
          |> Repo.insert!()

        plan ->
          plan
          |> SavingsPlan.changeset(%{planned_amount: planned_amount})
          |> Repo.update!()
      end
    end)
  end

  @doc """
  Updates a savings_goal, reconciling its month-by-month savings plan (see
  `reconcile_savings_plans!/1`) to match any change in amount or dates.

  ## Examples

      iex> update_savings_goal(scope, savings_goal, %{field: new_value})
      {:ok, %SavingsGoal{}}

      iex> update_savings_goal(scope, savings_goal, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_savings_goal(%Scope{} = scope, %SavingsGoal{} = savings_goal, attrs) do
    true = savings_goal.user_id == scope.user.id

    Repo.transact(fn ->
      with {:ok, updated = %SavingsGoal{}} <-
             savings_goal
             |> SavingsGoal.changeset(attrs, scope)
             |> Repo.update() do
        reconcile_savings_plans!(updated)
        plans_query = from(p in SavingsPlan, order_by: p.month)
        updated = Repo.preload(updated, [savings_plans: plans_query], force: true)
        broadcast_savings_goal(scope, {:updated, updated})
        {:ok, updated}
      end
    end)
  end

  @doc """
  Deletes a savings_goal.

  ## Examples

      iex> delete_savings_goal(scope, savings_goal)
      {:ok, %SavingsGoal{}}

      iex> delete_savings_goal(scope, savings_goal)
      {:error, %Ecto.Changeset{}}

  """
  def delete_savings_goal(%Scope{} = scope, %SavingsGoal{} = savings_goal) do
    true = savings_goal.user_id == scope.user.id

    with {:ok, savings_goal = %SavingsGoal{}} <-
           Repo.delete(savings_goal) do
      broadcast_savings_goal(scope, {:deleted, savings_goal})
      {:ok, savings_goal}
    end
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking savings_goal changes.

  ## Examples

      iex> change_savings_goal(scope, savings_goal)
      %Ecto.Changeset{data: %SavingsGoal{}}

  """
  def change_savings_goal(%Scope{} = scope, %SavingsGoal{} = savings_goal, attrs \\ %{}) do
    true = savings_goal.user_id == scope.user.id

    SavingsGoal.changeset(savings_goal, attrs, scope)
  end

  @doc """
  Toggles the `saved` flag on a savings plan row (a single month in a goal's
  "Plan & Track" checklist), after verifying it belongs to a goal owned by
  the given scope. Broadcasts the same `{:updated, %SavingsGoal{}}` event as
  `update_savings_goal/3` so subscribers can refresh totals.
  """
  def toggle_savings_plan(%Scope{} = scope, plan_id) do
    plan =
      SavingsPlan
      |> where(id: ^plan_id)
      |> preload(:savings_goal)
      |> Repo.one!()

    true = plan.savings_goal.user_id == scope.user.id

    {:ok, _plan} =
      plan
      |> SavingsPlan.changeset(%{saved: !plan.saved})
      |> Repo.update()

    savings_goal = get_savings_goal!(scope, plan.savings_goal_id)
    broadcast_savings_goal(scope, {:updated, savings_goal})
    {:ok, savings_goal}
  end
end
