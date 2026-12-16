defmodule BudgetPlanningApp.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      BudgetPlanningAppWeb.Telemetry,
      BudgetPlanningApp.Repo,
      {DNSCluster,
       query: Application.get_env(:budget_planning_app, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: BudgetPlanningApp.PubSub},
      # One-shot: give a fresh database its first admin from ADMIN_EMAIL.
      # Temporary (Task's default), so a failure is logged and never stops
      # the app; after PubSub because seeding categories broadcasts.
      {Task, &BudgetPlanningApp.AdminBootstrap.run/0},
      # Start a worker by calling: BudgetPlanningApp.Worker.start_link(arg)
      # {BudgetPlanningApp.Worker, arg},
      # Start to serve requests, typically the last entry
      BudgetPlanningAppWeb.Endpoint
    ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: BudgetPlanningApp.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    BudgetPlanningAppWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
