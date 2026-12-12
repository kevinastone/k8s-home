# Kanidm Identity & Access Management Runbook

Declarative OIDC and WebAuthn/Passkey identity provider managed by the [`kaniop`](https://github.com/pando85/kaniop) operator (`kaniop.rs`).

______________________________________________________________________

## Architecture Overview

- **Operator & CRDs (`crds/kaniop/`):** Deploys `kaniop` in the `kanidm` namespace alongside `ServiceMonitor`, `PrometheusRule`, and Grafana dashboard resources.
- **HA Kanidm Cluster (`backends/kanidm/kanidm.yaml`):** 2 active-active `write_replica` pods (`kanidm-default-0`, `kanidm-default-1`) backed by `openebs-rawfile` RWO PVCs with host anti-affinity on `idm.k8s.kevinastone.com`.
- **TLS (`backends/kanidm/certificate.yaml` & `http-route.yaml`):**
  - Public browser/client HTTPS terminates on `public-gateway` (`envoy` namespace) using the `*.k8s.kevinastone.com` Let's Encrypt wildcard cert, with cookie-based `sessionPersistence` (`kanidm_session`) so multi-step WebAuthn ceremonies stay pinned to one replica.
  - Upstream Envoy → Kanidm (`8443`) TLS uses the shared `cert-manager` internal CA (`ClusterIssuer/internal-ca` → `Certificate/kanidm-tls`), distributed as `ConfigMap/internal-ca` via `trust-manager` (`Bundle/internal-ca`) for `BackendTLSPolicy/kanidm` and `kanidm-token-coalescer`.
- **OAuth2 Token Refresh Coalescer (`helmrelease-token-coalescer.yaml`):**
  - `HTTPRoute/kanidm` routes `Exact /oauth2/token` through [`oauth2-refresh-coalescer`](https://github.com/kevinastone/oauth2-refresh-coalescer) (`kanidm-token-coalescer`), a single-replica stateless Rust singleflight proxy (`CACHE_TTL_SECS=10`) upstream of `Service/kanidm` (`8443`).
  - Prevents parallel browser XHRs across Envoy Gateway threads/pods from racing the same `refresh_token` and triggering Kanidm's single-use refresh token replay revocation, while bypassing `authorization_code` exchanges and never caching `4xx`/`5xx` errors (preserving ≤15m logout revocation).
- **Declarative Identities (`groups.yaml` & `persons.yaml`):**
  - `KanidmPersonAccount` CRs are rendered from 1Password (`Home LDAP`) via External Secrets Operator Generic Targets (`spec.target.manifest`) so personal email/display-name PII is never committed to Git.
  - `KanidmGroup` CRs (`admins`, `media`) manage group membership. Note that `admin` is reserved in Kanidm for the built-in system account, so the group is named `admins` while `KanidmOAuth2Client` `claimMap` emits `"admin"` in the `roles` claim.
- **Backups (`backup.yaml`):** Daily online backups (`0 4 * * *` UTC) written to `/data/backups` on `kanidm-default-0` and shipped by the `data-mover-transport` sidecar to `s3://kanidm` on `rustfs`.

______________________________________________________________________

## Initial User / Passkey Bootstrap

When a new `KanidmPersonAccount` (such as `kstone`) has no credentials enrolled yet, `kaniop` automatically generates a credential setup token (`credentialsTokenTtl: 86400`) and publishes the enrollment URL as a Kubernetes `Event` on the `KanidmPersonAccount` resource:

```bash
kubectl get events -n kanidm \
  --field-selector involvedObject.kind=KanidmPersonAccount,involvedObject.name=kstone
```

*(Note: Kubernetes Events expire from the API server after ~1 hour even while the token remains valid; once `credentialsTokenTtl` elapses while credentials are still absent, `kaniop` automatically issues a fresh Event.)*

1. Open the `https://idm.k8s.kevinastone.com/ui/reset?token=...` URL from the Event message in your browser.
1. Add a **Passkey** (and optionally a backup password + TOTP credential), then click **Submit Changes** to commit the credential update.
1. Sign in at `https://idm.k8s.kevinastone.com` using username `kstone`.

______________________________________________________________________

## Resetting Credentials for an Enrolled Account

Once an account has credentials enrolled, `kaniop` stops generating bootstrap tokens (`credentialBootstrap.state: completed`). If all passkeys/credentials for an account are lost, generate a one-time reset token using the break-glass `idm_admin` account stored in `Secret/kanidm-admin-passwords`:

```bash
# Retrieve the idm_admin password managed by kaniop
kubectl get secret -n kanidm kanidm-admin-passwords \
  -o jsonpath='{.data.idm_admin}' | base64 -d && echo

# Authenticate via the Kanidm CLI and issue a 24h reset token
nix run nixpkgs#kanidm_1_12 -- login -H https://idm.k8s.kevinastone.com -D idm_admin
nix run nixpkgs#kanidm_1_12 -- person credential create-reset-token \
  -H https://idm.k8s.kevinastone.com -D idm_admin --ttl 86400 kstone
```

*(Note on Safari + 1Password passkeys: ensure `https://idm.k8s.kevinastone.com` is in the **#1 website slot** on the 1Password Login item so macOS's `ASCredentialIdentityStore` indexes it for AutoFill.)*

Open `https://idm.k8s.kevinastone.com/ui/reset` and enter the printed reset token (or open the printed reset link directly) to register a replacement passkey.

______________________________________________________________________

## Backups & Restore

### Inspecting Available Backups

```bash
# Check remote backups cataloged in s3://kanidm
kubectl get kanidmbackup,kanidmbackupschedule,kanidmbackuprepository -n kanidm

# Check local online backup archives on the primary node
kubectl exec -n kanidm kanidm-default-0 -c kanidm -- ls -lh /data/backups/
```

### Restoring from a Backup (`KanidmRestore`)

Because this cluster is GitOps-managed, commit (or temporarily apply during break-glass recovery after suspending Flux reconciliation on `backends`) a `KanidmRestore` resource matching the running `Kanidm` UID and pinned server image:

```bash
kubectl get kanidm kanidm -n kanidm -o jsonpath='{.metadata.uid}{"\n"}{.spec.image}{"\n"}'
```

```yaml
apiVersion: kaniop.rs/v1beta1
kind: KanidmRestore
metadata:
  name: kanidm-restore
  namespace: kanidm
spec:
  targetRef:
    name: kanidm
    uid: <kanidm-uid>
  source:
    # Either restore from a discovered S3 KanidmBackup CR:
    backupRef:
      name: <kanidmbackup-name>
    # Or from a local archive basename under /data/backups/:
    # local:
    #   fileName: backup-<timestamp>.json.gz
  safetyBackup:
    repositoryRef:
      name: rustfs
  restoreImage: <exact-pinned-spec-image>
```

Monitor progress with `kubectl get kanidmrestore -n kanidm -w`. For cross-cluster / new-UID disaster recovery where the original `Kanidm` UID changed, see the upstream [`kaniop` Backup and Restore documentation](https://pando85.github.io/kaniop/usage/backup-restore.html#clean-cluster-and-cross-uid-disaster-recovery) for cataloging the retained S3 manifest and setting the three required `backup.kaniop.rs/*` break-glass annotations.
