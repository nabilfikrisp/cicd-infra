# Things that went wrong

[Back to infrastructure](../README.md) · [Verify a release](deployment.md#verify-a-release) · [Manual rollback](deployment.md#roll-back-the-app)

These are the failures I actually ran into while putting this together. I've tried to leave the guesses in here too, with a note where I couldn't prove them.

| Symptom                                  | First place I'd look                                     |
| ---------------------------------------- | -------------------------------------------------------- |
| GitHub is green but the site returns 502 | [App and migration state](#the-site-returns-502)         |
| PostgreSQL reports `28P01`               | [The migrator's login](#the-password-worked-in-psql)     |
| Tailscale returns 403 to Actions         | [The actual OIDC subject](#tailscale-rejects-the-runner) |
| The dashboard disappears                 | [Gateway and Arcane](#arcane-disappears)                 |
| MagicDNS fails on a phone                | [The private fallback](#magicdns-on-android)             |

## The site returns 502

I saw a successful publish job and two containers in Docker. For a minute I thought that meant the app was running. The status column told a different story.

From `projects/cicd-demo/` on the VPS, run these before restarting anything.

```bash
docker compose ps -a
docker compose logs --tail 50 migrate
docker compose logs --tail 50 app
```

| What I saw                   | What it meant                                          |
| ---------------------------- | ------------------------------------------------------ |
| `migrate` exited with code 1 | The migration command failed                           |
| `app` stayed in `Created`    | Compose was waiting for a successful migration         |
| Cloudflare returned 502      | The connector had no running API to reach on port 3003 |

The webhook returned HTTP 202 when Arcane accepted the request. GitHub had already finished by the time I needed the migration log.

If the app **is** running, try `curl -i http://127.0.0.1:3003/api/ready`. A 503 points back to the app and database. If that returns 200 and only the public route fails, check the tunnel hostname, the origin `http://127.0.0.1:3003` and the connector logs. From the infrastructure repo root, run `docker compose -f infra/cloudflared/compose.yml logs --tail 50`.

## The password worked in psql

My migration log said `password authentication failed for user "catalog_migrator"` with SQLSTATE `28P01`. The useful clue was that I could connect manually from the same VPS.

From the live project directory, replace the host and project reference. Enter the **raw migrator password** at the prompt.

```bash
docker run --rm -it -v "$PWD/postgres-ca.crt:/ca.crt:ro" postgres:17-alpine \
  psql -W 'host=POOLER_HOST port=5432 dbname=postgres user=catalog_migrator.PROJECT_REF sslmode=verify-full sslrootcert=/ca.crt' \
  -c 'SELECT current_user;'
```

- **Login fails.** Check the pooler host, project reference and whether the role has a password. [Bootstrap and password setup](https://github.com/nabilfikrisp/cicd-demo#supabase-setup) are separate steps.
- **Login works.** Compare the role and password with `MIGRATION_DATABASE_URL` in `.env.migrate` privately. The password in the URL needs percent-encoding exactly once. The runtime URL in `.env` uses a different role.

In my case I'd set the environment incorrectly. `docker compose config --quiet` had passed because it only checked the Compose configuration. Don't paste the full output of `docker compose config` into an issue. It can contain the passwords.

After fixing the file, redeploy the project in Arcane. If you're managing that same project from the terminal and the image is already present, you can recreate it locally on the VPS.

```bash
docker compose config --quiet && docker compose up -d --force-recreate --pull never
```

Expect a brief interruption. [Check the result](deployment.md#verify-a-release) before assuming the problem is gone.

## Tailscale rejects the runner

I originally set up trust using only a repository name. GitHub sent a subject containing immutable owner and repository IDs. In Tailscale's **Trust credentials**, open the identity and compare the subject in the last error with the [configured subject](security.md#connect-github-actions). Check the repository and branch before changing trust.

If authentication succeeds but the webhook fails, check `docker exec tailscale tailscale serve status`. Use the private HTTPS hostname on port 443 and preserve the complete webhook path and token.

## Arcane disappears

```bash
docker exec tailscale tailscale status
docker exec tailscale tailscale serve status
docker exec tailscale wget -S -O /dev/null http://127.0.0.1:3552
```

Once, recreating Arcane fixed this for me. I suspect it was still attached to an old network namespace, but I never confirmed that. [The setup script](../infra/setup.sh) now checks whether it replaced the gateway and recreates Arcane if it did.

Preserving the gateway state volume kept its identity and IP across restarts. Renaming the node didn't update its tags. I had to check the device actually had `tag:infra`.

## MagicDNS on Android

MagicDNS failed on my phone and using the raw Tailscale IP against the HTTPS route gave me a 404. I suspect hostname routing was involved. The private TCP forward on port 80 let me reach `http://<tailscale-ip>:80` from an authorized device without publishing a host port.

I prefer the [Serve HTTPS hostname](https://tailscale.com/docs/features/tailscale-serve). The fallback relies on the tailnet for transport encryption and doesn't add application-layer TLS.
