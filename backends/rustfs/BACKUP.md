# RustFS Off-Cluster Backup & Recovery Plan

This document specifies the architecture, GitOps implementation plan, and disaster recovery runbook for backing up in-cluster `rustfs` S3 buckets (`s3.k8s.kevinastone.com`) to the off-cluster NAS SMB share (`//storage.home.kevinastone.com/NAS/rustfs-backup`).

______________________________________________________________________

## 1. Context & Design Goals

### Why Back Up at the S3 Layer (Not PVC Snapshots)?

[`backends/rustfs/helmrelease.yaml`](./helmrelease.yaml) deploys `rustfs` as a 3-node distributed erasure-coded (`EC:1`) `StatefulSet` backed by `openebs-rawfile-retain` local NVMe volumes (`rustfs-0..2`).

- **No CSI volume snapshots on `openebs-rawfile`:** Unlike Longhorn volumes backed up by [`components/kopiur`](../../components/kopiur/README.md), `openebs-rawfile` provisions host-local raw image files without CSI `VolumeSnapshot` support.
- **Distributed erasure coding (`EC:1`):** Each S3 object is striped across all 3 pods as erasure-coded shards. Backing up individual `/data` PVCs independently cannot guarantee a cross-node consistent state and requires reconstructing the exact 3-drive erasure set topology on restore.
- **Direct S3-to-SMB streaming (`rclone sync rustfs: /backup`):** Pointing `rclone` at the root of the `rustfs:` S3 remote discovers every bucket via `ListBuckets` and streams reconstructed, checksum-verified objects in memory directly onto `/NAS/rustfs-backup/<bucket>/` over SMB3—with zero local disk staging and zero custom shell scripts.

### 3-2-1 Backup Posture

`rustfs` serves two distinct storage roles across the cluster, with **`clickhouse` carrying the highest data-loss risk**:

- **Primary Live Cold Storage (`clickhouse`):** [`initdb/telegraf.sql`](../clickhouse/initdb/telegraf.sql) and [`initdb/zigbee2mqtt.sql`](../clickhouse/initdb/zigbee2mqtt.sql) tier all partitions older than 3 days (`TTL toDateTime(timestamp) + INTERVAL 3 DAY TO VOLUME 'cold'`) onto `s3://clickhouse` with **no `DELETE` TTL**. For all historical home-monitoring and Zigbee sensor data (>3 days old), **`rustfs` is Copy 1 (live primary storage)**—without NAS replication, there is **zero** backup copy outside `rustfs`.
- **Secondary Backup Target (`postgres`, `dragonfly`, `kanidm`):** Live state already resides on worker node storage (**Copy 1**) and streams backup snapshots/WALs to `rustfs` (**Copy 2**); NAS replication provides the off-cluster **Copy 3**.

| Tier | `clickhouse` (>3d `s3_cold` data) | `postgres`, `dragonfly`, `kanidm` | Failure Domain Protected |
| :--- | :--- | :--- | :--- |
| **Worker Node PVCs** | Hot data (\<3d) + `s3_cold` pointer metadata on `data-clickhouse-0` (backed up via `kopiur` rolling 3d) | **Copy 1:** Live database / identity state (`openebs-rawfile`) | Single process / pod failure |
| **In-Cluster `rustfs` (`EC:1`)** | **Copy 1 (Primary):** Sole copy of all historical (>3d) MergeTree part blobs | **Copy 2:** Barman WAL + base backups, Dragonfly snapshots, `kaniop` backups | Single node loss |
| **Off-Cluster NAS (`/NAS/rustfs-backup`)** | **Copy 2 (First Backup):** Nightly `rclone` mirror over SMB3 (+ NAS filesystem snapshots) | **Copy 3:** Off-cluster replica over SMB3 (`csi-driver-smb`) | Multi-node K8s storage loss, `rustfs` quorum loss, cluster rebuild |
| *(Optional Off-Site Cloud)* | **Copy 3:** NAS cloud sync to B2 / R2 | Off-site DR copy | Site-wide disaster (fire, theft, hardware surge) |

### Automatic Bucket Discovery (Zero Duplicated Lists)

Bucket names are never hardcoded in `backends/rustfs/`. Every bucket in `rustfs` is provisioned via [`components/rustfs-bucket`](../../components/rustfs-bucket/tofu/main.tf), and `rclone sync rustfs: /backup` automatically enumerates and syncs all buckets returned by S3 `ListBuckets`:

