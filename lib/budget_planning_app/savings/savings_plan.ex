defmodule BudgetPlanningApp.Savings.SavingsPlan do
  use Ecto.Schema
  import Ecto.Changeset

  alias BudgetPlanningApp.Savings.SavingsGoal

  schema "savings_plans" do
    field :month, :date
    field :planned_amount, :decimal
    field :saved, :boolean, default: false
    belongs_to :savings_goal, SavingsGoal

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(savings_plan, attrs) do
    savings_plan
    |> cast(attrs, [:month, :planned_amount, :saved, :savings_goal_id])
    |> validate_required([:month, :planned_amount, :savings_goal_id])
    |> foreign_key_constraint(:savings_goal_id)
  end
end
