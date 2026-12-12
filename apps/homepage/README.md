# Homepage Architecture & Cross-Namespace Secret Aggregation

This directory deploys [Homepage](https://gethomepage.dev/) (`ghcr.io/gethomepage/homepage`), providing a single dashboard for cluster applications, metrics, and services.

Homepage discovers services dynamically by watching Kubernetes `HTTPRoute` and `Ingress` resources across all namespaces using cluster-level RBAC (`rbac.yaml`).

## Cross-Namespace Secret Aggregation

Homepage service widgets (e.g., Radarr, Sonarr, SABnzbd) require API keys to fetch live status, queue progress, and statistics. Rather than duplicating API credentials or creating per-namespace `kubernetes`-provider `ClusterSecretStore`s, applications publish their `HOMEPAGE_VAR_*` keys into **OpenBao** (`internal/homepage/<app>`) and Homepage aggregates them with a single [External Secrets Operator (ESO)](https://external-secrets.io/) `ExternalSecret`.

### How It Works

```
┌────────────────────────────────────────────────────────┐
│ Any App Namespace (e.g. `media`)                       │
│                                                        │
│ PushSecret (or OpenTofu vault_kv_secret_v2)            │
│   └── Writes { HOMEPAGE_VAR_RADARR_API_KEY: "..." }    │
│       to OpenBao `internal/homepage/<app>`             │
└───────────────────────────┬────────────────────────────┘
                            │
                            ▼
┌────────────────────────────────────────────────────────┐
│ OpenBao (`ClusterSecretStore/openbao`, KV v2)          │
│   ├── internal/homepage/radarr                         │
│   ├── internal/homepage/sonarr                         │
│   └── internal/homepage/sabnzbd                        │
└───────────────────────────┬────────────────────────────┘
                            │
                            ▼
┌────────────────────────────────────────────────────────┐
│ `homepage` Namespace                                   │
│                                                        │
│ 1. ExternalSecret (`external-secret.yaml`)             │
│    ├── Finds all keys under path: `homepage`           │
│    ├── merge.strategy: Extract                         │
│    └── target.creationPolicy: Owner                    │
│                                                        │
│ 2. Target Secret (`Secret/homepage-secrets`)           │
│    ├── HOMEPAGE_VAR_RADARR_API_KEY                     │
│    ├── HOMEPAGE_VAR_SONARR_API_KEY                     │
│    └── HOMEPAGE_VAR_SABNZBD_API_KEY                    │
│                                                        │
│ 3. Homepage Pod (`helmrelease.yaml`)                   │
│    └── envFrom: [{ secretRef: homepage-secrets }]      │
│                                                        │
│ 4. HTTPRoute Annotation Interpolation                  │
│    └── gethomepage.dev/widget.key:                     │
│        "{{HOMEPAGE_VAR_RADARR_API_KEY}}"               │
└────────────────────────────────────────────────────────┘
```

### Components

1. **Publishing to OpenBao (`internal/homepage/<app>`)**:
   Any application exposing a widget secret pushes its `HOMEPAGE_VAR_<SERVICE>_API_KEY` into OpenBao under `homepage/<app>` via an ESO `PushSecret` (or OpenTofu `vault_kv_secret_v2`).
   *Example from [`media/radarr/external-secret.yaml`](../../media/radarr/external-secret.yaml):*

   ```yaml
   apiVersion: external-secrets.io/v1alpha1
   kind: PushSecret
   metadata:
     name: radarr-homepage-secret
   spec:
     refreshInterval: 1h
     updatePolicy: Replace
     deletionPolicy: Delete
     secretStoreRefs:
     - name: openbao
       kind: ClusterSecretStore
     selector:
       secret:
         name: radarr-secret
     data:
     - match:
         secretKey: HOMEPAGE_VAR_RADARR_API_KEY
         remoteRef:
           remoteKey: homepage/radarr
           property: HOMEPAGE_VAR_RADARR_API_KEY
   ```

1. **ExternalSecret Aggregation (`external-secret.yaml`)**:
   Homepage's `ExternalSecret` queries `ClusterSecretStore/openbao` via `dataFrom[].find` (`path: homepage`, `name.regexp: ".*"`) and uses `rewrite[].merge.strategy: Extract` with `conflictPolicy: Ignore` to unpack all matching `HOMEPAGE_VAR_*` keys into `Secret/homepage-secrets` (`creationPolicy: Owner`).

1. **Injection into Homepage (`helmrelease.yaml`)**:
   The Homepage deployment injects all keys from `homepage-secrets` into the container environment via `envFrom`:

   ```yaml
   envFrom:
   - secretRef:
       name: homepage-secrets
   ```

1. **Runtime Widget Resolution**:
   When Homepage discovers an `HTTPRoute` annotated with widgets, Homepage substitutes `{{HOMEPAGE_VAR_<NAME>}}` placeholders with values from its environment.
   *Example from [`media/radarr/http-route.yaml`](../../media/radarr/http-route.yaml):*

   ```yaml
   metadata:
     annotations:
       gethomepage.dev/widget.type: radarr
       gethomepage.dev/widget.url: http://radarr.media.svc:7878
       gethomepage.dev/widget.key: "{{HOMEPAGE_VAR_RADARR_API_KEY}}"
   ```

## Adding Secrets from a New Namespace

No changes in [`apps/homepage/`](./) are needed to onboard a new namespace:

1. **Publish the key to OpenBao under `homepage/<app>`:**
   Add an ESO `PushSecret` (targeting `ClusterSecretStore/openbao`) or OpenTofu `vault_kv_secret_v2` writing `HOMEPAGE_VAR_<NAME>` to `homepage/<app>`.
1. **Reference it in your `HTTPRoute` annotation:**
   Homepage automatically picks up the new key on the next 1m `ExternalSecret` refresh and rolls via Reloader.
