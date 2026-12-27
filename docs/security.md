# Who can deploy what?

[Back to infrastructure](../README.md) · [Architecture](architecture.md) · [Deployment](deployment.md)

I started with “I don't want a public repo to have SSH access to my VPS.” That sounded like a fairly small requirement. Then I remembered that the runner still gets to publish the image the VPS will execute. I have to trust the release code either way.

## Who can reach what?

| Identity      | Intended access                   | What I check                                                               |
| ------------- | --------------------------------- | -------------------------------------------------------------------------- |
| Visitor       | Public catalog via Cloudflare     | Only the app hostname points to the tunnel                                 |
| Administrator | Arcane through the tailnet        | Dashboard works on Tailscale and fails when disconnected                   |
| `tag:runner`  | TCP 443 on `tag:infra`            | No SSH grant, no HTTP fallback, no broader grant covering the same devices |
| Arcane        | Docker daemon and project files   | Restricted dashboard access and a project-specific webhook                 |
| API           | Supabase using `catalog_app`      | Schema usage and table select/insert                                       |
| Migration job | Supabase using `catalog_migrator` | Runs once with its own environment file                                    |

[Tailscale grants](https://tailscale.com/docs/features/access-control/grants) combine. A broad existing grant can make a narrow runner rule ineffective. Port 443 covers the whole HTTPS listener. Arcane still needs to authenticate each request. I keep that port dedicated to Arcane and leave Funnel off.

## Connect GitHub Actions

This is a one-time setup for the **application repo**. The [publish workflow](https://github.com/nabilfikrisp/cicd-demo/blob/main/.github/workflows/publish.yml) gets package write and OIDC permissions. The test and lint jobs don't get the webhook or a database URL.

1. Create a Tailscale federated identity for GitHub Actions. Scope trust to your repository and `refs/heads/main`. Allow **Auth Keys write** for `tag:runner` and use short-lived runner nodes. The gateway's registration key belongs to the VPS.
2. Enable a redeploy webhook on the Arcane project. Copy its full path and token. If Arcane shows an HTTP IP address, replace the origin with the gateway's tailnet HTTPS hostname. Preserve the path and token exactly.
3. Set these Actions secrets in `cicd-demo`. Keep the webhook out of logs, examples and commits.

| Secret               | Source                                 |
| -------------------- | -------------------------------------- |
| `TS_OIDC_CLIENT_ID`  | Tailscale federated identity client ID |
| `TS_OIDC_AUDIENCE`   | Audience configured for that identity  |
| `ARCANE_WEBHOOK_URL` | Complete private HTTPS project webhook |

The subject that worked for **my** repo is below. A fork has its own identity. Check [GitHub's OIDC subject formats](https://docs.github.com/en/actions/reference/security/oidc#immutable-subject-claims) and the subject Tailscale received before copying a rule.

```text
repo:nabilfikrisp@79518623/cicd-demo@1471480995:ref:refs/heads/main
```

I got a 403 here when I used the repository name alone. [What I checked](troubleshooting.md#tailscale-rejects-the-runner).

## Things I still have to trust

- **The image.** Review changes to the workflow, Dockerfile, app and migrations. Code inside the migration container can use the migration login. Keep protections on `main` and check changes to release permissions.
- **The Docker host.** Arcane has access to [the Docker socket](https://docs.docker.com/engine/security/). Treat management access as host-level privilege. Owner-only files still need protection from root and privileged Docker users.
- **The network namespace.** Processes sharing the gateway can talk over loopback without crossing a Tailscale access rule. Losing the gateway also takes away the usual management path.
- **The proxy.** The app trusts `CF-Connecting-IP` only from a peer in `TRUSTED_PROXY_CIDRS`. With this template that peer is `127.0.0.1/32`. Other local processes can supply the header too. If you change networking, check which peer Go sees before changing the trusted range.
- **Persistent state.** Back up Arcane data with its encryption key and preserve the gateway state. Keep MFA enabled on the accounts that control the deployment.

Before committing, check `git diff --cached`. The live `projects/` directory and real environment files are ignored. If a secret ever enters Git, rotate it. Ignoring the file later won't remove earlier copies.

## If the image becomes private

The current GHCR package is public. I haven't tested private pulls in Arcane. I'd first verify that the publishing repository has write access using `GITHUB_TOKEN`, then configure a separate read-only registry credential on the VPS with package access and `read:packages`. I'd test a pull before replacing the running app.