| Bucket | Consumer | Workload Data | Write Pattern | Rationale |
| :--- | :--- | :--- | :--- | :--- |
| `clickhouse` | [`backends/clickhouse`](../clickhouse/config/config.yaml) | `s3_cold` primary storage for `metrics.telegraf` & `metrics.zigbee2mqtt` (>3d history, unbounded retention) | Continuous TTL tiering of immutable daily (`toYYYYMMDD`) MergeTree parts | **Highest priority:** `rustfs` is the **only** copy of historical ClickHouse data; `data-clickhouse-0` (`kopiur`) holds only \<3d hot parts and local `s3_cold` object pointers |
| `postgres` | [`backends/postgres`](../postgres/kustomization.yaml) | CloudNativePG Barman base backups & continuous WAL segments | Base backup `05:00` daily + continuous WAL | Off-cluster copy of relational database DR & PITR archives |
| `dragonfly` | [`backends/dragonfly`](../dragonfly/kustomization.yaml) | Dragonfly datastore RDB/snapshot exports | Periodic snapshot | Off-cluster copy of Redis/Dragonfly snapshots |
| `kanidm` | [`backends/kanidm`](../kanidm/backup.yaml) | `kaniop` identity database archives (`s3://kanidm/backups`) | `04:00` UTC daily | Off-cluster copy of OIDC/WebAuthn identity provider backups |

### ClickHouse `s3_cold` Split-Metadata Considerations

ClickHouse's `type: s3` disk ([`backends/clickhouse/config/config.yaml`](../clickhouse/config/config.yaml#L42-L59)) splits cold table parts across two locations:

1. **Object blobs in `s3://clickhouse/`:** Raw MergeTree column/index files stored under random 3-character prefixes (`<3-char>/<29-char-uuid>`), written once and never mutated in place.
1. **Metadata pointer files on `data-clickhouse-0` (`/data/disks/s3_cold/`):** Small local files mapping logical MergeTree table parts (`store/.../data.bin`) to their corresponding S3 object keys, backed up daily at `~02:00` PT to `/NAS/kopiur` via [`components/kopiur/rolling`](../../components/kopiur/rolling/kustomization.yaml) (`keepDaily: 3`).

Because `metrics.telegraf` and `metrics.zigbee2mqtt` partition by day (`toYYYYMMDD(timestamp)`), daily partitions finish compacting on the `hot` disk well before aging into `cold` at +3 days, making cold S3 objects practically immutable. Pairing `/NAS/rustfs-backup` with NAS-side ZFS/Btrfs snapshots provides immutable point-in-time history if an older `kopiur` snapshot ever references a merged cold part.

______________________________________________________________________

## 2. Target Architecture

```mermaid
flowchart LR
  subgraph K8s["Kubernetes Cluster"]
    RB["components/rustfs-bucket\n(Terraform per consumer)"] -->|"Provisions buckets"| RFS["rustfs StatefulSet\n(rustfs-main:9000)"]
    CH["ClickHouse\n(data-clickhouse-0)"] -.->|"kopiur @ 02:00 PT\n(/data + s3_cold pointers)"| KOP["/NAS/kopiur"]
    CH -->|"TTL +3d tiering"| RFS
    TF["Terraform CR\n(rustfs-backup)"] -->|"Wildcard read-only\nIAM user & policy"| RFS
    ES["ExternalSecret\n(rustfs-backup-creds)"] --> TF
    ES --> CJ["CronJob: rustfs-backup\n(rclone sync rustfs: /backup @ 06:00 PT)"]
    RFS -->|"S3 ListBuckets + GetObject\n(streamed in RAM)"| CJ
  end

  subgraph NAS["NAS (//storage.home.kevinastone.com/NAS)"]
    KOP
    BKP["/NAS/rustfs-backup/<bucket>/"]
  end

  CJ -->|"SMB3 (storage-nas)"| BKP
```

### Planned File Layout (`backends/rustfs/backup/`)

All backup resources live in a dedicated [`backends/rustfs/backup/`](./backup/) Kustomize subdirectory (matching [`system/fluxcd/webhook/`](../../system/fluxcd/webhook/kustomization.yaml)), keeping [`backends/rustfs/`](./) focused on the core S3 cluster:

