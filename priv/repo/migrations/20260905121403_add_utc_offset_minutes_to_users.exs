defmodule BudgetPlanningApp.Repo.Migrations.AddUtcOffsetMinutesToUsers do
  use Ecto.Migration

  def change do
    # Defaults to UTC+8 (480 minutes) rather than 0: this app is built
    # around PHP currency, so that's the sensible default for both new and
    # existing rows rather than defaulting a Philippines-currency app to
    # London time. Users can change it from Settings.
    alter table(:users) do
      add :utc_offset_minutes, :integer, default: 480, null: false
    end
  end
end
