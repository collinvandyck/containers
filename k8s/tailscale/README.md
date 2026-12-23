# Tailscale operator

Serves cluster apps on the tailnet instead of the public internet. An app with an Ingress of class `tailscale` gets its own tailnet device, a MagicDNS name (`<name>.neon-stargazer.ts.net`), and a Let's Encrypt certificate. Nothing is reachable from outside the tailnet, so these apps need no oauth2-proxy.

The operator is installed from Tailscale's Helm chart with the values in `values.yaml`.

## One-time setup in the Tailscale admin console

1. In the tailnet policy file ([Access controls](https://login.tailscale.com/admin/acls/file)), add the two tags the operator uses. Merge these into `tagOwners` if it already exists:

   ```json
   "tagOwners": {
     "tag:k8s-operator": ["autogroup:admin"],
     "tag:k8s":          ["tag:k8s-operator"],
   },
   ```

2. Under Settings, Trust credentials, create an OAuth client with these scopes, each tagged `tag:k8s-operator`:

   - Devices, Core: read and write
   - Keys, Auth Keys: read and write
   - General, Services: read and write

3. Put the client ID and secret in `.envrc` as `TS_OAUTH_CLIENT_ID` and `TS_OAUTH_CLIENT_SECRET`.

MagicDNS and HTTPS certificates must be enabled for the tailnet (they are).

## Install

```bash
cd k8s/tailscale
just create-secret
just install
just status
```

The operator joins the tailnet as `apps-k8s-operator`.

## Exposing an app

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: myapp
spec:
  ingressClassName: tailscale
  defaultBackend:
    service:
      name: myapp
      port:
        number: 80
  tls:
    - hosts:
        - myapp
```

The first label under `tls.hosts` becomes the device name, so this is served at `https://myapp.neon-stargazer.ts.net`. The first request can take a few seconds while the certificate is issued.

Devices tagged `tag:k8s` follow the tailnet's access rules like any other device. With the default allow-all policy every device on the tailnet can open them.