| File | Purpose |
| :--- | :--- |
| `backends/rustfs/backup/kustomization.yaml` | Sub-kustomization bundling backup resources and `../../../components/tf-runner` |
| `backends/rustfs/backup/pvc.yaml` | `ReadWriteMany` PVC (`rustfs-backup`) bound to the shared `storage-nas` `StorageClass` (`//storage.home.kevinastone.com/NAS/rustfs-backup`) |
| `backends/rustfs/backup/backup-creds.yaml` | `ExternalSecret` generating `Secret/rustfs-backup-creds` (`AWS_ACCESS_KEY_ID: rustfs-backup` + random alphanumeric secret key) |
| `backends/rustfs/backup/terraform.yaml` | Flux `Terraform` CR applying `./backends/rustfs/backup/tofu` with `rustfs-root-secret` and `rustfs-backup-creds` |
| `backends/rustfs/backup/tofu/{providers.tf,variables.tf,main.tf}` | OpenTofu module creating wildcard read-only `rustfs_policy` (`arn:aws:s3:::*`) and `rustfs_user` |
| `backends/rustfs/backup/helmrelease.yaml` | `app-template` `HelmRelease` (`rustfs-backup`) running `rclone sync rustfs: /backup` |
| `backends/rustfs/kustomization.yaml` | Includes `- backup` under `resources:` (inheriting `namespace: rustfs`) |

______________________________________________________________________

## 3. Step-by-Step Implementation Plan

### Step 1: NAS SMB Storage (`backup/pvc.yaml`)

Reuse the shared [`storage-nas`](../../system/csi-driver-smb/storage-class.yaml) `StorageClass` (`subDir: "${pvc.metadata.name}"`, `onDelete: "retain"`):

- **Self-bootstrapping:** Naming the PVC `rustfs-backup` causes `smb.csi.k8s.io` to automatically create and mount `//storage.home.kevinastone.com/NAS/rustfs-backup`.
- **Non-destructive retention:** `onDelete: "retain"` ensures that deleting the PVC or tearing down the cluster removes only the Kubernetes `PersistentVolume` object while leaving `/NAS/rustfs-backup` intact on disk, ready to re-bind on a rebuilt cluster.
- **Stage ordering:** Because [`backends.yaml`](../../backends.yaml) declares `dependsOn: [system]`, `csi-driver-smb`, `storage-nas`, and `smb/storage-cifs-secret` are guaranteed to be reconciled first.

#### `backends/rustfs/backup/pvc.yaml`

```yaml
# yaml-language-server: $schema=https://k8s-schemas.home-operations.com/core/persistentvolumeclaim_v1.json
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: rustfs-backup
spec:
  accessModes:
  - ReadWriteMany
  storageClassName: storage-nas
  resources:
    requests:
      storage: 1Ti
```

______________________________________________________________________

### Step 2: Wildcard Read-Only S3 Credentials (`backup/backup-creds.yaml`, `backup/terraform.yaml`, `backup/tofu/`)

Do **not** mount `rustfs-root-secret` into the backup CronJob. Provisioning a dedicated read-only user (`rustfs-backup`) with wildcard read access across `arn:aws:s3:::*` discovers all buckets automatically without maintaining a bucket list, while ensuring the backup job can never overwrite or delete live objects inside `rustfs`.

#### `backends/rustfs/backup/backup-creds.yaml`

```yaml
# yaml-language-server: $schema=https://k8s-schemas.home-operations.com/external-secrets.io/externalsecret_v1.json
apiVersion: external-secrets.io/v1
kind: ExternalSecret
metadata:
  name: rustfs-backup-creds
spec:
  refreshPolicy: CreatedOnce
  target:
    name: rustfs-backup-creds
    creationPolicy: Owner
    template:
      engineVersion: v2
      data:
        AWS_ACCESS_KEY_ID: rustfs-backup
        AWS_SECRET_ACCESS_KEY: "{{ .password }}"
  dataFrom:
  - sourceRef:
      generatorRef:
        apiVersion: generators.external-secrets.io/v1alpha1
        kind: ClusterGenerator
        name: password-alphanumeric
```

#### `backends/rustfs/backup/terraform.yaml`

