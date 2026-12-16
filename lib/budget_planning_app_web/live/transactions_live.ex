defmodule BudgetPlanningAppWeb.TransactionsLive do
  use BudgetPlanningAppWeb, :live_view

  alias BudgetPlanningApp.Budgeting
  alias BudgetPlanningApp.Budgeting.Transaction
  alias BudgetPlanningApp.Accounts.User

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:categories, Budgeting.list_categories(socket.assigns.current_scope))
     |> assign(:show_form, false)
     |> assign(:editing_id, nil)
     |> assign(:selected_type, "expense")
     |> assign(:form, nil)
     |> assign(:confirm_delete_id, nil)}
  end

  # Filter keys read straight off the URL's query params (see
  # `apply_transaction_filters/2` in the Budgeting context, which takes this
  # same map). Kept as an ordered list so both the filter form's field order
  # and the "does the URL have any filter at all" check below have one
  # source of truth.
  @filter_keys ["type", "category_id", "date_from", "date_to", "search"]

  # Always runs right after mount (and again on every page-link click, since
  # those patch rather than navigate), so this is the single place the
  # ledger's current page gets loaded — keeps the page number, filters, and
  # view mode bookmarkable, refresh-safe, and usable with the browser's
  # back/forward buttons.
  @impl true
  def handle_params(params, _uri, socket) do
    per_page = if params["view"] == "all", do: :all, else: Budgeting.transactions_per_page()
    filters = Map.take(params, @filter_keys)

    {:noreply,
     socket
     |> assign(:filters, filters)
     |> assign(:filter_form, to_form(filters, as: "filter"))
     |> load_page(parse_page(params["page"]), per_page, filters)}
  end

  defp parse_page(nil), do: 1

  defp parse_page(str) do
    case Integer.parse(str) do
      {page, _rest} -> page
      :error -> 1
    end
  end

  defp load_page(socket, page, per_page, filters) do
    result =
      Budgeting.list_transactions_page(socket.assigns.current_scope, page, per_page, filters)

    socket
    |> assign(
      page: result.page,
      total_pages: result.total_pages,
      total_count: result.total_count,
      per_page: result.per_page,
      range_start: result.range_start,
      range_end: result.range_end
    )
    |> stream(:transactions, result.transactions, reset: true)
  end

  # Non-blank filters, to fold into pagination/view links so switching pages
  # or "View all" never silently drops the active filters.
  defp active_filter_params(filters) do
    filters
    |> Enum.reject(fn {_key, value} -> value in [nil, ""] end)
    |> Map.new()
  end

  @impl true
  def handle_event("new", _params, socket) do
    scope = socket.assigns.current_scope

    # The type must be set here, to the same value as selected_type below.
    # Left nil, the Type select has no selected option, so the browser shows
    # (and later submits) its first option, Income, while the Category list
    # is built for Expense (F3).
    changeset =
      Budgeting.change_transaction(scope, %Transaction{
        user_id: scope.user.id,
        date: User.local_today(scope.user),
        type: :expense
      })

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
         |> load_page(socket.assigns.page, socket.assigns.per_page, socket.assigns.filters)}

      {:error, changeset} ->
        {:noreply, assign_form(socket, changeset)}
    end
  end

  def handle_event("request_delete", %{"id" => id}, socket) do
    {:noreply, assign(socket, :confirm_delete_id, id)}
  end

  def handle_event("cancel_delete", _params, socket) do
    {:noreply, assign(socket, :confirm_delete_id, nil)}
  end

  def handle_event("delete", %{"id" => id}, socket) do
    scope = socket.assigns.current_scope
    transaction = Budgeting.get_transaction!(scope, id)
    {:ok, _} = Budgeting.delete_transaction(scope, transaction)

    # Reload rather than stream_delete: removing a row can shift the total
    # page count (e.g. deleting the last item on the last page), and only a
    # fresh load_page/3 keeps @total_pages and the page itself correct.
    {:noreply,
     socket
     |> put_flash(:info, "Transaction deleted")
     |> assign(:confirm_delete_id, nil)
     |> load_page(socket.assigns.page, socket.assigns.per_page, socket.assigns.filters)}
  end

  # Fires on every filter-field change (phx-change on the filter form).
  # Patches the URL rather than reloading in place, dropping any `page` so
  # a filter change always lands back on page 1 — a stale page number from
  # before the filter would otherwise render an empty or truncated page.
  def handle_event("filter", %{"filter" => filter_params}, socket) do
    query =
      filter_params
      |> Map.take(@filter_keys)
      |> active_filter_params()
      |> Map.merge(view_param(socket))

    {:noreply, push_patch(socket, to: ~p"/transactions?#{query}")}
  end

  def handle_event("clear_filters", _params, socket) do
    {:noreply, push_patch(socket, to: ~p"/transactions?#{view_param(socket)}")}
  end

  defp view_param(socket) do
    if socket.assigns.per_page == :all, do: %{"view" => "all"}, else: %{}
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

  # Unlike the transaction form's category_options/2, the filter bar's
  # category dropdown isn't paired with a type selector the user has
  # necessarily set yet, so it lists every category regardless of kind
  # rather than needing "type" filtered first.
  defp category_options_all(categories) do
    Enum.map(categories, &{&1.name, &1.id})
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

        <.form
          for={@filter_form}
          id="transaction-filters"
          phx-change="filter"
          class="flex flex-wrap items-end gap-3 rounded-xl border border-base-300 bg-base-100 p-4"
        >
          <div class="w-36">
            <.input field={@filter_form[:date_from]} type="date" label="From" />
          </div>
          <div class="w-36">
            <.input field={@filter_form[:date_to]} type="date" label="To" />
          </div>
          <div class="w-36">
            <.input
              field={@filter_form[:type]}
              type="select"
              label="Type"
              prompt="All types"
              options={[Income: "income", Expense: "expense"]}
            />
          </div>
          <div class="w-48">
            <.input
              field={@filter_form[:category_id]}
              type="select"
              label="Category"
              prompt="All categories"
              options={category_options_all(@categories)}
            />
          </div>
          <div class="min-w-40 flex-1">
            <.input field={@filter_form[:search]} type="text" label="Description contains" />
          </div>
          <button
            :if={active_filter_params(@filters) != %{}}
            type="button"
            class="btn btn-ghost btn-sm"
            phx-click="clear_filters"
          >
            Clear filters
          </button>
        </.form>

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
                <td><.transaction_type_badge type={transaction.type} /></td>
                <td>{transaction.category.name}</td>
                <td class="text-right">₱{format_money(transaction.amount)}</td>
                <td>{transaction.description}</td>
                <td class="text-right space-x-2">
                  <button class="btn btn-ghost btn-xs" phx-click="edit" phx-value-id={transaction.id}>
                    <.icon name="hero-pencil-square" class="size-4" />
                  </button>
                  <button
                    class="btn btn-ghost btn-xs text-error"
                    phx-click="request_delete"
                    phx-value-id={transaction.id}
                  >
                    <.icon name="hero-trash" class="size-4" />
                  </button>
                </td>
              </tr>
            </tbody>
          </table>
          <div id="transactions-empty" class="hidden only:block p-8 text-center opacity-60">
            <%= if active_filter_params(@filters) != %{} do %>
              No transactions match these filters.
            <% else %>
              No transactions yet. Click "Add Transaction" to record your first one.
            <% end %>
          </div>
        </div>

        <div :if={@total_count > 0} class="flex items-center justify-between">
          <span class="text-sm opacity-70">
            Showing {@range_start}–{@range_end} of {@total_count} transactions
          </span>
          <div class="flex items-center gap-2">
            <%= if @per_page != :all and @total_pages > 1 do %>
              <.link
                :if={@page > 1}
                patch={
                  ~p"/transactions?#{Map.put(active_filter_params(@filters), "page", @page - 1)}"
                }
                class="btn btn-sm btn-ghost"
              >
                <.icon name="hero-chevron-left" class="size-4" /> Prev
              </.link>
              <button :if={@page <= 1} class="btn btn-sm btn-ghost" disabled>
                <.icon name="hero-chevron-left" class="size-4" /> Prev
              </button>

              <span class="font-semibold text-sm px-2">Page {@page} of {@total_pages}</span>

              <.link
                :if={@page < @total_pages}
                patch={
                  ~p"/transactions?#{Map.put(active_filter_params(@filters), "page", @page + 1)}"
                }
                class="btn btn-sm btn-ghost"
              >
                Next <.icon name="hero-chevron-right" class="size-4" />
              </.link>
              <button :if={@page >= @total_pages} class="btn btn-sm btn-ghost" disabled>
                Next <.icon name="hero-chevron-right" class="size-4" />
              </button>
            <% end %>

            <.link
              :if={@per_page == :all}
              patch={~p"/transactions?#{active_filter_params(@filters)}"}
              class="btn btn-sm btn-ghost"
            >
              Paginate
            </.link>
            <.link
              :if={@per_page != :all and @total_pages > 1}
              patch={~p"/transactions?#{Map.put(active_filter_params(@filters), "view", "all")}"}
              class="btn btn-sm btn-ghost"
            >
              View all
            </.link>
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

      <.confirm_modal
        show={@confirm_delete_id}
        confirm_event="delete"
        confirm_value={@confirm_delete_id}
        cancel_event="cancel_delete"
      >
        Delete this transaction? This can't be undone.
      </.confirm_modal>
    </Layouts.app>
    """
  end
end
