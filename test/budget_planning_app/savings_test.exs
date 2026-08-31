defmodule BudgetPlanningApp.SavingsTest do
  use BudgetPlanningApp.DataCase

  alias BudgetPlanningApp.Savings

  describe "savings_goals" do
    alias BudgetPlanningApp.Savings.SavingsGoal

    import BudgetPlanningApp.AccountsFixtures, only: [user_scope_fixture: 0]
    import BudgetPlanningApp.SavingsFixtures

    @invalid_attrs %{
      name: nil,
      color: "not-a-real-color",
      goal_amount: nil,
      start_date: nil,
      end_date: nil
    }

    test "list_savings_goals/1 returns all scoped savings_goals" do
      scope = user_scope_fixture()
      other_scope = user_scope_fixture()
      savings_goal = savings_goal_fixture(scope)
      other_savings_goal = savings_goal_fixture(other_scope)
      assert Savings.list_savings_goals(scope) == [savings_goal]
      assert Savings.list_savings_goals(other_scope) == [other_savings_goal]
    end

    test "get_savings_goal!/2 returns the savings_goal with given id" do
      scope = user_scope_fixture()
      savings_goal = savings_goal_fixture(scope)
      other_scope = user_scope_fixture()
      assert Savings.get_savings_goal!(scope, savings_goal.id) == savings_goal

      assert_raise Ecto.NoResultsError, fn ->
        Savings.get_savings_goal!(other_scope, savings_goal.id)
      end
    end

    test "create_savings_goal/2 with valid data creates a savings_goal" do
      valid_attrs = %{
        name: "some name",
        color: "pink",
        goal_amount: "120.5",
        start_date: ~D[2026-08-29],
        end_date: ~D[2026-08-29]
      }

      scope = user_scope_fixture()

      assert {:ok, %SavingsGoal{} = savings_goal} =
               Savings.create_savings_goal(scope, valid_attrs)

      assert savings_goal.name == "some name"
      assert savings_goal.color == "pink"
      assert savings_goal.goal_amount == Decimal.new("120.5")
      assert savings_goal.start_date == ~D[2026-08-29]
      assert savings_goal.end_date == ~D[2026-08-29]
      assert savings_goal.user_id == scope.user.id

      assert [
               %BudgetPlanningApp.Savings.SavingsPlan{
                 month: ~D[2026-08-01],
                 planned_amount: planned
               }
             ] = savings_goal.savings_plans

      assert Decimal.equal?(planned, Decimal.new("120.5"))
    end

    test "create_savings_goal/2 with invalid data returns error changeset" do
      scope = user_scope_fixture()
      assert {:error, %Ecto.Changeset{}} = Savings.create_savings_goal(scope, @invalid_attrs)
    end

    test "update_savings_goal/3 with valid data updates the savings_goal" do
      scope = user_scope_fixture()
      savings_goal = savings_goal_fixture(scope)

      update_attrs = %{
        name: "some updated name",
        color: "blue",
        goal_amount: "456.7",
        start_date: ~D[2026-08-30],
        end_date: ~D[2026-08-30]
      }

      assert {:ok, %SavingsGoal{} = savings_goal} =
               Savings.update_savings_goal(scope, savings_goal, update_attrs)

      assert savings_goal.name == "some updated name"
      assert savings_goal.color == "blue"
      assert savings_goal.goal_amount == Decimal.new("456.7")
      assert savings_goal.start_date == ~D[2026-08-30]
      assert savings_goal.end_date == ~D[2026-08-30]
    end

    test "update_savings_goal/3 with invalid scope raises" do
      scope = user_scope_fixture()
      other_scope = user_scope_fixture()
      savings_goal = savings_goal_fixture(scope)

      assert_raise MatchError, fn ->
        Savings.update_savings_goal(other_scope, savings_goal, %{})
      end
    end

    test "update_savings_goal/3 with invalid data returns error changeset" do
      scope = user_scope_fixture()
      savings_goal = savings_goal_fixture(scope)

      assert {:error, %Ecto.Changeset{}} =
               Savings.update_savings_goal(scope, savings_goal, @invalid_attrs)

      assert savings_goal == Savings.get_savings_goal!(scope, savings_goal.id)
    end

    test "delete_savings_goal/2 deletes the savings_goal" do
      scope = user_scope_fixture()
      savings_goal = savings_goal_fixture(scope)
      assert {:ok, %SavingsGoal{}} = Savings.delete_savings_goal(scope, savings_goal)

      assert_raise Ecto.NoResultsError, fn ->
        Savings.get_savings_goal!(scope, savings_goal.id)
      end
    end

    test "delete_savings_goal/2 with invalid scope raises" do
      scope = user_scope_fixture()
      other_scope = user_scope_fixture()
      savings_goal = savings_goal_fixture(scope)
      assert_raise MatchError, fn -> Savings.delete_savings_goal(other_scope, savings_goal) end
    end

    test "change_savings_goal/2 returns a savings_goal changeset" do
      scope = user_scope_fixture()
      savings_goal = savings_goal_fixture(scope)
      assert %Ecto.Changeset{} = Savings.change_savings_goal(scope, savings_goal)
    end
  end

  describe "savings_plans" do
    import BudgetPlanningApp.AccountsFixtures, only: [user_scope_fixture: 0]
    import BudgetPlanningApp.SavingsFixtures

    test "toggle_savings_plan/2 flips the saved flag and returns the updated goal" do
      scope = user_scope_fixture()
      savings_goal = savings_goal_fixture(scope)
      [plan | _] = savings_goal.savings_plans
      refute plan.saved

      assert {:ok, updated_goal} = Savings.toggle_savings_plan(scope, plan.id)
      assert Enum.find(updated_goal.savings_plans, &(&1.id == plan.id)).saved

      assert {:ok, updated_goal} = Savings.toggle_savings_plan(scope, plan.id)
      refute Enum.find(updated_goal.savings_plans, &(&1.id == plan.id)).saved
    end

    test "toggle_savings_plan/2 raises when the plan belongs to another user's goal" do
      scope = user_scope_fixture()
      other_scope = user_scope_fixture()
      savings_goal = savings_goal_fixture(scope)
      [plan | _] = savings_goal.savings_plans

      assert_raise MatchError, fn -> Savings.toggle_savings_plan(other_scope, plan.id) end
    end

    test "goal_saved_total/1 and goal_percentage/1 reflect checked plans" do
      scope = user_scope_fixture()
      savings_goal = savings_goal_fixture(scope, %{goal_amount: "300"})
      assert Savings.goal_saved_total(savings_goal) == Decimal.new(0)
      assert Savings.goal_percentage(savings_goal) == 0

      [plan | _] = savings_goal.savings_plans
      {:ok, updated_goal} = Savings.toggle_savings_plan(scope, plan.id)

      assert Decimal.equal?(Savings.goal_saved_total(updated_goal), Decimal.new("100"))
      assert Savings.goal_percentage(updated_goal) == 33
    end
  end
end
