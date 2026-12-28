# Where I'm leaving this

[Back to infrastructure](../README.md) · [Deployment](deployment.md) · [Things that went wrong](troubleshooting.md)

I wanted a public version of the deployment work I can't show, and a push to `main` now gets checked, scanned, published and deployed to the VPS. I've also rolled it back and broken it on purpose. That's enough for me to call this project done.

The unchecked items below are optional. I might come back to one when I'm curious, but nothing here is scheduled.

## What I finished

### Deployment

- [x] Run Arcane locally, then behind Tailscale on the VPS.
- [x] Keep the dashboard private and expose the catalog through Cloudflare Tunnel.
- [x] Check that the Tailscale and Arcane setup survives a reboot.
- [x] Deploy the app manually before wiring up the webhook.
- [x] Build and publish a tagged image from GitHub Actions with separate permissions for checks and publishing.
- [x] Let a temporary runner reach the webhook over HTTPS using Tailscale OIDC.
- [x] Run migrations on the VPS against Supabase and recover from a bad database environment setting.

### Recovery

- [x] [Roll back the app](deployment.md#roll-back-the-app) on the VPS from v0.3.0 to v0.2.0 and recover v0.3.0 with the featured data intact.
- [x] [Rehearse a failed deployment locally](deployment.md#rehearse-a-failed-deployment-locally). Check migration failure, startup failure and a running API that can't use PostgreSQL.

### Security checks

- [x] Scan the Git history of both repos with Gitleaks on pull requests and pushes to `main`.
- [x] Add `govulncheck`, `npm audit` and a Trivy image scan to the [application pipeline](https://github.com/nabilfikrisp/cicd-demo/blob/main/docs/ci.md). Block fixable high and critical findings in the image.

## Limits I'm accepting

- **A deployment can interrupt traffic.** There's one app instance, and a failed release can leave the site down until I step in.
- **I check the result myself.** GitHub finishes when Arcane accepts the webhook. It doesn't know whether the new version started.
- **Database rollback stays manual.** An older app can often use a newer schema, but a column dropped by a down migration takes its data with it.
- **A published image isn't scanned again.** A vulnerability disclosed later won't show up until the next push.
- **It's one VPS.** If it goes down, everything here goes with it.

## Optional, if I come back

### Recovery experiments

- [ ] Test restoring backups and add readiness checks for infrastructure services.
- [ ] Test a failed image push and a failed webhook separately. Record which release stays available in each case.
- [ ] Try two releases close together and compare the requested SHA with the one that actually starts.

### Bigger than this project

- [ ] Explore an SBOM and image signing if I can also verify them before deployment.
- [ ] Decide whether a [configuration helper](../optional-improvements.md) is worth maintaining. An external uptime check might be more useful first.
