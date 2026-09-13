defmodule BudgetPlanningAppWeb.CategoriesLive do
  @moduledoc """
  Add/edit/delete for a user's own categories (backlog item #7).

  Deleting is blocked while any transaction still references the category —
  the button is disabled with a tooltip explaining why, and
  `Budgeting.delete_category/2` refuses it server-side too (see its doc) in
  case a transaction was added in another tab after this page loaded.
  """
  use BudgetPlanningAppWeb, :live_view

  alias BudgetPlanningApp.Budgeting
  alias BudgetPlanningApp.Budgeting.Category

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:show_form, false)
     |> assign(:editing_id, nil)
     |> assign(:selected_kind, "expense")
     |> assign(:form, nil)
     |> assign(:pending_delete, nil)
     |> assign_rows()}
  end

  @impl true
  def handle_event("new", _params, socket) do
    scope = socket.assigns.current_scope

    changeset =
      Budgeting.change_category(scope, %Category{user_id: scope.user.id, kind: :expense})

    {:noreply,
     socket
     |> assign(show_form: true, editing_id: nil, selected_kind: "expense")
     |> assign_form(changeset)}
  end

  def handle_event("edit", %{"id" => id}, socket) do
    scope = socket.assigns.current_scope
    category = Budgeting.get_category!(scope, id)
    changeset = Budgeting.change_category(scope, category)

    {:noreply,
     socket
     |> assign(show_form: true, editing_id: category.id, selected_kind: to_string(category.kind))
     |> assign_form(changeset)}
  end

  def handle_event("cancel", _params, socket) do
    {:noreply, assign(socket, show_form: false, form: nil, editing_id: nil)}
  end

  def handle_event("validate", %{"category" => params}, socket) do
    scope = socket.assigns.current_scope
    category = current_category(socket)

    changeset =
      Budgeting.change_category(scope, category, params)
      |> Map.put(:action, :validate)

    selected_kind = Map.get(params, "kind", socket.assigns.selected_kind)

    {:noreply, socket |> assign(:selected_kind, selected_kind) |> assign_form(changeset)}
  end

  def handle_event("save", %{"category" => params}, socket) do
    scope = socket.assigns.current_scope

    result =
      case socket.assigns.editing_id do
        nil -> Budgeting.create_category(scope, params)
        id -> Budgeting.update_category(scope, Budgeting.get_category!(scope, id), params)
      end

    case result do
      {:ok, _category} ->
        {:noreply,
         socket
         |> put_flash(:info, "Category saved")
         |> assign(show_form: false, form: nil, editing_id: nil)
         |> assign_rows()}

      {:error, changeset} ->
        {:noreply, assign_form(socket, changeset)}
    end
  end

  def handle_event("request_delete", %{"id" => id}, socket) do
    pending = Enum.find(socket.assigns.rows, &(to_string(&1.category.id) == id))

    # The button is already disabled while in_use, but phx-click can still
    # fire from a stale render — refuse it here too rather than opening a
    # confirm modal for a delete that's about to fail.
    if pending && not pending.in_use do
      {:noreply, assign(socket, :pending_delete, pending.category)}
    else
      {:noreply, socket}
    end
  end

  def handle_event("cancel_delete", _params, socket) do
    {:noreply, assign(socket, :pending_delete, nil)}
  end

  def handle_event("delete", %{"id" => id}, socket) do
    scope = socket.assigns.current_scope
    category = Budgeting.get_category!(scope, id)

    case Budgeting.delete_category(scope, category) do
      {:ok, _category} ->
        {:noreply,
         socket
         |> put_flash(:info, "Category deleted")
         |> assign(:pending_delete, nil)
         |> assign_rows()}

      {:error, :category_in_use} ->
        {:noreply,
         socket
         |> put_flash(:error, "#{category.name} still has transactions — remove those first.")
         |> assign(:pending_delete, nil)
         |> assign_rows()}
    end
  end

  defp current_category(socket) do
    case socket.assigns.editing_id do
      nil -> %Category{user_id: socket.assigns.current_scope.user.id}
      id -> Budgeting.get_category!(socket.assigns.current_scope, id)
    end
  end

  defp assign_form(socket, changeset), do: assign(socket, :form, to_form(changeset))

  defp assign_rows(socket) do
    scope = socket.assigns.current_scope
    categories = Budgeting.list_categories(scope)
    in_use_ids = Budgeting.category_ids_in_use(scope)

    rows =
      categories
      |> Enum.sort_by(&{&1.kind, &1.name})
      |> Enum.map(&%{category: &1, in_use: MapSet.member?(in_use_ids, &1.id)})

    assign(socket, :rows, rows)
  end

  defp group_options(kind) do
    kind
    |> to_kind_atom()
    |> Category.groups_for_kind()
    |> Enum.map(&{humanize_group(&1), &1})
  end

  defp to_kind_atom("income"), do: :income
  defp to_kind_atom("expense"), do: :expense
  defp to_kind_atom(_other), do: nil

  defp humanize_group(group) do
    group |> to_string() |> String.replace("_", " ") |> String.capitalize()
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active_tab={:categories}>
      <div class="space-y-4">
        <div class="flex items-center justify-between">
          <h1 class="text-2xl font-bold">Categories</h1>
          <button class="btn btn-primary btn-sm" phx-click="new">
            <.icon name="hero-plus" class="size-4" /> Add Category
          </button>
        </div>

        <div class="rounded-xl border border-base-300 bg-base-100 overflow-x-auto">
          <table class="table w-full">
            <thead>
              <tr>
                <th>Name</th>
                <th>Type</th>
                <th>Group</th>
                <th class="text-right">Default Budget</th>
                <th class="text-right">Actions</th>
              </tr>
            </thead>
            <tbody>
              <tr :for={row <- @rows} id={"category-#{row.category.id}"}>
                <td>{row.category.name}</td>
                <td><.transaction_type_badge type={row.category.kind} /></td>
                <td>{humanize_group(row.category.group)}</td>
                <td class="text-right">
                  <%= if row.category.default_budget do %>
                    ₱{format_money(row.category.default_budget)}
                  <% else %>
                    <span class="opacity-50">—</span>
                  <% end %>
                </td>
                <td class="text-right space-x-2">
                  <button
                    class="btn btn-ghost btn-xs"
                    phx-click="edit"
                    phx-value-id={row.category.id}
                  >
                    <.icon name="hero-pencil-square" class="size-4" />
                  </button>
                  <button
                    class="btn btn-ghost btn-xs text-error"
                    phx-click="request_delete"
                    phx-value-id={row.category.id}
                    disabled={row.in_use}
                    title={
                      row.in_use &&
                        "#{row.category.name} still has transactions — remove those first."
                    }
                  >
                    <.icon name="hero-trash" class="size-4" />
                  </button>
                </td>
              </tr>
            </tbody>
          </table>
          <div :if={@rows == []} class="p-8 text-center opacity-60">
            No categories yet. Click "Add Category" to create your first one.
          </div>
        </div>
      </div>

      <div :if={@show_form} class="modal modal-open">
        <div class="modal-box">
          <h3 class="font-bold text-lg mb-4">
            {if @editing_id, do: "Edit Category", else: "New Category"}
          </h3>
          <.form for={@form} id="category-form" phx-change="validate" phx-submit="save">
            <.input field={@form[:name]} type="text" label="Name" required />
            <.input
              field={@form[:kind]}
              type="select"
              label="Type"
              options={[Income: "income", Expense: "expense"]}
              required
            />
            <.input
              field={@form[:group]}
              type="select"
              label="Group"
              prompt="Select a group"
              options={group_options(@selected_kind)}
              required
            />
            <.input
              field={@form[:default_budget]}
              type="number"
              step="0.01"
              label="Default Budget (optional)"
            />

            <div class="modal-action">
              <button type="button" class="btn btn-ghost" phx-click="cancel">Cancel</button>
              <.button phx-disable-with="Saving...">Save Category</.button>
            </div>
          </.form>
        </div>
        <div class="modal-backdrop" phx-click="cancel"></div>
      </div>

      <.confirm_modal
        show={@pending_delete}
        title="Delete this category?"
        confirm_event="delete"
        confirm_value={@pending_delete && @pending_delete.id}
        cancel_event="cancel_delete"
      >
        {@pending_delete && @pending_delete.name} will be removed permanently. This can't be undone.
      </.confirm_modal>
    </Layouts.app>
    """
  end
end
