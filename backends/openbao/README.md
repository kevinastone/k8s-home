# OpenBao (In-Cluster Ephemeral Secrets)

[OpenBao](https://openbao.org/) serves as the cluster's internal secrets store for **in-cluster ephemeral, auto-generated, and rotating credentials** (such as RustFS/S3 bucket and backup credentials managed by OpenTofu), replacing per-namespace `kubernetes`-provider `ClusterSecretStore`s.

External, human-managed credentials remain in **1Password** (`ClusterSecretStore/one-password`), and static bootstrap credentials remain in **SOPS / Age** (see [`AGENTS.md`](../../AGENTS.md#secrets-management-architecture)).

______________________________________________________________________

## Architecture

- **Deployment ([`helmrelease.yaml`](./helmrelease.yaml)):** Single-node `StatefulSet` (`replicas: 1`) using Raft integrated storage on `longhorn-retain` (backed up daily via `components/kopiur/rolling`), pre-wired with a `headless` service, `podAntiAffinity`, and `retry_join` stanzas so scaling to 3-node Raft HA later requires no `StatefulSet` recreation.
- **Static Auto-Unseal ([`config/config.hcl`](./config/config.hcl), `secrets/unseal-key.encrypted`):** Uses OpenBao's native `seal "static"` with a SOPS-encrypted 32-byte key mounted at `/openbao/unseal/current.key`.
- **Declarative Bootstrap (`initialize "bootstrap"`):** Runs once on an empty Raft volume to mount `internal/` (KV v2), enable `auth/kubernetes`, and configure least-privilege ACL policies and roles for `external-secrets` (`1h` TTL) and `tf-runner` (`15m` TTL).
- **Network Isolation ([`network-policy.yaml`](./network-policy.yaml)):** Uses `components/netpol/isolate-ingress` + `components/netpol/allow-monitoring` + `openbao-allow-clients`, restricting port `8200` to `external-secrets`, `victoria-metrics`, and `tf-runner` pods in authorized namespaces.
- **Observability:** Scraped by `vmagent` via `ServiceMonitor` (relabeled to `job="openbao-internal"`) and visualized with Grafana dashboard `23725` ([`dashboards/grafana_dashboards.toml`](./dashboards/grafana_dashboards.toml)).

______________________________________________________________________

## `internal/` KV v2 Layout

| Path | Writer | Consumers |
|---|---|---|
| `internal/rustfs/root` | `PushSecret/rustfs-root-secret` (`rustfs`) | `tf-runner` in `rustfs-bucket` & `rustfs-backup` |
| `internal/s3/<bucket>` | `Terraform/rustfs-bucket` (30d rotation) | `ExternalSecret/s3-creds` via `ClusterSecretStore/openbao` |
| `internal/s3/rustfs-backup` | `Terraform/rustfs-backup` (30d rotation) | `ExternalSecret/rustfs-backup-creds` (`rustfs`) |
| `internal/homepage/<app>` | `PushSecret` (`media/{sonarr,radarr,sabnzbd}`) | `ExternalSecret/homepage-secrets` (`homepage`) |
| `internal/clickhouse/{grafana,vector}` | `PushSecret` (`clickhouse`) | `clickhouse-datasource`, `ClusterExternalSecret/clickhouse-vector-creds` |

______________________________________________________________________

## Onboarding a New `tf-runner` Namespace

To allow a new namespace's `tf-runner` ServiceAccount to authenticate to OpenBao:

1. Add the namespace to `bound_service_account_namespaces` in `role_tf_runner` in [`config/config.hcl`](./config/config.hcl) (and update `policy_tf_runner` if it needs a new path prefix).
   - *Note:* `initialize "bootstrap"` only runs on first boot; for an already-initialized cluster, also update the live role/policy via `bao write auth/kubernetes/role/tf-runner ...` or manage OpenBao config with OpenTofu.
1. Add the namespace to `openbao-allow-clients` in [`network-policy.yaml`](./network-policy.yaml).

______________________________________________________________________

## Scaling to 3-Node Raft HA (Future)

Because `openbao-0` already runs Raft with `serviceName: headless` and `retry_join` configured for `openbao-{0,1,2}`:

1. Bump `replicas: 1` → `replicas: 3` in [`helmrelease.yaml`](./helmrelease.yaml) and add a `PodDisruptionBudget` (`minAvailable: 2`).
1. Replace Kopiur PVC snapshots with a `bao operator raft snapshot save` CronJob for Raft-consistent HA backups (and optionally switch `storageClass` to `openebs-rawfile-retain` via snapshot/restore).
