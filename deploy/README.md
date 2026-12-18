# Deploying to the Oracle Cloud VM

These files run the app on one Oracle Always Free Ampere A1 VM (arm64,
Ubuntu 24.04) with Docker Compose:

```
Browser --HTTPS--> caddy (80/443, automatic certificate)
                     -> app (Phoenix release, port 4000, internal only)
                        -> db (Postgres 18, internal only, Docker volume)
cron: nightly pg_dump --> Object Storage bucket (off the VM)
```

| File | What it is |
| --- | --- |
| `compose.yaml` | The three services. Postgres and the app publish no ports. |
| `Caddyfile` | HTTPS and reverse proxy for `PHX_HOST`. |
| `.env.example` | Every setting the stack needs, with placeholders. |
| `backup.sh` | Nightly `pg_dump` to the `budget-backups` bucket. |
| `../.github/workflows/deploy.yml` | Builds the arm64 image, pushes it to ghcr.io, and deploys once you switch it on. |

Everything outside the VM (account, compartment, network, security list,
bucket, policies, alarms) is in the setup plan PDF. This README covers the VM
side and how to rebuild.

## First-time setup on the VM

Assumes the VM is up, patched, Docker is installed (plan steps 5 to 8), and
the image is on ghcr.io (first push to `main`).

1. Make the folder and copy the files in. From your PC, in the repo:

   ```sh
   ssh ubuntu@<VM_IP> 'sudo mkdir -p /opt/budget-app && sudo chown ubuntu: /opt/budget-app'
   scp deploy/compose.yaml deploy/Caddyfile deploy/backup.sh deploy/.env.example ubuntu@<VM_IP>:/opt/budget-app/
   ```

2. Create the real `.env` on the VM and fill in every value:

   ```sh
   cd /opt/budget-app
   cp .env.example .env
   nano .env
   chmod 600 .env
   docker compose config --quiet && echo "config OK"
   ```

   `docker compose config` stops with "set X in .env" if anything required is
   missing. Use `openssl rand -hex 32` for the database password (letters and
   digits only, because it becomes part of `DATABASE_URL`).

3. Log in to ghcr.io so the VM can pull the private image. Use a classic
   personal access token with only `read:packages`:

   ```sh
   echo <token> | docker login ghcr.io -u alexander-arevalo --password-stdin
   ```

4. Start the database, run migrations, then everything:

   ```sh
   docker compose up -d db
   docker compose run --rm app bin/migrate
   docker compose up -d
   docker compose ps
   docker compose logs -f app
   ```

   Migrations don't run on boot; `bin/migrate` is the step that applies them.

5. Point your domain's A record at the VM. Caddy gets the certificate on its
   own; watch it with `docker compose logs -f caddy`. If LiveView connects
   then drops, `PHX_HOST` doesn't match the domain exactly.

6. Log in for the first time as described under "First admin" in the main
   README (the account from `ADMIN_EMAIL`).

## Turn on automatic deploys

The `deploy` job in `deploy.yml` is skipped until you switch it on, so pushes
to `main` only build and push the image until then.

1. On the VM, create the deploy user and give it the stack:

   ```sh
   sudo adduser --disabled-password --gecos "" deploy
   sudo usermod -aG docker deploy
   sudo chown -R deploy:deploy /opt/budget-app
   sudo chmod 600 /opt/budget-app/.env
   sudo usermod -aG deploy ubuntu   # so you can still work in the folder
   sudo chmod 770 /opt/budget-app
   ```

   After this, run Compose commands in that folder as deploy:
   `sudo -u deploy docker compose ps`. (Members of the docker group are
   effectively root, so keep this account for CI only.)

2. On your PC, make a key just for CI and install it for deploy:

   ```sh
   ssh-keygen -t ed25519 -f deploy_key -C github-actions-deploy
   ```

   Put `deploy_key.pub` in `/home/deploy/.ssh/authorized_keys` (folder 700,
   file 600, owned by deploy). Then log deploy in to ghcr.io with the step 3
   command, run as `sudo -iu deploy`.

