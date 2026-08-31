defmodule BudgetPlanningAppWeb.DashboardLive do
  use BudgetPlanningAppWeb, :live_view

  alias BudgetPlanningApp.Budgeting

  @group_labels %{
    bills: "Bills",
    debt: "Debt",
    other_expenses: "Other Expenses",
    savings: "Savings"
  }

  @group_colors %{
    bills: "#f472b6",
    debt: "#fb923c",
    other_expenses: "#a78bfa",
    savings: "#34d399"
  }

  @months ~w(January February March April May June July August September October November December)

  @impl true
  def mount(_params, _session, socket) do
    today = Date.utc_today()

    {:ok,
     socket
     |> assign(:year, today.year)
     |> assign(:month, today.month)
     |> load_summary()}
  end

  @impl true
  def handle_event("prev_month", _params, socket) do
    {year, month} = shift_month(socket.assigns.year, socket.assigns.month, -1)
    {:noreply, socket |> assign(year: year, month: month) |> load_summary()}
  end

  def handle_event("next_month", _params, socket) do
    {year, month} = shift_month(socket.assigns.year, socket.assigns.month, 1)
    {:noreply, socket |> assign(year: year, month: month) |> load_summary()}
  end

  defp shift_month(year, month, delta) do
    {:ok, date} = Date.new(year, month, 1)
    shifted = Date.shift(date, month: delta)
    {shifted.year, shifted.month}
  end

  defp load_summary(socket) do
    %{year: year, month: month, current_scope: scope} = socket.assigns
    summary = Budgeting.monthly_summary(scope, year, month)
    assign(socket, :summary, summary)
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
      "background: #e5e7eb;"
    end
  end

  defp calendar_weeks(year, month) do
    {:ok, first_day} = Date.new(year, month, 1)
    days_in_month = Date.days_in_month(first_day)
    lead_blanks = rem(Date.day_of_week(first_day), 7)

    days = Enum.map(1..days_in_month, &%{day: &1, blank?: false})
    blanks = Enum.map(1..lead_blanks, fn _ -> %{day: nil, blank?: true} end)

    (blanks ++ days)
    |> Enum.chunk_every(
      7,
      7,
      Stream.repeatedly(fn -> %{day: nil, blank?: true} end) |> Enum.take(6)
    )
    |> Enum.take_while(fn week -> Enum.any?(week, &(!&1.blank?)) end)
  end

  attr :label, :string, required: true
  attr :value, Decimal, required: true
  attr :color, :string, default: "base"

  defp stat_card(assigns) do
    ~H"""
    <div class={[
      "rounded-xl p-4 shadow-sm border",
      @color == "green" && "bg-emerald-50 border-emerald-200 text-emerald-900",
      @color == "red" && "bg-rose-50 border-rose-200 text-rose-900",
      @color == "blue" && "bg-sky-50 border-sky-200 text-sky-900",
      @color == "base" && "bg-base-100 border-base-300"
    ]}>
      <p class="text-xs font-semibold uppercase tracking-wide opacity-70">{@label}</p>
      <p class="text-2xl font-bold mt-1">₱{format_money(@value)}</p>
    </div>
    """
  end

  defp format_money(decimal) do
    decimal
    |> Decimal.round(2)
    |> Decimal.to_string(:normal)
    |> then(fn str ->
      [whole, cents] = String.split(str <> ".00", ".") |> Enum.take(2)

      whole
      |> String.to_integer()
      |> Integer.to_charlist()
      |> Enum.reverse()
      |> Enum.chunk_every(3)
      |> Enum.map(&Enum.reverse/1)
      |> Enum.reverse()
      |> Enum.map(&to_string/1)
      |> Enum.join(",")
      |> Kernel.<>("." <> String.pad_trailing(String.slice(cents, 0, 2), 2, "0"))
    end)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active_tab={:dashboard}>
      <div class="space-y-6">
        <div class="flex items-center justify-between">
          <h1 class="text-2xl font-bold">Monthly Overview</h1>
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
          <.stat_card label="Income" value={@summary.income_total} color="green" />
          <.stat_card label="Expense" value={@summary.expense_total} color="red" />
          <.stat_card label="Balance" value={@summary.balance} color="blue" />
        </div>

        <div class="grid grid-cols-1 lg:grid-cols-3 gap-6">
          <div class="lg:col-span-1 rounded-xl border border-base-300 bg-base-100 p-4">
            <h2 class="font-semibold mb-3">{month_name(@month)} {@year}</h2>
            <div class="grid grid-cols-7 gap-1 text-center text-xs">
              <div :for={d <- ~w(Sun Mon Tue Wed Thu Fri Sat)} class="font-semibold opacity-60 py-1">
                {d}
              </div>
              <%= for week <- calendar_weeks(@year, @month) do %>
                <div :for={cell <- week} class="py-1">
                  <span
                    :if={!cell.blank?}
                    class={[
                      "inline-flex items-center justify-center size-7 rounded-full",
                      today?(@year, @month, cell.day) && "bg-primary text-primary-content font-bold"
                    ]}
                  >
                    {cell.day}
                  </span>
                </div>
              <% end %>
            </div>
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
              <ul class="text-sm space-y-1">
                <li :for={{group, data} <- @summary.groups} class="flex items-center gap-2">
                  <span class="size-3 rounded-full" style={"background:#{group_color(group)}"} />
                  {group_label(group)}: ₱{format_money(data.total_actual)}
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
                  class="w-full bg-emerald-400 rounded-t-md"
                  style={"height: #{bar_height(@summary.income_total, @summary)}%"}
                />
                <span class="text-xs opacity-70">Income</span>
              </div>
              <div class="flex flex-col items-center gap-2 flex-1">
                <span class="text-xs font-semibold">₱{format_money(@summary.expense_total)}</span>
                <div
                  class="w-full bg-rose-400 rounded-t-md"
                  style={"height: #{bar_height(@summary.expense_total, @summary)}%"}
                />
                <span class="text-xs opacity-70">Expense</span>
              </div>
            </div>
          </div>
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
    <div class="rounded-xl border border-base-300 bg-base-100 overflow-hidden">
      <div class="px-4 py-2 font-semibold text-white" style={"background:#{group_color(@group)}"}>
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
            <td class="text-right">₱{format_money(row.actual)}</td>
          </tr>
          <tr :if={@data.rows == []}>
            <td colspan="3" class="text-center opacity-60 py-3">No categories yet</td>
          </tr>
          <tr class="font-bold border-t-2 border-base-300">
            <td>Total</td>
            <td class="text-right">₱{format_money(@data.total_budget)}</td>
            <td class="text-right">₱{format_money(@data.total_actual)}</td>
          </tr>
        </tbody>
      </table>
    </div>
    """
  end

  defp today?(year, month, day) do
    today = Date.utc_today()
    today.year == year && today.month == month && today.day == day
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
