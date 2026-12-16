defmodule BudgetPlanningAppWeb.DashboardLive do
  use BudgetPlanningAppWeb, :live_view

  alias BudgetPlanningApp.Budgeting
  alias BudgetPlanningApp.Accounts.User

  @group_labels %{
    bills: "Bills",
    debt: "Debt",
    other_expenses: "Other Expenses",
    savings: "Savings"
  }

  @group_colors %{
    bills: "var(--color-group-bills)",
    debt: "var(--color-group-debt)",
    other_expenses: "var(--color-group-other_expenses)",
    savings: "var(--color-group-savings)"
  }

  @months ~w(January February March April May June July August September October November December)

  @impl true
  def mount(_params, _session, socket) do
    today = User.local_today(socket.assigns.current_scope.user)

    {:ok,
     socket
     |> assign(:today, today)
     |> assign(:year, today.year)
     |> assign(:month, today.month)
     |> assign(:selected_start, nil)
     |> assign(:selected_end, nil)
     |> assign(:selected_transactions, [])
     |> load_summary()}
  end

  @impl true
  def handle_event("prev_month", _params, socket) do
    {year, month} = shift_month(socket.assigns.year, socket.assigns.month, -1)
    {:noreply, socket |> assign(year: year, month: month) |> clear_selection() |> load_summary()}
  end

  def handle_event("next_month", _params, socket) do
    {year, month} = shift_month(socket.assigns.year, socket.assigns.month, 1)
    {:noreply, socket |> assign(year: year, month: month) |> clear_selection() |> load_summary()}
  end

  # Clicking a day: no active selection (or a completed range already showing)
  # starts a fresh single-date selection; clicking the same day again clears
  # it; clicking a second, different day completes the range, in whichever
  # order the two days were clicked.
  def handle_event("select_date", %{"day" => day_str}, socket) do
    date = Date.new!(socket.assigns.year, socket.assigns.month, String.to_integer(day_str))

    socket =
      case {socket.assigns.selected_start, socket.assigns.selected_end} do
        {nil, _} ->
          assign(socket, selected_start: date, selected_end: nil)

        {^date, nil} ->
          assign(socket, selected_start: nil, selected_end: nil)

        {start_date, nil} ->
          {from, to} = Enum.min_max([start_date, date], Date)
          assign(socket, selected_start: from, selected_end: to)

        _completed_range ->
          assign(socket, selected_start: date, selected_end: nil)
      end

    {:noreply, socket |> load_summary() |> load_selected_transactions()}
  end

  def handle_event("clear_selection", _params, socket) do
    {:noreply, socket |> clear_selection() |> load_summary()}
  end

  defp clear_selection(socket) do
    assign(socket, selected_start: nil, selected_end: nil, selected_transactions: [])
  end

  defp shift_month(year, month, delta) do
    {:ok, date} = Date.new(year, month, 1)
    shifted = Date.shift(date, month: delta)
    {shifted.year, shifted.month}
  end

  # Selection-aware: with no calendar selection this is the whole displayed
  # month, same as before; with a selection active, every figure on the page
  # (stat cards, donut, cash flow, group tables) scopes to it instead, so the
  # dashboard never shows month-wide numbers next to a range-filtered list.
  defp load_summary(socket) do
    %{
      year: year,
      month: month,
      current_scope: scope,
      selected_start: start_date,
      selected_end: end_date
    } = socket.assigns

    summary =
      case start_date do
        nil -> Budgeting.monthly_summary(scope, year, month)
        _ -> Budgeting.summary_for_range(scope, start_date, end_date || start_date)
      end

    assign(socket, :summary, summary)
  end

  defp load_selected_transactions(socket) do
    case socket.assigns.selected_start do
      nil ->
        assign(socket, :selected_transactions, [])

      start_date ->
        end_date = socket.assigns.selected_end || start_date

        transactions =
          Budgeting.list_transactions_for_range(
            socket.assigns.current_scope,
            start_date,
            end_date
          )

        assign(socket, :selected_transactions, transactions)
    end
  end

  defp month_name(month), do: Enum.at(@months, month - 1)

  defp group_label(group), do: Map.fetch!(@group_labels, group)
  defp group_color(group), do: Map.fetch!(@group_colors, group)

  defp donut_style(groups) do
    total =
      groups
      |> Map.values()
      |> Enum.reduce(Decimal.new(0), &Decimal.add(&1.total_actual, &2))

    if Decimal.compare(total, 0) == :gt do
      {segments, _} =
        Enum.reduce(groups, {[], Decimal.new(0)}, fn {group, %{total_actual: actual}},
                                                     {segs, acc} ->
          if Decimal.compare(actual, 0) == :gt do
            start_pct = acc |> Decimal.div(total) |> Decimal.mult(100)
            acc = Decimal.add(acc, actual)
            end_pct = acc |> Decimal.div(total) |> Decimal.mult(100)

            seg =
              "#{group_color(group)} #{Decimal.round(start_pct, 2)}% #{Decimal.round(end_pct, 2)}%"

            {[seg | segs], acc}
          else
            {segs, acc}
          end
        end)

      "background: conic-gradient(#{Enum.join(Enum.reverse(segments), ", ")});"
    else
      "background: var(--color-base-300);"
    end
  end

  defp calendar_weeks(year, month) do
    {:ok, first_day} = Date.new(year, month, 1)
    days_in_month = Date.days_in_month(first_day)
    lead_blanks = rem(Date.day_of_week(first_day), 7)

    days =
      Enum.map(1..days_in_month, fn day ->
        %{day: day, date: Date.new!(year, month, day), blank?: false}
      end)

    # List.duplicate, not Enum.map(1..lead_blanks, ...): for a month starting on
    # a Sunday lead_blanks is 0, and 1..0 is a *descending* range [1, 0] in
    # Elixir, which produced two blanks and pushed the whole month two columns
    # right.
    blanks = List.duplicate(%{day: nil, date: nil, blank?: true}, lead_blanks)

    (blanks ++ days)
    |> Enum.chunk_every(
      7,
      7,
      Stream.repeatedly(fn -> %{day: nil, date: nil, blank?: true} end) |> Enum.take(6)
    )
    |> Enum.take_while(fn week -> Enum.any?(week, &(!&1.blank?)) end)
  end

  # Selection state -> which visual role a calendar day plays. `:selected`
  # covers both endpoints of a range and a lone selected date; `:between`
  # is a day strictly inside a completed range.
  defp day_status(_date, nil, _end_date), do: :none
  defp day_status(date, start_date, nil), do: if(date == start_date, do: :selected, else: :none)

  defp day_status(date, start_date, end_date) do
    cond do
      date == start_date or date == end_date -> :selected
      Date.compare(date, start_date) == :gt and Date.compare(date, end_date) == :lt -> :between
      true -> :none
    end
  end

  # Selection (primary, high emphasis) and "today" (secondary, an ambient
  # marker) are deliberately different roles so the two never look the same.
  defp day_classes(date, selected_start, selected_end, today) do
    status = day_status(date, selected_start, selected_end)

    [
      "inline-flex items-center justify-center size-7 rounded-full cursor-pointer transition-colors",
      status == :selected && "bg-primary text-primary-content font-bold",
      status == :between && "bg-primary/15",
      status == :none && date == today && "ring-2 ring-secondary text-secondary font-bold",
      status == :none && date != today && "hover:bg-base-200"
    ]
  end

  defp selection_label(start_date, nil), do: Calendar.strftime(start_date, "%B %-d, %Y")

  defp selection_label(start_date, end_date) do
    Calendar.strftime(start_date, "%B %-d") <> " – " <> Calendar.strftime(end_date, "%B %-d, %Y")
  end

  attr :label, :string, required: true
  attr :value, Decimal, required: true
  attr :tone, :string, default: "base"

  defp stat_card(assigns) do
    ~H"""
    <div class={[
      "rounded-xl p-4 shadow-sm border",
      @tone == "income" && "bg-[var(--color-income)]/10 border-[var(--color-income)]/30",
      @tone == "expense" && "bg-[var(--color-expense)]/10 border-[var(--color-expense)]/30",
      @tone == "info" && "bg-info/10 border-info/30",
      @tone == "base" && "bg-base-100 border-base-300"
    ]}>
      <p class={[
        "text-xs font-semibold uppercase tracking-wide",
        @tone == "income" && "text-[var(--color-income)]",
        @tone == "expense" && "text-[var(--color-expense)]",
        @tone == "info" && "text-info",
        @tone == "base" && "opacity-70"
      ]}>
        {@label}
      </p>
      <p class="text-2xl font-bold mt-1">₱{format_money(@value)}</p>
    </div>
    """
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active_tab={:dashboard}>
      <div class="space-y-6">
        <div class="flex items-center justify-between">
          <div>
            <h1 class="text-2xl font-bold">Monthly Overview</h1>
            <p :if={@selected_start} class="text-sm opacity-70">
              Showing totals for {selection_label(@selected_start, @selected_end)}
            </p>
          </div>
          <div class="flex items-center gap-2">
            <button class="btn btn-sm btn-ghost" phx-click="prev_month" aria-label="Previous month">
              <.icon name="hero-chevron-left" class="size-4" />
            </button>
            <span class="font-semibold w-40 text-center">{month_name(@month)} {@year}</span>
            <button class="btn btn-sm btn-ghost" phx-click="next_month" aria-label="Next month">
              <.icon name="hero-chevron-right" class="size-4" />
            </button>
          </div>
        </div>

        <div class="grid grid-cols-1 sm:grid-cols-3 gap-4">
          <.stat_card label="Income" value={@summary.income_total} tone="income" />
          <.stat_card label="Expense" value={@summary.expense_total} tone="expense" />
          <.stat_card label="Balance" value={@summary.balance} tone="base" />
        </div>

        <div class="grid grid-cols-1 lg:grid-cols-3 gap-6">
          <div class="lg:col-span-1 rounded-xl border border-base-300 bg-base-100 p-4">
            <h2 class="font-semibold mb-3">{month_name(@month)} {@year}</h2>
            <div id="calendar-grid" class="grid grid-cols-7 gap-1 text-center text-xs">
              <div :for={d <- ~w(Sun Mon Tue Wed Thu Fri Sat)} class="font-semibold opacity-60 py-1">
                {d}
              </div>
              <%= for week <- calendar_weeks(@year, @month) do %>
                <div :for={cell <- week} class="py-1">
                  <button
                    :if={!cell.blank?}
                    type="button"
                    phx-click="select_date"
                    phx-value-day={cell.day}
                    aria-pressed={day_status(cell.date, @selected_start, @selected_end) == :selected}
                    class={day_classes(cell.date, @selected_start, @selected_end, @today)}
                  >
                    {cell.day}
                  </button>
                </div>
              <% end %>
            </div>
            <p class="text-xs opacity-60 mt-2">
              Click a day to see its transactions, or a second day for a range.
            </p>
          </div>

          <div class="lg:col-span-1 rounded-xl border border-base-300 bg-base-100 p-4">
            <h2 class="font-semibold mb-3">Expense Breakdown</h2>
            <div class="flex items-center gap-6">
              <div class="size-32 rounded-full shrink-0" style={donut_style(@summary.groups)}>
                <div class="size-32 rounded-full flex items-center justify-center">
                  <div class="size-16 rounded-full bg-base-100 flex items-center justify-center text-xs font-semibold">
                    ₱{format_money(@summary.expense_total)}
                  </div>
                </div>
              </div>
              <!-- The group's colour is carried by the label text rather than a
                   leading dot: on a wrapped two-line entry the dot sat centred
                   against the block instead of lining up with the first line. -->
              <ul class="text-sm space-y-1">
                <li :for={{group, data} <- @summary.groups}>
                  <span class="font-medium" style={"color:#{group_color(group)}"}>{group_label(group)}:</span>
                  ₱{format_money(data.total_actual)}
                </li>
              </ul>
            </div>
          </div>

          <div class="lg:col-span-1 rounded-xl border border-base-300 bg-base-100 p-4">
            <h2 class="font-semibold mb-3">Cash Flow</h2>
            <div class="flex items-end gap-8 h-40 px-4">
              <div class="flex flex-col items-center gap-2 flex-1">
                <span class="text-xs font-semibold">₱{format_money(@summary.income_total)}</span>
                <div
                  class="w-full bg-[var(--color-income)] rounded-t-md"
                  style={"height: #{bar_height(@summary.income_total, @summary)}%"}
                />
                <span class="text-xs opacity-70">Income</span>
              </div>
              <div class="flex flex-col items-center gap-2 flex-1">
                <span class="text-xs font-semibold">₱{format_money(@summary.expense_total)}</span>
                <div
                  class="w-full bg-[var(--color-expense)] rounded-t-md"
                  style={"height: #{bar_height(@summary.expense_total, @summary)}%"}
                />
                <span class="text-xs opacity-70">Expense</span>
              </div>
            </div>
          </div>
        </div>

        <div
          :if={@selected_start}
          class="rounded-xl border border-base-300 bg-base-100 overflow-hidden"
        >
          <div class="flex items-center justify-between gap-2 px-4 py-2 font-semibold border-b border-base-300 bg-base-200">
            <span>Transactions — {selection_label(@selected_start, @selected_end)}</span>
            <button class="btn btn-ghost btn-xs" phx-click="clear_selection">
              <.icon name="hero-x-mark" class="size-4" /> Clear
            </button>
          </div>
          <table class="table table-sm w-full">
            <thead>
              <tr>
                <th>Date</th>
                <th>Type</th>
                <th>Category</th>
                <th class="text-right">Amount</th>
                <th>Description</th>
              </tr>
            </thead>
            <tbody>
              <tr :for={t <- @selected_transactions}>
                <td>{t.date}</td>
                <td><.transaction_type_badge type={t.type} /></td>
                <td>{t.category.name}</td>
                <td class="text-right">₱{format_money(t.amount)}</td>
                <td>{t.description}</td>
              </tr>
              <tr :if={@selected_transactions == []}>
                <td colspan="5" class="text-center opacity-60 py-3">
                  No transactions in this {if @selected_end, do: "range", else: "day"}.
                </td>
              </tr>
            </tbody>
          </table>
        </div>

        <div class="grid grid-cols-1 lg:grid-cols-2 gap-6">
          <.group_table :for={{group, data} <- @summary.groups} group={group} data={data} />
        </div>
      </div>
    </Layouts.app>
    """
  end

  attr :group, :atom, required: true
  attr :data, :map, required: true

  defp group_table(assigns) do
    ~H"""
    <div
      class="rounded-xl border border-base-300 border-l-4 bg-base-100 overflow-hidden"
      style={"border-left-color:#{group_color(@group)}"}
    >
      <div class="px-4 py-2 font-semibold border-b border-base-300 bg-base-200">
        {group_label(@group)}
      </div>
      <table class="table table-sm w-full">
        <thead>
          <tr>
            <th>Category</th>
            <th class="text-right">Budget</th>
            <th class="text-right">Actual</th>
          </tr>
        </thead>
        <tbody>
          <tr :for={row <- @data.rows}>
            <td>{row.category.name}</td>
            <td class="text-right">₱{format_money(row.budget)}</td>
            <td class={["text-right", over_budget?(row.actual, row.budget) && "text-error"]}>
              <.icon
                :if={over_budget?(row.actual, row.budget)}
                name="hero-exclamation-triangle-mini"
                class="size-3.5 align-text-top"
              /> ₱{format_money(row.actual)}
            </td>
          </tr>
          <tr :if={@data.rows == []}>
            <td colspan="3" class="text-center opacity-60 py-3">No categories yet</td>
          </tr>
          <tr class="font-bold border-t-2 border-base-300">
            <td>Total</td>
            <td class="text-right">₱{format_money(@data.total_budget)}</td>
            <td class={[
              "text-right",
              over_budget?(@data.total_actual, @data.total_budget) && "text-error"
            ]}>
              <.icon
                :if={over_budget?(@data.total_actual, @data.total_budget)}
                name="hero-exclamation-triangle-mini"
                class="size-3.5 align-text-top"
              /> ₱{format_money(@data.total_actual)}
            </td>
          </tr>
        </tbody>
      </table>
    </div>
    """
  end

  # Purely informational — never blocks anything. A category with no budget
  # set (budget == 0) isn't flagged; that's "no budget," not "over budget."
  defp over_budget?(actual, budget) do
    Decimal.compare(budget, 0) == :gt and Decimal.compare(actual, budget) == :gt
  end

  defp bar_height(value, %{income_total: income, expense_total: expense}) do
    max_value = income |> Decimal.max(expense) |> Decimal.max(Decimal.new(1))

    value
    |> Decimal.div(max_value)
    |> Decimal.mult(100)
    |> Decimal.round()
    |> Decimal.to_integer()
    |> max(4)
  end
end
