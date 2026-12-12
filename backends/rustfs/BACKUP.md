# RustFS Off-Cluster Backup & Recovery Runbook

This document covers the architecture, operational procedures, and disaster recovery runbook for backing up in-cluster `rustfs` S3 buckets (`https://s3.k8s.kevinastone.com`) to the off-cluster NAS SMB share (`//storage.home.kevinastone.com/NAS/rustfs-backup`).

______________________________________________________________________

## Architecture Overview

- **Storage (`system/csi-driver-smb/storage-class.yaml` & `backends/rustfs/backup/pvc.yaml`):** `PVC/rustfs-backup` (`ReadWriteMany`, `storageClassName: storage-nas`) dynamically provisions and mounts `//storage.home.kevinastone.com/NAS/rustfs-backup` with `onDelete: "retain"`, preserving NAS data across cluster teardowns and rebuilds.
- **Read-Only S3 Credentials (`backends/rustfs/backup/backup-creds.yaml`, `terraform.yaml`, `tofu/`):** OpenTofu reads `internal/rustfs/root` from OpenBao via `tf-runner` Kubernetes auth, provisions a dedicated `rustfs-backup` IAM user with wildcard read-only permissions (`s3:ListAllMyBuckets`, `s3:GetBucketLocation`, `s3:ListBucket`, `s3:GetObject`, `s3:GetObjectVersion` on `arn:aws:s3:::*` and `arn:aws:s3:::*/*`), rotates the secret key every 30 days (`time_rotating` + `random_password`), and writes the active credentials to OpenBao (`internal/s3/rustfs-backup`). `ExternalSecret/rustfs-backup-creds` syncs them from `ClusterSecretStore/openbao`.
- **Scheduled Replication (`backends/rustfs/backup/helmrelease.yaml`):** `CronJob/rustfs-backup` runs daily at `06:00` (`America/Los_Angeles`, after `kopiur`, `kanidm`, and `postgres` backups complete) using `ghcr.io/rclone/rclone` with `rclone sync rustfs: /backup`, streaming objects in memory directly from `https://s3.k8s.kevinastone.com` to SMB3 with zero local node disk staging (`RCLONE_CONFIG: /dev/null`, `ephemeral-storage` limit `64Mi`).
- **Alerting:** Job failures are covered cluster-wide by `victoria-metrics-k8s-stack`'s built-in `KubeJobFailed` and `KubeCronJobRunning` rules.

```mermaid
flowchart LR
  subgraph K8s["Kubernetes Cluster"]
    RB["components/rustfs-bucket\n(Terraform per consumer)"] -->|"Provisions buckets"| RFS["rustfs StatefulSet\n(s3.k8s.kevinastone.com)"]
    CH["ClickHouse\n(data-clickhouse-0)"] -.->|"kopiur @ 02:00 PT\n(/data + s3_cold pointers)"| KOP["/NAS/kopiur"]
    CH -->|"TTL +3d tiering"| RFS
    TF["Terraform CR\n(rustfs-backup)"] -->|"Wildcard read-only\nIAM user & policy"| RFS
    TF -->|"30d rotated creds\n(internal/s3/rustfs-backup)"| BAO["OpenBao\n(KV v2)"]
    BAO --> ES["ExternalSecret\n(rustfs-backup-creds)"]
    ES --> CJ["CronJob: rustfs-backup\n(rclone sync rustfs: /backup @ 06:00 PT)"]
    RFS -->|"S3 ListBuckets + GetObject\n(streamed in RAM)"| CJ
  end

  subgraph NAS["NAS (//storage.home.kevinastone.com/NAS)"]
    KOP
    BKP["/NAS/rustfs-backup/<bucket>/"]
  end

  CJ -->|"SMB3 (storage-nas)"| BKP
```

### Backup Posture & ClickHouse `s3_cold` Coupling

- **`clickhouse` (`s3_cold` — Highest Priority):** [`initdb/telegraf.sql`](../clickhouse/initdb/telegraf.sql) and [`initdb/zigbee2mqtt.sql`](../clickhouse/initdb/zigbee2mqtt.sql) tier all partitions older than 3 days onto `s3://clickhouse` with **no `DELETE` TTL**. For data older than 3 days, `rustfs` is **Copy 1 (live primary storage)** and `/NAS/rustfs-backup/clickhouse` is **Copy 2**. Local pointer files mapping MergeTree parts to S3 object keys live in `/data/disks/s3_cold/` on `data-clickhouse-0` (backed up daily to `/NAS/kopiur` via [`components/kopiur/rolling`](../../components/kopiur/rolling/kustomization.yaml)).
- **`postgres`, `dragonfly`, `kanidm`:** Live state resides on worker node disks (**Copy 1**), backups stream to `rustfs` (**Copy 2**), and `/NAS/rustfs-backup` provides the off-cluster **Copy 3**.

______________________________________________________________________

## Operations & Inspection