3. Get the host key and check it: run `ssh-keyscan <VM_IP>` on your PC, and
   compare its ed25519 fingerprint with
   `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub` on the VM.

4. In GitHub, Settings > Secrets and variables > Actions:
   - Secrets: `SSH_HOST` (the VM's IP), `SSH_PRIVATE_KEY` (contents of
     `deploy_key`), `SSH_KNOWN_HOSTS` (the checked `ssh-keyscan` lines).
   - Variables: `DEPLOY_ENABLED` = `true`.

5. Test: `ssh -i deploy_key deploy@<VM_IP> docker ps`, then push a small
   visible change to `main` and watch it reach your domain.

To pause deploys, set `DEPLOY_ENABLED` to anything else.

Each deploy pulls the image tagged with the commit it built, runs
`bin/migrate`, and restarts only the app. To roll back by hand:

```sh
cd /opt/budget-app
APP_TAG=<older commit sha> docker compose up -d app
```

(Roll back only to a commit whose migrations match the database.)

## Backups

1. Install the OCI CLI and confirm the instance principal works (plan
   step 17): `oci os ns get --auth instance_principal`.
2. Make the script private and schedule it as the user that runs Compose
   (`deploy` once automatic deploys are on: `sudo crontab -u deploy -e`, and
   install the OCI CLI as that user):

   ```sh
   chmod 700 /opt/budget-app/backup.sh
   crontab -e
   # 0 18 * * * OCI_BIN=/home/<user>/bin/oci /opt/budget-app/backup.sh >> /opt/budget-app/backup.log 2>&1
   ```

   Set `OCI_BIN` to the path the OCI installer printed. `BACKUP_BUCKET`
   overrides the bucket name (default `budget-backups`).

3. Run it once by hand and check the bucket has a `budget-<time>.dump` file.

### Restore test (do this once, then after big changes)

```sh
cd /opt/budget-app
oci os object list --auth instance_principal -bn budget-backups --query 'data[].name'
oci os object get --auth instance_principal -bn budget-backups --name <file>.dump --file /tmp/restore.dump
docker compose exec -T db createdb -U budget restore_test
docker compose exec -T db pg_restore -U budget -d restore_test --no-owner < /tmp/restore.dump
docker compose exec db psql -U budget -d restore_test -c 'select count(*) from users;'
docker compose exec -T db dropdb -U budget restore_test
rm /tmp/restore.dump
```

## If the VM disappears: rebuild

Oracle may reclaim an idle Always Free VM. Nothing on the VM is the only copy
of anything you need, if these three are true:

- The code and these files are on GitHub.
- The latest database dump is in the `budget-backups` bucket (14 days kept).
- Your `.env` values are saved somewhere safe off the VM (a password
  manager). Without the same `SECRET_KEY_BASE`, everyone is just logged out;
  without the database password you simply set a new one.

Steps:

1. Launch a new VM as in plan step 5, then steps 6 to 8 (patch, firewall,
   Docker). If the reclaim kept the network and policies, skip phases 1 and 2.
2. Update the dynamic group rule (plan step 17) to the new VM's OCID, so the
   instance principal works again.
3. Do "First-time setup on the VM" above, steps 1 to 3, with your saved
   `.env` values.
4. Restore the newest dump into the empty database before starting the app:

   ```sh
   docker compose up -d db
   oci os object get --auth instance_principal -bn budget-backups --name <newest>.dump --file /tmp/latest.dump
   docker compose exec -T db pg_restore -U budget -d budget_prod --no-owner < /tmp/latest.dump
   docker compose run --rm app bin/migrate
   docker compose up -d
   ```

5. Point the A record at the new IP, update the `SSH_HOST` and
   `SSH_KNOWN_HOSTS` secrets, and redo "Turn on automatic deploys" step 1
   to 2 on the new VM.

Phase 9 of the plan (Terraform) turns steps 1 and 2 into one `terraform apply`.
