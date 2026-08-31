defmodule BudgetPlanningApp.Repo.Migrations.CreateSavingsPlans do
  use Ecto.Migration

  def change do
    create table(:savings_plans) do
      add :month, :date
      add :planned_amount, :decimal
      add :saved, :boolean, default: false, null: false
      add :savings_goal_id, references(:savings_goals, on_delete: :nothing)

      timestamps(type: :utc_datetime)
    end

    create index(:savings_plans, [:savings_goal_id])
  end
end