```yaml
# yaml-language-server: $schema=https://k8s-schemas.home-operations.com/infra.contrib.fluxcd.io/terraform_v1alpha2.json
apiVersion: infra.contrib.fluxcd.io/v1alpha2
kind: Terraform
metadata:
  name: rustfs-backup
spec:
  serviceAccountName: tf-runner
  interval: 10m
  approvePlan: auto
  path: ./backends/rustfs/backup/tofu
  sourceRef:
    kind: GitRepository
    name: fluxcd-sync
    namespace: flux-system
  varsFrom:
  - kind: Secret
    name: rustfs-root-secret
  - kind: Secret
    name: rustfs-backup-creds
```

#### `backends/rustfs/backup/tofu/providers.tf`

```hcl
terraform {
  required_version = ">= 1.10.0"
  required_providers {
    rustfs = {
      source  = "caberdo/rustfs"
      version = "~> 0.10"
    }
  }
}

provider "rustfs" {
  endpoint   = var.rustfs_server
  access_key = var.RUSTFS_ACCESS_KEY
  secret_key = var.RUSTFS_SECRET_KEY
}
```

#### `backends/rustfs/backup/tofu/variables.tf`

```hcl
variable "rustfs_server" {
  type        = string
  description = "RustFS server endpoint"
  default     = "rustfs-main.rustfs.svc.cluster.local:9000"
}

variable "RUSTFS_ACCESS_KEY" {
  type        = string
  description = "RustFS root access key"
  sensitive   = true
}

variable "RUSTFS_SECRET_KEY" {
  type        = string
  description = "RustFS root secret key"
  sensitive   = true
}

variable "AWS_ACCESS_KEY_ID" {
  type        = string
  description = "IAM access key for the backup reader"
}

variable "AWS_SECRET_ACCESS_KEY" {
  type        = string
  description = "IAM secret key for the backup reader"
  sensitive   = true
}
```

#### `backends/rustfs/backup/tofu/main.tf`

```hcl
resource "rustfs_policy" "backup_readonly" {
  name = "${var.AWS_ACCESS_KEY_ID}-readonly"
  statement = [
    {
      action = [
        "s3:ListAllMyBuckets",
        "s3:GetBucketLocation",
        "s3:ListBucket",
      ]
      effect   = "Allow"
      resource = ["arn:aws:s3:::*"]
    },
    {
      action = [
        "s3:GetObject",
        "s3:GetObjectVersion",
      ]
      effect   = "Allow"
      resource = ["arn:aws:s3:::*/*"]
    },
  ]
}

resource "rustfs_user" "backup" {
  access_key = var.AWS_ACCESS_KEY_ID
  secret_key = var.AWS_SECRET_ACCESS_KEY
  policy     = rustfs_policy.backup_readonly.name
  status     = "enabled"

  lifecycle {
    ignore_changes = [secret_key]
    replace_triggered_by = [
      terraform_data.secret_rotation,
      terraform_data.user_replacement,
    ]
  }
}

resource "terraform_data" "secret_rotation" {
  input = var.AWS_SECRET_ACCESS_KEY
}

resource "terraform_data" "user_replacement" {
  input = var.AWS_ACCESS_KEY_ID
}
```

______________________________________________________________________

### Step 3: One-Line `rclone` Backup CronJob (`backup/helmrelease.yaml`)

Deploy the backup job as its own `HelmRelease` (`backup/helmrelease.yaml`):

- **Direct `rclone` invocation (`rclone sync rustfs: /backup`):** Upstream `ghcr.io/rclone/rclone` sets `ENTRYPOINT ["rclone"]`, so passing `args: ["sync", "rustfs:", "/backup", ...]` syncs every bucket in `rustfs` to `/NAS/rustfs-backup/<bucket>/` in a single command—no shell wrapper, no `initContainer`, and no `emptyDir` scratch volumes.
- **Zero node disk usage:** `rclone` streams HTTP `GetObject` chunks in RAM (`16 MiB` buffer per transfer) straight into the SMB mount (`/backup`), writing any in-flight `.partial` files directly on the NAS share. Setting `RCLONE_CONFIG: "/dev/null"` and `limits.ephemeral-storage: 64Mi` enforces zero node disk staging at the kubelet level.
- **Schedule alignment (`0 6 * * *` `America/Los_Angeles`):** Runs after `kopiur` (`~02:00`), `kanidm` (`04:00` UTC), and `postgres` base backups (`05:00`) complete.
- **SMB & S3 flags:** `--modify-window=2s` avoids false re-uploads from SMB timestamp granularity without reading multi-GB files over LAN for checksums, `--fast-list` collapses thousands of ClickHouse `s3_cold` blobs and Barman WAL segments into paginated `ListObjectsV2` requests, and `--transfers=8 --checkers=16` parallelizes SMB metadata/file operations across ClickHouse's 3-character random object prefixes.

