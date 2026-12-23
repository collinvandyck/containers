# Tailscale operator: serves cluster apps on the tailnet

# Create the tailscale namespace
create-namespace:
    kubectl create namespace tailscale --dry-run=client -o yaml | kubectl apply -f -

# Create the operator's OAuth client secret
# Requires TS_OAUTH_CLIENT_ID and TS_OAUTH_CLIENT_SECRET environment variables
create-secret: create-namespace
    #!/usr/bin/env bash
    set -euo pipefail
    if [ -z "${TS_OAUTH_CLIENT_ID:-}" ] || [ -z "${TS_OAUTH_CLIENT_SECRET:-}" ]; then
        echo "Error: TS_OAUTH_CLIENT_ID and TS_OAUTH_CLIENT_SECRET environment variables are required"
        exit 1
    fi
    kubectl create secret generic operator-oauth \
        --namespace tailscale \
        --from-literal=client_id="${TS_OAUTH_CLIENT_ID}" \
        --from-literal=client_secret="${TS_OAUTH_CLIENT_SECRET}" \
        --dry-run=client -o yaml | kubectl apply -f -
    echo "Created operator-oauth secret"

# Add the Tailscale Helm repository
add-repo:
    helm repo add tailscale https://pkgs.tailscale.com/helmcharts || true
    helm repo update tailscale

chart_version := "1.106.6"

# Install or upgrade the operator
install: add-repo
    helm upgrade --install tailscale-operator tailscale/tailscale-operator \
        --namespace tailscale \
        --version {{chart_version}} \
        --values values.yaml \
        --wait

# Show the operator, its proxies, and every tailnet ingress
status:
    helm status tailscale-operator -n tailscale
    kubectl get pods -n tailscale
    kubectl get ingress -A --field-selector spec.ingressClassName=tailscale 2>/dev/null || kubectl get ingress -A

# Follow the operator's logs
logs:
    kubectl logs -n tailscale deployment/operator -f

# Remove the operator (tailnet ingresses stop working)
uninstall:
    helm uninstall tailscale-operator -n tailscale
