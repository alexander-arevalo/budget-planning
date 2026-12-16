defmodule BudgetPlanningApp.Budgeting.Category do
  use Ecto.Schema
  import Ecto.Changeset

  alias BudgetPlanningApp.Validations

  schema "categories" do
    field :name, :string
    field :kind, Ecto.Enum, values: [:income, :expense]

    field :group, Ecto.Enum,
      values: [:salary, :other_income, :bills, :debt, :other_expenses, :savings]

    field :default_budget, :decimal
    field :user_id, :id

    timestamps(type: :utc_datetime)
  end

  @income_groups [:salary, :other_income]
  @expense_groups [:bills, :debt, :other_expenses, :savings]

  @doc """
  The `:group` values valid for a given `:kind` — `:income` categories only
  ever show up as flat totals, `:expense` categories are the ones broken out
  by group on the dashboard. Exposed so the Categories form can offer only
  the groups that make sense for whichever kind is currently selected.
  """
  def groups_for_kind(:income), do: @income_groups
  def groups_for_kind(:expense), do: @expense_groups
  def groups_for_kind(_kind), do: @income_groups ++ @expense_groups

  @doc false
  def changeset(category, attrs, user_scope) do
    category
    |> cast(attrs, [:name, :kind, :group, :default_budget])
    |> validate_required([:name, :kind, :group])
    |> validate_group_matches_kind()
    # Same rules as the other money fields, except that 0 is allowed ("no
    # budget"). A negative budget can never be exceeded, so the dashboard's
    # over-budget flag would silently never fire for that category.
    |> validate_number(:default_budget, greater_than_or_equal_to: 0)
    |> Validations.validate_money_scale(:default_budget)
    |> put_change(:user_id, user_scope.user.id)
  end

  # Nothing upstream enforces that e.g. an :income category's :group is one
  # of the income groups — that pairing used to be implicit because only
  # `seed_default_categories/1` ever created categories, always with a
  # matching pair. Now that users can create their own via the Categories
  # page, a mismatched pair (kind: :income, group: :bills) would silently
  # never show up in the dashboard's expense group breakdown, so it's
  # rejected here instead.
  defp validate_group_matches_kind(changeset) do
    kind = get_field(changeset, :kind)
    group = get_field(changeset, :group)

    if is_nil(kind) or is_nil(group) or group in groups_for_kind(kind) do
      changeset
    else
      add_error(changeset, :group, "is not valid for the selected type")
    end
  end
end
