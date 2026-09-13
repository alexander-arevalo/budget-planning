defmodule BudgetPlanningAppWeb.Router do
  use BudgetPlanningAppWeb, :router

  import BudgetPlanningAppWeb.UserAuth

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {BudgetPlanningAppWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :fetch_current_scope_for_user
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/", BudgetPlanningAppWeb do
    pipe_through :browser

    get "/", PageController, :home
  end

  # Other scopes may use custom stacks.
  # scope "/api", BudgetPlanningAppWeb do
  #   pipe_through :api
  # end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:budget_planning_app, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: BudgetPlanningAppWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end

  ## Authentication routes

  scope "/", BudgetPlanningAppWeb do
    pipe_through [:browser, :require_authenticated_user]

    # Authenticated but deliberately without :require_password_set — this is
    # where that hook sends people, so gating it on itself would loop.
    live_session :require_authenticated_only,
      on_mount: [{BudgetPlanningAppWeb.UserAuth, :require_authenticated}] do
      live "/users/set-password", UserLive.SetPassword
    end

    live_session :require_authenticated_user,
      on_mount: [
        {BudgetPlanningAppWeb.UserAuth, :require_authenticated},
        {BudgetPlanningAppWeb.UserAuth, :require_password_set}
      ] do
      live "/dashboard", DashboardLive
      live "/transactions", TransactionsLive
      live "/categories", CategoriesLive
      live "/savings", SavingsLive
      live "/users/settings", UserLive.Settings, :edit
      live "/users/settings/confirm-email/:token", UserLive.Settings, :confirm_email
    end

    # Admin routes get their own live_session so the admin check runs on mount
    # for every LiveView in it, rather than being something each view has to
    # remember to do.
    live_session :require_admin,
      on_mount: [
        {BudgetPlanningAppWeb.UserAuth, :require_authenticated},
        {BudgetPlanningAppWeb.UserAuth, :require_password_set},
        {BudgetPlanningAppWeb.UserAuth, :require_admin}
      ] do
      live "/admin/users", AdminLive.Users
    end

    post "/users/create-password", UserSessionController, :create_password
    post "/users/update-password", UserSessionController, :update_password
  end

  scope "/", BudgetPlanningAppWeb do
    pipe_through [:browser]

    live_session :current_user,
      on_mount: [{BudgetPlanningAppWeb.UserAuth, :mount_current_scope}] do
      live "/users/register", UserLive.Registration, :new
      live "/users/log-in", UserLive.Login, :new
      live "/users/log-in/:token", UserLive.Confirmation, :new
    end

    post "/users/log-in", UserSessionController, :create
    delete "/users/log-out", UserSessionController, :delete
  end
end
