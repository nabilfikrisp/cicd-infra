# First boot on a VPS

[Back to infrastructure](../README.md) · [Deployment](deployment.md) · [Troubleshooting](troubleshooting.md)

My first checkpoint is pretty modest. I want to be able to sign in to Arcane from my own device, then disconnect Tailscale and lose access. The app can wait until that works.

Start with a Linux VPS, Git, Bash, Docker with Compose v2 or later, a Tailscale account and connected client, and a Cloudflare account with a tunnel. Keep a separate way to reach the VPS while changing network access.

```bash
git clone https://github.com/nabilfikrisp/cicd-infra.git
cd cicd-infra
docker info
docker compose version
```

Run commands from this repository's root unless a step says otherwise.

## 1. Give the gateway an identity

In [Tailscale Access Controls](https://login.tailscale.com/admin/acls), create `tag:infra` for the gateway and `tag:runner` for temporary CI nodes. I use `autogroup:admin` as the tag owner. These are the general network access rules I used.

| From                       | To                           | Allowed   |
| -------------------------- | ---------------------------- | --------- |
| My Tailscale account email | `tag:infra` and `tag:runner` | All ports |
| `tag:runner`               | `tag:infra`                  | TCP 443   |

Check for broader grants, including the default allow-all rule. Narrow those only after checking what your other devices need. [Why this matters](security.md#who-can-reach-what).

In [Keys](https://login.tailscale.com/admin/settings/keys), create a one-time auth key named `infra-gateway`, tagged `tag:infra`. I set expiry to one day and turn off both **Reusable** and **Ephemeral**. I want the gateway's identity to persist across reboots.

Enable MagicDNS and HTTPS certificates in [DNS settings](https://login.tailscale.com/admin/dns).

## 2. Prepare the three infrastructure environments

```bash
mkdir -p projects
realpath projects
id -u
id -g
(
  umask 077
  for stack in tailscale arcane cloudflared
  do
    file="infra/$stack/.env"
    if [ ! -e "$file" ]; then
      cp "$file.example" "$file"
    fi
    chmod 600 "$file"
  done
)
```

This leaves existing files in place. Fill in the copies, keeping the examples free of credentials.

| File                                                        | Values to supply                                                                                                              |
| ----------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------- |
| [infra/tailscale/.env](../infra/tailscale/.env.example)     | `TS_AUTHKEY` and `TS_HOSTNAME`, for example `infra-local`                                                                     |
| [infra/arcane/.env](../infra/arcane/.env.example)           | `ARCANE_APP_URL` using the gateway's full tailnet HTTPS URL, `ARCANE_ENCRYPTION_KEY`, `PROJECTS_DIR`, `PUID`, `PGID` and `TZ` |
| [infra/cloudflared/.env](../infra/cloudflared/.env.example) | `TUNNEL_TOKEN` from your tunnel                                                                                               |

Use the absolute path printed by `realpath projects` and the two numbers from `id` for Arcane. Docker resolves bind mounts on the host. Arcane needs to see the projects at that exact same path.

For a **new** Arcane database, generate an encryption key in a private terminal.

```bash
docker run --rm ghcr.io/getarcaneapp/manager:latest /app/arcane generate secret
```

Keep the key with your backups. If you're restoring Arcane, reuse the original key.

In Cloudflare, route the app hostname to `http://127.0.0.1:3003`. Keep Arcane off the public tunnel. Until the app is deployed, there's nothing listening on that port.

## 3. Start the private stack

```bash
bash infra/setup.sh
docker exec tailscale tailscale status
docker exec tailscale tailscale serve status
docker exec tailscale wget -S -O /dev/null http://127.0.0.1:3552
```

[setup.sh](../infra/setup.sh) checks the Compose configs, starts Tailscale, recreates Arcane if the gateway container ID changed, then starts cloudflared. The final status table tells you which containers started. Give Arcane time to initialize and look for HTTP 200 from the last command.

From an authorized device, open the HTTPS URL printed by Serve. Check that it matches `ARCANE_APP_URL`. Disconnect Tailscale on that device and confirm the dashboard becomes unreachable. Reconnect before signing in.

After registration, clear the consumed `TS_AUTHKEY` in the environment file and run setup again to remove it from the container environment. Preserve the Tailscale state volume.

## 4. Sign in

The first account is `arcane`. In a private terminal, copy out the initial password and read it.

```bash
(
  cd infra/arcane
  umask 077
  docker compose cp arcane:/app/data/initial-admin-password .
  chmod 600 initial-admin-password
  cat initial-admin-password
)
```

Change the password after signing in, then remove the copy with `rm infra/arcane/initial-admin-password`. Continue with [the app project](deployment.md).

## Restarting later

Wait for deployments to finish. [teardown.sh](../infra/teardown.sh) stops Arcane before Tailscale with a 30-second timeout. It preserves named volumes and leaves cloudflared and the app alone.

```bash
bash infra/teardown.sh
bash infra/setup.sh
```

To stop the public tunnel separately, run `docker compose -f infra/cloudflared/compose.yml down`. Avoid `down -v` unless you intend to delete persistent state.

## Optional local Arcane test

I used this to check Arcane before adding Tailscale. Use a development machine with just the Arcane environment prepared. Keep this override off the VPS.

```bash
cd infra/arcane
docker compose -f compose.yml -f compose.local.yml up -d
```

Open <http://localhost:3552>. Include both Compose files when copying out the initial password too. Stop this stack before switching to the private setup.

```bash
docker compose -f compose.yml -f compose.local.yml down
```
