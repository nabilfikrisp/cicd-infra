# CI/CD Infrastructure

I wanted to show how I've deployed applications at work. I can't share the actual project or walk anyone through the company infrastructure, so I built a small public replica on my own VPS.

The [demo app](https://github.com/nabilfikrisp/cicd-demo) gives me something to ship. This repo is about what happens on the other end of a push to `main`.

## Where I went off script

At work we use GitLab on premises. I deploy over SSH inside a private network, and a separate team handles network security and access. Here, well, that's me too.

For this version I picked GitHub Actions and GitHub Container Registry. I was curious whether a GitHub-hosted runner could trigger a deployment without getting a shell on the server. That's how I ended up trying Tailscale, OIDC and a private Arcane webhook. The tools and network layout here are my own.

Is that a lot of setup for one Go app? Probably. I wanted to understand which machine gets access to what, and this gave me a reason to find out.

## Follow a deployment

```mermaid
flowchart TD
    CI["GitHub Actions · publish job"] -->|Push image| Registry["GHCR · SHA and main tags"]
    CI -->|After publishing| Notify["Runner calls private webhook"]
    subgraph VPS
        Arcane["Arcane pulls the image"] --> Migrate["Run /migrate up"]
        Migrate -->|Exit 0| App["Start /server"]
        Migrate -->|Failure| Stop["New API stays stopped"]
    end
    Notify -->|Tailscale HTTPS| Arcane
    Arcane -->|Pull| Registry
    Migrate --> DB[(Supabase)]
    App --> DB
```

One thing I learned from a real deployment here was that GitHub can be green and the site can still return a 502. Arcane accepted the webhook, then the migration failed on the VPS. [Here's what I checked](docs/troubleshooting.md#the-site-returns-502).

## VPS deployment

| What are you trying to do?                                      | Start here                                                                           |
| --------------------------------------------------------------- | ------------------------------------------------------------------------------------ |
| Understand how the public app and private dashboard share a VPS | [Architecture](docs/architecture.md)                                                 |
| Set up the gateway, Arcane and Cloudflare on a fresh VPS        | [First boot](docs/setup.md)                                                          |
| Give the runner access to the webhook                           | [GitHub Actions and Tailscale](docs/security.md#connect-github-actions)              |
| Connect Supabase and deploy the app                             | [Deployment](docs/deployment.md)                                                     |
| Find out which image is running                                 | [Verify a release](docs/deployment.md#verify-a-release)                              |
| Bring back a previous release                                   | [Manual rollback](docs/deployment.md#roll-back-the-app)                              |
| Reproduce three deployment failures locally                     | [Run the recovery exercise](docs/deployment.md#rehearse-a-failed-deployment-locally) |
| Investigate a failed deployment                                 | [Troubleshooting](docs/troubleshooting.md)                                           |
| See what I finished and what I left open                         | [Roadmap](docs/roadmap.md)                                                           |

## Where things stand

I've deployed the PostgreSQL-backed app through the private webhook and tried a manual rollback on the VPS. The [public endpoint](https://cicd-demo.nabilfikrisp.my.id/api/version) reports the running build. I can recover an older version, but the single app instance can disappear before its replacement is ready. I'm fine with that for a demo.

I consider this project finished. The [roadmap](docs/roadmap.md) lists the limits I accepted and a few optional experiments.

The files in [infra/](infra/) start the supporting services. [project-templates/](project-templates/cicd-demo/) holds examples for the app. The live project goes in `projects/`, which Git ignores. Changes to this repo don't automatically update the VPS.
