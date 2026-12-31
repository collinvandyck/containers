# Atomic: a personal knowledge base

# Create the atomic-secrets secret with a random setup token, unless it exists
create-secrets:
    #!/usr/bin/env bash
    set -euo pipefail
    kubectl create namespace atomic --dry-run=client -o yaml | kubectl apply -f -
    if kubectl get secret atomic-secrets -n atomic >/dev/null 2>&1; then
        echo "atomic-secrets already exists"
        exit 0
    fi
    kubectl create secret generic atomic-secrets --namespace atomic \
        --from-literal=ATOMIC_SETUP_TOKEN="$(openssl rand -base64 24)"

# Reuses the Google OAuth client that excalidash and temporal-ui use, by
# copying its ID and secret from the excalidash namespace.
#
# Create the oauth2-proxy-secrets secret, unless it exists
create-oauth-secret:
    #!/usr/bin/env bash
    set -euo pipefail
    kubectl create namespace atomic --dry-run=client -o yaml | kubectl apply -f -
    if kubectl get secret oauth2-proxy-secrets -n atomic >/dev/null 2>&1; then
        echo "oauth2-proxy-secrets already exists"
        exit 0
    fi
    get() { kubectl get secret oauth2-proxy-secrets -n excalidash -o jsonpath="{.data.$1}" | base64 -d; }
    kubectl create secret generic oauth2-proxy-secrets --namespace atomic \
        --from-literal=client-id="$(get client-id)" \
        --from-literal=client-secret="$(get client-secret)" \
        --from-literal=cookie-secret="$(openssl rand -base64 32 | tr -- '+/' '-_' | tr -d '=')"

# Print the setup token that the first-run wizard asks for
setup-token:
    @kubectl get secret atomic-secrets -n atomic -o jsonpath='{.data.ATOMIC_SETUP_TOKEN}' | base64 -d; echo

# Create an API token, for an MCP client or the browser extension
token-create name:
    kubectl exec -n atomic deploy/atomic -c server -- atomic-server --data-dir /data token create --name {{name}}

# List API tokens
token-list:
    kubectl exec -n atomic deploy/atomic -c server -- atomic-server --data-dir /data token list

# Preview what apply would change
diff:
    kubectl diff -k overlays/production || true

# Deploy atomic to k8s
apply:
    kubectl apply -k overlays/production

# Restart the pod
restart:
    kubectl rollout restart deployment/atomic -n atomic
    kubectl rollout status deployment/atomic -n atomic

# Get atomic pod status
status:
    kubectl get pods -n atomic

# Get all atomic resources
get-all:
    kubectl get all,ingress,pvc,configmap,middleware,certificate -n atomic

# View server logs
logs:
    kubectl logs -n atomic -l app=atomic -c server --tail=100 -f

# View oauth2-proxy logs
logs-oauth:
    kubectl logs -n atomic -l app=oauth2-proxy --tail=100 -f

# Check certificate status
cert-status:
    kubectl get certificate,challenge -n atomic

# View nginx logs
logs-web:
    kubectl logs -n atomic -l app=atomic -c web --tail=100 -f

# Full deployment: create secrets and apply manifests
deploy: create-secrets create-oauth-secret apply
