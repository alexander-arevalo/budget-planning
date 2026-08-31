defmodule BudgetPlanningApp.Repo.Migrations.CreateSavingsGoals do
  use Ecto.Migration

  def change do
    create table(:savings_goals) do
      add :name, :string
      add :goal_amount, :decimal
      add :start_date, :date
      add :end_date, :date
      add :color, :string
      add :user_id, references(:users, on_delete: :delete_all)

      timestamps(type: :utc_datetime)
    end

    create index(:savings_goals, [:user_id])
  end
end
