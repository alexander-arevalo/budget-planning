# Budget Planner

A personal budgeting web app: track income and expenses against monthly
budgets by category, plan and check off savings goals month by month, and
drill into any date or date range from a calendar view. Built with
[Phoenix](https://www.phoenixframework.org/) and LiveView — the whole UI is
server-rendered Elixir, no separate frontend app or JS framework.

## Features

- **Dashboard** — income/expense/balance for the selected month, a
  budget-vs-actual breakdown per expense group (Bills, Debt, Other Expenses,
  Savings), an expense-by-group donut chart, and a cash-flow comparison.
  Click a day on the calendar to see that day's transactions, or click a
  second day to select a range — every figure on the page (including the
  budget breakdown) scopes to the selection until it's cleared.
- **Transactions** — a full ledger of income and expenses, filterable by
  category, with inline create/edit/delete.
- **Savings** — savings goals with a target amount and date range. Each goal
  auto-generates a month-by-month savings plan (goal amount ÷ number of
  months) that you check off as you save.
- **Accounts** — email-based sign-up with a confirmation step, magic-link
  login, and password login as an alternative once a password is set.

Every category and transaction is scoped to the signed-in user; a new
account gets a default set of categories (Salary, Other Income, Bills, Debt,
Other Expenses, Savings) on registration.

## Stack

- [Elixir](https://elixir-lang.org/) ~> 1.17 / [Phoenix](https://www.phoenixframework.org/) 1.8 / [LiveView](https://hexdocs.pm/phoenix_live_view) 1.2
- PostgreSQL via [Ecto](https://hexdocs.pm/ecto)
- Tailwind CSS v4 + [daisyUI](https://daisyui.com/) for styling, [Heroicons](https://heroicons.com/) for icons
- [Bandit](https://hexdocs.pm/bandit) as the HTTP server

## Running locally

Requires Elixir ~> 1.17 and a running PostgreSQL instance (defaults to
`localhost`, user/password `postgres` — see [`config/dev.exs`](config/dev.exs)).

```sh
mix setup       # deps.get, ecto.create, ecto.migrate, assets.setup, assets.build
mix phx.server  # or: iex -S mix phx.server
```

Then visit [`localhost:4000`](http://localhost:4000).

Before committing, run:

```sh
mix precommit   # compile --warnings-as-errors, deps.unlock --unused, format, test
```

## Deployment

The [`Dockerfile`](Dockerfile) builds a production release. It expects
`DATABASE_URL`, `SECRET_KEY_BASE`, and `PHX_HOST` as environment variables
(see [`config/runtime.exs`](config/runtime.exs)). Migrations don't run on
boot: run `bin/migrate` in the release (it calls
[`lib/budget_planning_app/release.ex`](lib/budget_planning_app/release.ex)).
The database connection uses SSL unless `DATABASE_SSL=false`.

The production setup on an Oracle Cloud VM (Docker Compose, Caddy, nightly
backups, CI that builds and deploys the arm64 image) is in
[`deploy/README.md`](deploy/README.md). For a non-Docker deployment, see the
[Phoenix deployment guides](https://phoenix.hexdocs.pm/deployment.html).

Production also needs `SENDGRID_API_KEY` and `MAILER_FROM_EMAIL` (sign-in links
are sent by email), and, for the first deployment, `ADMIN_EMAIL`.

### First admin

New accounts wait for an administrator's approval, so a fresh database needs
its first admin from somewhere: set `ADMIN_EMAIL` to the owner's address.
When the app starts and finds no admin, it makes that account an approved
admin, creating it if nobody has registered with that email yet. Then:

1. Open the log-in page and use **Log in with email** with that address.
2. Follow the link in the email; the app asks you to set a password.
3. You're in, with the **Admin** page for approving everyone else.

Once any admin exists the setting is ignored, so it is safe to leave in place.
See [`lib/budget_planning_app/admin_bootstrap.ex`](lib/budget_planning_app/admin_bootstrap.ex).
