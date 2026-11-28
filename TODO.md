# Homelab FluxCD Improvement Recommendations (`TODO.md`)

This document outlines architectural, operational, reliability, and maintainability improvements for the `k8s-home` GitOps repository. Items are grouped by domain and ordered by impact.

______________________________________________________________________

## 1. Off-Cluster Backups & Storage Reliability

While CloudNativePG (`postgres`) and `dragonfly` back up to the in-cluster `rustfs` S3 service and `kopiur` backs up key Longhorn PVCs to the NAS over SMB, several storage paths can be hardened further.

- [ ] **Off-Cluster / 3-2-1 Backup Strategy for `rustfs`**:
  - [ ] `postgres` (Barman) and `dragonfly` back up to `s3.k8s.kevinastone.com` (`rustfs`), which runs as a 3-node distributed erasure-coded cluster on `openebs-rawfile`. Add an off-cluster replication job (e.g., `rclone` CronJob to the NAS SMB share or Backblaze B2) for `rustfs` buckets to satisfy the 3-2-1 backup rule.
- [ ] **Extend `components/kopiur` Backups to Remaining Stateful Media PVCs**:
  - [ ] Include [`components/kopiur`](./components/kopiur/kustomization.yaml) in [`media/kustomization.yaml`](./media/kustomization.yaml) and add the `kopiur.home-operations.com/backup: "true"` label to the `config` PVCs in [`media/qbittorrent/helmrelease.yaml`](./media/qbittorrent/helmrelease.yaml) (which holds `/config/qBittorrent/BT_backup` `.torrent` and `.fastresume` state) and [`media/sabnzbd/helmrelease.yaml`](./media/sabnzbd/helmrelease.yaml) (queue/history state).
- [ ] **Optimize VictoriaLogs Storage & High Availability**:
  - [ ] **Migrate VictoriaLogs from `vlsingle` (Longhorn) to Clustered / Replicated HA on `openebs-rawfile`**:
    - [`monitoring/victoria-metrics/helmrelease.yaml`](./monitoring/victoria-metrics/helmrelease.yaml) currently runs `vlsingle` with a single `50Gi` replicated Longhorn PVC (`vlsingle-vm-stack`).
    - Because `openebs-rawfile` binds PVs to a single physical host (`nodeAffinity`), running a single instance on `openebs-rawfile` would cause VictoriaLogs to be unavailable whenever that node is drained or offline.
    - To combine local NVMe speed (`openebs-rawfile`) with resilience, migrate from `vlsingle` to **`vlcluster`** (using `vlinsert`, `vlselect`, and multi-node `vlstorage` on `openebs-rawfile`) or run **dual mirrored `vlsingle` instances** paired with dual-write in [`monitoring/vector/helmrelease-agent.yaml`](./monitoring/vector/helmrelease-agent.yaml) (`sinks.vlogs`) and `vmauth` failover, so log ingestion and search remain available across host restarts.

______________________________________________________________________

## 2. Kustomize Components, Templating & DRY Opportunities

- [ ] **Consolidate Media OpenTofu Modules (`prowlarr`, `radarr`, `sonarr`)**:
  - [ ] Currently 3 separate `Terraform` CRs in [`media/`](./media/) spawn 3 `tf-runner` pods every 10 minutes with duplicated `varsFrom` (`sabnzbd-secret`, `nzbgeek-secret`) and duplicated NZBGeek/SABnzbd resources across [`radarr/tofu/main.tf`](./media/radarr/tofu/main.tf) and [`sonarr/tofu/main.tf`](./media/sonarr/tofu/main.tf). Consolidate into a single `media/tofu/` module (or use `prowlarr_application_radarr` / `prowlarr_application_sonarr` to sync indexers from Prowlarr) to cut `tofu-controller` runner pods and state secrets from 3 to 1.

______________________________________________________________________

## 3. Secrets Management & FluxCD Lifecycle Architecture

- [ ] **Fix Cold-Bootstrap Dependency Inversion Between `system` `ExternalSecret`s and `backends/one-password`**:
  - [ ] [`backends.yaml`](./backends.yaml) depends on [`system.yaml`](./system.yaml) (`dependsOn: [system]`), yet 5 directories in `system/` (`cert-manager`, `external-dns`, `csi-driver-smb`, `kopiur`, `tailscale-operator`) create `ExternalSecret`s targeting `ClusterSecretStore/one-password`, which is deployed later in [`backends/one-password/`](./backends/one-password/kustomization.yaml).
  - [ ] Move `one-password` into `system/one-password/` (or a dedicated stage between `crds` and `system`) so `ClusterSecretStore/one-password` is ready before `system` workloads reconcile, and deduplicate the byte-for-byte identical [`system/cert-manager/cloudflare-api-token-secret.yaml`](./system/cert-manager/cloudflare-api-token-secret.yaml) and [`system/external-dns/cloudflare-api-token-secret.yaml`](./system/external-dns/cloudflare-api-token-secret.yaml).
