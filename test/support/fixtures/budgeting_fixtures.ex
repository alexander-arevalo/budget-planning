defmodule BudgetPlanningApp.BudgetingFixtures do
  @moduledoc """
  This module defines test helpers for creating
  entities via the `BudgetPlanningApp.Budgeting` context.
  """

  @doc """
  Generate a category.
  """
  def category_fixture(scope, attrs \\ %{}) do
    attrs =
      Enum.into(attrs, %{
        default_budget: "120.5",
        group: :salary,
        kind: :income,
        name: "some name"
      })

    {:ok, category} = BudgetPlanningApp.Budgeting.create_category(scope, attrs)
    category
  end

  @doc """
  Generate a transaction.
  """
  def transaction_fixture(scope, attrs \\ %{}) do
    attrs = Enum.into(attrs, %{})

    category_id =
      Map.get_lazy(attrs, :category_id, fn ->
        category_fixture(scope, %{kind: :income, group: :salary}).id
      end)

    attrs =
      attrs
      |> Map.delete(:category_id)
      |> Enum.into(%{
        amount: "120.5",
        date: ~D[2026-08-29],
        description: "some description",
        type: :income,
        category_id: category_id
      })

    {:ok, transaction} = BudgetPlanningApp.Budgeting.create_transaction(scope, attrs)
    transaction
  end
end
