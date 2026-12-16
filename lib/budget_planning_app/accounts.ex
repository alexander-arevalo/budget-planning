defmodule BudgetPlanningApp.Accounts do
  @moduledoc """
  The Accounts context.
  """

  import Ecto.Query, warn: false
  alias BudgetPlanningApp.Repo

  alias BudgetPlanningApp.Accounts.{User, UserToken, UserNotifier}

  ## Database getters

  @doc """
  Gets a user by email.

  ## Examples

      iex> get_user_by_email("foo@example.com")
      %User{}

      iex> get_user_by_email("unknown@example.com")
      nil

  """
  def get_user_by_email(email) when is_binary(email) do
    Repo.get_by(User, email: email)
  end

  @doc """
  Gets a user by email and password.

  ## Examples

      iex> get_user_by_email_and_password("foo@example.com", "correct_password")
      %User{}

      iex> get_user_by_email_and_password("foo@example.com", "invalid_password")
      nil

  """
  def get_user_by_email_and_password(email, password)
      when is_binary(email) and is_binary(password) do
    user = Repo.get_by(User, email: email)
    if User.valid_password?(user, password), do: user
  end

  @doc """
  Gets a single user.

  Raises `Ecto.NoResultsError` if the User does not exist.

  ## Examples

      iex> get_user!(123)
      %User{}

      iex> get_user!(456)
      ** (Ecto.NoResultsError)

  """
  def get_user!(id), do: Repo.get!(User, id)

  ## User registration

  @doc """
  Registers a user.

  ## Examples

      iex> register_user(%{field: value})
      {:ok, %User{}}

      iex> register_user(%{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def register_user(attrs) do
    %User{}
    |> User.email_changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Gives a fresh installation its first administrator.

  New accounts start out pending, and only an admin can approve an account or
  grant admin rights, so an empty database has no way in. Given the owner's
  email (the `ADMIN_EMAIL` setting, applied at boot by
  `BudgetPlanningApp.AdminBootstrap`), this approves that account and makes it
  an admin, creating it first if nobody has registered with that email yet.

  It only acts while **no admin exists at all**: once the first admin is in
  place the setting has no further effect, so leaving it set can never
  re-promote anyone or undo a later revoke.

  Returns `:skipped` for a blank email, `{:ok, :admin_exists}`,
  `{:ok, {:created, user}}`, `{:ok, {:promoted, user}}`, or
  `{:error, changeset}` (e.g. a malformed email).
  """
  def ensure_first_admin(email) when is_binary(email) do
    email = String.trim(email)

    cond do
      email == "" ->
        :skipped

      Repo.exists?(from u in User, where: u.is_admin) ->
        {:ok, :admin_exists}

      user = get_user_by_email(email) ->
        with {:ok, user} <- user |> make_first_admin() |> Repo.update() do
          {:ok, {:promoted, user}}
        end

      true ->
        with {:ok, user} <-
               %User{}
               |> User.email_changeset(%{email: email})
               |> make_first_admin()
               |> Repo.insert() do
          {:ok, {:created, user}}
        end
    end
  end

  def ensure_first_admin(nil), do: :skipped

  defp make_first_admin(user_or_changeset) do
    user_or_changeset
    |> User.status_changeset("approved")
    |> User.admin_changeset(true)
  end

  ## Settings

  @doc """
  Checks whether the user is in sudo mode.

  The user is in sudo mode when the last authentication was done no further
  than 20 minutes ago. The limit can be given as second argument in minutes.
  """
  def sudo_mode?(user, minutes \\ -20)

  def sudo_mode?(%User{authenticated_at: ts}, minutes) when is_struct(ts, DateTime) do
    DateTime.after?(ts, DateTime.utc_now() |> DateTime.add(minutes, :minute))
  end

  def sudo_mode?(_user, _minutes), do: false

  @doc """
  Returns an `%Ecto.Changeset{}` for changing the user email.

  See `BudgetPlanningApp.Accounts.User.email_changeset/3` for a list of supported options.

  ## Examples

      iex> change_user_email(user)
      %Ecto.Changeset{data: %User{}}

  """
  def change_user_email(user, attrs \\ %{}, opts \\ []) do
    User.email_changeset(user, attrs, opts)
  end

  @doc """
  Updates the user email using the given token.

  If the token matches, the user email is updated and the token is deleted.
  """
  def update_user_email(user, token) do
    context = "change:#{user.email}"

    Repo.transact(fn ->
      with {:ok, query} <- UserToken.verify_change_email_token_query(token, context),
           %UserToken{sent_to: email} <- Repo.one(query),
           {:ok, user} <- Repo.update(User.email_changeset(user, %{email: email})),
           {_count, _result} <-
             Repo.delete_all(from(UserToken, where: [user_id: ^user.id, context: ^context])) do
        {:ok, user}
      else
        _ -> {:error, :transaction_aborted}
      end
    end)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for changing the user password.

  See `BudgetPlanningApp.Accounts.User.password_changeset/3` for a list of supported options.

  ## Examples

      iex> change_user_password(user)
      %Ecto.Changeset{data: %User{}}

  """
  def change_user_password(user, attrs \\ %{}, opts \\ []) do
    User.password_changeset(user, attrs, opts)
  end

  @doc """
  Updates the user password.

  Returns a tuple with the updated user, as well as a list of expired tokens.

  ## Examples

      iex> update_user_password(user, %{password: ...})
      {:ok, {%User{}, [...]}}

      iex> update_user_password(user, %{password: "too short"})
      {:error, %Ecto.Changeset{}}

  """
  def update_user_password(user, attrs) do
    user
    |> User.password_changeset(attrs)
    |> update_user_and_delete_all_tokens()
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking a UTC-offset (timezone) change.
  """
  def change_user_timezone(user, attrs \\ %{}) do
    User.timezone_changeset(user, attrs)
  end

  @doc """
  Updates the user's stored UTC offset. Unlike email/password, this isn't
  security-sensitive, so it's a plain update — no session invalidation.
  """
  def update_user_timezone(user, attrs) do
    user
    |> User.timezone_changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking a "Custom" theme color change.
  """
  def change_user_custom_theme(user, attrs \\ %{}) do
    User.custom_theme_changeset(user, attrs)
  end

  @doc """
  Updates the user's "Custom" theme colors. Not security-sensitive — a plain
  update, no session invalidation.
  """
  def update_user_custom_theme(user, attrs) do
    user
    |> User.custom_theme_changeset(attrs)
    |> Repo.update()
  end

  ## Session

  @doc """
  Generates a session token.
  """
  def generate_user_session_token(user) do
    {token, user_token} = UserToken.build_session_token(user)
    Repo.insert!(user_token)
    token
  end

  @doc """
  Gets the user with the given signed token.

  If the token is valid `{user, token_inserted_at}` is returned, otherwise `nil` is returned.
  """
  def get_user_by_session_token(token) do
    {:ok, query} = UserToken.verify_session_token_query(token)
    Repo.one(query)
  end

  @doc """
  Gets the user with the given magic link token.
  """
  def get_user_by_magic_link_token(token) do
    with {:ok, query} <- UserToken.verify_magic_link_token_query(token),
         {user, _token} <- Repo.one(query) do
      user
    else
      _ -> nil
    end
  end

  @doc """
  Logs the user in by magic link.

  There are three cases to consider:

  1. The user has already confirmed their email. They are logged in
     and the magic link is expired.

  2. The user has not confirmed their email and no password is set.
     In this case, the user gets confirmed, logged in, and all tokens -
     including session ones - are expired. In theory, no other tokens
     exist but we delete all of them for best security practices.

  3. The user has not confirmed their email but a password is set.
     This cannot happen in the default implementation but may be the
     source of security pitfalls. See the "Mixing magic link and password registration" section of
     `mix help phx.gen.auth`.
  """
  def login_user_by_magic_link(token) do
    {:ok, query} = UserToken.verify_magic_link_token_query(token)

    case Repo.one(query) do
      # Prevent session fixation attacks by disallowing magic links for unconfirmed users with password
      {%User{confirmed_at: nil, hashed_password: hash}, _token} when not is_nil(hash) ->
        raise """
        magic link log in is not allowed for unconfirmed users with a password set!

        This cannot happen with the default implementation, which indicates that you
        might have adapted the code to a different use case. Please make sure to read the
        "Mixing magic link and password registration" section of `mix help phx.gen.auth`.
        """

      {%User{confirmed_at: nil} = user, _token} ->
        user
        |> User.confirm_changeset()
        |> update_user_and_delete_all_tokens()

      {user, token} ->
        Repo.delete!(token)
        {:ok, {user, []}}

      nil ->
        {:error, :not_found}
    end
  end

  @doc ~S"""
  Delivers the update email instructions to the given user.

  ## Examples

      iex> deliver_user_update_email_instructions(user, current_email, &url(~p"/users/settings/confirm-email/#{&1}"))
      {:ok, %{to: ..., body: ...}}

  """
  def deliver_user_update_email_instructions(%User{} = user, current_email, update_email_url_fun)
      when is_function(update_email_url_fun, 1) do
    {encoded_token, user_token} = UserToken.build_email_token(user, "change:#{current_email}")

    Repo.insert!(user_token)
    UserNotifier.deliver_update_email_instructions(user, update_email_url_fun.(encoded_token))
  end

  @doc """
  Tells a user their account has been approved, pointing them at the log-in
  page. Carries no token — see `UserNotifier.deliver_account_approved/2`.
  """
  def deliver_account_approved(%User{} = user, login_url) when is_binary(login_url) do
    UserNotifier.deliver_account_approved(user, login_url)
  end

  @doc """
  Delivers the magic link login instructions to the given user.
  """
  def deliver_login_instructions(%User{} = user, magic_link_url_fun)
      when is_function(magic_link_url_fun, 1) do
    {encoded_token, user_token} = UserToken.build_email_token(user, "login")
    Repo.insert!(user_token)
    UserNotifier.deliver_login_instructions(user, magic_link_url_fun.(encoded_token))
  end

  @doc """
  Deletes the signed token with the given context.
  """
  def delete_user_session_token(token) do
    Repo.delete_all(from(UserToken, where: [token: ^token, context: "session"]))
    :ok
  end

  ## Token helper

  ## Admin / access control

  @doc """
  Every user together with their session activity, for the admin list.

  Pending accounts sort first — they're the ones waiting on a decision — then
  approved, then rejected, alphabetically within each group.
  """
  def list_users_with_access_info do
    sessions = UserToken.active_sessions_by_user_query()

    from(u in User,
      left_join: s in subquery(sessions),
      on: s.user_id == u.id,
      order_by: [
        asc:
          fragment(
            "case ? when 'pending' then 0 when 'approved' then 1 else 2 end",
            u.status
          ),
        asc: u.email
      ],
      select: %{
        user: u,
        active_sessions: coalesce(s.active_sessions, 0),
        last_authenticated_at: s.last_authenticated_at
      }
    )
    |> Repo.all()
  end

  @doc """
  Moves an account between access states on behalf of `admin`.

  Any state other than "approved" also deletes that user's tokens and returns
  them, so the caller can disconnect their live sessions. Without that a
  revoked user would keep working until their session token expired — up to
  14 days later.

  An admin cannot change their own access. That guard lives here rather than
  only in the UI so the app can't be left with nobody able to administer it,
  no matter how the function is reached.
  """
  def set_user_status(admin, user, status)

  def set_user_status(%User{id: id}, %User{id: id}, _status),
    do: {:error, :cannot_change_own_access}

  def set_user_status(%User{is_admin: true}, %User{} = user, status) do
    changeset = User.status_changeset(user, status)

    if status == "approved" do
      with {:ok, updated} <- Repo.update(changeset), do: {:ok, updated, []}
    else
      with {:ok, {updated, tokens}} <- update_user_and_delete_all_tokens(changeset) do
        {:ok, updated, tokens}
      end
    end
  end

  def set_user_status(_admin, _user, _status), do: {:error, :not_an_admin}

  @doc """
  Grants or removes admin rights on behalf of `admin`. Same self-change guard
  as `set_user_status/3`: an admin can't demote themselves, so the last admin
  can't disappear.
  """
  def set_user_admin(admin, user, is_admin)

  def set_user_admin(%User{id: id}, %User{id: id}, _is_admin),
    do: {:error, :cannot_change_own_access}

  def set_user_admin(%User{is_admin: true}, %User{} = user, is_admin) do
    user
    |> User.admin_changeset(is_admin)
    |> Repo.update()
  end

  def set_user_admin(_admin, _user, _is_admin), do: {:error, :not_an_admin}

  @doc """
  Deletes an account outright, and with it everything the account owns —
  categories, transactions, savings goals and plans, and tokens all cascade
  (`on_delete: :delete_all`).

  Restricted to accounts that were never approved or have been rejected. This
  exists to clear out sign-up spam, not as a general "remove a user" tool: an
  approved account has real data behind it, and a mis-click would take all of
  it. To delete an approved account, revoke or reject it first — which forces
  the decision to be made twice.
  """
  def delete_user(admin, user)

  def delete_user(%User{id: id}, %User{id: id}), do: {:error, :cannot_change_own_access}

  def delete_user(%User{is_admin: true}, %User{status: status} = user)
      when status in ["pending", "rejected"] do
    Repo.delete(user)
  end

  def delete_user(%User{is_admin: true}, %User{}), do: {:error, :cannot_delete_approved}

  def delete_user(_admin, _user), do: {:error, :not_an_admin}

  defp update_user_and_delete_all_tokens(changeset) do
    Repo.transact(fn ->
      with {:ok, user} <- Repo.update(changeset) do
        tokens_to_expire = Repo.all_by(UserToken, user_id: user.id)

        Repo.delete_all(from(t in UserToken, where: t.id in ^Enum.map(tokens_to_expire, & &1.id)))

        {:ok, {user, tokens_to_expire}}
      end
    end)
  end
end
