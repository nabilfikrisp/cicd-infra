# Deploying the catalog

[Back to infrastructure](../README.md) · [First boot](setup.md) · [Troubleshooting](troubleshooting.md)

I set up the first Compose project manually over SSH. After that, a push to `main` in the **application repo** should be enough. When I'm changing only a VPS setting, I can redeploy the existing image from Arcane.

Already have the project running? Jump to [verification](#verify-a-release) or [rollback](#roll-back-the-app).

## Prepare the project

1. Finish [the private stack](setup.md) and the [one-time Supabase setup](https://github.com/nabilfikrisp/cicd-demo#supabase-setup). Have both role passwords, the Session pooler host, the project reference and the CA certificate ready.
2. Check that GHCR has a release with both `/migrate` and `/server`. The public image is `ghcr.io/nabilfikrisp/cicd-demo`. If replacing a running app, save the current Compose file, environment files and the full commit from `/api/version` in a private location first.
3. From the root of this repo on the VPS, prepare a fresh project. The commands below leave existing files untouched. For an existing project, compare its Compose file with the [template](../project-templates/cicd-demo/compose.yml) and apply the changes deliberately. Keep the same Arcane project so its webhook stays valid.

```bash
mkdir -p projects/cicd-demo
(
  umask 077
  src=project-templates/cicd-demo
  dst=projects/cicd-demo
  test -e "$dst/compose.yml" || cp "$src/compose.yml" "$dst/compose.yml"
  test -e "$dst/.env" || cp "$src/.env.example" "$dst/.env"
  test -e "$dst/.env.migrate" || cp "$src/.env.migrate.example" "$dst/.env.migrate"
  chmod 600 "$dst/.env" "$dst/.env.migrate"
)
```

Copy the Supabase CA into that directory as `postgres-ca.crt`. Here's what I expect to find in `projects/cicd-demo/`.

| File              | What belongs there                                                                                                                         |
| ----------------- | ------------------------------------------------------------------------------------------------------------------------------------------ |
| `compose.yml`     | The [release template](../project-templates/cicd-demo/compose.yml) with two services using one image                                       |
| `.env`            | [Runtime settings](../project-templates/cicd-demo/.env.example) with `DATABASE_URL` for `catalog_app.PROJECT_REF` and `APP_IMAGE_TAG=main` |
| `.env.migrate`    | [Migration settings](../project-templates/cicd-demo/.env.migrate.example) with `MIGRATION_DATABASE_URL` for `catalog_migrator.PROJECT_REF` |
| `postgres-ca.crt` | Public CA certificate, readable by UID 65532, mounted read-only at `/run/postgres/ca.crt`                                                  |

Replace the placeholders in both environment files. Use each role's own password, percent-encoded once, with the Session pooler on `5432`. Keep `sslmode=verify-full` and the certificate path from the examples. The admin password stays off the VPS.

Make sure Arcane's configured user can read the files. Keep automatic injection of project environment variables disabled in Arcane so only the migrator receives its database login.

## First deployment

Run these from the repo root. Stay in the project directory for the rest of this guide.

```bash
cd projects/cicd-demo
chmod 644 postgres-ca.crt
docker compose config --quiet
```

Silence and exit code zero mean the configuration parsed. I got past this check with the wrong password, so there's still one fairly important test left.

Deploy the project in Arcane, or use the same Compose project from this directory for the initial launch.

```bash
docker compose pull
docker compose up -d
```

Check that the project in Arcane points to this directory. [Connect the webhook to Actions](security.md#connect-github-actions) before expecting automated releases.

## Verify a release

I check the migration first, then the running API, then the public route.

```bash
docker compose ps -a
docker compose logs --tail 30 migrate
curl -fsS http://127.0.0.1:3003/api/ready
curl -fsS http://127.0.0.1:3003/api/version
```

| Check          | What success looks like                                               |
| -------------- | --------------------------------------------------------------------- |
| `migrate`      | `Exited (0)`, with newly applied migrations or an up-to-date database |
| `app`          | Running and healthy after startup                                     |
| `/api/ready`   | HTTP 200 and `status: ready`                                          |
| `/api/version` | Full commit matches the release you intended to run                   |

Repeat both HTTP checks over your Cloudflare hostname. For my deployment these are [readiness](https://cicd-demo.nabilfikrisp.my.id/api/ready) and [version](https://cicd-demo.nabilfikrisp.my.id/api/version). If only the public checks fail, [start at the tunnel](troubleshooting.md#the-site-returns-502).

A failed migration blocks the new app. With one instance, the old one may already be gone. Correct the cause, recreate the affected containers and check again. Migrations that already succeeded stay applied.

## Roll back the app

This is the manual procedure I'd use. I still need to rehearse it end to end on the VPS. Allow for a short interruption.

1. Check the last successful deployment and find its **full** commit SHA in your saved version response or GHCR. Check compatibility with the current schema before continuing.
2. Set `APP_IMAGE_TAG` in the live `.env` to that SHA. This pins both services. Leave the database URLs alone.
3. Redeploy in Arcane. Check [readiness and version](#verify-a-release) again. The image's migration command runs `up`, so later database changes stay in place.
4. When the fix is published, restore `APP_IMAGE_TAG=main` and redeploy. Until you do, webhook calls still use the pinned version.

> [!WARNING]
> An incompatible schema needs a separate recovery decision. Review the applied SQL and backups before touching the database. A blind `down` can destroy data. [Migration consequences](https://github.com/nabilfikrisp/cicd-demo/blob/main/docs/database.md#try-a-migration-locally)

The original in-memory image is a special case. It lacks `/migrate` and `/api/ready`. Going that far back requires its saved Compose file and environment, the previous SHA and a check against `/api/health`. Export any in-memory records you need before replacing that container. They're never copied into Supabase automatically.
