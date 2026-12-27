# Would a setup helper be worth it?

[Back to the roadmap](docs/roadmap.md)

I'm a little torn on this one. There are three environment files just to start the infrastructure. A small CLI could save some trips between directories, but it would also be one more thing to keep in sync with Compose.

If I build it, I'd start with a read-only check.

- Show which settings are missing, empty, still placeholders or present. Never print the values.
- Recognize that the gateway can have an empty `TS_AUTHKEY` after registration.
- Check that the projects directory exists and the right user can access it.

If that's useful, I'd consider letting it edit one setting at a time, hide secret input and preserve the rest. It should let me skip services, keep files owner-readable only and leave an existing Arcane encryption key alone. Generating a key would be for a fresh installation.

I'd keep startup separate. A tool can tell me I filled in a password. I still need to try a login to know whether I got it right.
