# Atomic: working notes

Notes for agents working on this deployment. `README.md` describes how it runs and how to operate it. This file tracks what is still undecided or undone. Update it when an item is finished or a decision is made.

## Current state

As of 2026-12-31:

- Atomic 1.46.0 runs in the `atomic` namespace with one database. It is claimed and an AI provider is configured.
- It is served at three addresses, described in `README.md`: the tailnet address, `atomic.5xx.engineer` behind Google login, and `mcp.atomic.5xx.engineer` for `/mcp` only.
- The MCP address was tested end to end with a temporary token: `initialize` and `tools/list` succeed, other paths return 404, a missing or revoked token returns 401, and the rate limit returns 429.
- The web UI through oauth2-proxy works, with the Gmail account on the allowed list.
- No MCP client is connected yet.
- The data is on a `local-path` volume with no backup.

## Open work

### 1. Public web UI

Done. Login through oauth2-proxy and the web UI were confirmed working on 2026-12-31. Chat streaming and live embedding updates through oauth2-proxy were not checked separately, so look there first if either misbehaves.

### 2. Protections for the public MCP address

Decided on 2026-12-31. The first four are to be built. The address is currently protected by the API token and a rate limit.

- **A second secret checked by Traefik.** Require a header such as `X-Proxy-Key` before routing, so requests without it never reach Atomic. This needs an `IngressRoute` in place of the `atomic-mcp` Ingress, because an Ingress can't match on headers. For a client that only takes a URL, a long random path prefix would do the same.
- **Container hardening.** Non-root, read-only root filesystem, no capabilities, no service account token. nginx needs writable cache and pid paths.
- **Egress network policy.** `ingest_url` makes the server fetch any URL, so a token holder or a manipulated agent could reach Grafana, Prometheus, Temporal, or the Hetzner metadata address. Allow DNS and the public internet, block private and link-local ranges. The cluster has no network policies yet, so confirm k3s enforces it. OpenRouter and RSS feeds must keep working.
- **Concurrency limit.** A Traefik `inFlightReq` middleware on the MCP route, so a flood can't exhaust the pod's 512Mi.
- **IP allowlist.** Deferred.

Also worth doing: a Loki alert on repeated 401s from the MCP host.

### 3. Database partitioning

Not in use. Work and personal notes share one database on purpose, so that work sessions can draw on personal notes. Tags can organize them: `semantic_search` and `list_atoms` take a `tag_id`.

Findings from the 1.46.0 source, in case this is revisited:

- Tokens can't be scoped. A token has a name and a hash and nothing else (`atomic-core/src/tokens.rs`). OAuth grants are the same.
- The client chooses the database per request, with an `X-Atomic-Database: <id>` header or `?db=<id>` on the URL. The header wins. This applies to `/mcp` too (`mcp/transport.rs`, `db_extractor.rs`).
- MCP tools have no database argument. `list_databases` shows the names of all databases.
- So a Traefik middleware that sets `X-Atomic-Database` on a hostname would confine that hostname's clients to one database.
- A request that names no database uses the server's active database, a single server-wide setting that the web UI changes. If a second database is ever created, every MCP client should name its database explicitly.

### 4. Backups

Deferred. Hetzner's VPS backups are the fallback and are not enabled yet. The MCP tools can't delete atoms but can overwrite them, so a leaked token on the public address is a reason to enable them.

If an in-cluster backup is wanted later, it has to copy `/data/registry.db` and every file in `/data/databases/`. `registry.db` holds the API tokens, settings, and provider key. The databases run in WAL mode, so use `sqlite3 .backup` or stop the pod rather than copying live files. Upstream's Litestream config only replicates `/data/atomic.db`, which this version does not create, so it can't be used as is.

### 5. Connect MCP clients

Add the server to each agent, with one token per client. Use the tailnet address on tailnet machines and `https://mcp.atomic.5xx.engineer/mcp` elsewhere:

```bash
just token-create claude-code-<machine>
claude mcp add --transport http --scope user atomic \
  https://atomic.neon-stargazer.ts.net/mcp \
  --header "Authorization: Bearer <token>"
```

Then decide whether to revoke the unused `mcp-integration` token.

### 6. Smaller items

- **Setup token.** The instance is claimed, and setup does not reopen when tokens are revoked. The `ATOMIC_SETUP_TOKEN` env var and the `atomic-secrets` secret are probably no longer needed. Confirm the server starts without it before removing, and keep `just create-secrets` working for a rebuild from an empty volume.
- **Memory limit.** The server container is limited to 512Mi with a read pool of 4. It used 23Mi when empty. Check its usage once there are a few thousand atoms, and during a large import.
- **Upgrades.** The images are pinned to 1.46.0. Both must move to the same version together. There is no notification for new releases.
- **Monitoring.** No ServiceMonitor or alert exists. The server has `/health` and an authenticated `/api/logs`. Check whether it exports Prometheus metrics before adding anything.

## Facts worth knowing

- The server runs as UID 999. The volume is world-writable because `local-path` creates it that way, so no `fsGroup` is set.
- The frontend keeps the server address and API token in the browser's local storage, per origin. A new browser, or the same browser at a different address such as a port forward, shows the setup wizard again and needs a token pasted in. The server's state is unaffected.
- The AI provider, its key, and the model choices are stored in `registry.db`, not in a Kubernetes secret.
- A WebSocket handshake to `/ws` without a token returns 400 from the server, and the Tailscale proxy turns that into a 502. That response does not mean the proxy is broken.
- There are two Google OAuth clients, in two Google Cloud projects. oauth2-proxy for atomic, excalidash, and temporal-ui uses the client whose ID starts with `692005091404`. Grafana uses a different one, starting with `123310502923`. A new callback URI goes on the first. Adding it to Grafana's client gives `redirect_uri_mismatch`.
- oauth2-proxy runs with `--pass-basic-auth=false` so that it leaves the frontend's `Authorization: Bearer` header alone.
- The oauth2-proxy login cookie lasts 168 hours. When it expires, a tab left open gets redirects on its API calls and needs a reload.
- Only addresses in the `oauth2-proxy-emails` ConfigMap pass the Google login. A work Google account is not on it.
