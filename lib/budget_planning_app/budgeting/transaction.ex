defmodule BudgetPlanningApp.Budgeting.Transaction do
  use Ecto.Schema
  import Ecto.Changeset

  alias BudgetPlanningApp.Budgeting.Category
  alias BudgetPlanningApp.Validations

  schema "transactions" do
    field :date, :date
    field :type, Ecto.Enum, values: [:income, :expense]
    field :amount, :decimal
    field :description, :string
    field :user_id, :id
    belongs_to :category, Category

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(transaction, attrs, user_scope) do
    transaction
    |> cast(attrs, [:date, :type, :amount, :description, :category_id])
    |> validate_required([:date, :type, :amount, :category_id])
    |> validate_number(:amount, greater_than: 0)
    |> Validations.validate_money_scale(:amount)
    |> foreign_key_constraint(:category_id)
    |> put_change(:user_id, user_scope.user.id)
  end
end
