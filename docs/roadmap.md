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

- [ ] Pin a previous compatible image on the VPS, verify the commit and data, then return to `main`. I've tested the older API against the newer schema locally.
- [ ] Test a failed image push and a failed webhook separately. Record which release stays available in each case.
- [ ] Try two releases close together and compare the requested SHA with the one that actually starts.
- [ ] Add readiness checks for infrastructure services and test restoring backups.
- [ ] Try blue-green deployment with one active backend. Start the candidate, check readiness and switch traffic only after it passes. I'd like to test switching back while the old instance is still available.

I'd keep database rollback manual. An older app can often use a newer schema, but a column dropped by a down migration takes its data with it. I want to test that assumption on each schema change.

## Security work still open

- [ ] Recheck the Tailscale admin console for a machine update warning I saw earlier. Confirm the affected device and the current fix, then verify connectivity after updating.
- [ ] Pin third-party Actions to full commit SHAs and test explicit infrastructure image versions.
- [ ] Try `govulncheck` for Go dependencies, Trivy for the release image and Gitleaks for secrets.
- [ ] Decide how to handle high and critical findings, document exceptions and rescan published images periodically.
- [ ] Explore an SBOM and image signing if I can also verify them before deployment.

The current pipeline doesn't run these scans. I'd like to scan the exact image that gets published, so there's no second build between the scan and the release.

## Maybe later

I haven't decided whether a [configuration helper](../optional-improvements.md) is worth maintaining. The password mix-up makes it tempting. An external uptime check might be more useful first.
