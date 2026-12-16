defmodule BudgetPlanningApp.Budgeting.Transaction do
  use Ecto.Schema
  import Ecto.Changeset
  import Ecto.Query, only: [from: 2]

  alias BudgetPlanningApp.Budgeting.Category
  alias BudgetPlanningApp.Repo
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
    |> validate_own_category(user_scope)
    |> foreign_key_constraint(:category_id)
    |> put_change(:user_id, user_scope.user.id)
  end

  # category_id comes straight from the form. foreign_key_constraint/2 only
  # proves the category exists for *some* user; this proves it is one of this
  # user's own. Without it a hand-edited request could file a transaction under
  # any account's category — reading that category's name back through the
  # ledger, and leaving its owner unable to delete it.
  defp validate_own_category(changeset, user_scope) do
    validate_change(changeset, :category_id, fn :category_id, category_id ->
      own? =
        Repo.exists?(
          from c in Category,
            where: c.id == ^category_id and c.user_id == ^user_scope.user.id
        )

      if own?, do: [], else: [category_id: "is invalid"]
    end)
  end
end
