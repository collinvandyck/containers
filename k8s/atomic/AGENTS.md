# Atomic: working notes

Notes for agents working on this deployment. `README.md` describes how it runs and how to operate it. This file tracks what is still undecided or undone. Update it when an item is finished or a decision is made.

## Current state

As of 2026-12-31:

- Atomic 1.46.0 runs in the `atomic` namespace and is served only on the tailnet at `https://atomic.neon-stargazer.ts.net`.
- The instance is claimed and an AI provider is configured. The web UI works from tailnet browsers.
- Two API tokens exist, `default` (the browser) and `mcp-integration` (created in the UI, never used).
- No MCP client is connected yet.
- The data is on a `local-path` volume with no backup.

## Open work

### 1. Access from devices that are not on the tailnet

The goal is to let an agent outside the tailnet, such as a Claude at work, read and write the knowledge base. Nothing is decided.

There are two different clients, and they need different things:

- **A claude.ai custom connector** makes its requests from Anthropic's servers, so the MCP endpoint has to be on the public internet. It authenticates with OAuth, which Atomic implements. The consent page asks for an API token once. The connector needs `/mcp`, `/oauth/`, and `/.well-known/`, and `PUBLIC_URL` must be the address it connects to.
- **Claude Code on a machine that is not on the tailnet** only needs the machine to reach `/mcp`, with a Bearer token in the config.

Options:

1. **Public Traefik ingress for the whole app** at `atomic.5xx.engineer`, with a cert-manager certificate like the other apps. Atomic's API tokens would be the only protection. oauth2-proxy cannot go in front, because it would block the API, MCP, and mobile clients. `PUBLIC_URL` changes to the public address.
2. **Public Traefik ingress for the MCP and OAuth paths only** (`/mcp`, `/oauth/`, `/.well-known/`), leaving the web UI and the rest of the API on the tailnet. This exposes less. `PUBLIC_URL` is a single value, so it would have to be the public address. Needs a test that the OAuth consent page works with only those paths public, since it may load frontend assets from other paths.
3. **Tailscale Funnel** on the existing ingress, with the `tailscale.com/funnel: "true"` annotation. The address stays `atomic.neon-stargazer.ts.net` and `PUBLIC_URL` does not change. The tailnet policy needs the `funnel` node attribute for `tag:k8s`. Funnel exposes whatever the ingress serves, so limiting it to the MCP paths would take a second ingress with path rules and its own hostname.
4. **Put the other device on the tailnet.** This covers Claude Code on a personal machine. It does not cover a claude.ai connector, and a work machine probably can't join a personal tailnet.

Questions to answer first:

- Which client is the work Claude: a claude.ai connector, Claude Code on a work laptop, or both?
- Should a work agent see the whole knowledge base? Atomic supports several databases. Check whether an API token or an OAuth grant can be limited to one database. If not, every token reads and writes everything.
- Is it acceptable for work-related notes to be stored here, and for personal notes to be readable from a work account?

If any part becomes public, also consider a Traefik rate-limit middleware on the public paths, and removing `ATOMIC_SETUP_TOKEN` from the deployment (see item 4).

### 2. Backups

Deferred. Hetzner's VPS backups are the fallback and are not enabled yet.

If an in-cluster backup is wanted later, it has to copy `/data/registry.db` and every file in `/data/databases/`. `registry.db` holds the API tokens, settings, and provider key. The databases run in WAL mode, so use `sqlite3 .backup` or stop the pod rather than copying live files. Upstream's Litestream config only replicates `/data/atomic.db`, which this version does not create, so it can't be used as is.

### 3. Connect MCP clients on the tailnet

Add the server to Claude Code on each tailnet machine, with one token per client:

```bash
just token-create claude-code-<machine>
claude mcp add --transport http --scope user atomic \
  https://atomic.neon-stargazer.ts.net/mcp \
  --header "Authorization: Bearer <token>"
```

Then decide whether to revoke the unused `mcp-integration` token.

### 4. Smaller items

- **Setup token.** The instance is claimed, and setup does not reopen when tokens are revoked. The `ATOMIC_SETUP_TOKEN` env var and the `atomic-secrets` secret are probably no longer needed. Confirm the server starts without it before removing, and keep `just create-secrets` working for a rebuild from an empty volume.
- **Memory limit.** The server container is limited to 512Mi with a read pool of 4. It used 23Mi when empty. Check its usage once there are a few thousand atoms, and during a large import.
- **Upgrades.** The images are pinned to 1.46.0. Both must move to the same version together. There is no notification for new releases.
- **Monitoring.** No ServiceMonitor or alert exists. The server has `/health` and an authenticated `/api/logs`. Check whether it exports Prometheus metrics before adding anything.

## Facts worth knowing

- The server runs as UID 999. The volume is world-writable because `local-path` creates it that way, so no `fsGroup` is set.
- The frontend keeps the server address and API token in the browser's local storage, per origin. A new browser, or the same browser at a different address such as a port forward, shows the setup wizard again and needs a token pasted in. The server's state is unaffected.
- The AI provider, its key, and the model choices are stored in `registry.db`, not in a Kubernetes secret.
- A WebSocket handshake to `/ws` without a token returns 400 from the server, and the Tailscale proxy turns that into a 502. That response does not mean the proxy is broken.
