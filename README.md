# CI/CD Infrastructure

A small self-hosted CI/CD playground using Docker, Arcane, and Tailscale.

This learning project runs application images without building them or checking out application source on the VPS. The management dashboard stays private. It is not a production reference architecture.

**Status:** Arcane, Tailscale, Cloudflared, and the demo application run on the VPS. A push to `main` has published and deployed an image through the private Arcane webhook. Arcane and Tailscale recovered after a reboot, and the public `/api/health` and `/api/version` endpoints work through Cloudflare Tunnel. Rollback and live failure tests remain.

## Why am I doing this?

At work, I deploy applications over SSH within a private network. I built this project to show the kind of deployment work I do and to explore a different way of putting the pieces together.

At work, a dedicated team handles network security, access control, and infrastructure protection. Here, I get to explore those concerns myself. Tailscale is new to me, and I think it's really cool: it lets me experiment with private networking while keeping the management dashboard and deployment webhook off the public internet.

This public project uses GitHub-hosted runners, so I also wanted to add guardrails rather than give a runner direct shell access to my server. My main goal is to keep development source code off the VPS and run only the built application image. Arcane's Git Sync requires a repository checkout on the server; it could sync a separate deployment-only repository, but I chose an image-based webhook workflow. I also wanted to experiment with event-driven deployments rather than scheduled polling. Git Sync supports webhooks too, so this isn't an argument against GitOps in general.

Along the way, I'm learning about OIDC, access policies, and infrastructure security. Am I overcomplicating things? Probably. But that's the point: this is a learning project, not a production reference architecture.

## Deployment strategy

GitHub Actions runs lint and race tests, builds one release image and publishes it to GHCR with full commit SHA and `main` tags. The runner temporarily joins Tailscale as `tag:runner` using OIDC, then calls Arcane's project redeploy webhook over HTTPS. Arcane pulls the image, runs a one-shot migration container on the VPS and starts the API from the same image when migration succeeds. Cloudflared exposes only the API and frontend.

Publication and webhook notification share a job-level concurrency lock. The job checks that its SHA is the current `main` head before updating `:main`. It succeeds when Arcane accepts the webhook with HTTP 202. The lock ends when the job finishes, so a later run can update `:main` while Arcane is still processing the previous request. GitHub may replace pending runs, and only this application's publish job participates in the lock. Check Arcane for the migration and deployment outcome.

## Monitoring

Arcane is the current monitoring baseline for deployment status, container state, and event visibility. A separate uptime monitor is deferred for now: it would add another service to operate and, if hosted on the same VPS, would not survive a host-level outage. Revisit Uptime Kuma when there is a concrete need for external HTTP probing, database checks, or backup-success heartbeats.

## Architecture

```mermaid
flowchart LR
    Admin["Administrator"]
    Runner["CI/CD Runner · tag:runner"]
    Visitor["Application client"]
    Cloudflare["Cloudflare Tunnel"]
    App["Go app · localhost:3003"]

    subgraph Gateway["Tailscale · tag:infra"]
        HTTPS["TCP 443"]
        Other["Other ports"]
    end

    Admin --> HTTPS
    Admin --> Other
    Runner --> HTTPS

    HTTPS --> Arcane
    Other -->|TCP 80| Arcane
    Other --> Services["Other services (planned)"]
    Visitor --> Cloudflare --> App
    Arcane --> Migrator["Migration container on VPS"]
    Migrator -->|Schema changes| DB["Supabase PostgreSQL"]
    App -->|Catalog data| DB

    linkStyle 2 stroke:#22c55e,stroke-width:2px
```

The policy gives the administrator access to infrastructure ports and restricts the runner to TCP 443, reserved for Arcane. Runner access to the gateway on TCP 443 has been tested. This is a network-level restriction, not API-level authorization.

Arcane and Tailscale share a network namespace across separate Compose projects. Arcane publishes no host ports, and Tailscale Funnel is disabled. Cloudflared uses host networking to reach the app at `127.0.0.1:3003`.

## Application and image

