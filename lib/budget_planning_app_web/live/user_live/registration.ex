defmodule BudgetPlanningAppWeb.UserLive.Registration do
  use BudgetPlanningAppWeb, :live_view

  alias BudgetPlanningApp.Accounts
  alias BudgetPlanningApp.Accounts.{User, Scope}
  alias BudgetPlanningApp.Budgeting

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="mx-auto max-w-sm">
        <div class="text-center">
          <.header>
            Register for an account
            <:subtitle>
              Already registered?
              <.link navigate={~p"/users/log-in"} class="font-semibold text-brand hover:underline">
                Log in
              </.link>
              to your account now.
            </:subtitle>
          </.header>
        </div>

        <.form for={@form} id="registration_form" phx-submit="save" phx-change="validate">
          <.input
            field={@form[:email]}
            type="email"
            label="Email"
            autocomplete="username"
            spellcheck="false"
            required
            phx-mounted={JS.focus()}
          />

          <.button phx-disable-with="Creating account..." class="btn btn-primary w-full">
            Create an account
          </.button>
        </.form>
      </div>

      <!-- Shown instead of a flash because this is the whole outcome of the
           action, not a footnote to it: nothing was emailed and there is
           nothing to click yet, so the person needs to be told plainly that
           the account cannot be used until an admin approves it. -->
      <div :if={@registered_email} class="modal modal-open" id="awaiting_approval_modal">
        <div class="modal-box">
          <h3 class="text-lg font-bold">Account created</h3>

          <p class="py-2 text-sm opacity-80">
            <span class="font-medium">{@registered_email}</span>
            is registered, but an administrator has to approve it before you can log in.
          </p>

          <p class="text-sm opacity-80">
            You will get an email once it is approved. There is nothing to do until then.
          </p>

          <div class="modal-action">
            <.link navigate={~p"/users/log-in"} class="btn btn-primary">Got it</.link>
          </div>
        </div>
        <div class="modal-backdrop"></div>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, %{assigns: %{current_scope: %{user: user}}} = socket)
      when not is_nil(user) do
    {:ok, redirect(socket, to: BudgetPlanningAppWeb.UserAuth.signed_in_path(socket))}
  end

  def mount(_params, _session, socket) do
    changeset = Accounts.change_user_email(%User{}, %{}, validate_unique: false)

    {:ok, socket |> assign(registered_email: nil) |> assign_form(changeset),
     temporary_assigns: [form: nil]}
  end

  @impl true
  def handle_event("save", %{"user" => user_params}, socket) do
    case Accounts.register_user(user_params) do
      {:ok, user} ->
        Budgeting.seed_default_categories(Scope.for_user(user))

        # Registration used to email a magic link straight away, which logged
        # the person in on click. That does not fit the current flow: a new
        # account is "pending" and cannot log in yet, so the link would be burnt
        # (login_user_by_magic_link/1 consumes the token before the approval
        # gate refuses) and its 15-minute window would have expired long before
        # an admin got to it anyway. The login link is now sent on approval
        # instead. Kept here, commented, because this flow may come back.
        #
        # {:ok, _} =
        #   Accounts.deliver_login_instructions(
        #     user,
        #     &url(~p"/users/log-in/#{&1}")
        #   )

        {:noreply, assign(socket, :registered_email, user.email)}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign_form(socket, changeset)}
    end
  end

  def handle_event("validate", %{"user" => user_params}, socket) do
    changeset = Accounts.change_user_email(%User{}, user_params, validate_unique: false)
    {:noreply, assign_form(socket, Map.put(changeset, :action, :validate))}
  end

  defp assign_form(socket, %Ecto.Changeset{} = changeset) do
    form = to_form(changeset, as: "user")
    assign(socket, form: form)
  end
end
