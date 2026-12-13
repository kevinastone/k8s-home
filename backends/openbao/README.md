# OpenBao (In-Cluster Ephemeral Secrets)

[OpenBao](https://openbao.org/) serves as the cluster's internal secrets store for **in-cluster ephemeral, auto-generated, and rotating credentials** (such as RustFS/S3 bucket and backup credentials managed by OpenTofu), replacing per-namespace `kubernetes`-provider `ClusterSecretStore`s.

External, human-managed credentials remain in **1Password** (`ClusterSecretStore/one-password`), and static bootstrap credentials remain in **SOPS / Age** (see [`AGENTS.md`](../../AGENTS.md#secrets-management-architecture)).

______________________________________________________________________

## Architecture

- **Deployment ([`helmrelease.yaml`](./helmrelease.yaml)):** Single-node `StatefulSet` (`replicas: 1`) using Raft integrated storage on `longhorn-retain` (backed up daily via `components/kopiur/rolling`), pre-wired with a `headless` service, `podAntiAffinity`, and `retry_join` stanzas so scaling to 3-node Raft HA later requires no `StatefulSet` recreation.
- **Static Auto-Unseal ([`config/config.hcl`](./config/config.hcl), `secrets/unseal-key.encrypted`):** Uses OpenBao's native `seal "static"` with a SOPS-encrypted 32-byte key mounted at `/openbao/unseal/current.key`.
- **Declarative Bootstrap (`initialize "bootstrap"`):** Runs once on an empty Raft volume to enable `auth/kubernetes` and create a single `openbao-admin` policy + role bound exclusively to `ServiceAccount/tf-runner` in the `openbao` namespace.
- **Continuous GitOps Configuration ([`terraform.yaml`](./terraform.yaml), [`tofu/`](./tofu/)):** Managed by `tofu-controller` (`Terraform/openbao-config`), authenticating via `openbao-admin` to declaratively reconcile the `internal/` KV v2 mount, ACL policies (`external-secrets`, `tf-runner`), and Kubernetes auth roles.
- **Network Isolation ([`network-policy.yaml`](./network-policy.yaml)):** Uses `components/netpol/isolate-ingress` + `components/netpol/allow-monitoring` + `openbao-allow-clients`, restricting port `8200` to `external-secrets`, `victoria-metrics`, and pods labeled `app.kubernetes.io/name: tf-runner` in any namespace.
- **Observability:** Scraped by `vmagent` via `ServiceMonitor` (relabeled to `job="openbao-internal"`) and visualized with Grafana dashboard `23725` ([`dashboards/grafana_dashboards.toml`](./dashboards/grafana_dashboards.toml)).

______________________________________________________________________

## `internal/` KV v2 Layout

| Path | Writer | Consumers |
|---|---|---|
| `internal/rustfs/root` | `PushSecret/rustfs-root-secret` (`rustfs`) | `tf-runner` in `rustfs-bucket` & `rustfs-backup` |
| `internal/clickhouse/provisioning` | `PushSecret/clickhouse-provisioning-user` (`clickhouse`) | `tf-runner` (`clickhouse-user`), `clickhouse-migrator` |
| `internal/s3/<bucket>` | `Terraform/rustfs-bucket` (30d rotation) | `ExternalSecret/s3-creds` via `ClusterSecretStore/openbao` |
| `internal/s3/rustfs-backup` | `Terraform/rustfs-backup` (30d rotation) | `ExternalSecret/rustfs-backup-creds` (`rustfs`) |
| `internal/homepage/<app>` | `PushSecret` (`media/{sonarr,radarr,sabnzbd}`) | `ExternalSecret/homepage-secrets` (`homepage`) |
| `internal/clickhouse/users/<user>` | `Terraform/clickhouse-user` (30d rotation) | Per-namespace `ExternalSecret`s (`grafana`, `vector`, `home-monitoring`) |

______________________________________________________________________

## Onboarding a New `tf-runner` Namespace

`role_tf_runner` binds `bound_service_account_names = ["tf-runner"]` across `bound_service_account_namespaces = ["*"]`, and `openbao-allow-clients` allows ingress on port `8200` from pods labeled `app.kubernetes.io/name: tf-runner` in any namespace.

1. Include `components/tf-runner` (or `components/rustfs-bucket`, which includes it) in the target namespace's `kustomization.yaml` so it creates the `tf-runner` ServiceAccount and pod labels.
1. If the new workflow writes to a new KV v2 prefix outside `internal/{s3,media,homepage}/*`, update `vault_policy.tf_runner` in [`tofu/main.tf`](./tofu/main.tf) — `tofu-controller` will automatically apply the change.

______________________________________________________________________

## Scaling to 3-Node Raft HA (Future)

Because `openbao-0` already runs Raft with `serviceName: headless` and `retry_join` configured for `openbao-{0,1,2}`:

1. Bump `replicas: 1` → `replicas: 3` in [`helmrelease.yaml`](./helmrelease.yaml) and add a `PodDisruptionBudget` (`minAvailable: 2`).
1. Replace Kopiur PVC snapshots with a `bao operator raft snapshot save` CronJob for Raft-consistent HA backups (and optionally switch `storageClass` to `openebs-rawfile-retain` via snapshot/restore).
