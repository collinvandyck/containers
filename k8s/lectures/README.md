# Lectures K8s Deployment

Writes and narrates long-form audio lectures. The app's code is in the [lectures](https://github.com/collinvandyck/lectures) repo, which publishes the image. This directory has everything about running it on the cluster.

## Architecture

- **Namespace**: `lectures`
- **Components**: the app (web interface and Temporal worker in one pod) and a Kokoro speech server, limited to three cores
- **Address**: `https://lectures.neon-stargazer.ts.net`, served only on the tailnet by the Tailscale operator. There is no public ingress and the app has no login
- **Storage**: a 10Gi volume, `lectures-data`, mounted at `/data`, which holds every lecture's files
- **Image**: `ghcr.io/collinvandyck/lectures:latest`, published by the lectures repo's CI on every push to `main`

The data volume is ReadWriteOnce and the worker writes to it, so the deployment uses the Recreate strategy and must stay at one replica.

## Prerequisites

1. The Tailscale operator (`k8s/tailscale`), for the ingress.
2. Temporal (`k8s/temporal`), which runs each lecture's stages as a workflow. The app presents a client certificate that cert-manager issues from the `temporal-ca` ClusterIssuer into the `temporal-client-tls` secret, and its workflows run in a Temporal namespace named `lectures`. Both are set up once:

   ```bash
   cd ../temporal
   just apply-cluster-issuer
   just create-temporal-namespace lectures 30d
   ```

3. The image pull secret, from the repo root: `just create-ghcr-secret lectures`.

## Secrets Setup

Set these in your environment (e.g., `.envrc`):

```bash
export CLAUDE_CODE_OAUTH_TOKEN="..."   # from `claude setup-token`, valid for a year
export OPENROUTER_API_KEY="..."        # optional, for openrouter: models
export GEMINI_API_KEY="..."            # optional, for Gemini narration
```

Then create the secret:

```bash
just create-secrets
```

This replaces the whole secret, so a key that is not set in the environment is removed from it.

## Deployment

From the `k8s/lectures` directory:

```bash
just deploy    # create secrets and apply manifests
just diff      # preview what apply would change
just apply     # apply manifests only
just restart   # pull the newest image
```

A lecture run that is in progress when the app restarts waits for the new pod and carries on.

## Configuration

The production overlay sets two things on the app's deployment:

- `LECTURES_PUBLIC_URL`, the address that the podcast feed's episode links start with.
- `LECTURES_MODELS`, the text models a lecture may choose besides the default. Each is `backend:model`.

The server's default models are `LECTURES_MODEL`, `LECTURES_MODEL_RESEARCH`, and `LECTURES_MODEL_REVIEW`. None is set here, so every role uses the app's default.

## Operations

```bash
just status          # pods
just get-all         # every resource, including the certificate
just logs            # app logs
just logs-kokoro     # speech server logs
just restart-kokoro  # restart the speech server
```
