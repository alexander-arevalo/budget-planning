defmodule BudgetPlanningApp.Accounts.User do
  use Ecto.Schema
  import Ecto.Changeset

  # Fixed UTC offsets rather than IANA time zone names — this app only ever
  # needs "what calendar date is it for this user", not real DST-aware
  # timestamp display, so there's no need for a `tzdata`-style time zone
  # database dependency. The trade-off: a user in a DST-observing region
  # will be off by an hour for the few weeks a year clocks are shifted,
  # since a fixed offset can't track that. Good enough for "which day is
  # it", not a substitute for real time zone conversion.
  @utc_offsets [
    {"UTC-12:00", -720},
    {"UTC-11:00", -660},
    {"UTC-10:00", -600},
    {"UTC-09:30", -570},
    {"UTC-09:00", -540},
    {"UTC-08:00", -480},
    {"UTC-07:00", -420},
    {"UTC-06:00", -360},
    {"UTC-05:00", -300},
    {"UTC-04:30", -270},
    {"UTC-04:00", -240},
    {"UTC-03:30", -210},
    {"UTC-03:00", -180},
    {"UTC-02:00", -120},
    {"UTC-01:00", -60},
    {"UTC+00:00", 0},
    {"UTC+01:00", 60},
    {"UTC+02:00", 120},
    {"UTC+03:00", 180},
    {"UTC+03:30", 210},
    {"UTC+04:00", 240},
    {"UTC+04:30", 270},
    {"UTC+05:00", 300},
    {"UTC+05:30", 330},
    {"UTC+05:45", 345},
    {"UTC+06:00", 360},
    {"UTC+06:30", 390},
    {"UTC+07:00", 420},
    {"UTC+08:00 (Philippines, Singapore, China)", 480},
    {"UTC+08:45", 525},
    {"UTC+09:00", 540},
    {"UTC+09:30", 570},
    {"UTC+10:00", 600},
    {"UTC+10:30", 630},
    {"UTC+11:00", 660},
    {"UTC+12:00", 720},
    {"UTC+12:45", 765},
    {"UTC+13:00", 780},
    {"UTC+14:00", 840}
  ]

  def utc_offsets, do: @utc_offsets

  schema "users" do
    field :email, :string
    field :password, :string, virtual: true, redact: true
    field :hashed_password, :string, redact: true
    field :confirmed_at, :utc_datetime
    field :authenticated_at, :utc_datetime, virtual: true
    field :utc_offset_minutes, :integer, default: 480
    field :custom_theme, :map, default: %{}
    field :is_admin, :boolean, default: false
    field :status, :string, default: "pending"
    field :approved_at, :utc_datetime

    timestamps(type: :utc_datetime)
  end

  @doc """
  Returns "today" as a `Date`, shifted by the user's stored UTC offset
  instead of the server's UTC clock — so the calendar, default transaction
  date, etc. reflect the user's own day rather than wherever the server
  happens to be.
  """
  def local_today(%__MODULE__{utc_offset_minutes: offset}, now \\ DateTime.utc_now()) do
    now
    |> DateTime.add(offset, :minute)
    |> DateTime.to_date()
  end

  @doc """
  A user changeset for changing the stored UTC offset (Settings page).
  """
  def timezone_changeset(user, attrs) do
    user
    |> cast(attrs, [:utc_offset_minutes])
    |> validate_required([:utc_offset_minutes])
    |> validate_inclusion(:utc_offset_minutes, Enum.map(@utc_offsets, &elem(&1, 1)))
  end

  @doc """
  A user changeset for saving the "Custom" theme's colors (Settings page).
  `attrs` is expected as `%{"custom_theme" => %{"background" => "#rrggbb",
  ...}}`, one entry per `BudgetPlanningApp.Theming.curated_keys/0`.
  """
  def custom_theme_changeset(user, attrs) do
    user
    |> cast(attrs, [:custom_theme])
    |> validate_change(:custom_theme, fn :custom_theme, theme ->
      curated_keys = BudgetPlanningApp.Theming.curated_keys()

      invalid_keys =
        theme
        |> Enum.reject(fn {key, value} ->
          key in curated_keys and BudgetPlanningApp.Theming.valid_hex?(value)
        end)
        |> Enum.map(&elem(&1, 0))

      case invalid_keys do
        [] -> []
        keys -> [custom_theme: "has invalid colors for: #{Enum.join(keys, ", ")}"]
      end
    end)
  end

  @statuses ~w(pending approved rejected)

  @doc "The access states an account can be in: pending, approved, rejected."
  def statuses, do: @statuses

  @doc """
  True only for accounts an admin has approved. Every login path and every
  authenticated route checks this, so "not approved" means "cannot use the
  app" rather than "sees a reduced version of it".
  """
  def approved?(%__MODULE__{status: "approved"}), do: true
  def approved?(_user), do: false

  @doc """
  Changeset for an admin moving an account between access states.

  `approved_at` is stamped on approval and cleared otherwise, so it always
  answers "when was this account last granted access" rather than lingering
  from a previous approval that has since been revoked.
  """
  def status_changeset(user, status) do
    approved_at = if status == "approved", do: DateTime.utc_now(:second), else: nil

    user
    |> change(%{status: status, approved_at: approved_at})
    |> validate_inclusion(:status, @statuses)
  end

  @doc "Changeset for an admin granting or removing admin rights."
  def admin_changeset(user, is_admin) when is_boolean(is_admin) do
    change(user, %{is_admin: is_admin})
  end

  @doc """
  A user changeset for registering or changing the email.

  It requires the email to change otherwise an error is added.

  ## Options

    * `:validate_unique` - Set to false if you don't want to validate the
      uniqueness of the email, useful when displaying live validations.
      Defaults to `true`.
  """
  def email_changeset(user, attrs, opts \\ []) do
    user
    |> cast(attrs, [:email])
    |> validate_email(opts)
  end

  defp validate_email(changeset, opts) do
    changeset =
      changeset
      |> validate_required([:email])
      |> validate_format(:email, ~r/^[^@,;\s]+@[^@,;\s]+$/,
        message: "must have the @ sign and no spaces"
      )
      |> validate_length(:email, max: 160)

    if Keyword.get(opts, :validate_unique, true) do
      changeset
      |> unsafe_validate_unique(:email, BudgetPlanningApp.Repo)
      |> unique_constraint(:email)
      |> validate_email_changed()
    else
      changeset
    end
  end

  defp validate_email_changed(changeset) do
    if get_field(changeset, :email) && get_change(changeset, :email) == nil do
      add_error(changeset, :email, "did not change")
    else
      changeset
    end
  end

  @doc """
  A user changeset for changing the password.

  It is important to validate the length of the password, as long passwords may
  be very expensive to hash for certain algorithms.

  ## Options

    * `:hash_password` - Hashes the password so it can be stored securely
      in the database and ensures the password field is cleared to prevent
      leaks in the logs. If password hashing is not needed and clearing the
      password field is not desired (like when using this changeset for
      validations on a LiveView form), this option can be set to `false`.
      Defaults to `true`.
  """
  def password_changeset(user, attrs, opts \\ []) do
    user
    |> cast(attrs, [:password])
    |> validate_confirmation(:password, message: "does not match password")
    |> validate_password(opts)
  end

  defp validate_password(changeset, opts) do
    changeset
    |> validate_required([:password])
    |> validate_length(:password, min: 12, max: 72)
    # Examples of additional password validation:
    # |> validate_format(:password, ~r/[a-z]/, message: "at least one lower case character")
    # |> validate_format(:password, ~r/[A-Z]/, message: "at least one upper case character")
    # |> validate_format(:password, ~r/[!?@#$%^&*_0-9]/, message: "at least one digit or punctuation character")
    |> maybe_hash_password(opts)
  end

  defp maybe_hash_password(changeset, opts) do
    hash_password? = Keyword.get(opts, :hash_password, true)
    password = get_change(changeset, :password)

    if hash_password? && password && changeset.valid? do
      changeset
      # Hashing could be done with `Ecto.Changeset.prepare_changes/2`, but that
      # would keep the database transaction open longer and hurt performance.
      |> put_change(:hashed_password, Pbkdf2.hash_pwd_salt(password))
      |> delete_change(:password)
    else
      changeset
    end
  end

  @doc """
  Confirms the account by setting `confirmed_at`.
  """
  def confirm_changeset(user) do
    now = DateTime.utc_now(:second)
    change(user, confirmed_at: now)
  end

  @doc """
  Verifies the password.

  If there is no user or the user doesn't have a password, we call
  `Pbkdf2.no_user_verify/0` to avoid timing attacks.
  """
  def valid_password?(
        %BudgetPlanningApp.Accounts.User{hashed_password: hashed_password},
        password
      )
      when is_binary(hashed_password) and byte_size(password) > 0 do
    Pbkdf2.verify_pass(password, hashed_password)
  end

  def valid_password?(_, _) do
    Pbkdf2.no_user_verify()
    false
  end
end
