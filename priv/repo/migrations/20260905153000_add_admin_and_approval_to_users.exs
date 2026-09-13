defmodule BudgetPlanningApp.Repo.Migrations.AddAdminAndApprovalToUsers do
  use Ecto.Migration

  def up do
    alter table(:users) do
      add :is_admin, :boolean, default: false, null: false
      # pending | approved | rejected — decides whether this account is
      # allowed to log in at all. New sign-ups land on "pending" so a public
      # deployment can't be used by whoever finds the registration page.
      add :status, :string, default: "pending", null: false
      add :approved_at, :utc_datetime
    end

    create constraint(:users, :users_status_must_be_known,
             check: "status in ('pending', 'approved', 'rejected')"
           )

    create index(:users, [:status])

    # Grandfather everyone who already had an account. Without this the new
    # default would silently lock out every existing user — including whoever
    # runs the migration.
    execute "UPDATE users SET status = 'approved', approved_at = (NOW() AT TIME ZONE 'utc')"
  end

  # Present for completeness, but rolling this back is a one-way loss: `up/0`
  # re-creates `is_admin` with its `false` default and has no way to know who
  # was an admin before, so a rollback-then-migrate cycle leaves nobody able to
  # reach /admin/users without a manual database write. Don't reach for this
  # without a plan to restore the admin flags.
  def down do
    drop constraint(:users, :users_status_must_be_known)
    drop index(:users, [:status])

    alter table(:users) do
      remove :is_admin
      remove :status
      remove :approved_at
    end
  end
end
