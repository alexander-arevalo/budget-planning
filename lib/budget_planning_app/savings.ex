defmodule BudgetPlanningApp.Savings do
  @moduledoc """
  The Savings context.
  """

  import Ecto.Query, warn: false
  alias BudgetPlanningApp.Repo

  alias BudgetPlanningApp.Savings.SavingsGoal
  alias BudgetPlanningApp.Savings.SavingsPlan
  alias BudgetPlanningApp.Accounts.Scope

  @doc """
  Subscribes to scoped notifications about any savings_goal changes.

  The broadcasted messages match the pattern:

    * {:created, %SavingsGoal{}}
    * {:updated, %SavingsGoal{}}
    * {:deleted, %SavingsGoal{}}

  """
  def subscribe_savings_goals(%Scope{} = scope) do
    key = scope.user.id

    Phoenix.PubSub.subscribe(BudgetPlanningApp.PubSub, "user:#{key}:savings_goals")
  end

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
        generate_savings_plans!(savings_goal)
        plans_query = from(p in SavingsPlan, order_by: p.month)
        savings_goal = Repo.preload(savings_goal, savings_plans: plans_query)
        broadcast_savings_goal(scope, {:created, savings_goal})
        {:ok, savings_goal}
      end
    end)
  end

  @doc false
  def generate_savings_plans!(%SavingsGoal{} = savings_goal) do
    start_month = Date.beginning_of_month(savings_goal.start_date)
    end_month = Date.beginning_of_month(savings_goal.end_date)

    month_count =
      (end_month.year - start_month.year) * 12 + (end_month.month - start_month.month) + 1

    months =
      Enum.map(0..(month_count - 1), fn offset ->
        Date.shift(start_month, month: offset)
      end)

    planned_amount =
      savings_goal.goal_amount
      |> Decimal.div(Decimal.new(length(months)))
      |> Decimal.round(2)

    Enum.each(months, fn month ->
      %SavingsPlan{}
      |> SavingsPlan.changeset(%{
        savings_goal_id: savings_goal.id,
        month: month,
        planned_amount: planned_amount
      })
      |> Repo.insert!()
    end)
  end

  @doc """
  Updates a savings_goal.

  ## Examples

      iex> update_savings_goal(scope, savings_goal, %{field: new_value})
      {:ok, %SavingsGoal{}}

      iex> update_savings_goal(scope, savings_goal, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_savings_goal(%Scope{} = scope, %SavingsGoal{} = savings_goal, attrs) do
    true = savings_goal.user_id == scope.user.id

    with {:ok, savings_goal = %SavingsGoal{}} <-
           savings_goal
           |> SavingsGoal.changeset(attrs, scope)
           |> Repo.update() do
      broadcast_savings_goal(scope, {:updated, savings_goal})
      {:ok, savings_goal}
    end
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
