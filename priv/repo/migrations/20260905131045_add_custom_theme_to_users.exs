defmodule BudgetPlanningApp.Repo.Migrations.AddCustomThemeToUsers do
  use Ecto.Migration

  def change do
    alter table(:users) do
      add :custom_theme, :map, default: %{}, null: false
    end
  end
end
