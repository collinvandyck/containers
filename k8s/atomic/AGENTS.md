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

The goal is to let agents on machines outside the tailnet, such as a work laptop, read and write a knowledge base. The clients are local agents (Claude Code and others), not a claude.ai cloud connector. So only `/mcp` has to be reachable, with a Bearer token in each client's config. The OAuth paths and `PUBLIC_URL` are not involved.

Mixing work and personal notes on one server is acceptable. Partitioning them would be a bonus.

#### What Atomic offers for partitioning

Read from the 1.46.0 source on 2026-12-31:

- **Tokens can't be scoped.** A token has a name and a hash and nothing else (`atomic-core/src/tokens.rs`). Upstream's multi-database guide says tokens "can access databases unless your deployment adds its own network or proxy controls". OAuth grants are the same. No upstream issue asks for scoping.
- **Databases are the unit of partition.** Each database has its own atoms, tags, embeddings, wikis, and reports. A "work" database would be fully separate from the default one.
- **The client chooses the database per request**, with an `X-Atomic-Database: <id>` header or `?db=<id>` on the URL. The header wins. This applies to `/mcp` as well as the REST API (`mcp/transport.rs`, `db_extractor.rs`).
- **MCP tools have no database argument.** An agent can't switch databases during a session. `list_databases` does show the names of all of them.
- **A request that names no database uses the server's active database**, which is one server-wide setting that the web UI changes when someone switches databases. Once a second database exists, every MCP client should name its database explicitly, or its reads and writes will follow whatever the UI last selected.

So Atomic alone gives partition by convention: an agent configured with `/mcp?db=<work-id>` stays in the work database, but its token would work against any database.

#### Proposed design

A proxy can enforce the partition, as upstream's note suggests. Expose a second, public hostname that routes only `/mcp` and overwrites `X-Atomic-Database` with the work database's ID:

- A Traefik Ingress for a host such as `atomic-work.5xx.engineer`, path `/mcp` only, with a cert-manager certificate like the other public apps.
- A Traefik `Middleware` with `headers.customRequestHeaders` setting `X-Atomic-Database` to the work database's ID. Because the header wins over `?db=`, a client on that hostname can't select another database.
- A second `Middleware` for rate limiting.
- A dedicated API token for each outside client.

Through that hostname a token reaches the MCP tools for the work database and nothing else: no REST API, no web UI, no other database. The same token would have full access at the tailnet address, but a machine outside the tailnet can't reach that address.

Tailnet clients keep using `atomic.neon-stargazer.ts.net` and choose a database with `?db=`.

Tailscale Funnel was the other candidate. It can't set a request header, so it can't enforce the partition, and it would need a tailnet policy change. A public ingress for the whole app is no longer needed.

#### To do

- Decide on the design above, and on the hostname.
- Create the work database in the UI and note its ID (`GET /api/databases`).
- Add the ingress and middlewares to the production overlay.
- Test that a request through the public hostname with `?db=<default-id>` still lands in the work database, and that paths other than `/mcp` return 404.
- Add `?db=<id>` to every existing MCP client config.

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
