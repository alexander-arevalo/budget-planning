defmodule BudgetPlanningAppWeb.UserLive.Settings do
  use BudgetPlanningAppWeb, :live_view

  on_mount {BudgetPlanningAppWeb.UserAuth, :require_sudo_mode}

  alias BudgetPlanningApp.Accounts
  alias BudgetPlanningApp.Accounts.User
  alias BudgetPlanningApp.Theming

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active_tab={:settings}>
      <div class="text-center">
        <.header>
          Account Settings
          <:subtitle>Manage your account email address and password settings</:subtitle>
        </.header>
      </div>

      <.form for={@email_form} id="email_form" phx-submit="update_email" phx-change="validate_email">
        <.input
          field={@email_form[:email]}
          type="email"
          label="Email"
          autocomplete="username"
          spellcheck="false"
          required
        />
        <.button variant="primary" phx-disable-with="Changing...">Change Email</.button>
      </.form>

      <div class="divider" />

      <.form
        for={@password_form}
        id="password_form"
        action={~p"/users/update-password"}
        method="post"
        phx-change="validate_password"
        phx-submit="update_password"
        phx-trigger-action={@trigger_submit}
      >
        <input
          name={@password_form[:email].name}
          type="hidden"
          id="hidden_user_email"
          spellcheck="false"
          value={@current_email}
        />
        <.input
          field={@password_form[:password]}
          type="password"
          label="New password"
          autocomplete="new-password"
          spellcheck="false"
          required
        />
        <.input
          field={@password_form[:password_confirmation]}
          type="password"
          label="Confirm new password"
          autocomplete="new-password"
          spellcheck="false"
        />
        <.button variant="primary" phx-disable-with="Saving...">
          Save Password
        </.button>
      </.form>

      <div class="divider" />

      <.form for={@timezone_form} id="timezone_form" phx-submit="update_timezone">
        <.input
          field={@timezone_form[:utc_offset_minutes]}
          type="select"
          label="Timezone"
          options={User.utc_offsets()}
        />
        <p class="text-xs opacity-60 -mt-2 mb-2">
          Used for "today" on the dashboard and the default date on new
          transactions — not full daylight-saving-aware time zone support.
        </p>
        <.button variant="primary" phx-disable-with="Saving...">Save Timezone</.button>
      </.form>

      <div class="divider" />

      <div>
        <h3 class="font-semibold mb-1">Custom Theme</h3>
        <p class="text-xs opacity-60 mb-3">
          Pick a color with the swatch or type a hex code like <code class="font-mono">#FFB6C1</code>
          — the two stay in sync. Switch to your colors with the
          <.icon name="hero-swatch-micro" class="size-3.5 inline align-text-bottom" />
          option next to the theme toggle — Light and Dark stay exactly as they
          are, and the sidebar keeps its neutral chrome either way.
        </p>

        <.form for={%{}} as={:user} id="custom_theme_form" phx-submit="update_custom_theme">
          <div class="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-4 mb-4">
            <.color_field
              :for={key <- Theming.curated_keys()}
              key={key}
              label={Phoenix.Naming.humanize(key)}
              value={theme_color(@current_scope.user, key)}
            />
          </div>
          <div class="flex items-center gap-2">
            <.button variant="primary" phx-disable-with="Saving...">Save Theme</.button>
            <button
              type="submit"
              name="reset"
              value="true"
              class="btn btn-ghost"
              phx-disable-with="Resetting..."
            >
              Reset to Defaults
            </button>
          </div>
        </.form>
      </div>
    </Layouts.app>
    """
  end

  attr :key, :string, required: true
  attr :label, :string, required: true
  attr :value, :string, required: true

  defp color_field(assigns) do
    ~H"""
    <div id={"color-field-#{@key}"} phx-hook=".ColorField">
      <label for={"color-hex-#{@key}"} class="mb-1 block text-xs font-medium">
        {@label}
      </label>
      <div class="flex items-center gap-2">
        <input
          type="color"
          data-role="picker"
          value={@value}
          aria-label={"#{@label} color picker"}
          class="h-9 w-10 shrink-0 cursor-pointer rounded border border-base-300 bg-base-100 p-0.5"
        />
        <input
          type="text"
          id={"color-hex-#{@key}"}
          name={"custom_theme[#{@key}]"}
          value={@value}
          data-role="hex"
          maxlength="7"
          spellcheck="false"
          autocomplete="off"
          placeholder="#RRGGBB"
          class="input input-sm w-full font-mono uppercase"
        />
      </div>
    </div>

    <script :type={Phoenix.LiveView.ColocatedHook} name=".ColorField">
      // Keeps the swatch and the hex box showing the same colour. The text box
      // is the field that actually submits, so the swatch is a convenience and
      // typing always wins; the server normalises too (Theming.normalize_hex/1)
      // so this still works with JS disabled.
      export default {
        mounted() {
          const picker = this.el.querySelector('[data-role="picker"]')
          const hex = this.el.querySelector('[data-role="hex"]')

          const normalize = (raw) => {
            let digits = (raw || "").trim().replace(/^#+/, "").toLowerCase()
            if (/^[0-9a-f]{3}$/.test(digits)) {
              digits = digits.split("").map((c) => c + c).join("")
            }
            return /^[0-9a-f]{6}$/.test(digits) ? "#" + digits : null
          }

          picker.addEventListener("input", () => {
            hex.value = picker.value.toUpperCase()
          })

          hex.addEventListener("input", () => {
            const normalized = normalize(hex.value)
            if (normalized) picker.value = normalized
          })

          // On blur, snap the text box to canonical #RRGGBB — or back to the
          // swatch's colour if what was typed isn't a colour at all, so the
          // form can never submit something the server would just reject.
          hex.addEventListener("blur", () => {
            hex.value = (normalize(hex.value) || picker.value).toUpperCase()
          })
        }
      }
    </script>
    """
  end

  defp theme_color(user, key), do: Map.get(user.custom_theme, key, Theming.defaults()[key])

  @impl true
  def mount(%{"token" => token}, _session, socket) do
    socket =
      case Accounts.update_user_email(socket.assigns.current_scope.user, token) do
        {:ok, _user} ->
          put_flash(socket, :info, "Email changed successfully.")

        {:error, _} ->
          put_flash(socket, :error, "Email change link is invalid or it has expired.")
      end

    {:ok, push_navigate(socket, to: ~p"/users/settings")}
  end

  def mount(_params, _session, socket) do
    user = socket.assigns.current_scope.user
    email_changeset = Accounts.change_user_email(user, %{}, validate_unique: false)
    password_changeset = Accounts.change_user_password(user, %{}, hash_password: false)

    timezone_changeset = Accounts.change_user_timezone(user)

    socket =
      socket
      |> assign(:current_email, user.email)
      |> assign(:email_form, to_form(email_changeset))
      |> assign(:password_form, to_form(password_changeset))
      |> assign(:timezone_form, to_form(timezone_changeset))
      |> assign(:trigger_submit, false)

    {:ok, socket}
  end

  @impl true
  def handle_event("validate_email", params, socket) do
    %{"user" => user_params} = params

    email_form =
      socket.assigns.current_scope.user
      |> Accounts.change_user_email(user_params, validate_unique: false)
      |> Map.put(:action, :validate)
      |> to_form()

    {:noreply, assign(socket, email_form: email_form)}
  end

  def handle_event("update_email", params, socket) do
    %{"user" => user_params} = params
    user = socket.assigns.current_scope.user

    if Accounts.sudo_mode?(user) do
      case Accounts.change_user_email(user, user_params) do
        %{valid?: true} = changeset ->
          Accounts.deliver_user_update_email_instructions(
            Ecto.Changeset.apply_action!(changeset, :insert),
            user.email,
            &url(~p"/users/settings/confirm-email/#{&1}")
          )

          info = "A link to confirm your email change has been sent to the new address."
          {:noreply, socket |> put_flash(:info, info)}

        changeset ->
          {:noreply, assign(socket, :email_form, to_form(changeset, action: :insert))}
      end
    else
      {:noreply, require_reauthentication(socket)}
    end
  end

  def handle_event("validate_password", params, socket) do
    %{"user" => user_params} = params

    password_form =
      socket.assigns.current_scope.user
      |> Accounts.change_user_password(user_params, hash_password: false)
      |> Map.put(:action, :validate)
      |> to_form()

    {:noreply, assign(socket, password_form: password_form)}
  end

  def handle_event("update_password", params, socket) do
    %{"user" => user_params} = params
    user = socket.assigns.current_scope.user

    if Accounts.sudo_mode?(user) do
      case Accounts.change_user_password(user, user_params) do
        %{valid?: true} = changeset ->
          {:noreply, assign(socket, trigger_submit: true, password_form: to_form(changeset))}

        changeset ->
          {:noreply, assign(socket, password_form: to_form(changeset, action: :insert))}
      end
    else
      {:noreply, require_reauthentication(socket)}
    end
  end

  def handle_event("update_timezone", %{"user" => user_params}, socket) do
    user = socket.assigns.current_scope.user

    case Accounts.update_user_timezone(user, user_params) do
      {:ok, updated_user} ->
        {:noreply,
         socket
         |> put_flash(:info, "Timezone updated")
         |> assign(:current_scope, BudgetPlanningApp.Accounts.Scope.for_user(updated_user))
         |> assign(:timezone_form, to_form(Accounts.change_user_timezone(updated_user)))}

      {:error, changeset} ->
        {:noreply, assign(socket, :timezone_form, to_form(changeset, action: :insert))}
    end
  end

  def handle_event("update_custom_theme", params, socket) do
    user = socket.assigns.current_scope.user

    reset? = params["reset"] == "true"

    colors =
      if reset?,
        do: Theming.defaults(),
        else: Theming.normalize(params["custom_theme"] || %{})

    case Accounts.update_user_custom_theme(user, %{"custom_theme" => colors}) do
      {:ok, _updated} ->
        # A full redirect, not just updated assigns: the injected <style>
        # block with these colors lives in root.html.heex, which only
        # renders once per HTTP connection — a LiveView patch/navigate
        # wouldn't re-run it, so this forces a real page load to pick up
        # the change. The flash travels with the redirect, so the reloaded
        # page confirms the save like the other Settings sections do.
        message = if reset?, do: "Theme reset to the default colours.", else: "Theme saved."

        {:noreply,
         socket
         |> put_flash(:info, message)
         |> redirect(to: ~p"/users/settings")}

      {:error, _changeset} ->
        {:noreply, put_flash(socket, :error, "Could not save theme — invalid color values.")}
    end
  end

  # The page-level :require_sudo_mode gate only runs on mount, so a form left
  # open long enough can still be submitted after the window has closed. These
  # call sites used to answer that with `true = Accounts.sudo_mode?(user)`,
  # which raised a MatchError and handed the user a 500 for doing nothing worse
  # than taking their time. Send them to re-authenticate instead — same outcome
  # the mount gate produces, same wording.
  defp require_reauthentication(socket) do
    socket
    |> put_flash(:error, "You must re-authenticate to access this page.")
    |> redirect(to: ~p"/users/log-in")
  end
end
