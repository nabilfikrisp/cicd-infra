# What I'd like to try next

[Back to infrastructure](../README.md) · [Deployment](deployment.md) · [Things that went wrong](troubleshooting.md)

Getting a push to reach the VPS was the first goal. It works. I'm a bit less confident about what I'd do on a bad day, so recovery is where I'd spend time next.

## Things I've tried

- [x] Run Arcane locally, then behind Tailscale on the VPS.
- [x] Keep the dashboard private and expose the catalog through Cloudflare Tunnel.
- [x] Check that the Tailscale and Arcane setup survives a reboot.
- [x] Deploy the app manually before wiring up the webhook.
- [x] Build and publish a tagged image from GitHub Actions with separate permissions for checks and publishing.
- [x] Let a temporary runner reach the webhook over HTTPS using Tailscale OIDC.
- [x] Run migrations on the VPS against Supabase and recover from a bad database environment setting.

## Recovery experiments

- [x] [Roll back the app](deployment.md#roll-back-the-app) on the VPS from v0.3.0 to v0.2.0 and recover v0.3.0 with the featured data intact.
- [x] [Rehearse a failed deployment locally](deployment.md#rehearse-a-failed-deployment-locally). Check migration failure, startup failure and a running API that can't use PostgreSQL.
- [ ] Test a failed image push and a failed webhook separately. Record which release stays available in each case.
- [ ] Try two releases close together and compare the requested SHA with the one that actually starts.
- [ ] Add readiness checks for infrastructure services and test restoring backups.
- [ ] Try blue-green deployment with one active backend. Keep the old API serving during migrations and startup. Check the candidate's `/api/ready` response and SHA before switching traffic. Repeat the failure cases above and check which release answers through the proxy.

I'd keep database rollback manual. An older app can often use a newer schema, but a column dropped by a down migration takes its data with it. I want to test that assumption on each schema change.

## Security work still open

- [ ] Recheck the Tailscale admin console for a machine update warning I saw earlier. Confirm the affected device and the current fix, then verify connectivity after updating.
- [ ] Pin third-party Actions to full commit SHAs and test explicit infrastructure image versions.
- [x] Scan the Git history of both repos with Gitleaks on pull requests and pushes to `main`.
- [x] Add `govulncheck`, `npm audit` and a Trivy image scan to the [application pipeline](https://github.com/nabilfikrisp/cicd-demo/blob/main/docs/ci.md). Block fixable high and critical findings in the image.
- [ ] Document exceptions when a finding can't be fixed, and rescan published images periodically.
- [ ] Explore an SBOM and image signing if I can also verify them before deployment.

Trivy scans the exact image that gets published, so there's no second build between the scan and the release. It doesn't look at the image again after that. A vulnerability disclosed later won't show up until the next push.

## Maybe later

I haven't decided whether a [configuration helper](../optional-improvements.md) is worth maintaining. The password mix-up makes it tempting. An external uptime check might be more useful first.