#### `backends/rustfs/backup/helmrelease.yaml`

```yaml
# yaml-language-server: $schema=https://raw.githubusercontent.com/bjw-s-labs/helm-charts/refs/heads/main/charts/other/app-template/schemas/helmrelease-helm-v2.schema.json
apiVersion: helm.toolkit.fluxcd.io/v2
kind: HelmRelease
metadata:
  name: rustfs-backup
spec:
  interval: 5m
  chartRef:
    kind: OCIRepository
    name: app-template
    namespace: flux-system
  values:
    controllers:
      main:
        type: cronjob
        cronjob:
          schedule: "0 6 * * *"
          timeZone: America/Los_Angeles
          concurrencyPolicy: Forbid
          successfulJobsHistory: 1
          failedJobsHistory: 3
          ttlSecondsAfterFinished: 86400
        containers:
          main:
            image:
              repository: ghcr.io/rclone/rclone
              tag: 1.76.0@sha256:7cbeec24a44f206067597c0368be4de90ae19a64d5113c7d1938bd737a81e466
            args:
            - sync
            - "rustfs:"
            - /backup
            - --fast-list
            - --modify-window=2s
            - --transfers=8
            - --checkers=16
            - --stats=30s
            - --stats-one-line
            - --log-level=INFO
            env:
              RCLONE_CONFIG: "/dev/null"
              RCLONE_CONFIG_RUSTFS_TYPE: "s3"
              RCLONE_CONFIG_RUSTFS_PROVIDER: "Other"
              RCLONE_CONFIG_RUSTFS_ENV_AUTH: "true"
              RCLONE_CONFIG_RUSTFS_ENDPOINT: "https://s3.k8s.kevinastone.com"
              RCLONE_CONFIG_RUSTFS_REGION: "us-east-1"
              RCLONE_CONFIG_RUSTFS_FORCE_PATH_STYLE: "true"
            envFrom:
            - secretRef:
                name: rustfs-backup-creds
            resources:
              requests:
                cpu: 100m
                memory: 128Mi
                ephemeral-storage: 10Mi
              limits:
                cpu: 1000m
                memory: 512Mi
                ephemeral-storage: 64Mi
            securityContext:
              allowPrivilegeEscalation: false
              readOnlyRootFilesystem: true
              capabilities:
                drop: ["ALL"]
    defaultPodOptions:
      automountServiceAccountToken: false
      securityContext:
        runAsNonRoot: true
        runAsUser: 1000
        runAsGroup: 1000
        fsGroup: 1000
        fsGroupChangePolicy: OnRootMismatch
    persistence:
      backup:
        existingClaim: rustfs-backup
        globalMounts:
        - path: /backup
```

*(Before committing `backup/helmrelease.yaml`, resolve the current `ghcr.io/rclone/rclone` tag digest via `nix develop --command crane digest ghcr.io/rclone/rclone:1.76.0` so it matches the repository's `tag@sha256:...` convention. Job failures are already covered cluster-wide by `victoria-metrics-k8s-stack`'s built-in `KubeJobFailed` / `KubeCronJobRunning` rules.)*

______________________________________________________________________

### Step 4: Kustomization Wiring (`backup/kustomization.yaml`, `kustomization.yaml`) & `TODO.md`

#### `backends/rustfs/backup/kustomization.yaml`

```yaml
# yaml-language-server: $schema=https://json.schemastore.org/kustomization
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
- backup-creds.yaml
- helmrelease.yaml
- pvc.yaml
- terraform.yaml
components:
- ../../../components/tf-runner
```

#### `backends/rustfs/kustomization.yaml`

Add `- backup` to `resources:` (the parent `namespace: rustfs` flows down to `backup/` automatically):

