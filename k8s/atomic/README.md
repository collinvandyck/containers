# Atomic K8s Deployment

[Atomic](https://github.com/kenforthewin/atomic) is a personal knowledge base that chunks, embeds, tags, and links markdown notes. This directory has everything about running it on the cluster.

## Architecture

- **Namespace**: `atomic`
- **Components**: one pod with two containers. `server` is the API, WebSocket, and MCP server on port 8080. `web` is nginx on port 80, which serves the frontend and proxies `/api/`, `/ws`, `/mcp`, `/oauth/`, `/.well-known/`, and `/health` to the server
- **Address**: `https://atomic.neon-stargazer.ts.net`, served only on the tailnet by the Tailscale operator. There is no public ingress. The app also requires an API token
- **Storage**: a 5Gi volume, `atomic-data`, mounted at `/data`, which holds the SQLite databases
- **Images**: `ghcr.io/kenforthewin/atomic-server` and `ghcr.io/kenforthewin/atomic-web`, both public and pinned to the same version

`base/nginx.conf` is upstream's `docker/nginx-fly.conf` with the listen port changed to 80. Kustomize generates the ConfigMap from it with a content hash in its name, so a change to the file restarts the pod.

The data volume is ReadWriteOnce, so the deployment uses the Recreate strategy and must stay at one replica.

Nothing backs up the volume.

## Prerequisites

The Tailscale operator (`k8s/tailscale`), for the ingress.

## Deployment

From the `k8s/atomic` directory:

```bash
just deploy    # create the secret and apply manifests
just diff      # preview what apply would change
just apply     # apply manifests only
```

`just deploy` creates the `atomic-secrets` secret with a random `ATOMIC_SETUP_TOKEN` the first time, and leaves an existing secret alone.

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

The MCP endpoint is `https://atomic.neon-stargazer.ts.net/mcp`, with the token as a Bearer token. A claude.ai custom connector cannot reach it, because the address is only on the tailnet.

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
just restart     # restart the pod
```
