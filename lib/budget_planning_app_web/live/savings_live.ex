defmodule BudgetPlanningAppWeb.SavingsLive do
  use BudgetPlanningAppWeb, :live_view

  alias BudgetPlanningApp.Savings
  alias BudgetPlanningApp.Savings.SavingsGoal

  # Fill classes are for small data elements only (the progress bar) — per
  # Stone's "Choosing Colors for Data Visualization", a few high-chroma
  # colors are appropriate there precisely because nothing else on the card
  # competes with them. The border classes are for the card header stripe:
  # a colored accent with enough area to read as the goal's identity without
  # the full-bleed banner these used to be, which also fixed a real defect —
  # white text on top of these fills failed WCAG contrast on every single
  # color (as low as 2.15:1 for amber; none reached the 4.5:1 minimum).
  @color_classes %{
    "pink" => "bg-pink-500",
    "blue" => "bg-sky-500",
    "teal" => "bg-teal-500",
    "orange" => "bg-orange-500",
    "purple" => "bg-purple-500",
    "amber" => "bg-amber-500",
    "rose" => "bg-rose-500",
    "emerald" => "bg-emerald-500"
  }

  @border_classes %{
    "pink" => "border-pink-500",
    "blue" => "border-sky-500",
    "teal" => "border-teal-500",
    "orange" => "border-orange-500",
    "purple" => "border-purple-500",
    "amber" => "border-amber-500",
    "rose" => "border-rose-500",
    "emerald" => "border-emerald-500"
  }

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:show_form, false)
     |> assign(:editing_id, nil)
     |> assign(:form, nil)
     |> assign(:confirm_delete_id, nil)
     |> load_goals()}
  end

  defp load_goals(socket) do
    assign(socket, :goals, Savings.list_savings_goals(socket.assigns.current_scope))
  end

  @impl true
  def handle_event("new_goal", _params, socket) do
    scope = socket.assigns.current_scope
    changeset = Savings.change_savings_goal(scope, %SavingsGoal{user_id: scope.user.id})
    {:noreply, socket |> assign(show_form: true, editing_id: nil) |> assign_form(changeset)}
  end

  def handle_event("edit_goal", %{"id" => id}, socket) do
    scope = socket.assigns.current_scope
    goal = Savings.get_savings_goal!(scope, id)
    changeset = Savings.change_savings_goal(scope, goal)
    {:noreply, socket |> assign(show_form: true, editing_id: goal.id) |> assign_form(changeset)}
  end

  def handle_event("cancel", _params, socket) do
    {:noreply, assign(socket, show_form: false, form: nil, editing_id: nil)}
  end

  def handle_event("validate", %{"savings_goal" => params}, socket) do
    scope = socket.assigns.current_scope
    goal = current_goal(socket)

    changeset =
      Savings.change_savings_goal(scope, goal, params)
      |> Map.put(:action, :validate)

    {:noreply, assign_form(socket, changeset)}
  end

  def handle_event("save", %{"savings_goal" => params}, socket) do
    scope = socket.assigns.current_scope

    result =
      case socket.assigns.editing_id do
        nil -> Savings.create_savings_goal(scope, params)
        id -> Savings.update_savings_goal(scope, Savings.get_savings_goal!(scope, id), params)
      end

    case result do
      {:ok, _goal} ->
        message =
          if socket.assigns.editing_id, do: "Savings goal updated", else: "Savings goal created"

        {:noreply,
         socket
         |> put_flash(:info, message)
         |> assign(show_form: false, form: nil, editing_id: nil)
         |> load_goals()}

      {:error, changeset} ->
        {:noreply, assign_form(socket, changeset)}
    end
  end

  def handle_event("toggle_plan", %{"plan-id" => plan_id}, socket) do
    {:ok, _goal} = Savings.toggle_savings_plan(socket.assigns.current_scope, plan_id)
    {:noreply, load_goals(socket)}
  end

  def handle_event("request_delete_goal", %{"id" => id}, socket) do
    {:noreply, assign(socket, :confirm_delete_id, id)}
  end

  def handle_event("cancel_delete", _params, socket) do
    {:noreply, assign(socket, :confirm_delete_id, nil)}
  end

  def handle_event("delete_goal", %{"id" => id}, socket) do
    scope = socket.assigns.current_scope
    goal = Savings.get_savings_goal!(scope, id)
    {:ok, _} = Savings.delete_savings_goal(scope, goal)

    {:noreply,
     socket
     |> put_flash(:info, "Savings goal deleted")
     |> assign(:confirm_delete_id, nil)
     |> load_goals()}
  end

  defp current_goal(socket) do
    case socket.assigns.editing_id do
      nil -> %SavingsGoal{user_id: socket.assigns.current_scope.user.id}
      id -> Savings.get_savings_goal!(socket.assigns.current_scope, id)
    end
  end

  defp assign_form(socket, changeset), do: assign(socket, :form, to_form(changeset))

  defp color_class(color), do: Map.get(@color_classes, color, "bg-neutral")
  defp border_class(color), do: Map.get(@border_classes, color, "border-neutral")

  defp totals(goals) do
    Enum.reduce(goals, {Decimal.new(0), Decimal.new(0)}, fn goal, {saved_acc, goal_acc} ->
      {Decimal.add(saved_acc, Savings.goal_saved_total(goal)),
       Decimal.add(goal_acc, goal.goal_amount)}
    end)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active_tab={:savings}>
      <div class="space-y-6">
        <div class="flex items-center justify-between">
          <h1 class="text-2xl font-bold">Savings Tracker</h1>
          <button class="btn btn-primary btn-sm" phx-click="new_goal">
            <.icon name="hero-plus" class="size-4" /> New Goal
          </button>
        </div>

        <div class="rounded-xl border border-base-300 bg-base-100 overflow-hidden max-w-md">
          <table class="table w-full">
            <thead>
              <tr>
                <th>Type</th>
                <th class="text-right">Saved</th>
                <th class="text-right">Goal</th>
              </tr>
            </thead>
            <tbody>
              <tr :for={goal <- @goals}>
                <td>{goal.name}</td>
                <td class="text-right">₱{format_money(Savings.goal_saved_total(goal))}</td>
                <td class="text-right">₱{format_money(goal.goal_amount)}</td>
              </tr>
              <tr :if={@goals == []}>
                <td colspan="3" class="text-center opacity-60 py-3">No savings goals yet</td>
              </tr>
              <tr :if={@goals != []} class="font-bold border-t-2 border-base-300">
                <td>Total</td>
                <td class="text-right">₱{format_money(elem(totals(@goals), 0))}</td>
                <td class="text-right">₱{format_money(elem(totals(@goals), 1))}</td>
              </tr>
            </tbody>
          </table>
        </div>

        <div class="grid grid-cols-1 sm:grid-cols-2 xl:grid-cols-3 gap-5">
          <.goal_card :for={goal <- @goals} goal={goal} />
        </div>
      </div>

      <div :if={@show_form} class="modal modal-open">
        <div class="modal-box">
          <h3 class="font-bold text-lg mb-4">
            {if @editing_id, do: "Edit Savings Goal", else: "New Savings Goal"}
          </h3>
          <.form for={@form} id="savings-goal-form" phx-change="validate" phx-submit="save">
            <.input field={@form[:name]} type="text" label="Name" required />
            <.input
              field={@form[:goal_amount]}
              type="number"
              step="0.01"
              label="Goal Amount"
              required
            />
            <.input field={@form[:start_date]} type="date" label="Start Date" required />
            <.input field={@form[:end_date]} type="date" label="End Date" required />
            <.input
              field={@form[:color]}
              type="select"
              label="Color"
              options={Enum.map(SavingsGoal.colors(), &{String.capitalize(&1), &1})}
              required
            />

            <div class="modal-action">
              <button type="button" class="btn btn-ghost" phx-click="cancel">Cancel</button>
              <.button phx-disable-with="Saving...">
                {if @editing_id, do: "Save Changes", else: "Create Goal"}
              </.button>
            </div>
          </.form>
        </div>
        <div class="modal-backdrop" phx-click="cancel"></div>
      </div>

      <.confirm_modal
        show={@confirm_delete_id}
        confirm_event="delete_goal"
        confirm_value={@confirm_delete_id}
        cancel_event="cancel_delete"
      >
        Delete this savings goal? This can't be undone.
      </.confirm_modal>
    </Layouts.app>
    """
  end

  attr :goal, :map, required: true

  defp goal_card(assigns) do
    saved = Savings.goal_saved_total(assigns.goal)
    percentage = Savings.goal_percentage(assigns.goal)
    remaining = Decimal.sub(assigns.goal.goal_amount, saved) |> Decimal.max(Decimal.new(0))

    assigns = assign(assigns, saved: saved, percentage: percentage, remaining: remaining)

    ~H"""
    <div class={[
      "rounded-xl border border-base-300 border-l-4 bg-base-100 overflow-hidden",
      border_class(@goal.color)
    ]}>
      <div class="px-4 py-3 flex items-center justify-between border-b border-base-300 bg-base-200">
        <h3 class="font-bold">{@goal.name}</h3>
        <div class="flex items-center gap-2">
          <button
            class="opacity-60 hover:opacity-100"
            phx-click="edit_goal"
            phx-value-id={@goal.id}
          >
            <.icon name="hero-pencil-square" class="size-4" />
          </button>
          <button
            class="opacity-60 hover:opacity-100"
            phx-click="request_delete_goal"
            phx-value-id={@goal.id}
          >
            <.icon name="hero-trash" class="size-4" />
          </button>
        </div>
      </div>

      <div class="p-4 space-y-3">
        <div class="grid grid-cols-2 gap-2 text-sm">
          <div>
            <p class="opacity-60">Goal Amount</p>
            <p class="font-semibold">₱{format_money(@goal.goal_amount)}</p>
          </div>
          <div>
            <p class="opacity-60">Percentage Saved</p>
            <p class="font-semibold">{@percentage}%</p>
          </div>
          <div>
            <p class="opacity-60">Start Date</p>
            <p class="font-semibold">{@goal.start_date}</p>
          </div>
          <div>
            <p class="opacity-60">End Date</p>
            <p class="font-semibold">{@goal.end_date}</p>
          </div>
        </div>

        <div class="w-full bg-base-200 rounded-full h-2">
          <div
            class={["h-2 rounded-full", color_class(@goal.color)]}
            style={"width: #{@percentage}%"}
          />
        </div>

        <div class="flex justify-between text-sm font-semibold">
          <span>₱{format_money(@saved)} saved</span>
          <span>₱{format_money(@remaining)} left</span>
        </div>

        <%!-- Whether the panel is open lives only in the browser. Without
             ignore_attributes, every re-render (e.g. after ticking a month)
             patches the element back to the server markup, which has no
             `open`, and the panel collapses (F7). --%>
        <details
          id={"goal-#{@goal.id}-plan"}
          class="mt-2"
          phx-mounted={JS.ignore_attributes("open")}
        >
          <summary class="cursor-pointer text-sm font-semibold opacity-70 hover:opacity-100">
            Plan &amp; Track
          </summary>
          <table class="table table-sm w-full mt-2">
            <thead>
              <tr>
                <th>Month</th>
                <th class="text-right">Amount</th>
                <th class="text-center">Status</th>
              </tr>
            </thead>
            <tbody>
              <tr :for={plan <- @goal.savings_plans}>
                <td>{Calendar.strftime(plan.month, "%B %Y")}</td>
                <td class="text-right">₱{format_money(plan.planned_amount)}</td>
                <td class="text-center">
                  <input
                    type="checkbox"
                    class="checkbox checkbox-sm"
                    checked={plan.saved}
                    phx-click="toggle_plan"
                    phx-value-plan-id={plan.id}
                  />
                </td>
              </tr>
            </tbody>
          </table>
        </details>
      </div>
    </div>
    """
  end
end
