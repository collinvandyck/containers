# excalidash (self-hosted Excalidraw)

Self-hosted Excalidraw at `https://excalidraw.5xx.engineer`, using [ExcaliDash](https://github.com/ZimengXiong/ExcaliDash) for server-side drawing storage and shareable links.

See [`docs/superpowers/specs/2026-05-27-excalidraw-design.md`](../../docs/superpowers/specs/2026-05-27-excalidraw-design.md) for the full design rationale.

## Layout

- `values-backend.yaml` / `values-frontend.yaml` — two `webapp` Helm chart releases for the ExcaliDash backend and frontend
- `oauth2-proxy-{deployment,service,emails}.yaml` — Google OAuth gate that all public traffic flows through
- `ingress.yaml` — Traefik ingress pointing `excalidraw.5xx.engineer` at oauth2-proxy
- `.justfile` — deploy / status / log recipes

## Public path

```
Browser → Traefik → ingress(excalidash) → oauth2-proxy:4180 → excalidash-frontend:80 → /api/* → excalidash-backend:8000 → SQLite (PVC)
```

The chart-managed frontend ingress is disabled (`values-frontend.yaml: ingress.enabled: false`); the only public-facing ingress is `ingress.yaml`, which targets oauth2-proxy.

## First-time deploy

1. **In Google Cloud Console**, on your existing OAuth 2.0 Web Application client (the one shared with temporal-ui), add this authorized redirect URI:
   - `https://excalidraw.5xx.engineer/oauth2/callback`
2. **Add to `.envrc`** (literal values, not `$(openssl ...)`):
   ```bash
   export EXCALIDASH_JWT_SECRET="..."                  # openssl rand -hex 32
   export EXCALIDASH_CSRF_SECRET="..."                 # openssl rand -hex 32
   export EXCALIDASH_OAUTH_CLIENT_ID="..."             # same as TEMPORAL_OAUTH_CLIENT_ID
   export EXCALIDASH_OAUTH_CLIENT_SECRET="..."         # same as TEMPORAL_OAUTH_CLIENT_SECRET
   export EXCALIDASH_OAUTH_COOKIE_SECRET="..."         # openssl rand -base64 32 | tr -- '+/' '-_' | tr -d '='
   ```
   Then `direnv allow`.
3. **Add allowed emails** to `oauth2-proxy-emails.yaml` (one per line, under `authenticated-emails`).
4. **Deploy**:
   ```sh
   just deploy
   ```
5. Visit `https://excalidraw.5xx.engineer`, sign in with Google, and you're in. No in-app onboarding — `DISABLE_ONBOARDING_GATE=true` on the backend skips it.

## Auth model

Single layer: **Google (oauth2-proxy) at the ingress**. ExcaliDash's own auth is disabled via `DISABLE_ONBOARDING_GATE=true`, which makes the backend respond to `/api/auth/me` with `{"error":"Not found","message":"Authentication is disabled"}`. Every authenticated Google user enters as the same anonymous identity, which is fine for a single-user setup; *not* fine if you ever want per-user drawings.

### If you ever want per-user identity inside ExcaliDash

Switch to ExcaliDash's native OIDC against Google and drop the oauth2-proxy. Roughly:

- Set on the backend release:
  - `AUTH_MODE=oidc_enforced`
  - `OIDC_PROVIDER_NAME=Google`
  - `OIDC_ISSUER_URL=https://accounts.google.com`
  - `OIDC_REDIRECT_URI=https://excalidraw.5xx.engineer/api/auth/oidc/callback`
  - `OIDC_CLIENT_ID` / `OIDC_CLIENT_SECRET` from secret
- Remove `DISABLE_ONBOARDING_GATE` from the backend env.
- Add `https://excalidraw.5xx.engineer/api/auth/oidc/callback` to the Google OAuth client's authorized redirect URIs.
- Remove the oauth2-proxy deployment / service / configmap and revert the ingress to target `excalidash-frontend:80` directly (or enable the chart-managed ingress again in `values-frontend.yaml`).

Trade-off vs. today: a different access pattern from the rest of the apps in this repo, and no email-list allowlist at the edge — anyone with a Google account can reach the login screen before getting rejected.

## Common operations

```sh
just status            # all resources in namespace
just logs-backend      # follow backend logs
just logs-frontend     # follow frontend logs
just logs-oauth        # follow oauth2-proxy logs
just restart           # rolling-restart backend + frontend (re-pulls :latest)
just restart-oauth     # rolling-restart oauth2-proxy
just cert-debug        # cert-manager troubleshooting
just bootstrap-code    # surface the one-time admin setup code
just uninstall         # remove releases + oauth resources (keeps namespace, PVC, secrets)
just clean             # WARNING: deletes namespace and the drawings PVC
```

## Operational notes

- **Backend is single-replica** by design: SQLite + in-memory Socket.IO presence prevent scale-out.
- **PVC `excalidash-backend-data` (1Gi)** holds all drawings and account state. Not backed up by anything yet — flag for a future repo-wide backup pass.
- **`:latest` tags + `imagePullPolicy: Always`** mean `just restart` rolls forward to whatever's currently on Docker Hub.
- **Scan traffic** in `logs-frontend` (probes for `/.env`, `/.git/config`, `/actuator/env`, LeakIX requests, etc.) is normal internet background noise and was hitting the frontend before oauth2-proxy went in. After oauth2-proxy, all unauthenticated requests are 302'd to Google before they ever touch nginx.
