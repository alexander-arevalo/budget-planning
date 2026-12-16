defmodule BudgetPlanningAppWeb.CoreComponentsTest do
  use ExUnit.Case, async: true

  import BudgetPlanningAppWeb.CoreComponents, only: [format_money: 1]
  import Phoenix.LiveViewTest, only: [render_component: 2]

  describe "format_money/1" do
    test "groups thousands and always shows 2 decimals" do
      for {input, expected} <- [
            {"0", "0.00"},
            {"7", "7.00"},
            {"1234.5", "1,234.50"},
            {"1234567.891", "1,234,567.89"},
            {"999.999", "1,000.00"}
          ] do
        assert format_money(Decimal.new(input)) == expected, "#{input}"
      end
    end

    # Regression: the sign used to be grouped as a digit ("-,500.00") and a
    # whole part of "-0" lost its sign ("0.50").
    test "keeps the sign in front of negative amounts" do
      for {input, expected} <- [
            {"-500", "-500.00"},
            {"-1500", "-1,500.00"},
            {"-123456.78", "-123,456.78"},
            {"-6250.75", "-6,250.75"},
            {"-0.50", "-0.50"},
            {"-0.01", "-0.01"}
          ] do
        assert format_money(Decimal.new(input)) == expected, "#{input}"
      end
    end

    test "an amount that rounds to zero is never shown as negative zero" do
      assert format_money(Decimal.new("-0.004")) == "0.00"
      assert format_money(Decimal.new("-0")) == "0.00"
    end
  end

  # Regression (F6): toasts sat top-right, exactly over each page's main
  # button, and stayed until clicked. The browser test checks the real
  # behaviour; these check the markup that drives it.
  describe "flash/1" do
    test "info toasts sit bottom-right and dismiss themselves" do
      toast = render_flash(kind: :info, flash: %{"info" => "Category saved"})

      assert class_of(toast) =~ "toast-bottom"
      refute class_of(toast) =~ "toast-top"
      assert hooks_in(toast) == ["BudgetPlanningAppWeb.CoreComponents.AutoDismiss"]
    end

    test "error toasts sit bottom-right but stay until closed" do
      toast = render_flash(kind: :error, flash: %{"error" => "Could not save"})

      assert class_of(toast) =~ "toast-bottom"
      assert hooks_in(toast) == []
    end
  end

  defp hooks_in(toast),
    do: toast |> LazyHTML.query("[phx-hook]") |> LazyHTML.attribute("phx-hook")

  defp render_flash(assigns) do
    (&BudgetPlanningAppWeb.CoreComponents.flash/1)
    |> render_component(assigns)
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("[role=alert]")
  end

  defp attr_of(node, name), do: node |> LazyHTML.attribute(name) |> List.first()
  defp class_of(node), do: attr_of(node, "class") || ""
end
