defmodule BudgetPlanningAppWeb.UserSessionController do
  use BudgetPlanningAppWeb, :controller

  alias BudgetPlanningApp.Accounts
  alias BudgetPlanningAppWeb.UserAuth

  def create(conn, %{"_action" => "confirmed"} = params) do
    create(conn, params, "User confirmed successfully.")
  end

  def create(conn, params) do
    create(conn, params, "Welcome back!")
  end

  # magic link login
  defp create(conn, %{"user" => %{"token" => token} = user_params}, info) do
    case Accounts.login_user_by_magic_link(token) do
      {:ok, {user, tokens_to_disconnect}} ->
        UserAuth.disconnect_sessions(tokens_to_disconnect)

        conn
        |> put_flash(:info, info)
        |> UserAuth.log_in_user(user, user_params)

      _ ->
        conn
        |> put_flash(:error, "The link is invalid or it has expired.")
        |> redirect(to: ~p"/users/log-in")
    end
  end

  # email + password login
  defp create(conn, %{"user" => user_params}, info) do
    %{"email" => email, "password" => password} = user_params

    if user = Accounts.get_user_by_email_and_password(email, password) do
      conn
      |> put_flash(:info, info)
      |> UserAuth.log_in_user(user, user_params)
    else
      # In order to prevent user enumeration attacks, don't disclose whether the email is registered.
      conn
      |> put_flash(:error, "Invalid email or password")
      |> put_flash(:email, String.slice(email, 0, 160))
      |> redirect(to: ~p"/users/log-in")
    end
  end

  @doc """
  Sets the first password on an account that has none.

  Separate from `update_password/2` because the two guard different things.
  Changing an existing password requires sudo mode — proof the person at the
  keyboard is the owner. Here there is no password to protect and the account
  is already authenticated; requiring recent auth on top would only mean a
  magic-link user who paused on the form gets a 500 or a bounce. The
  `hashed_password` nil check is the guard: once one exists this path refuses,
  so it can never be used to sidestep sudo mode on a real change.
  """
  def create_password(conn, %{"user" => user_params} = params) do
    user = conn.assigns.current_scope.user

    if is_nil(user.hashed_password) do
      {:ok, {_user, expired_tokens}} = Accounts.update_user_password(user, user_params)
      UserAuth.disconnect_sessions(expired_tokens)

      conn
      |> put_session(:user_return_to, ~p"/dashboard")
      |> create(params, "Password set. You are all set up.")
    else
      conn
      |> put_flash(:error, "That account already has a password. Change it in Settings.")
      |> redirect(to: ~p"/users/settings")
    end
  end

  def update_password(conn, %{"user" => user_params} = params) do
    user = conn.assigns.current_scope.user

    # Was `true = Accounts.sudo_mode?(user)`, which turned an expired window
    # into a 500. The LiveView form that posts here is already guarded, but
    # this is a plain POST endpoint and has to hold on its own.
    if Accounts.sudo_mode?(user) do
      {:ok, {_user, expired_tokens}} = Accounts.update_user_password(user, user_params)

      # disconnect all existing LiveViews with old sessions
      UserAuth.disconnect_sessions(expired_tokens)

      conn
      |> put_session(:user_return_to, ~p"/users/settings")
      |> create(params, "Password updated successfully!")
    else
      conn
      |> put_flash(:error, "You must re-authenticate to access this page.")
      |> redirect(to: ~p"/users/log-in")
    end
  end

  def delete(conn, _params) do
    conn
    |> put_flash(:info, "Logged out successfully.")
    |> UserAuth.log_out_user()
  end
end