The Go backend lives in [cicd-demo](https://github.com/nabilfikrisp/cicd-demo). The deployed in-memory release listens on port `3003` by default and exposes `/api/health` and `/api/version`. The PostgreSQL-backed release adds `/api/ready`. The repository includes linting, race tests, and a multi-stage Dockerfile.

Pull requests to `main` run lint checks with read-only permissions. Pushes to `main` run lint and the backend race tests. The publish job has `packages: write`. The database credentials stay on the VPS.

The public image, `ghcr.io/nabilfikrisp/cicd-demo`, is published under the full commit SHA and `:main`. `/api/version` identifies the running commit. If the package becomes private, the publish job can use `GITHUB_TOKEN` with `packages: write` while repository Actions retains write access to the package. Arcane will need registry credentials from an account with package access and a `read:packages` token. Private pulls through Arcane have not been tested.

### Runner and webhook credentials

The application repository stores `TS_OIDC_CLIENT_ID`, `TS_OIDC_AUDIENCE`, and `ARCANE_WEBHOOK_URL` as GitHub Actions secrets. The Tailscale federated identity has Auth Keys write access for `tag:runner` and trusts this GitHub immutable subject:

```text
repo:nabilfikrisp@79518623/cicd-demo@1471480995:ref:refs/heads/main
```

A name-only subject caused an OIDC HTTP 403; Tailscale's Trust credentials page showed the received subject. The webhook secret uses the tailnet HTTPS hostname on port 443, even if Arcane's dialog displays an HTTP IP and port. Preserve the complete webhook path and token, and keep the URL out of Git and logs.

## Repository layout

```text
cicd-infra/
├── infra/
│   ├── arcane/
│   │   ├── compose.yml
│   │   ├── compose.local.yml
│   │   └── .env.example
│   ├── cloudflared/
│   │   ├── compose.yml
│   │   └── .env.example
│   ├── tailscale/
│   │   ├── compose.yml
│   │   ├── .env.example
│   │   └── config/serve.json
│   ├── setup.sh
│   └── teardown.sh
├── project-templates/cicd-demo/  # Compose and example environment for Arcane
├── projects/                 # Runtime files, ignored by Git
├── .gitignore
└── README.md
```

## Setup

Requirements: Docker, Docker Compose v2, Bash, a Tailscale account and connected client, and a Cloudflare account with a configured tunnel.

### 1. Configure Tailscale

In [Access Controls](https://login.tailscale.com/admin/acls), create these tags with `autogroup:admin` as the owner:

| Tag | Description |
| --- | --- |
| `tag:infra` | Shared Tailscale gateway for private infrastructure services and management dashboards. |
| `tag:runner` | Automation identity with restricted access to infrastructure services required for CI/CD deployments. |

Create two **General access rules** (not Tailscale SSH):

| Source | Destination | Port and protocol |
| --- | --- | --- |
| Your account email | `tag:infra`, `tag:runner` | `*` |
| `tag:runner` | `tag:infra` | `tcp:443` |

Remove or narrow the default allow-all rule after checking that other devices won't lose required access. Grants are additive. The runner rule allows the entire HTTPS listener, not individual API endpoints; Arcane authentication is still required. Keep port 443 dedicated to Arcane.

In [Keys](https://login.tailscale.com/admin/settings/keys), generate an **auth key**, not an API token:

- Description: `infra-gateway`
- Reusable: off
- Expiration: 1 day
- Ephemeral: off
- Tags: `tag:infra`

Enable MagicDNS and HTTPS certificates in [DNS settings](https://login.tailscale.com/admin/dns). The runner identity is reserved for GitHub Actions; don't assign it to the gateway.

### 2. Prepare environment files

From the repository root:

```bash
mkdir -p projects
realpath projects
id -u
id -g

(umask 077; cp -n infra/tailscale/.env.example infra/tailscale/.env)
(umask 077; cp -n infra/arcane/.env.example infra/arcane/.env)
(umask 077; cp -n infra/cloudflared/.env.example infra/cloudflared/.env)
chmod 600 infra/tailscale/.env infra/arcane/.env infra/cloudflared/.env
```

These commands preserve existing `.env` files and restrict them to the owner. Root and users with privileged Docker access can still read the secrets.

Generate an encryption key. Run this and copy the output:

```bash
docker run --rm ghcr.io/getarcaneapp/manager:latest /app/arcane generate secret
```

**`infra/tailscale/.env`**

```dotenv
TS_AUTHKEY=your-one-time-auth-key
TS_HOSTNAME=infra-local
```

**`infra/arcane/.env`**

```dotenv
ARCANE_APP_URL=https://infra-local.example-tailnet.ts.net
ARCANE_ENCRYPTION_KEY=your-generated-key
PROJECTS_DIR=/absolute/path/to/cicd-infra/projects
PUID=1000
PGID=1000
TZ=Asia/Jakarta
```

Use your actual tailnet DNS name, project path, UID and GID. Keep the project path identical on the host and inside Arcane because it deploys through the host Docker socket. Keep the encryption key stable across updates and back it up with Arcane's data.

**`infra/cloudflared/.env`**

```dotenv
TUNNEL_TOKEN=your-cloudflare-tunnel-token
```

Create a Cloudflare Tunnel and configure the application's public hostname to route to HTTP `127.0.0.1:3003`. The connector uses host networking. Keep the token private and do not route Arcane through the tunnel.

### 3. Optional: test Arcane without Tailscale

```bash
cd infra/arcane
docker compose -f compose.yml -f compose.local.yml up -d
```

Open <http://localhost:3552>. Only Arcane's `.env` is required. The local override binds the published port to localhost and explicitly overrides the server network settings. It is not automatically loaded by Compose.

Stop this stack before testing Tailscale:

```bash
docker compose -f compose.yml -f compose.local.yml down
cd ../..
```

### 4. Start the private stack

From the repository root:

```bash
bash infra/setup.sh
```

The script validates all three stacks, starts Tailscale before Arcane, recreates Arcane if the gateway container ID changes, and starts Cloudflared. It reports container status but does not verify service readiness.

`infra/tailscale/config/serve.json` configures tailnet-only HTTPS on port 443 and a private TCP forward on port 80 for clients with DNS problems. Prefer HTTPS.

Verify:

```bash
docker ps
docker exec tailscale tailscale status
docker exec tailscale tailscale serve status
docker exec tailscale wget -S -O /dev/null http://127.0.0.1:3552
```

Expect HTTP 200 from the last command. From a connected, authorized client, open the HTTPS URL shown by Serve or `http://<tailscale-ip>:80`. Test again with Tailscale disconnected and verify that access fails.

Once registered, the non-reusable auth key is consumed. You can clear `TS_AUTHKEY` from `.env` and rerun setup to remove it from the container environment. The persistent state volume preserves the node identity.

### 5. Sign in to Arcane

Sign in as `arcane`. Arcane generates the password on first start and writes it to `/app/data/initial-admin-password`. Run the following to copy the file out:

```bash
cd infra/arcane
(umask 077; docker compose cp arcane:/app/data/initial-admin-password .)
chmod 600 initial-admin-password
cat initial-admin-password
```

Sign in, change the password, and remove the copied file (`rm initial-admin-password`). Don't commit it. If using the local override, include both Compose files in the `cp` command as well.

### 6. Teardown and restart

From the repository root:

```bash
bash infra/teardown.sh
bash infra/setup.sh
```

Teardown stops Arcane before Tailscale with a 30-second shutdown timeout; it does **not** stop Cloudflared. To stop Cloudflared separately, run `docker compose --project-directory infra/cloudflared --env-file infra/cloudflared/.env -f infra/cloudflared/compose.yml down`. Avoid shutting down during deployments; the timeout doesn't guarantee every operation finishes.

Named volumes are preserved. **Do not use `down -v`** unless you deliberately want to delete persistent data.

## Things that broke (and what I learned)

- MagicDNS failed on Android, and direct IPv4 access to Serve returned 404, likely due to hostname routing. The private TCP forward fixed access without publishing Docker ports.
- Tailscale once lost access to Arcane; recreating Arcane fixed it. A stale shared network namespace is suspected but unconfirmed.
- Preserving Tailscale's state volume keeps its identity and IP across restarts. Renaming a node does not change its ACL tags; updating the tags fixed access after migrating to `tag:infra`.

## Security guardrails

Configured and tested:

- Private Arcane access through Tailscale, no published management ports or Funnel. Administrator and runner grants are separate; the runner has reached Arcane on TCP 443.
- Secrets outside Git, owner-only `.env` files, and persistent state preserved across restarts.

Ongoing security work:

- The Tailscale admin console reports a known security vulnerability on a machine and recommends updating it to version `1.104.7`. Identify the affected machine, update it to a supported fixed version, and verify connectivity afterward.
- The application's `main` ruleset requires lint and tests, and pull request checks have read-only repository permissions. Protect future deployment workflows as well.
- Maintain the short-lived OIDC identity scoped to the trusted repository and branch, ephemeral `tag:runner` nodes, and minimal workflow permissions.
- Reserve TCP 443 for Arcane; use the project-scoped webhook credential, never an admin credential or SSH access. Keep the webhook URL out of logs and Git.
- Pin third-party Actions to full commit SHAs, use tested image versions, and test rollback and deployment concurrency behavior.
- Keep Cloudflared limited to the Go application, enable MFA, and back up state and encryption keys.

A few risks remain: Arcane's Docker socket is effectively host-level privilege, shared network namespaces allow local communication outside Tailscale grants, and the gateway is a single point of failure. HTTP over Tailscale is network-encrypted but lacks application-layer TLS; prefer HTTPS. A compromised deployment runner could still publish or deploy a malicious image within its granted privileges. None of this is a claim of production readiness.

Check `git diff --cached` and ensure real `.env` files are not already tracked. Gitignore cannot undo a previous secret leak.

## VPS deployment

For a fresh VPS, clone this infrastructure repository, prepare the three environment files above, and run `bash infra/setup.sh`. Use a fresh Tailscale auth key and, for a fresh Arcane database, a new encryption key. Never enable the local Compose override on the VPS.

The demo app was deployed manually over SSH from a Compose file under the ignored `projects/` directory, without cloning its source repository on the VPS. Its port is bound to `127.0.0.1:3003`. Verify `/api/health` and `/api/version` locally and through the Cloudflare hostname. The public GHCR package requires no registry credentials.

### Configure the app with Supabase

Complete these steps before merging the first PostgreSQL release into `main`.

1. Follow the [cicd-demo database setup](https://github.com/nabilfikrisp/cicd-demo#supabase-setup) to run the bootstrap SQL once and set distinct passwords for `catalog_migrator` and `catalog_app`.
2. Save the current Compose file, environment and full commit SHA from `/api/version` for rollback. Export any in-memory catalog records you need before replacing the container. The new catalog starts empty.
3. In the existing Arcane project, upload the Supabase CA certificate as `postgres-ca.crt` beside the Compose file. Both containers run as UID 65532 and must be able to read the certificate. The [Compose template](project-templates/cicd-demo/compose.yml) mounts it read-only at `/run/postgres/ca.crt`.
4. Create the two files below in the live project directory. Use mode `0600` and make them readable by Arcane. Use the Supabase Session pooler host on port 5432 and URL-encode each password. Keep Arcane's automatic injection of project environment variables disabled so each container receives only its own database login.
   - [`.env.example`](project-templates/cicd-demo/.env.example) → `.env` with `DATABASE_URL` for `catalog_app.PROJECT_REF` and `APP_IMAGE_TAG=main`.
   - [`.env.migrate.example`](project-templates/cicd-demo/.env.migrate.example) → `.env.migrate` with `MIGRATION_DATABASE_URL` for `catalog_migrator.PROJECT_REF`. Only the `migrate` service loads this file.
5. Save the Compose template in the same project so its webhook still works. Validate with `docker compose config --quiet` from the live project directory. Wait for CI to publish the first image containing both `/migrate` and `/server` before redeploying.

Each redeploy runs `/migrate up`. Compose waits for exit code 0 before starting the new API. A successful migration container stays exited. If it fails, inspect `docker compose logs migrate`, correct the problem and redeploy. A failed migration can leave the app unavailable during container replacement. Goose tracks applied migrations, so a retry picks up pending changes. The webhook only triggers deployment, and GitHub Actions can finish successfully even when the migration fails.

After the webhook runs, check the Arcane activity log, then query the VPS and the public hostname. Expect `/api/ready` to return HTTP 200 and `/api/version` to identify the published commit.

```bash
curl -fsS http://127.0.0.1:3003/api/ready
curl -fsS http://127.0.0.1:3003/api/version
```

Container replacement causes a brief outage. To roll back to a compatible PostgreSQL release, set `APP_IMAGE_TAG` to its full SHA and redeploy in Arcane. For the first rollback to the in-memory release, restore its saved Compose file and environment, pin the previous image SHA and use `/api/health`. Database migrations stay applied. Restore the new Compose configuration with `APP_IMAGE_TAG=main` to resume following CI releases.

## What's next

### Phase 1 — Make it work

- [x] Arcane standalone and private local integration
- [x] Shared gateway, access policies, setup and teardown scripts
- [x] Build a small Go backend in a separate repository, with linting, tests, and a multi-stage Dockerfile
- [x] Deploy infrastructure to the VPS and test reboot recovery
- [ ] Improve infrastructure readiness checks
- [x] Deploy the demo application manually and verify its endpoints
- [x] Create and manually test the Arcane project webhook
- [x] Set up GitHub Actions and GHCR with restricted workflow permissions
- [x] Configure short-lived Tailscale runner authentication via OIDC
- [x] Integrate Arcane's inbound webhook and verify runner access to TCP 443
- [x] Expose only the Go backend through Cloudflare Tunnel
- [x] Test automated deployment
- [ ] Test rollback and live publication and notification failure cases

Done when a push to `main` can deploy the application without SSH or an application repository checkout on the VPS.

### Phase 2 — Software supply chain security

- [ ] Scan Go dependencies with `govulncheck`
- [ ] Scan the built container image with Trivy before publishing to GHCR
- [ ] Scan the repository for secrets with Gitleaks
- [ ] Block HIGH and CRITICAL image vulnerabilities, with documented exceptions if needed
- [ ] Rescan published images periodically for newly discovered vulnerabilities
- [ ] Experiment with SBOM generation and image signing/verification with Cosign (optional)

Build once, scan that same image, and publish it only if the security checks pass. Scanning runs in CI, not as another permanent service on the VPS.

Automated scanning comes later; images are not yet automatically checked for known vulnerabilities. Phase 1 access controls remain part of the baseline.

References: [Arcane](https://getarcane.app/docs/) · [Tailscale Docker](https://tailscale.com/kb/1282/docker) · [Tailscale Serve](https://tailscale.com/kb/1242/tailscale-serve) · [Docker Compose](https://docs.docker.com/compose/)
