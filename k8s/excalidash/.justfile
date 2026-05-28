# Excalidash K8s deployment management

chart := "../charts/webapp"
ns := "excalidash"

# Requires: EXCALIDASH_JWT_SECRET, EXCALIDASH_CSRF_SECRET
#
# Create namespace and excalidash-secrets (JWT_SECRET, CSRF_SECRET)
create-secrets:
    #!/usr/bin/env bash
    set -euo pipefail
    if [ -z "${EXCALIDASH_JWT_SECRET:-}" ] || [ -z "${EXCALIDASH_CSRF_SECRET:-}" ]; then
        echo "Error: EXCALIDASH_JWT_SECRET and EXCALIDASH_CSRF_SECRET environment variables are required"
        exit 1
    fi
    kubectl create namespace {{ns}} --dry-run=client -o yaml | kubectl apply -f -
    kubectl create secret generic excalidash-secrets \
        --namespace {{ns}} \
        --from-literal=JWT_SECRET="${EXCALIDASH_JWT_SECRET}" \
        --from-literal=CSRF_SECRET="${EXCALIDASH_CSRF_SECRET}" \
        --dry-run=client -o yaml | kubectl apply -f -
    echo "Created excalidash-secrets in namespace {{ns}}"

# Preview rendered manifests for the backend release
template-backend:
    helm template excalidash-backend {{chart}} -f values-backend.yaml -n {{ns}}

# Preview rendered manifests for the frontend release
template-frontend:
    helm template excalidash-frontend {{chart}} -f values-frontend.yaml -n {{ns}}

# Deploy the backend release
deploy-backend:
    helm upgrade --install excalidash-backend {{chart}} -f values-backend.yaml -n {{ns}} --create-namespace

# Deploy the frontend release
deploy-frontend:
    helm upgrade --install excalidash-frontend {{chart}} -f values-frontend.yaml -n {{ns}} --create-namespace

# Requires: EXCALIDASH_OAUTH_CLIENT_ID, EXCALIDASH_OAUTH_CLIENT_SECRET, EXCALIDASH_OAUTH_COOKIE_SECRET
# (cookie-secret: 32 url-safe base64 chars; gen with
#  `openssl rand -base64 32 | tr -- '+/' '-_' | tr -d '='`)
#
# Create oauth2-proxy-secrets (client-id, client-secret, cookie-secret)
create-oauth-secret:
    #!/usr/bin/env bash
    set -euo pipefail
    : "${EXCALIDASH_OAUTH_CLIENT_ID:?required}"
    : "${EXCALIDASH_OAUTH_CLIENT_SECRET:?required}"
    : "${EXCALIDASH_OAUTH_COOKIE_SECRET:?required}"
    kubectl create namespace {{ns}} --dry-run=client -o yaml | kubectl apply -f -
    kubectl create secret generic oauth2-proxy-secrets \
        --namespace {{ns}} \
        --from-literal=client-id="${EXCALIDASH_OAUTH_CLIENT_ID}" \
        --from-literal=client-secret="${EXCALIDASH_OAUTH_CLIENT_SECRET}" \
        --from-literal=cookie-secret="${EXCALIDASH_OAUTH_COOKIE_SECRET}" \
        --dry-run=client -o yaml | kubectl apply -f -
    echo "Created oauth2-proxy-secrets in namespace {{ns}}"

# Apply oauth2-proxy resources and the public ingress
apply-ingress:
    kubectl apply \
        -f oauth2-proxy-emails.yaml \
        -f oauth2-proxy-deployment.yaml \
        -f oauth2-proxy-service.yaml \
        -f ingress.yaml

# Full deploy: secrets, backend, frontend, oauth2-proxy + ingress
deploy: create-secrets create-oauth-secret deploy-backend deploy-frontend apply-ingress
    @echo ""
    @echo "Excalidash deployed."
    @echo "On first install, fetch the bootstrap admin code with: just bootstrap-code"

# Uninstall helm releases and oauth2-proxy + ingress (keeps namespace, PVC, secrets)
uninstall:
    -kubectl delete -f ingress.yaml --ignore-not-found=true
    -kubectl delete -f oauth2-proxy-service.yaml --ignore-not-found=true
    -kubectl delete -f oauth2-proxy-deployment.yaml --ignore-not-found=true
    -kubectl delete -f oauth2-proxy-emails.yaml --ignore-not-found=true
    -helm uninstall excalidash-frontend -n {{ns}}
    -helm uninstall excalidash-backend -n {{ns}}

# Restart oauth2-proxy
restart-oauth:
    kubectl rollout restart deployment/oauth2-proxy -n {{ns}}

# Follow oauth2-proxy logs
logs-oauth:
    kubectl logs -n {{ns}} -l app=oauth2-proxy -f

# Follow backend logs
logs-backend:
    kubectl logs -n {{ns}} -l app=excalidash-backend -f

# Follow frontend logs
logs-frontend:
    kubectl logs -n {{ns}} -l app=excalidash-frontend -f

# Print the one-time [BOOTSTRAP SETUP] admin code from backend logs
bootstrap-code:
    @kubectl logs -n {{ns}} -l app=excalidash-backend --tail=-1 | grep -i bootstrap || echo "No bootstrap code found. Backend may not be ready yet, or admin already configured."

# Rolling-restart both deployments (re-pulls :latest)
restart:
    kubectl rollout restart deployment/excalidash-backend -n {{ns}}
    kubectl rollout restart deployment/excalidash-frontend -n {{ns}}

# Show all resources
status:
    kubectl get all,ingress,pvc,secret -n {{ns}}

# List secrets
list-secrets:
    kubectl get secrets -n {{ns}}

# Check certificate status
cert-status:
    kubectl get certificate -n {{ns}}

# Full certificate debug output
cert-debug:
    #!/usr/bin/env bash
    echo "=== Certificate ==="
    kubectl get certificate -n {{ns}}
    echo ""
    echo "=== Challenge ==="
    kubectl get challenge -n {{ns}} 2>/dev/null || echo "No challenges"
    echo ""
    echo "=== Order ==="
    kubectl get order -n {{ns}} 2>/dev/null || echo "No orders"

# Clean up everything including namespace (WARNING: deletes the SQLite PVC and all drawings)
clean:
    kubectl delete namespace {{ns}} --ignore-not-found=true