```yaml
# yaml-language-server: $schema=https://json.schemastore.org/kustomization
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
namespace: rustfs
resources:
- helmrelease.yaml
- gateway.yaml
- http-route.yaml
- oauth2-client.yaml
- rustfs-root-secret.yaml
- rustfs-kubernetes-store.yaml
- prometheus-rule.yaml
- backup
configMapGenerator:
- name: rustfs-dashboard
  options:
    labels:
      grafana_dashboard: "true"
  files:
  - dashboards/rustfs.json
components:
- ../../components/namespace
- ../../components/goldilocks
- ../../components/kustomizeconfig
```

Once verified, mark the **Off-Cluster / 3-2-1 Backup Strategy for `rustfs`** checklist item complete in [`TODO.md`](../../TODO.md).

______________________________________________________________________

## 4. Validation & Rollout Checklist

### Pre-Commit Local Validation

1. **Format all YAML, Markdown, Nix, and OpenTofu files:**
   ```bash
   nix fmt
   ```
1. **Run flake checks (includes `tflint` on `backends/rustfs/backup/tofu/*.tf`):**
   ```bash
   nix flake check -L
   ```
1. **Render Kustomize + Helm manifests locally:**
   ```bash
   nix develop --command kustomize build --enable-helm backends/rustfs
   ```

### Post-Sync Cluster Verification (Read-Only Inspection)

Once pushed and reconciled by Flux:

```bash
# 1. Verify ExternalSecret and OpenTofu user/policy provisioning
kubectl get externalsecret,secret -n rustfs | grep rustfs-backup
kubectl get terraform -n rustfs rustfs-backup

# 2. Verify SMB PVC bound cleanly to //storage.home.kevinastone.com/NAS/rustfs-backup
kubectl get pvc -n rustfs rustfs-backup

# 3. Verify CronJob creation and monitor scheduled/completed Jobs
kubectl get cronjob,job -n rustfs
kubectl logs -n rustfs -l app.kubernetes.io/name=rustfs-backup --tail=100
```

______________________________________________________________________

## 5. Disaster Recovery & Restore Runbook

> [!IMPORTANT]
> This cluster is strictly GitOps-managed. Do **not** run imperative mutation commands against live workloads during normal operations. In a break-glass disaster recovery event, either declare a one-shot recovery `Job` in Git or suspend Flux reconciliation on `backends` while executing recovery steps.

### Scenario 1: Single-Bucket or Prefix Restore

To copy a specific bucket or prefix back into `rustfs` without deleting newer live objects, run a one-shot `Job` in `rustfs` mounting `rustfs-backup` at `/backup` and authenticating with `rustfs-root-secret` (since `rustfs-backup-creds` is intentionally read-only) using **`rclone copy`** (never `rclone sync`):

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
   Run a one-shot restore `Job` in `rustfs` mounting `rustfs-backup` at `/backup` and authenticating with `rustfs-root-secret` (`RCLONE_CONFIG_RUSTFS_ACCESS_KEY_ID=$(RUSTFS_ACCESS_KEY)`, `RCLONE_CONFIG_RUSTFS_SECRET_ACCESS_KEY=$(RUSTFS_SECRET_KEY)`):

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

## 6. Future Extensions

- **NAS Snapshots & Off-Site Cloud Sync (Full 3-2-1):** Configure `storage.home.kevinastone.com` to take daily local snapshots (ZFS/Btrfs) of `/NAS/rustfs-backup` alongside `/NAS/kopiur` and replicate both shares to an encrypted Backblaze B2 or Cloudflare R2 bucket. Keeping `/NAS/kopiur` (`data-clickhouse-0` metadata) and `/NAS/rustfs-backup` (`s3://clickhouse` blobs) in the same snapshot/offsite window ensures ClickHouse cold-tier pointers and S3 blobs stay paired off-premises.
- **Self-Contained ClickHouse Native Backups *(Optional Hardening)*:** Because ClickHouse's `s3_cold` disk couples S3 random-UUID blobs with local `/data/disks/s3_cold/` pointer metadata (rolling 3 days in `kopiur`), an optional defense-in-depth improvement is running a periodic ClickHouse native `BACKUP DATABASE metrics` with incremental `base_backup` chaining so schemas, metadata, and column data can be restored via `RESTORE DATABASE metrics` even if `data-clickhouse-0` were lost independently.
