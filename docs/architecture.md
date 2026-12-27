# How the pieces fit together

[Back to infrastructure](../README.md) · [Setup](setup.md) · [Security](security.md)

I find it easier to draw this as two requests. A visitor wants to use the catalog. A runner wants to ask Arcane to replace it. Only the first request should work from the public internet.

```mermaid
flowchart TD
    Visitor["Visitor"] --> Tunnel["Cloudflare Tunnel"]
    subgraph VPS
        Tunnel --> Connector["cloudflared · host network"]
        Connector --> App["Go API · 127.0.0.1:3003"]
        subgraph Gateway["Shared network namespace · tag:infra"]
            Serve["Tailscale Serve"] --> Arcane["Arcane · 127.0.0.1:3552"]
        end
        Arcane --> Docker["Host Docker socket"]
        Docker --> Migrator["One-shot migrator"]
        Docker --> App
    end
    Admin["My device"] -->|HTTPS| Serve
    Runner["GitHub runner · tag:runner"] -->|TCP 443| Serve
    Docker -->|Pull image| GHCR["GitHub Container Registry"]
    App -->|catalog_app| DB[(Supabase)]
    Migrator -->|catalog_migrator| DB
```

## Two different localhost addresses

I have to remind myself which container I'm looking at when I see `127.0.0.1`. There are two different loopback interfaces involved here.

| Listener         | Where it lives                          | Who reaches it                                                                               |
| ---------------- | --------------------------------------- | -------------------------------------------------------------------------------------------- |
| `127.0.0.1:3003` | Host network                            | [cloudflared](../infra/cloudflared/compose.yml) and local processes                          |
| `127.0.0.1:3552` | Tailscale container's network namespace | [Tailscale Serve](../infra/tailscale/config/serve.json) and processes sharing that namespace |

[Arcane](../infra/arcane/compose.yml) joins the [Tailscale container](../infra/tailscale/compose.yml) with `network_mode: container:tailscale`. There's no public dashboard port. I use HTTPS on 443 inside the tailnet. A private forward on port 80 is there for a DNS issue I ran into on Android. The runner only gets 443.

## Why pull an image?

I wanted the VPS to run an image without checking out application source. The runner publishes to GHCR and sends a webhook. Arcane uses the host Docker socket to manage the Compose project. All the Go and frontend build tools stay off the VPS.

I did consider Arcane's Git Sync. A separate repo with just deployment files could work too. I went with a webhook because I wanted to see the whole path from a push to a running container, and I already had an image to deploy.

## Why a separate migration container?

At first this felt pretty close to migrating on app startup. The order is the same. What changes is who gets the migration password, and whether restarting the API runs migrations again.

The [project template](../project-templates/cicd-demo/compose.yml) uses the same image for both commands. Compose waits for `/migrate up` to exit successfully before starting `/server`. The migrator stays exited afterwards. [The application repo](https://github.com/nabilfikrisp/cicd-demo/blob/main/docs/database.md) covers the roles and schema changes.

## What I can see from here

Arcane shows deployment activity, container state and logs. I check the public endpoint separately. If the entire VPS disappears, a monitor on that same VPS would disappear with it. I haven't settled on external monitoring yet.
