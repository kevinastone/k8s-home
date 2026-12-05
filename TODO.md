# Homelab FluxCD Improvement Recommendations (`TODO.md`)

This document tracks architectural, operational, and automation improvements for the `k8s-home` GitOps repository, ordered roughly from lowest-effort/highest-clarity wins to larger stretch projects.

______________________________________________________________________

## 1. CI/CD & PR Ergonomics

- [ ] **Rendered Manifest Diff as Pull Request Comment**:
  - **Benefit:** Surfaces rendered Flux/Helm manifest diffs inline in the PR discussion instead of requiring a click into the GitHub Actions job summary.
  - **Current state:** The `diff` job in [`.github/workflows/ci.yaml`](./.github/workflows/ci.yaml) already runs `flate diff all -o github >> $GITHUB_STEP_SUMMARY` on non-Renovate PRs.
  - **Changes:**
    - Grant `pull-requests: write` to the `diff` job.
    - Pipe `flate diff all -o github` to both `$GITHUB_STEP_SUMMARY` (supports up to 1MB) and a truncated `diff.patch` (~60,000 chars max) to stay under GitHub's 65,536-character comment limit.
    - Use `marocchino/sticky-pull-request-comment@v3` (`header: flate-diff`, `path: diff.patch`) to upsert a single comment across PR updates.
    - *(Optional)* Re-enable the `diff` job for `renovate[bot]` PRs if rendered diffs on dependency bumps are useful.

______________________________________________________________________

## 2. FluxCD Lifecycle & Cold-Bootstrap Hygiene

- [ ] **Fix Cold-Bootstrap Dependency Inversion Between `system` `ExternalSecret`s and `backends/one-password`**:
  - **Benefit:** Eliminates noisy `CreateContainerConfigError` / missing-store reconciliation errors during a cold cluster bootstrap and keeps the Flux dependency graph acyclic if `wait: true` is ever enabled.
  - **Current state:** [`backends.yaml`](./backends.yaml) depends on [`system.yaml`](./system.yaml) (`dependsOn: [system]`), yet 4 directories in `system/` (`cluster-secrets`, `csi-driver-smb`, `kopiur`, `tailscale-operator`) create `ExternalSecret`s targeting `ClusterSecretStore/one-password`, which is deployed later in [`backends/one-password/`](./backends/one-password/kustomization.yaml).
  - **Approach:** Move `one-password` into `system/` (or into a dedicated `secrets` Flux `Kustomization` ordered between `operators` and `system`).

______________________________________________________________________

## 3. Stretch / Learning Projects

- [ ] **Custom `kube-rs` Operator for Per-App ClickHouse Users**:
  - **Benefit:** Replaces centralized `users.d` secret provisioning in [`backends/clickhouse/users.yaml`](./backends/clickhouse/users.yaml) with self-service per-namespace `ClickHouseUser` CRs while keeping admin credentials inside the `clickhouse` namespace. Currently only covers 2 app users (`grafana`, `vector`), so this is tracked as a Rust/Kubernetes operator learning exercise (and potential pattern for `RustFSBucket`).
  - **Plan:** See [`backends/clickhouse/PLAN.md`](./backends/clickhouse/PLAN.md).
