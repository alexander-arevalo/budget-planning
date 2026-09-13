defmodule BudgetPlanningAppWeb.Layouts do
  @moduledoc """
  This module holds layouts and related functionality
  used by your application.
  """
  use BudgetPlanningAppWeb, :html

  # Embed all files in layouts/* within this module.
  # The default root.html.heex file contains the HTML
  # skeleton of your application, namely HTML headers
  # and other static content.
  embed_templates "layouts/*"

  @doc """
  Renders your app layout.

  This function is typically invoked from every template,
  and it often contains your application menu, sidebar,
  or similar.

  ## Examples

      <Layouts.app flash={@flash}>
        <h1>Content</h1>
      </Layouts.app>

  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://phoenix.hexdocs.pm/scopes.html)"

  attr :active_tab, :atom,
    default: nil,
    doc:
      "which primary nav tab (:dashboard, :transactions, :categories, :savings, :admin, :settings) is active"

  slot :inner_block, required: true

  def app(assigns) do
    ~H"""
    <div class="flex min-h-screen bg-base-200">
      <div
        id="nav-backdrop"
        class="fixed inset-0 z-30 hidden bg-neutral/60 lg:hidden"
        phx-click={close_nav()}
      />

      <aside
        :if={@current_scope}
        id="sidebar"
        class="app-chrome fixed inset-y-0 left-0 z-40 flex w-60 shrink-0 -translate-x-full flex-col border-r border-base-300 bg-base-100 transition-transform duration-200 lg:static lg:translate-x-0"
      >
        <div class="flex h-14 shrink-0 items-center gap-2 border-b border-base-300 px-4">
          <.link navigate={~p"/dashboard"} class="flex w-fit items-center gap-2">
            <span class="text-xl">💰</span>
            <span class="text-lg font-bold">Budget Planner</span>
          </.link>

          <button
            class="btn btn-ghost btn-sm btn-square ml-auto lg:hidden"
            phx-click={close_nav()}
            aria-label="Close menu"
          >
            <.icon name="hero-x-mark" class="size-5" />
          </button>
        </div>

        <nav class="flex-1 space-y-1 p-3">
          <.nav_item
            navigate={~p"/dashboard"}
            icon="hero-squares-2x2"
            label="Dashboard"
            active={@active_tab == :dashboard}
          />
          <.nav_item
            navigate={~p"/transactions"}
            icon="hero-arrows-right-left"
            label="Transactions"
            active={@active_tab == :transactions}
          />
          <.nav_item
            navigate={~p"/savings"}
            icon="hero-banknotes"
            label="Savings"
            active={@active_tab == :savings}
          />
          <.nav_item
            navigate={~p"/categories"}
            icon="hero-tag"
            label="Categories"
            active={@active_tab == :categories}
          />
          <.nav_item
            :if={@current_scope.user.is_admin}
            navigate={~p"/admin/users"}
            icon="hero-shield-check"
            label="Admin"
            active={@active_tab == :admin}
          />
        </nav>

        <div class="shrink-0 space-y-3 border-t border-base-300 p-3">
          <.theme_toggle current_scope={@current_scope} />

          <p class="truncate px-3 text-sm opacity-75" title={@current_scope.user.email}>
            {@current_scope.user.email}
          </p>

          <.nav_item
            navigate={~p"/users/settings"}
            icon="hero-cog-6-tooth"
            label="Settings"
            active={@active_tab == :settings}
          />

          <.link
            href={~p"/users/log-out"}
            method="delete"
            class="btn btn-ghost btn-sm w-full justify-start"
          >
            <.icon name="hero-arrow-right-start-on-rectangle" class="size-4" /> Log out
          </.link>
        </div>
      </aside>

      <div class="flex min-w-0 flex-1 flex-col">
        <!-- Mobile only: the sidebar (and everything in it — theme toggle,
             account, log out) is off-canvas below `lg`, so this bar exists
             purely to open it. At `lg` and up the sidebar is permanently
             visible and this header doesn't render at all. -->
        <header
          :if={@current_scope}
          class="app-chrome sticky top-0 z-20 flex h-14 shrink-0 items-center gap-3 border-b border-base-300 bg-base-100 px-4 lg:hidden"
        >
          <button
            class="btn btn-ghost btn-sm btn-square"
            phx-click={toggle_nav()}
            aria-label="Open menu"
          >
            <.icon name="hero-bars-3" class="size-5" />
          </button>

          <a href={~p"/dashboard"} class="flex w-fit items-center gap-2">
            <span class="text-xl">💰</span>
            <span class="text-lg font-bold">Budget Planner</span>
          </a>
        </header>

        <!-- Logged out (login/register/etc.): there's no sidebar to carry
             the brand and theme toggle, so this is a normal, always-visible
             header instead of the mobile-only one above. -->
        <header
          :if={!@current_scope}
          class="flex h-14 shrink-0 items-center gap-3 border-b border-base-300 bg-base-100 px-4 sm:px-6"
        >
          <a href={~p"/"} class="flex w-fit items-center gap-2">
            <span class="text-xl">💰</span>
            <span class="text-lg font-bold">Budget Planner</span>
          </a>
          <div class="ml-auto">
            <.theme_toggle current_scope={@current_scope} />
          </div>
        </header>

        <main class="flex-1 px-4 py-8 sm:px-6 lg:px-8">
          <div class="mx-auto max-w-7xl space-y-4">
            {render_slot(@inner_block)}
          </div>
        </main>
      </div>
    </div>

    <.flash_group flash={@flash} />
    """
  end

  attr :navigate, :string, required: true
  attr :icon, :string, required: true
  attr :label, :string, required: true
  attr :active, :boolean, default: false

  defp nav_item(assigns) do
    ~H"""
    <.link
      navigate={@navigate}
      aria-current={@active && "page"}
      class={[
        "flex items-center gap-3 rounded-lg px-3 py-2 text-sm font-medium transition-colors",
        @active && "bg-primary text-primary-content",
        !@active && "text-base-content/70 hover:bg-base-200 hover:text-base-content"
      ]}
    >
      <.icon name={@icon} class="size-5 shrink-0" />
      {@label}
    </.link>
    """
  end

  # The sidebar is permanent from `lg` up (`lg:translate-x-0`), so these only
  # have a visible effect on small screens, where it slides in over a backdrop.
  defp toggle_nav do
    %JS{}
    |> JS.toggle_class("-translate-x-full", to: "#sidebar")
    |> JS.toggle_class("hidden", to: "#nav-backdrop")
  end

  defp close_nav do
    %JS{}
    |> JS.add_class("-translate-x-full", to: "#sidebar")
    |> JS.add_class("hidden", to: "#nav-backdrop")
  end

  @doc """
  Shows the flash group with standard titles and content.

  ## Examples

      <.flash_group flash={@flash} />
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div id={@id} aria-live="polite">
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title={gettext("We can't find the internet")}
        phx-disconnected={
          show(".phx-client-error #client-error")
          |> JS.remove_attribute("hidden", to: ".phx-client-error #client-error")
        }
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title={gettext("Something went wrong!")}
        phx-disconnected={
          show(".phx-server-error #server-error")
          |> JS.remove_attribute("hidden", to: ".phx-server-error #server-error")
        }
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end

  @doc """
  Provides dark vs light theme toggle based on themes defined in app.css.

  See <head> in root.html.heex which applies the theme before page load.
  """
  attr :current_scope, :map, default: nil

  def theme_toggle(assigns) do
    ~H"""
    <div class="card relative flex flex-row items-center border-2 border-base-300 bg-base-300 rounded-full">
      <div class={[
        "absolute h-full rounded-full border-1 border-base-200 bg-base-100 brightness-200 left-0 transition-[left]",
        if(@current_scope,
          do:
            "w-1/4 [[data-theme=light]_&]:left-1/4 [[data-theme=dark]_&]:left-2/4 [[data-theme=custom]_&]:left-3/4 [[data-theme-source=system]_&]:!left-0",
          else:
            "w-1/3 [[data-theme=light]_&]:left-1/3 [[data-theme=dark]_&]:left-2/3 [[data-theme-source=system]_&]:!left-0"
        )
      ]} />

      <button
        class={["flex p-2 cursor-pointer", @current_scope && "w-1/4", !@current_scope && "w-1/3"]}
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="system"
      >
        <.icon name="hero-computer-desktop-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>

      <button
        class={["flex p-2 cursor-pointer", @current_scope && "w-1/4", !@current_scope && "w-1/3"]}
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="light"
      >
        <.icon name="hero-sun-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>

      <button
        class={["flex p-2 cursor-pointer", @current_scope && "w-1/4", !@current_scope && "w-1/3"]}
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="dark"
      >
        <.icon name="hero-moon-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>

      <button
        :if={@current_scope}
        class="flex p-2 cursor-pointer w-1/4"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="custom"
        aria-label="Custom theme"
      >
        <.icon name="hero-swatch-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>
    </div>
    """
  end
end
