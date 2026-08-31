defmodule BudgetPlanningApp.Repo do
  use Ecto.Repo,
    otp_app: :budget_planning_app,
    adapter: Ecto.Adapters.Postgres
end
