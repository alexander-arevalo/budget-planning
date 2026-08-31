defmodule BudgetPlanningApp.SavingsFixtures do
  @moduledoc """
  This module defines test helpers for creating
  entities via the `BudgetPlanningApp.Savings` context.
  """

  @doc """
  Generate a savings_goal. Defaults to a 3-month span so it produces a few
  savings_plan rows for tests that need one.
  """
  def savings_goal_fixture(scope, attrs \\ %{}) do
    attrs =
      Enum.into(attrs, %{
        color: "pink",
        start_date: ~D[2026-08-01],
        end_date: ~D[2026-10-31],
        goal_amount: "120.5",
        name: "some name"
      })

    {:ok, savings_goal} = BudgetPlanningApp.Savings.create_savings_goal(scope, attrs)
    savings_goal
  end
end