- [ ] **Unify `cert-manager` & `envoy-gateway` CRD Management with Other Operators**:
  - [ ] Unlike all other operators in `crds/`, [`crds/cert-manager/crds.yaml`](./crds/cert-manager/crds.yaml) and [`crds/envoy-gateway/crds.yaml`](./crds/envoy-gateway/crds.yaml) clone full upstream Git repositories via `GitRepository` + nested Flux `Kustomization`s while their `HelmRelease`s run in `system/` with `crds: Skip`, requiring custom `groupName` rules in [`.github/renovate.jsonc`](./.github/renovate.jsonc) to prevent version skew.
  - [ ] Move the `cert-manager` and `envoy-gateway` controller `HelmRelease`s into `crds/` with `crds: CreateReplace` (leaving `ClusterIssuer`, `GatewayClass`, and `Gateway` CRs in `system/`) to eliminate 2 `GitRepository` clones, 2 extra Flux `Kustomization`s, and 24 lines of Renovate grouping rules.
- [ ] **Custom `kube-rs` Operator for Per-App ClickHouse Users**:
  - [ ] **Goal:** Replace centralized `users.d` provisioning in [`backends/clickhouse/users.yaml`](./backends/clickhouse/users.yaml) with self-service per-app `ClickHouseUser` CRs while keeping admin credentials strictly inside the `clickhouse` namespace (avoiding the root-secret fan-out trade-off of per-namespace `tf-runner` components).
  - [ ] **CRD & Controller (`kube-rs`)**:
    - Define a `ClickHouseUser` CRD via `#[derive(CustomResource, JsonSchema)]` (`spec.username`, `spec.profile`, `spec.grants`, `spec.secretName`, and `status.conditions` / password hash fingerprint).
    - Run a single static Rust binary (`kube`, `k8s-openapi`, `tokio`, `reqwest` with `rustls-tls`) in the `clickhouse` namespace using `clickhouse-admin-user` credentials against `http://clickhouse.clickhouse.svc.cluster.local:8123`.
    - Reconcile with `kube::runtime::finalizer`: generate a password `Secret` in the CR's namespace (owned via `OwnerReference`), execute `CREATE USER IF NOT EXISTS ... IDENTIFIED WITH bcrypt_password BY ... COMMENT 'k8s:<namespace>/<name>'` (checking ownership to prevent cross-namespace username collisions), reconcile `GRANT`/`REVOKE` against `SHOW GRANTS`, and `DROP USER IF EXISTS` on delete.
    - Requeue periodically (e.g., every 10m) so users and grants self-heal automatically after a `/data` PVC wipe.
  - [ ] **Packaging & Migration**:
    - Publish a minimal `scratch`/`distroless` container image and chart/manifests, installing the CRD in `crds/` and the operator in `backends/clickhouse/`.
    - Migrate `grafana` and `vector` to `ClickHouseUser` CRs with least-privilege grants (`SELECT` / `INSERT` on `metrics.*`), then remove `clickhouse-grafana-user`, `clickhouse-vector-user`, [`backends/clickhouse/vector-creds.yaml`](./backends/clickhouse/vector-creds.yaml), and [`backends/clickhouse/kubernetes-store.yaml`](./backends/clickhouse/kubernetes-store.yaml).
    - *(Optional follow-up)* Evaluate applying the same operator pattern to `RustFSBucket` to remove `rustfs-root-secret` fan-out in [`components/rustfs-bucket/`](./components/rustfs-bucket/kustomization.yaml).

______________________________________________________________________

## 4. Repository Organization & Directory Boundaries