```bash
# Check ExternalSecret, OpenTofu user/policy, PVC, and CronJob status
kubectl get externalsecret,terraform,pvc,cronjob,job -n rustfs

# Trigger an ad-hoc test run and stream logs
kubectl create job -n rustfs --from=cronjob/rustfs-backup rustfs-backup-manual
kubectl logs -n rustfs job/rustfs-backup-manual -f
```

______________________________________________________________________

## Disaster Recovery & Restore Runbook

> [!IMPORTANT]
> This cluster is strictly GitOps-managed. Do **not** run imperative mutation commands against live workloads during normal operations. In a break-glass disaster recovery event, either declare a one-shot recovery `Job` in Git or suspend Flux reconciliation on `backends` while executing recovery steps.

### Scenario 1: Single-Bucket or Prefix Restore

To copy a specific bucket or prefix back into `rustfs` without deleting newer live objects, run a one-shot `Job` in `rustfs` mounting `PVC/rustfs-backup` at `/backup` and authenticating with `rustfs-root-secret` (since `rustfs-backup-creds` is intentionally read-only) using **`rclone copy`** (never `rclone sync`):

```sh
rclone copy "/backup/<bucket>/<prefix>" "rustfs:<bucket>/<prefix>" \
  --fast-list \
  --transfers=8 \
  --log-level=INFO
```

*(If recovering from an accidental deletion that already synced to `/NAS/rustfs-backup`, restore from the corresponding NAS ZFS/Btrfs snapshot on `storage.home.kevinastone.com`.)*

### Scenario 2: Full `rustfs` Cluster Loss & Rebuild

If all 3 `openebs-rawfile` drives backing `rustfs` are lost simultaneously:

1. **Suspend `HelmRelease/rustfs-backup` and `HelmRelease/clickhouse` immediately** (via GitOps or break-glass Flux suspend):

   - Suspending `rustfs-backup` ensures the 06:00 AM `rclone sync` cannot run against empty newly recreated buckets before `/backup` is restored.
   - Suspending `clickhouse` prevents ClickHouse from marking cold `metrics.telegraf` / `metrics.zigbee2mqtt` parts broken while `s3://clickhouse` is empty.

1. **Let GitOps rebuild empty `rustfs` infrastructure:**

   - Flux reconciles `StatefulSet/rustfs` (`rustfs-0..2`) and initializes a fresh 3-drive erasure set.
   - `tofu-controller` reconciles the `rustfs-bucket` `Terraform` CRs in `clickhouse`, `postgres`, `dragonfly-operator-system`, and `kanidm` (plus `rustfs-backup` in `rustfs`), automatically recreating the empty buckets and IAM users.

1. **Repopulate all `rustfs` buckets in one command:**
   Run a one-shot restore `Job` in `rustfs` mounting `PVC/rustfs-backup` at `/backup` and authenticating with `rustfs-root-secret` (`RCLONE_CONFIG_RUSTFS_ACCESS_KEY_ID=$(RUSTFS_ACCESS_KEY)`, `RCLONE_CONFIG_RUSTFS_SECRET_ACCESS_KEY=$(RUSTFS_SECRET_KEY)`):

   ```sh
   rclone copy /backup rustfs: \
     --fast-list \
     --transfers=8 \
     --checkers=16 \
     --stats=15s \
     --log-level=INFO
   ```

1. **Recover downstream stateful services & resume `rustfs-backup`:**

   - **ClickHouse:**
     - If `data-clickhouse-0` (Longhorn) survived intact: resume `HelmRelease/clickhouse` once `rustfs:clickhouse` finishes restoring.
     - If `data-clickhouse-0` was *also* lost: restore `data-clickhouse-0` from `ClusterRepository/nas-smb` following [`components/kopiur/README.md`](../../components/kopiur/README.md#scenario-2-in-place-restore-to-an-existing-pvc) *before* starting `StatefulSet/clickhouse`, so `/data/disks/s3_cold/` pointer files match the restored `s3://clickhouse` blobs.
   - **PostgreSQL (CloudNativePG):** Follow [`components/postgres/README.md`](../../components/postgres/README.md) (`spec.bootstrap.recovery` against `s3://postgres`).
   - **Kanidm:** Follow [`backends/kanidm/README.md`](../kanidm/README.md#restoring-from-a-backup-kanidmrestore) (`KanidmRestore` against `s3://kanidm`).
   - **Dragonfly:** Restore from the snapshot restored into `s3://dragonfly`.
   - **Resume `HelmRelease/rustfs-backup`** once all buckets are verified populated.

______________________________________________________________________

## Future Extensions

- **NAS Snapshots & Off-Site Cloud Sync (Full 3-2-1):** Configure `storage.home.kevinastone.com` to take daily local snapshots (ZFS/Btrfs) of `/NAS/rustfs-backup` alongside `/NAS/kopiur` and replicate both shares to an encrypted Backblaze B2 or Cloudflare R2 bucket.
- **Self-Contained ClickHouse Native Backups *(Optional Hardening)*:** Periodic ClickHouse native `BACKUP DATABASE metrics` with incremental `base_backup` chaining decouples ClickHouse recovery from `s3_cold`'s split `/data/disks/s3_cold/` metadata pointers.
