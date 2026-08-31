defmodule BudgetPlanningApp.Budgeting.Category do
  use Ecto.Schema
  import Ecto.Changeset

  schema "categories" do
    field :name, :string
    field :kind, Ecto.Enum, values: [:income, :expense]

    field :group, Ecto.Enum,
      values: [:salary, :other_income, :bills, :debt, :other_expenses, :savings]

    field :default_budget, :decimal
    field :user_id, :id

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(category, attrs, user_scope) do
    category
    |> cast(attrs, [:name, :kind, :group, :default_budget])
    |> validate_required([:name, :kind, :group])
    |> put_change(:user_id, user_scope.user.id)
  end
end