- [ ] **Standardize Service vs. `monitoring/` Directory Boundaries**:
  - [ ] **Co-locate Service Dashboards, Alerts & Maintenance Jobs**: Currently, some services co-locate their `dashboards/` and `prometheus-rule.yaml` inside their own directory (`system/cert-manager/`, `system/longhorn/`, `backends/rustfs/`, `backends/authelia/`), while others split them into `monitoring/<service>/` (`monitoring/argo/`, `monitoring/dragonfly/`, `monitoring/envoy-gateway/`, `monitoring/external-secrets/`, `monitoring/openebs/`, `monitoring/tofu-controller/`). Because `PrometheusRule` and `PodMonitor` CRDs are already reconciled in the `crds` stage prior to `system`, `backends`, and `apps`, co-locating `dashboards/`, `pod-monitor.yaml`, and `prometheus-rule.yaml` directly within each service's directory simplifies navigation and keeps `monitoring/` focused strictly on the observability stack (`victoria-metrics`, `grafana`, `vector`, `prometheus`, `goldilocks`).
  - [ ] **Move Longhorn `RecurringJob`s out of `monitoring/longhorn/`**: [`monitoring/longhorn/recurringjob.yaml`](./monitoring/longhorn/recurringjob.yaml) defines storage maintenance jobs (`snapshot-cleanup`, `filesystem-trim`) inside `monitoring/` rather than [`system/longhorn/`](./system/longhorn/kustomization.yaml). Move `recurringjob.yaml` into `system/longhorn/` (decoupling Longhorn CRD installation if needed) and remove `monitoring/longhorn/`.
  - [ ] **Align `apps/home-monitoring/` and `monitoring/{network-ups-tools,peanut}`**: [`apps/home-monitoring/`](./apps/home-monitoring/kustomization.yaml) lives under `apps/` despite only containing a `Namespace` and a Grafana dashboard (`dashboards/home.cue`), whereas [`monitoring/network-ups-tools/`](./monitoring/network-ups-tools/kustomization.yaml) and [`monitoring/peanut/`](./monitoring/peanut/kustomization.yaml) deploy UPS daemon/web workloads under `monitoring/`. Standardize where hardware monitoring workloads and standalone dashboards reside.

______________________________________________________________________

## 5. CI/CD, Validation & Automation

- [ ] **Rendered Manifest Diff as Pull Request Comment**:
  - [ ] Update the `diff` job in [`.github/workflows/ci.yaml`](./.github/workflows/ci.yaml) with `pull-requests: write` permissions to post rendered manifest diffs directly to PR discussion threads alongside `$GITHUB_STEP_SUMMARY`.
  - [ ] Pipe `flate diff all -o github` to both `$GITHUB_STEP_SUMMARY` (supports up to 1MB) and a truncated `diff.patch` artifact (~60,000 chars max) so large chart bumps don't fail the GitHub API's 65,536-character comment limit.
  - [ ] Use `marocchino/sticky-pull-request-comment@v3` with `header: flate-diff` and `path: diff.patch` to upsert a single sticky comment across PR updates and Renovate rebases.

______________________________________________________________________

## 6. Identity & Access Management

