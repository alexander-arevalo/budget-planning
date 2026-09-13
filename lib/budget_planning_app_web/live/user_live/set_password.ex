defmodule BudgetPlanningAppWeb.UserLive.SetPassword do
  @moduledoc """
  Forced one-time step. Registration only asks for an email, so a new account
  reaches its first log-in through a magic link with no password set. Every
  other authenticated LiveView redirects here (see
  `UserAuth.on_mount(:require_password_set, ...)`) until one exists.

  The form posts to a real controller action rather than saving in place:
  setting a password deletes every token the account has, including the session
  running this LiveView, so a full HTTP round-trip is needed to hand back a
  fresh one. Same reason `UserLive.Settings` posts its password form.
  """
  use BudgetPlanningAppWeb, :live_view

  alias BudgetPlanningApp.Accounts

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="mx-auto max-w-sm space-y-4">
        <div class="text-center">
          <.header>
            Set your password
            <:subtitle>
              Your account was created from an email link and has no password yet.
              Choose one to finish setting it up — you will need it to get back in.
            </:subtitle>
          </.header>
        </div>

        <.form
          for={@form}
          id="set_password_form"
          action={~p"/users/create-password"}
          method="post"
          phx-change="validate"
          phx-submit="save"
          phx-trigger-action={@trigger_submit}
        >
          <input
            name={@form[:email].name}
            type="hidden"
            id="hidden_user_email"
            value={@current_scope.user.email}
          />

          <.input
            field={@form[:password]}
            type="password"
            label="Password"
            autocomplete="new-password"
            spellcheck="false"
            required
          />

          <.input
            field={@form[:password_confirmation]}
            type="password"
            label="Confirm password"
            autocomplete="new-password"
            spellcheck="false"
          />

          <.button variant="primary" phx-disable-with="Saving..." class="w-full">
            Save password
          </.button>
        </.form>

        <p class="text-center text-xs opacity-60">
          At least 12 characters. You can change it later in Settings.
        </p>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    user = socket.assigns.current_scope.user

    if user.hashed_password do
      # Nothing to set. Also keeps this page from becoming a way to change an
      # existing password without passing through sudo mode, the way Settings
      # requires.
      {:ok, push_navigate(socket, to: ~p"/dashboard")}
    else
      changeset = Accounts.change_user_password(user, %{}, hash_password: false)

      {:ok,
       socket
       |> assign(:trigger_submit, false)
       |> assign(:form, to_form(changeset, as: "user"))}
    end
  end

  @impl true
  def handle_event("validate", %{"user" => user_params}, socket) do
    changeset =
      socket.assigns.current_scope.user
      |> Accounts.change_user_password(user_params, hash_password: false)
      |> Map.put(:action, :validate)

    {:noreply, assign(socket, :form, to_form(changeset, as: "user"))}
  end

  def handle_event("save", _params, socket) do
    {:noreply, assign(socket, :trigger_submit, true)}
  end
end
