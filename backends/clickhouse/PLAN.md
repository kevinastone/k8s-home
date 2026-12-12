# Plan: Custom `kube-rs` Operator for Per-App ClickHouse Users

## Goal

Replace centralized `users.d` secret provisioning in [`users.yaml`](./users.yaml) with self-service per-namespace `ClickHouseUser` CRs while keeping admin credentials strictly inside the `clickhouse` namespace (avoiding root-secret fan-out across namespaces).

> **Note:** Today ClickHouse only has two app users (`grafana`, `vector`), so this is primarily a Rust / Kubernetes operator learning exercise—or a reusable pattern if later applied to `RustFSBucket`.

______________________________________________________________________

## 1. CRD & Controller (`kube-rs`)

- **CRD (`ClickHouseUser`)**:
  - Define via `#[derive(CustomResource, JsonSchema)]` with `spec.username`, `spec.profile`, `spec.grants`, `spec.secretName`, and `status.conditions` / password hash fingerprint.
- **Runtime**:
  - Single static Rust binary (`kube`, `k8s-openapi`, `tokio`, `reqwest` with `rustls-tls`) running in the `clickhouse` namespace.
  - Authenticate against `http://clickhouse.clickhouse.svc.cluster.local:8123` using `clickhouse-admin-user` credentials.
- **Reconciliation Loop (`kube::runtime::finalizer`)**:
  - Generate a password `Secret` in the CR's namespace (owned via `OwnerReference`).
  - Execute `CREATE USER IF NOT EXISTS ... IDENTIFIED WITH bcrypt_password BY ... COMMENT 'k8s:<namespace>/<name>'`, checking the ownership comment to prevent cross-namespace username collisions.
  - Reconcile `GRANT` / `REVOKE` statements against `SHOW GRANTS`.
  - Execute `DROP USER IF EXISTS` on deletion.
  - Requeue periodically (e.g., every 10m) so users and grants self-heal automatically after a `/data` PVC wipe.

______________________________________________________________________

## 2. Packaging & Deployment

- Publish a minimal `scratch` / `distroless` container image and Kubernetes manifests.
- Install the `ClickHouseUser` CRD under [`crds/`](../../crds/) and deploy the operator in [`backends/clickhouse/`](./).

______________________________________________________________________

## 3. Migration & Cleanup

- Migrate `grafana` and `vector` to `ClickHouseUser` CRs with least-privilege grants (`SELECT` / `INSERT` on `metrics.*`).
- Remove `clickhouse-grafana-user`, `clickhouse-vector-user`, [`vector-creds.yaml`](./vector-creds.yaml), and [`kubernetes-store.yaml`](./kubernetes-store.yaml).
- ~~*(Optional follow-up)* Evaluate applying the same operator pattern to `RustFSBucket` to eliminate `rustfs-root-secret` fan-out in [`components/rustfs-bucket/`](../../components/rustfs-bucket/kustomization.yaml).~~ *(Resolved via OpenBao `internal/rustfs/root` + `tf-runner` Kubernetes auth.)*
