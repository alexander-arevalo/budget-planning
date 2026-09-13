defmodule BudgetPlanningApp.Validations do
  @moduledoc """
  Small validation helpers shared across schemas.
  """

  import Ecto.Changeset

  @doc """
  Validates that a `:decimal` field has at most 2 digits after the decimal
  point (i.e. represents whole cents). Ecto's `:decimal` column type and
  `validate_number/3` don't check this on their own, so without it nothing
  stops e.g. `12.999` from being cast and stored — it would then silently
  sit one fractional cent off from what's displayed, since `Decimal.round/2`
  at display time hides the extra digit rather than catching it at entry.
  """
  def validate_money_scale(changeset, field) do
    validate_change(changeset, field, fn ^field, value ->
      if is_struct(value, Decimal) and Decimal.scale(value) > 2 do
        [{field, "must have at most 2 decimal places"}]
      else
        []
      end
    end)
  end
end