- [ ] **Migrate Identity Management from Keycloak + LLDAP to Kanidm (`kaniop`)**:
  - [ ] **Goal:** Consolidate [`backends/keycloak/`](./backends/keycloak/kustomization.yaml), [`backends/ldap/`](./backends/ldap/kustomization.yaml), 2 CloudNativePG `postgres` clusters, `keycloak-kubernetes-store`, and 5 `tofu-controller` `Terraform` loops (`keycloak`, `lldap`, `envoy`, `grafana`, `rustfs`) into a single lightweight Rust identity stack using **Kanidm** and the [`kaniop`](https://github.com/pando85/kaniop) Kubernetes operator (`kaniop.rs`).
  - [x] **Phase 1 — Operator & CRD Installation ([`crds/kaniop/`](./crds/kaniop/kustomization.yaml))**:
    - Added [`crds/kaniop/`](./crds/kaniop/kustomization.yaml) with a `HelmRelease` installing `oci://ghcr.io/pando85/helm-charts/kaniop` (`install.crds: CreateReplace`, `upgrade.crds: CreateReplace`, `ServiceMonitor`, `PrometheusRule`, and Grafana dashboard enabled, plus [`components/namespace`](./components/namespace/kustomization.yaml) and [`components/goldilocks`](./components/goldilocks/kustomization.yaml)) and registered it in [`crds/kustomization.yaml`](./crds/kustomization.yaml).
  - [x] **Phase 2 — Side-by-Side Kanidm Instance, Backend TLS & S3 Backups ([`backends/kanidm/`](./backends/kanidm/kustomization.yaml))**:
    - Stood up a 2-replica active-active `Kanidm` CR on `openebs-rawfile` in [`backends/kanidm/kanidm.yaml`](./backends/kanidm/kanidm.yaml) on `idm.k8s.kevinastone.com` (keeping `sso.k8s.kevinastone.com` live on Keycloak during validation).
    - Configured `cert-manager` TLS ([`backends/kanidm/certificate.yaml`](./backends/kanidm/certificate.yaml)) and exposed `idm.k8s.kevinastone.com` on `public-gateway` via [`backends/kanidm/http-route.yaml`](./backends/kanidm/http-route.yaml) (`HTTPRoute` with cookie `sessionPersistence` + `BackendTLSPolicy`).
    - Provisioned `s3://kanidm` in `rustfs` via [`components/rustfs-bucket`](./components/rustfs-bucket/kustomization.yaml) and configured `KanidmBackupRepository` + `KanidmBackupSchedule` CRs in [`backends/kanidm/backup.yaml`](./backends/kanidm/backup.yaml).
  - [x] **Phase 3 — Declarative Groups, Users & Passkey Bootstrap**:
    - [x] Ported groups (`admins`, `media`, and `idm_all_persons` 1-year session policy) into [`backends/kanidm/groups.yaml`](./backends/kanidm/groups.yaml), synced `kstone` (`KanidmPersonAccount`) from 1Password (`Home LDAP`) via an ESO generic target `ExternalSecret` in [`backends/kanidm/persons.yaml`](./backends/kanidm/persons.yaml) (enabled `genericTargets` in [`crds/external-secrets/helmrelease.yaml`](./crds/external-secrets/helmrelease.yaml)), and pre-staged `KanidmOAuth2Client` CRs in [`backends/envoy-gateway/oauth2-client.yaml`](./backends/envoy-gateway/oauth2-client.yaml), [`monitoring/grafana/oauth2-client.yaml`](./monitoring/grafana/oauth2-client.yaml), and [`backends/rustfs/oauth2-client.yaml`](./backends/rustfs/oauth2-client.yaml).
    - [x] Enrolled WebAuthn passkey for `kstone` in 1Password and verified login at `idm.k8s.kevinastone.com` (documented in [`backends/kanidm/README.md`](./backends/kanidm/README.md)).
  - [x] **Phase 4 — Co-Located Per-App OIDC Cutover (`KanidmOAuth2Client`)**:
    - Switched live OIDC configuration on each consumer from Keycloak (`oidc-client` component) to the pre-staged `KanidmOAuth2Client` `Secret`s (`<name>-kanidm-oauth2-credentials`) and custom `roles` claim map:
      - **Grafana** ([`monitoring/grafana/kustomization.yaml`](./monitoring/grafana/kustomization.yaml), [`monitoring/grafana/helmrelease.yaml`](./monitoring/grafana/helmrelease.yaml)): Point `auth.generic_oauth` (`auth_url`, `token_url`, `api_url`) at `https://idm.k8s.kevinastone.com/ui/oauth2`, `https://idm.k8s.kevinastone.com/oauth2/token`, and `https://idm.k8s.kevinastone.com/oauth2/openid/grafana/userinfo`, update `scopes: openid profile email` and `role_attribute_path: contains(roles[*], 'admin') && 'Admin' || 'Viewer'`, switch `envFromSecret` to `grafana-kanidm-oauth2-credentials`, and remove `components/oidc-client`.
      - **RustFS** ([`backends/rustfs/kustomization.yaml`](./backends/rustfs/kustomization.yaml), [`backends/rustfs/helmrelease.yaml`](./backends/rustfs/helmrelease.yaml)): Update `RUSTFS_IDENTITY_OPENID_CONFIG_URL` (`https://idm.k8s.kevinastone.com/oauth2/openid/rustfs/.well-known/openid-configuration`), `RUSTFS_OUTBOUND_ALLOW_ORIGINS` (`https://idm.k8s.kevinastone.com`), `CLAIM_PREFIX`, and `DISPLAY_NAME`, switch `secretRef` to `rustfs-kanidm-oauth2-credentials`, and remove `components/oidc-client`.
      - **Envoy Gateway & Route Policies** ([`backends/envoy-gateway/kustomization.yaml`](./backends/envoy-gateway/kustomization.yaml), [`backends/envoy-gateway/security-policy.yaml`](./backends/envoy-gateway/security-policy.yaml), [`media/security-policy.yaml`](./media/security-policy.yaml)): Point `oidc.provider.issuer` and `jwt.providers[].issuer` (`https://idm.k8s.kevinastone.com/oauth2/openid/envoy-gateway`) plus `remoteJWKS.uri` (`https://idm.k8s.kevinastone.com/oauth2/openid/envoy-gateway/public_key.jwk`) to Kanidm, switch `clientSecret.name` to `envoy-gateway-kanidm-oauth2-credentials` and `scopes: [openid, profile, email, offline_access]`, rename `jwt.providers[].name` to `kanidm` and check the `roles` claim across `auth-gateway-policy` and `media-authz`, rotate `cookieNames` suffix (`IdToken-kd`), and remove `components/oidc-client`.
  - [ ] **Phase 5 — Decommission Keycloak, LLDAP & Legacy Provisioner**:
    - After verifying OIDC and passkey logins across `envoy-gateway`, `grafana`, and `rustfs`, remove `keycloak` and `ldap` from [`backends/kustomization.yaml`](./backends/kustomization.yaml) and delete [`backends/keycloak/`](./backends/keycloak/kustomization.yaml), [`backends/ldap/`](./backends/ldap/kustomization.yaml), and [`components/oidc-client/`](./components/oidc-client/kustomization.yaml).
    - Update [`README.md`](./README.md) to document Kanidm + `kaniop` as the cluster identity stack.
