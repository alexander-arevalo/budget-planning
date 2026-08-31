defmodule BudgetPlanningApp.Repo.Migrations.CascadeDeleteSavingsPlans do
  use Ecto.Migration

  def change do
    drop constraint(:savings_plans, "savings_plans_savings_goal_id_fkey")

    alter table(:savings_plans) do
      modify :savings_goal_id, references(:savings_goals, on_delete: :delete_all)
    end
  end
end
