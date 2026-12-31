# Atomic K8s Deployment

[Atomic](https://github.com/kenforthewin/atomic) is a personal knowledge base that chunks, embeds, tags, and links markdown notes. This directory has everything about running it on the cluster.

## Architecture

- **Namespace**: `atomic`
- **Components**: one pod with two containers. `server` is the API, WebSocket, and MCP server on port 8080. `web` is nginx on port 80, which serves the frontend and proxies `/api/`, `/ws`, `/mcp`, `/oauth/`, `/.well-known/`, and `/health` to the server
- **Addresses**: three, listed under Addresses below. Every one also requires an Atomic API token
- **Storage**: a 5Gi volume, `atomic-data`, mounted at `/data`, which holds the SQLite databases
- **Images**: `ghcr.io/kenforthewin/atomic-server` and `ghcr.io/kenforthewin/atomic-web`, both public and pinned to the same version

`base/nginx.conf` is upstream's `docker/nginx-fly.conf` with the listen port changed to 80. Kustomize generates the ConfigMap from it with a content hash in its name, so a change to the file restarts the pod.

The data volume is ReadWriteOnce, so the deployment uses the Recreate strategy and must stay at one replica.

Nothing backs up the volume.

## Addresses

| Address | Reachable from | Serves | In front of the app |
|---|---|---|---|
| `https://atomic.neon-stargazer.ts.net` | the tailnet | everything | the Tailscale operator |
| `https://atomic.5xx.engineer` | the internet | everything | oauth2-proxy with Google login, limited to the addresses in `oauth2-proxy-emails` |
| `https://mcp.atomic.5xx.engineer` | the internet | `/mcp` only | Traefik, with a rate limit of 20 requests a second per source address |

The MCP address exists for agents on machines outside the tailnet. Every other path on it returns 404. An Atomic API token is its only credential, and a token reads and writes the whole knowledge base.

The iOS app and the browser extension can't pass the Google login, so they use the tailnet address.

Neither public name has its own DNS record. The `*.5xx.engineer` wildcard answers for both. Adding a record for `atomic.5xx.engineer` would stop the wildcard from covering `mcp.atomic.5xx.engineer`, which would then need its own record.

`PUBLIC_URL` is the tailnet address. It only affects Atomic's OAuth flow for cloud MCP connectors, which is not in use.

## Prerequisites

1. The Tailscale operator (`k8s/tailscale`), for the tailnet ingress.
2. cert-manager (`k8s/cert-manager`), for the public certificates.
3. In Google Cloud Console, on the OAuth client shared with excalidash and temporal-ui, the authorized redirect URI `https://atomic.5xx.engineer/oauth2/callback`.

## Deployment

From the `k8s/atomic` directory:

```bash
just deploy    # create the secrets and apply manifests
just diff      # preview what apply would change
just apply     # apply manifests only
```

`just deploy` creates two secrets the first time and leaves existing ones alone. `atomic-secrets` gets a random `ATOMIC_SETUP_TOKEN`. `oauth2-proxy-secrets` gets the Google client ID and secret copied from the `excalidash` namespace, and a new cookie secret.

## First run

1. Print the setup token with `just setup-token`.
2. Open `https://atomic.neon-stargazer.ts.net`, enter the setup token, and save the API token the wizard shows. It is shown once.
3. Choose an AI provider in the wizard. The provider and its key are stored in the database, not in a Kubernetes secret.

The setup token is only used to claim a fresh instance.

## API tokens and MCP

Each client needs its own API token:

```bash
just token-create claude-code
just token-list
```

The MCP endpoint is `/mcp`, with the token as a Bearer token. Use `https://atomic.neon-stargazer.ts.net/mcp` on a tailnet machine and `https://mcp.atomic.5xx.engineer/mcp` elsewhere:

```bash
claude mcp add --transport http --scope user atomic \
  https://mcp.atomic.5xx.engineer/mcp \
  --header "Authorization: Bearer <token>"
```

To let someone else through the Google login, add their address to the `oauth2-proxy-emails` ConfigMap in `overlays/production/oauth2-proxy.yaml` and run `just apply`.

## Configuration

- `PUBLIC_URL`, set in the production overlay, is the address the server puts in its OAuth discovery documents. It must match the ingress address.
- `ATOMIC_SERVER_READ_POOL_SIZE` is 4 instead of the default 16, to keep memory down. Each database opens that many read connections, each with its own 8MB page cache.

## Upgrading

Change the tag on both images in `base/deployment.yaml` to the same version and run `just apply`. The server migrates its databases when it starts.

## Operations

```bash
just status      # pods
just get-all     # every resource
just logs        # server logs
just logs-web    # nginx logs
just logs-oauth  # oauth2-proxy logs
just cert-status # public certificates
just restart     # restart the pod
```
