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
    |> validate_category(user_scope)
    |> foreign_key_constraint(:category_id)
    |> put_change(:user_id, user_scope.user.id)
  end

  # category_id comes straight from the form, so two things are checked here
  # whenever the category or the type changes:
  #
  #   * the category is one of this user's own. foreign_key_constraint/2 only
  #     proves it exists for *some* user; without this a hand-edited request
  #     could file a transaction under any account's category (F1).
  #   * the category's kind matches the transaction's type. The dashboard
  #     totals by the transaction's type but breaks expenses down by the
  #     category, so an income entry in an expense category (or the reverse)
  #     makes the two disagree (F2).
  defp validate_category(changeset, user_scope) do
    category_id = get_field(changeset, :category_id)
    type = get_field(changeset, :type)

    cond do
      Keyword.has_key?(changeset.errors, :category_id) or is_nil(category_id) ->
        changeset

      not (changed?(changeset, :category_id) or changed?(changeset, :type)) ->
        changeset

      true ->
        kind =
          Repo.one(
            from c in Category,
              where: c.id == ^category_id and c.user_id == ^user_scope.user.id,
              select: c.kind
          )

        cond do
          is_nil(kind) -> add_error(changeset, :category_id, "is invalid")
          is_nil(type) or kind == type -> changeset
          true -> add_error(changeset, :category_id, "doesn't match the transaction type")
        end
    end
  end
end
