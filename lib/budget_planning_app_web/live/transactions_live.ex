defmodule BudgetPlanningAppWeb.TransactionsLive do
  use BudgetPlanningAppWeb, :live_view

  alias BudgetPlanningApp.Budgeting
  alias BudgetPlanningApp.Budgeting.Transaction

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:categories, Budgeting.list_categories(socket.assigns.current_scope))
     |> assign(:show_form, false)
     |> assign(:editing_id, nil)
     |> assign(:selected_type, "expense")
     |> assign(:form, nil)
     |> stream(:transactions, list_transactions(socket))}
  end

  defp list_transactions(socket) do
    Budgeting.list_transactions_for_all_time(socket.assigns.current_scope)
  end

  @impl true
  def handle_event("new", _params, socket) do
    scope = socket.assigns.current_scope
    changeset = Budgeting.change_transaction(scope, %Transaction{user_id: scope.user.id})

    {:noreply,
     socket
     |> assign(show_form: true, editing_id: nil, selected_type: "expense")
     |> assign_form(changeset)}
  end

  def handle_event("edit", %{"id" => id}, socket) do
    transaction = Budgeting.get_transaction!(socket.assigns.current_scope, id)
    changeset = Budgeting.change_transaction(socket.assigns.current_scope, transaction)

    {:noreply,
     socket
     |> assign(
       show_form: true,
       editing_id: transaction.id,
       selected_type: to_string(transaction.type)
     )
     |> assign_form(changeset)}
  end

  def handle_event("cancel", _params, socket) do
    {:noreply, assign(socket, show_form: false, form: nil, editing_id: nil)}
  end

  def handle_event("validate", %{"transaction" => params}, socket) do
    transaction = current_transaction(socket)

    changeset =
      Budgeting.change_transaction(socket.assigns.current_scope, transaction, params)
      |> Map.put(:action, :validate)

    selected_type = Map.get(params, "type", socket.assigns.selected_type)

    {:noreply, socket |> assign(:selected_type, selected_type) |> assign_form(changeset)}
  end

  def handle_event("save", %{"transaction" => params}, socket) do
    scope = socket.assigns.current_scope

    result =
      case socket.assigns.editing_id do
        nil -> Budgeting.create_transaction(scope, params)
        id -> Budgeting.update_transaction(scope, Budgeting.get_transaction!(scope, id), params)
      end

    case result do
      {:ok, _transaction} ->
        {:noreply,
         socket
         |> put_flash(:info, "Transaction saved")
         |> assign(show_form: false, form: nil, editing_id: nil)
         |> stream(:transactions, list_transactions(socket), reset: true)}

      {:error, changeset} ->
        {:noreply, assign_form(socket, changeset)}
    end
  end

  def handle_event("delete", %{"id" => id}, socket) do
    scope = socket.assigns.current_scope
    transaction = Budgeting.get_transaction!(scope, id)
    {:ok, _} = Budgeting.delete_transaction(scope, transaction)

    {:noreply,
     socket
     |> put_flash(:info, "Transaction deleted")
     |> stream_delete(:transactions, transaction)}
  end

  defp current_transaction(socket) do
    case socket.assigns.editing_id do
      nil -> %Transaction{user_id: socket.assigns.current_scope.user.id}
      id -> Budgeting.get_transaction!(socket.assigns.current_scope, id)
    end
  end

  defp assign_form(socket, changeset), do: assign(socket, :form, to_form(changeset))

  defp category_options(categories, selected_type) do
    categories
    |> Enum.filter(&(to_string(&1.kind) == selected_type))
    |> Enum.map(&{&1.name, &1.id})
  end

  defp type_badge_class("income"), do: "badge badge-success badge-soft"
  defp type_badge_class("expense"), do: "badge badge-error badge-soft"
  defp type_badge_class(type), do: type_badge_class(to_string(type))

  defp format_money(decimal) do
    decimal
    |> Decimal.round(2)
    |> Decimal.to_string(:normal)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active_tab={:transactions}>
      <div class="space-y-4">
        <div class="flex items-center justify-between">
          <h1 class="text-2xl font-bold">Transactions</h1>
          <button class="btn btn-primary btn-sm" phx-click="new">
            <.icon name="hero-plus" class="size-4" /> Add Transaction
          </button>
        </div>

        <div class="rounded-xl border border-base-300 bg-base-100 overflow-x-auto">
          <table class="table w-full">
            <thead>
              <tr>
                <th>Date</th>
                <th>Type</th>
                <th>Category</th>
                <th class="text-right">Amount</th>
                <th>Description</th>
                <th class="text-right">Actions</th>
              </tr>
            </thead>
            <tbody id="transactions" phx-update="stream">
              <tr :for={{id, transaction} <- @streams.transactions} id={id}>
                <td>{transaction.date}</td>
                <td><span class={type_badge_class(transaction.type)}>{transaction.type}</span></td>
                <td>{transaction.category.name}</td>
                <td class="text-right">₱{format_money(transaction.amount)}</td>
                <td>{transaction.description}</td>
                <td class="text-right space-x-2">
                  <button class="btn btn-ghost btn-xs" phx-click="edit" phx-value-id={transaction.id}>
                    <.icon name="hero-pencil-square" class="size-4" />
                  </button>
                  <button
                    class="btn btn-ghost btn-xs text-error"
                    phx-click="delete"
                    phx-value-id={transaction.id}
                    data-confirm="Delete this transaction?"
                  >
                    <.icon name="hero-trash" class="size-4" />
                  </button>
                </td>
              </tr>
            </tbody>
          </table>
          <div id="transactions-empty" class="hidden only:block p-8 text-center opacity-60">
            No transactions yet. Click "Add Transaction" to record your first one.
          </div>
        </div>
      </div>

      <div :if={@show_form} class="modal modal-open">
        <div class="modal-box">
          <h3 class="font-bold text-lg mb-4">
            {if @editing_id, do: "Edit Transaction", else: "New Transaction"}
          </h3>
          <.form for={@form} id="transaction-form" phx-change="validate" phx-submit="save">
            <.input field={@form[:date]} type="date" label="Date" required />
            <.input
              field={@form[:type]}
              type="select"
              label="Type"
              options={[Income: "income", Expense: "expense"]}
              required
            />
            <.input
              field={@form[:category_id]}
              type="select"
              label="Category"
              prompt="Select a category"
              options={category_options(@categories, @selected_type)}
              required
            />
            <.input field={@form[:amount]} type="number" step="0.01" label="Amount" required />
            <.input field={@form[:description]} type="text" label="Description" />

            <div class="modal-action">
              <button type="button" class="btn btn-ghost" phx-click="cancel">Cancel</button>
              <.button phx-disable-with="Saving...">Save Transaction</.button>
            </div>
          </.form>
        </div>
        <div class="modal-backdrop" phx-click="cancel"></div>
      </div>
    </Layouts.app>
    """
  end
end
