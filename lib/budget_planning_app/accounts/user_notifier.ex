defmodule BudgetPlanningApp.Accounts.UserNotifier do
  import Swoosh.Email

  alias BudgetPlanningApp.Mailer
  alias BudgetPlanningApp.Accounts.User

  # Delivers the email using the application mailer.
  defp deliver(recipient, subject, body) do
    from_email =
      Application.get_env(:budget_planning_app, :mailer_from_email, "contact@example.com")

    email =
      new()
      |> to(recipient)
      |> from({"Budget Planner", from_email})
      |> subject(subject)
      |> text_body(body)

    with {:ok, _metadata} <- Mailer.deliver(email) do
      {:ok, email}
    end
  end

  @doc """
  Deliver instructions to update a user email.
  """
  def deliver_update_email_instructions(user, url) do
    deliver(user.email, "Update email instructions", """

    ==============================

    Hi #{user.email},

    You can change your email by visiting the URL below:

    #{url}

    If you didn't request this change, please ignore this.

    ==============================
    """)
  end

  @doc """
  Tell a user an admin has approved their account.

  Deliberately not a magic link. Approval and authentication are separate
  moments: a token minted when the admin clicks Approve would almost always
  have passed its 15-minute window before the person read the mail, so this
  points at the log-in page and lets them ask for a fresh link themselves.
  """
  def deliver_account_approved(user, url) do
    deliver(user.email, "Your account has been approved", """

    ==============================

    Hi #{user.email},

    An administrator has approved your Budget Planner account. You can log in
    here:

    #{url}

    Choose "Log in with email" and we will send you a link.

    ==============================
    """)
  end

  @doc """
  Deliver instructions to log in with a magic link.
  """
  def deliver_login_instructions(user, url) do
    case user do
      %User{confirmed_at: nil} -> deliver_confirmation_instructions(user, url)
      _ -> deliver_magic_link_instructions(user, url)
    end
  end

  defp deliver_magic_link_instructions(user, url) do
    deliver(user.email, "Log in instructions", """

    ==============================

    Hi #{user.email},

    You can log into your account by visiting the URL below:

    #{url}

    If you didn't request this email, please ignore this.

    ==============================
    """)
  end

  defp deliver_confirmation_instructions(user, url) do
    deliver(user.email, "Confirmation instructions", """

    ==============================

    Hi #{user.email},

    You can confirm your account by visiting the URL below:

    #{url}

    If you didn't create an account with us, please ignore this.

    ==============================
    """)
  end
end
