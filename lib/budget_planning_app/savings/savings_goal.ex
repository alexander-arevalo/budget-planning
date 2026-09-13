defmodule BudgetPlanningApp.Savings.SavingsGoal do
  use Ecto.Schema
  import Ecto.Changeset

  alias BudgetPlanningApp.Savings.SavingsPlan
  alias BudgetPlanningApp.Validations

  @colors ~w(pink blue teal orange purple amber rose emerald)

  def colors, do: @colors

  schema "savings_goals" do
    field :name, :string
    field :goal_amount, :decimal
    field :start_date, :date
    field :end_date, :date
    field :color, :string
    field :user_id, :id
    has_many :savings_plans, SavingsPlan

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(savings_goal, attrs, user_scope) do
    savings_goal
    |> cast(attrs, [:name, :goal_amount, :start_date, :end_date, :color])
    |> validate_required([:name, :goal_amount, :start_date, :end_date, :color])
    |> validate_number(:goal_amount, greater_than: 0)
    |> Validations.validate_money_scale(:goal_amount)
    |> validate_inclusion(:color, @colors)
    |> validate_end_date_after_start_date()
    |> put_change(:user_id, user_scope.user.id)
  end

  defp validate_end_date_after_start_date(changeset) do
    start_date = get_field(changeset, :start_date)
    end_date = get_field(changeset, :end_date)

    if start_date && end_date && Date.compare(end_date, start_date) == :lt do
      add_error(changeset, :end_date, "must be on or after the start date")
    else
      changeset
    end
  end
end
