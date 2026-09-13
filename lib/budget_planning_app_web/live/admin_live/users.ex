defmodule BudgetPlanningAppWeb.AdminLive.Users do
  @moduledoc """
  Admin-only user list: who has an account, who currently holds a session, and
  who is allowed to sign in at all.

  Access is opt-in rather than opt-out — a new account sits at "pending" until
  an admin approves it — so a publicly reachable deployment cannot be used by
  whoever happens to find the registration page.
  """
  use BudgetPlanningAppWeb, :live_view

  alias BudgetPlanningApp.Accounts
  alias BudgetPlanningAppWeb.UserAuth

  @impl true
  def mount(_params, _session, socket) do
    {:ok, socket |> assign(:pending_delete, nil) |> assign_rows()}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active_tab={:admin}>
      <.header>
        Users
        <:subtitle>
          Approve who is allowed to sign in. New accounts start out pending and
          cannot log in until you approve them.
        </:subtitle>
      </.header>

      <div class="flex flex-wrap items-center gap-2">
        <span class="badge badge-warning badge-soft">{@counts.pending} pending</span>
        <span class="badge badge-success badge-soft">{@counts.approved} approved</span>
        <span class="badge badge-error badge-soft">{@counts.rejected} rejected</span>
        <span class="badge badge-ghost">{@counts.signed_in} with an active session</span>
      </div>

      <div class="overflow-x-auto rounded-box border border-base-300 bg-base-100">
        <table class="table table-sm">
          <thead>
            <tr>
              <th>Email</th>
              <th>Status</th>
              <th>Session</th>
              <th>Last login</th>
              <th>Registered</th>
              <th class="text-right">Actions</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={row <- @rows} class={row.user.id == @current_scope.user.id && "bg-base-200"}>
              <td class="font-medium">
                <div class="flex flex-wrap items-center gap-2">
                  <span>{row.user.email}</span>
                  <span :if={row.user.is_admin} class="badge badge-primary badge-xs">admin</span>
                  <span
                    :if={row.user.id == @current_scope.user.id}
                    class="badge badge-ghost badge-xs"
                  >
                    you
                  </span>
                </div>
              </td>

              <td>
                <span class={["badge badge-sm badge-soft", status_class(row.user.status)]}>
                  {row.user.status}
                </span>
              </td>

              <td class="whitespace-nowrap">
                <span :if={row.active_sessions > 0} class="text-success">
                  Yes ({row.active_sessions})
                </span>
                <span :if={row.active_sessions == 0} class="opacity-50">No</span>
              </td>

              <td class="whitespace-nowrap">
                {format_moment(row.last_authenticated_at, @offset)}
              </td>

              <td class="whitespace-nowrap">
                {format_moment(row.user.inserted_at, @offset)}
              </td>

              <td class="text-right">
                <span :if={row.user.id == @current_scope.user.id} class="text-xs opacity-60">
                  Your own account
                </span>

                <div :if={row.user.id != @current_scope.user.id} class="flex justify-end gap-1">
                  <button
                    :if={row.user.status != "approved"}
                    type="button"
                    class="btn btn-xs btn-success"
                    phx-click="set_status"
                    phx-value-id={row.user.id}
                    phx-value-status="approved"
                  >
                    Approve
                  </button>

                  <button
                    :if={row.user.status == "approved"}
                    type="button"
                    class="btn btn-xs"
                    phx-click="set_status"
                    phx-value-id={row.user.id}
                    phx-value-status="pending"
                  >
                    Revoke
                  </button>

                  <button
                    :if={row.user.status != "rejected"}
                    type="button"
                    class="btn btn-xs btn-error btn-outline"
                    phx-click="set_status"
                    phx-value-id={row.user.id}
                    phx-value-status="rejected"
                  >
                    Reject
                  </button>

                  <button
                    type="button"
                    class="btn btn-xs btn-ghost"
                    phx-click="set_admin"
                    phx-value-id={row.user.id}
                    phx-value-admin={to_string(not row.user.is_admin)}
                  >
                    {if row.user.is_admin, do: "Remove admin", else: "Make admin"}
                  </button>

                  <button
                    :if={row.user.status != "approved"}
                    type="button"
                    class="btn btn-xs btn-ghost text-error"
                    phx-click="request_delete"
                    phx-value-id={row.user.id}
                  >
                    Delete
                  </button>
                </div>
              </td>
            </tr>
          </tbody>
        </table>
      </div>

      <p class="text-xs opacity-60">
        "Session" means the account holds a login token that has not expired.
        Revoking or rejecting deletes those tokens and disconnects the account
        immediately, rather than waiting for them to expire on their own.
        Only pending and rejected accounts can be deleted — revoke an approved
        one first.
      </p>

      <.confirm_modal
        show={@pending_delete}
        title="Delete this account?"
        confirm_event="delete"
        confirm_value={@pending_delete && @pending_delete.id}
        confirm_label="Delete account"
        cancel_event="cancel_delete"
      >
        {@pending_delete.email} will be removed permanently, along with everything it owns — its
        categories, transactions and savings goals. This cannot be undone.
      </.confirm_modal>
    </Layouts.app>
    """
  end

  @impl true
  def handle_event("set_status", %{"id" => id, "status" => status}, socket) do
    admin = socket.assigns.current_scope.user
    target = Accounts.get_user!(id)

    case Accounts.set_user_status(admin, target, status) do
      {:ok, updated, tokens_to_disconnect} ->
        # Kick any live sessions the account still has open, so losing access
        # takes effect on the page they are looking at, not the next one.
        UserAuth.disconnect_sessions(tokens_to_disconnect)

        socket =
          case maybe_notify_approved(target, updated) do
            {:error, reason} ->
              # The status change is committed and that is the part that
              # matters, so this is a warning rather than a failure. But it has
              # to be said out loud: the account is approved and has been told
              # nothing, and it is now waiting for an email that never arrived.
              put_flash(
                socket,
                :error,
                "#{updated.email} is approved, but the notification email failed to send " <>
                  "(#{mail_error(reason)}). Let them know they can log in."
              )

            _sent_or_not_applicable ->
              put_flash(socket, :info, "#{updated.email} is now #{updated.status}.")
          end

        {:noreply, assign_rows(socket)}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, error_message(reason))}
    end
  end

  def handle_event("set_admin", %{"id" => id, "admin" => admin_flag}, socket) do
    admin = socket.assigns.current_scope.user
    target = Accounts.get_user!(id)

    case Accounts.set_user_admin(admin, target, admin_flag == "true") do
      {:ok, updated} ->
        message =
          if updated.is_admin,
            do: "#{updated.email} is now an admin.",
            else: "#{updated.email} is no longer an admin."

        {:noreply, socket |> put_flash(:info, message) |> assign_rows()}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, error_message(reason))}
    end
  end

  # Deleting takes the account's data with it, so it goes through the shared
  # confirm modal rather than firing straight off the button.
  def handle_event("request_delete", %{"id" => id}, socket) do
    pending = Enum.find(socket.assigns.rows, &(to_string(&1.user.id) == id))
    {:noreply, assign(socket, :pending_delete, pending && pending.user)}
  end

  def handle_event("cancel_delete", _params, socket) do
    {:noreply, assign(socket, :pending_delete, nil)}
  end

  def handle_event("delete", %{"id" => id}, socket) do
    admin = socket.assigns.current_scope.user
    target = Accounts.get_user!(id)

    case Accounts.delete_user(admin, target) do
      {:ok, deleted} ->
        {:noreply,
         socket
         |> put_flash(:info, "#{deleted.email} was deleted.")
         |> assign(:pending_delete, nil)
         |> assign_rows()}

      {:error, reason} ->
        {:noreply,
         socket
         |> put_flash(:error, error_message(reason))
         |> assign(:pending_delete, nil)}
    end
  end

  # Registration no longer emails anything (see UserLive.Registration), so this
  # is the only notification a new account ever gets. Only on the actual
  # transition into "approved" — re-approving an already-approved account
  # should not mail them again.
  defp maybe_notify_approved(%{status: previous}, %{status: "approved"} = user)
       when previous != "approved" do
    Accounts.deliver_account_approved(user, url(~p"/users/log-in"))
  rescue
    # Swoosh returns {:error, reason} for a delivery that fails, but some
    # adapters raise outright on bad configuration. Either way the status
    # change is already committed, so a mail problem must not take the admin's
    # page down with it — it becomes a visible warning instead.
    error -> {:error, Exception.message(error)}
  end

  defp maybe_notify_approved(_before, _after), do: :ok

  defp mail_error(reason) when is_binary(reason), do: reason
  defp mail_error(reason), do: inspect(reason)

  defp assign_rows(socket) do
    rows = Accounts.list_users_with_access_info()

    counts = %{
      pending: Enum.count(rows, &(&1.user.status == "pending")),
      approved: Enum.count(rows, &(&1.user.status == "approved")),
      rejected: Enum.count(rows, &(&1.user.status == "rejected")),
      signed_in: Enum.count(rows, &(&1.active_sessions > 0))
    }

    assign(socket,
      rows: rows,
      counts: counts,
      offset: socket.assigns.current_scope.user.utc_offset_minutes
    )
  end

  defp status_class("approved"), do: "badge-success"
  defp status_class("rejected"), do: "badge-error"
  defp status_class(_pending), do: "badge-warning"

  defp error_message(:cannot_change_own_access),
    do:
      "You cannot change your own access — that is what keeps the app from losing its last admin."

  defp error_message(:cannot_delete_approved),
    do: "Approved accounts cannot be deleted. Revoke or reject it first."

  defp error_message(:not_an_admin), do: "Only an admin can change account access."
  defp error_message(_other), do: "Could not update that account."

  defp format_moment(nil, _offset), do: "Never"

  # Postgres aggregates lose Ecto's type information, so max(authenticated_at)
  # arrives as a naive datetime even though the column is UTC.
  defp format_moment(%NaiveDateTime{} = naive, offset) do
    naive |> DateTime.from_naive!("Etc/UTC") |> format_moment(offset)
  end

  defp format_moment(%DateTime{} = datetime, offset) do
    datetime
    |> DateTime.add(offset, :minute)
    |> Calendar.strftime("%b %d, %Y %H:%M")
  end
end
