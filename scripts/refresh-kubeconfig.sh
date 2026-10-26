#!/usr/bin/env bash
# Renews the k3s admin client cert on the VPS (if needed) and copies it into the local kubeconfig.
#
# Usage: scripts/refresh-kubeconfig.sh [--force]
#
# Env overrides:
#   HOST            ssh host running k3s (default: 5xx.engineer)
#   CONTEXT         local kubeconfig context to update (default: apps)
#   RENEW_DAYS      refresh when the cert expires within this many days (default: 90, matching k3s)
#   KUBECONFIG_PATH local kubeconfig file (default: ~/.kube/config)
set -euo pipefail

HOST="${HOST:-5xx.engineer}"
CONTEXT="${CONTEXT:-apps}"
RENEW_DAYS="${RENEW_DAYS:-90}"
KUBECONFIG_PATH="${KUBECONFIG_PATH:-$HOME/.kube/config}"
REMOTE_COPY=".k3s-admin.yaml"

force=false
for arg in "$@"; do
    case "$arg" in
        --force) force=true ;;
        *) echo "unknown argument: $arg" >&2; exit 1 ;;
    esac
done

kc() { kubectl --kubeconfig "$KUBECONFIG_PATH" "$@"; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

user=$(kc config view --minify --context "$CONTEXT" -o jsonpath='{.contexts[0].context.user}')
cluster=$(kc config view --minify --context "$CONTEXT" -o jsonpath='{.contexts[0].context.cluster}')

kc config view --raw --minify --context "$CONTEXT" -o jsonpath='{.users[0].user.client-certificate-data}' \
    | base64 -d >"$tmp/current.crt"
echo "local cert for context $CONTEXT: $(openssl x509 -noout -enddate -in "$tmp/current.crt")"

if ! $force && openssl x509 -checkend $((RENEW_DAYS * 86400)) -noout -in "$tmp/current.crt" >/dev/null; then
    echo "cert is good for more than $RENEW_DAYS days; nothing to do (use --force to refresh anyway)"
    exit 0
fi

# Runs as root on the VPS. k3s renews certs expiring within 90 days when it starts, so a restart is usually enough;
# certificate rotate is the fallback for when it isn't.
remote_script=$(cat <<EOF
set -euo pipefail
crt=/var/lib/rancher/k3s/server/tls/client-admin.crt
expiring() { ! openssl x509 -checkend $((RENEW_DAYS * 86400)) -noout -in "\$crt" >/dev/null; }
wait_ready() {
    for _ in \$(seq 60); do
        k3s kubectl get --raw /readyz >/dev/null 2>&1 && return 0
        sleep 2
    done
    echo "k3s did not become ready" >&2
    return 1
}
echo "server admin cert: \$(openssl x509 -noout -enddate -in "\$crt")"
if expiring; then
    echo "restarting k3s to renew certs"
    systemctl restart k3s
    wait_ready
fi
if expiring; then
    echo "restart did not renew the cert; rotating"
    systemctl stop k3s
    k3s certificate rotate
    systemctl start k3s
    wait_ready
fi
echo "server admin cert: \$(openssl x509 -noout -enddate -in "\$crt")"
home=\$(getent passwd "\$SUDO_USER" | cut -d: -f6)
install -m 600 -o "\$SUDO_USER" /etc/rancher/k3s/k3s.yaml "\$home/$REMOTE_COPY"
EOF
)

echo "connecting to $HOST (sudo will prompt for your password)"
ssh -t "$HOST" "echo $(printf '%s' "$remote_script" | base64) | base64 -d | sudo bash"
ssh "$HOST" "cat ~/$REMOTE_COPY && rm -f ~/$REMOTE_COPY" >"$tmp/k3s.yaml"

fetched() { kubectl --kubeconfig "$tmp/k3s.yaml" config view --raw -o jsonpath="$1" | base64 -d; }
fetched '{.users[0].user.client-certificate-data}' >"$tmp/client.crt"
fetched '{.users[0].user.client-key-data}' >"$tmp/client.key"
fetched '{.clusters[0].cluster.certificate-authority-data}' >"$tmp/ca.crt"

backup="$KUBECONFIG_PATH.bak.$(date +%Y%m%d%H%M%S)"
cp "$KUBECONFIG_PATH" "$backup"
echo "backed up kubeconfig to $backup"

kc config set-credentials "$user" --embed-certs=true \
    --client-certificate="$tmp/client.crt" --client-key="$tmp/client.key" >/dev/null
kc config set-cluster "$cluster" --embed-certs=true --certificate-authority="$tmp/ca.crt" >/dev/null

echo "new local cert: $(openssl x509 -noout -enddate -in "$tmp/client.crt")"
kc --context "$CONTEXT" get --raw /readyz >/dev/null
echo "context $CONTEXT is reachable again"
