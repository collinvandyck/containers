# Lectures: writes and narrates long-form audio lectures, served on the tailnet

# Requires CLAUDE_CODE_OAUTH_TOKEN (from `claude setup-token`). GEMINI_API_KEY
# and OPENROUTER_API_KEY are added when set.
# Create the lectures-secrets secret
create-secrets:
    #!/usr/bin/env bash
    set -euo pipefail
    if [ -z "${CLAUDE_CODE_OAUTH_TOKEN:-}" ]; then
        echo "Error: CLAUDE_CODE_OAUTH_TOKEN is required; run: claude setup-token"
        exit 1
    fi
    args=(--from-literal=CLAUDE_CODE_OAUTH_TOKEN="${CLAUDE_CODE_OAUTH_TOKEN}")
    if [ -n "${GEMINI_API_KEY:-}" ]; then
        args+=(--from-literal=GEMINI_API_KEY="${GEMINI_API_KEY}")
    fi
    if [ -n "${OPENROUTER_API_KEY:-}" ]; then
        args+=(--from-literal=OPENROUTER_API_KEY="${OPENROUTER_API_KEY}")
    fi
    kubectl create namespace lectures --dry-run=client -o yaml | kubectl apply -f -
    kubectl create secret generic lectures-secrets --namespace lectures "${args[@]}" \
        --dry-run=client -o yaml | kubectl apply -f -

# List secrets in lectures namespace
list-secrets:
    kubectl get secrets -n lectures

# Preview what apply would change
diff:
    kubectl diff -k overlays/production || true

# Deploy lectures to k8s
apply:
    kubectl apply -k overlays/production

# Restart the app so it pulls the newest :latest image. A run in progress carries on afterwards.
restart:
    kubectl rollout restart deployment/lectures -n lectures
    kubectl rollout status deployment/lectures -n lectures

# Restart the Kokoro speech server
restart-kokoro:
    kubectl rollout restart deployment/kokoro -n lectures
    kubectl rollout status deployment/kokoro -n lectures

# Get lectures pod status
status:
    kubectl get pods -n lectures

# Get all lectures resources
get-all:
    kubectl get all,ingress,pvc,certificate -n lectures

# View app logs
logs:
    kubectl logs -n lectures -l app=lectures --tail=100 -f

# View Kokoro logs
logs-kokoro:
    kubectl logs -n lectures -l app=kokoro --tail=100 -f

# Full deployment: create secrets and apply manifests
deploy: create-secrets apply
