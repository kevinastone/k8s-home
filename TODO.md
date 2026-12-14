# Homelab FluxCD Improvement Recommendations (`TODO.md`)

This document tracks architectural, operational, security, and automation improvements for the `k8s-home` GitOps repository, ordered roughly from high-impact bug/security quick wins to larger platform resilience projects.

______________________________________________________________________

## 1. Quick Wins & Active Bugs

- [x] **Fix Broken Prometheus Alert Expressions (`CNPGClusterDown`, `VectorDown`, `VectorDiscardedEvents`)**:

  - **Why it matters:** Single-cluster Postgres outages never page, `vector-aggregator` / `home-monitoring-vector` crashes go undetected, and intentional VRL `abort` drops trigger false-positive alerts.
  - **Current state:**
    - [`monitoring/postgres/prometheus-rule.yaml`](./monitoring/postgres/prometheus-rule.yaml) evaluates `sum by (cluster) (cnpg_collector_up) == 0`, but all CNPG clusters (`pocket-id`, `mqtt`, `peek`, `media`) inherit `metadata.name: postgres` from [`components/postgres/cluster.yaml`](./components/postgres/cluster.yaml) (`cluster="postgres"`), so the sum stays `> 0` unless every Postgres cluster across all namespaces dies simultaneously (or goes `absent` when pods stop scraping).
    - [`monitoring/vector/prometheus-rule.yaml`](./monitoring/vector/prometheus-rule.yaml) only checks `absent(up{job="vector"} == 1)` (missing `vector-aggregator` and `home-monitoring-vector`) and alerts on `rate(vector_component_discarded_events_total[5m]) > 0` without filtering `intentional="false"`, firing on deliberate `abort` statements in [`apps/home-monitoring/config/vector.yaml`](./apps/home-monitoring/config/vector.yaml).
  - **Changes:**
    - Group `CNPGClusterDown` and `CNPGReplicationLag` by `(namespace, cluster)` and include scrape down checks (`or max by (namespace, job) (up{job=~".*/postgres"}) == 0`).
    - Check `up` presence for `vector`, `vector-aggregator`, and `home-monitoring-vector`, and filter `vector_component_discarded_events_total{intentional="false"}`.

- [x] **Expose Flux `ArtifactGenerator` & `ExternalArtifact` Metrics to `kube-state-metrics`**:

  - **Why it matters:** Every top-level layer (`crds`, `operators`, `system`, `monitoring`, `backends`, `media`, `apps`) reconciles from `ExternalArtifact`s, yet failures in `ArtifactGenerator` or `ExternalArtifact` are completely invisible to alerting.
  - **Current state:** `FluxReconciliationFailure` in [`monitoring/fluxcd/prometheus-rule.yaml`](./monitoring/fluxcd/prometheus-rule.yaml) matches `customresource_group=~".*\\.(toolkit|extensions)\\.fluxcd\\.io"`, but `kube-state-metrics` in [`monitoring/victoria-metrics/helmrelease.yaml`](./monitoring/victoria-metrics/helmrelease.yaml) omits `source.extensions.fluxcd.io` (`artifactgenerators`, `externalartifacts`) from both `rbac.extraRules` and `customResourceState.config.spec.resources` (while watching unused `Bucket` and `ImageUpdateAutomation` CRDs).
  - **Changes:**
    - Add `source.extensions.fluxcd.io` (`artifactgenerators`, `externalartifacts`) and `fluxcd.controlplane.io` (`fluxinstances`) to `kube-state-metrics` RBAC and `customResourceState` in [`monitoring/victoria-metrics/helmrelease.yaml`](./monitoring/victoria-metrics/helmrelease.yaml).

- [x] **Fix `external-dns` Domain Filter Ignoring `fluxcd.kevinastone.com`**:

  - **Why it matters:** The Cloudflare Tunnel webhook CNAME is never reconciled by `external-dns`.
  - **Current state:** [`backends/external-dns/helmrelease.yaml`](./backends/external-dns/helmrelease.yaml) sets `domainFilters: [k8s.kevinastone.com]` with `sources: [service]`, while the only `external-dns.alpha.kubernetes.io/hostname` annotation in the repository is `fluxcd.kevinastone.com` in [`system/cloudflared/helmrelease.yaml`](./system/cloudflared/helmrelease.yaml).
  - **Changes:**
    - Add `fluxcd.kevinastone.com` to `domainFilters` and add `extraArgs.annotation-filter: "external-dns.alpha.kubernetes.io/hostname"` in [`backends/external-dns/helmrelease.yaml`](./backends/external-dns/helmrelease.yaml) so `external-dns` reconciles `fluxcd.kevinastone.com` without broadening scope to all of `kevinastone.com` or publishing unannotated internal RFC1918 Services.

- [x] **Fix `media/transcoder` Error-Swallowing, Extension-Renaming & GPU-Locking Bugs**:

  - **Why it matters:** Partial SMB copies or unreadable files are moved out of `Transcode/` into `Output/` without retrying; skipped `.avi`/`.mov`/`.wmv`/`.m2ts` files have their filenames renamed to `.mp4` without remuxing; and CPU software transcodes lock physical VAAPI GPU slots and unscheduled node root-disk `/tmp` space.
  - **Current state:**
    - [`media/transcoder/scripts/probe-file.sh`](./media/transcoder/scripts/probe-file.sh) writes empty fallback JSON and exits `0` when the input file is missing or `ffprobe` fails; OPA sets `should_transcode = false`, causing `move-file` in [`media/transcoder/workflow-template.yaml`](./media/transcoder/workflow-template.yaml) to move the broken file instead of triggering Argo's `retryStrategy`.
    - [`media/transcoder/policy/file/path.rego`](./media/transcoder/policy/file/path.rego) unconditionally rewrites non-`.mp4`/`.mkv` extensions to `.mp4` even when `should_transcode == false`.
    - [`media/transcoder/workflow-template.yaml`](./media/transcoder/workflow-template.yaml) defaults `encoder` to `"software"` while requesting `limits: { device/vaapi: 1 }` and mounts an unbounded `emptyDir` at `/tmp` without `sizeLimit` or `ephemeral-storage` requests/limits.
    - [`media/transcoder/policy/audio/main.rego`](./media/transcoder/policy/audio/main.rego) omits `lower(...)` on `codec_name`, and [`media/transcoder/scripts/transcode.sh`](./media/transcoder/scripts/transcode.sh) runs `ffmpeg` without `-map`, dropping secondary audio tracks and subtitles.
  - **Changes:**
    - Exit non-zero in `probe-file.sh` on missing file or `ffprobe` failure, and block `move-file` when `count(data.policy.error) > 0`.
    - Preserve the original extension in `move-file` when `should_transcode == false`.
    - Decouple `device/vaapi: 1` from software encoding (or default `encoder` to `"hardware"`), add `emptyDir.sizeLimit` + `ephemeral-storage` requests/limits, normalize audio codec casing with `lower(...)`, and evaluate explicit stream `-map` flags in `transcode.sh`.

- [x] **Fix `qBittorrent` `orphan-cleanup` `postStart` Race & Harden Gluetun VPN Sidecar**:

  - **Why it matters:** Kubernetes executes `lifecycle.postStart` hooks asynchronously in parallel with container `command`, racing `qbit_manage.py` against config file copy; meanwhile, `qbittorrent` starts before WireGuard `tun0` is ready and never restarts a wedged Gluetun tunnel.
  - **Current state:** [`media/qbittorrent/helmrelease.yaml`](./media/qbittorrent/helmrelease.yaml) copies `/config-src/qbit-manage.yaml` via `postStart` in the `orphan-cleanup` CronJob, omits `probes` and `resources` on the `vpn` (`gluetun`) sidecar, shadows `FIREWALL_VPN_INPUT_PORTS` from `vpn-secret` with a hardcoded `"55920"`, and allows outbound non-VPN traffic to all RFC1918 (`10.0.0.0/8,172.16.0.0/12,192.168.0.0/16`) while `Session\LSDEnabled=true` in [`media/qbittorrent/resources/qBittorrent.conf`](./media/qbittorrent/resources/qBittorrent.conf).
  - **Changes:**
    - Pass `--config-file /config-src/qbit-manage.yaml` (or use an `initContainer`) instead of `postStart`.
    - Add `startup`, `liveness`, and `readiness` HTTP probes against Gluetun's health server (`127.0.0.1:9999`), add CPU/memory requests/limits, deduplicate `FIREWALL_VPN_INPUT_PORTS`, disable `LSDEnabled`, and narrow `FIREWALL_OUTBOUND_SUBNETS`.

- [x] **Fix Homepage → Longhorn NetworkPolicy Block & Reusable Component Patch Pitfalls**:

  - **Why it matters:** Homepage's Longhorn widget is blocked by ingress isolation, `components/kopiur` clobbers any pre-existing namespace annotations, and an unpatched `components/postgres` inclusion would corrupt S3 backups.
  - **Current state:**
    - [`system/longhorn/kustomization.yaml`](./system/longhorn/kustomization.yaml) includes `netpol/isolate-ingress` without `netpol/allow-homepage`, blocking [`apps/homepage/resources/widgets.yaml`](./apps/homepage/resources/widgets.yaml) from polling `http://longhorn-frontend.longhorn-system.svc`.
    - [`components/kopiur/_base/kustomization.yaml`](./components/kopiur/_base/kustomization.yaml) uses RFC 6902 `op: add` on `/metadata/annotations`, which replaces the entire `annotations` map if any annotation already exists.
    - [`components/postgres/objectstore.yaml`](./components/postgres/objectstore.yaml) defaults `destinationPath` to a valid path (`s3://postgres`) with `serverName: postgres-v19`, and [`media/postgres/kustomization.yaml`](./media/postgres/kustomization.yaml) omits staggering `ScheduledBackup` (`0 0 5 * * *`).
  - **Changes:**
    - Add `../../components/netpol/allow-homepage` to [`system/longhorn/kustomization.yaml`](./system/longhorn/kustomization.yaml) (and `allow-monitoring` to [`apps/peek/kustomization.yaml`](./apps/peek/kustomization.yaml)).
    - Convert `components/kopiur/_base/kustomization.yaml` to a strategic merge patch on `Namespace` metadata.
    - Set `destinationPath: s3://postgres/CHANGE_ME` in [`components/postgres/objectstore.yaml`](./components/postgres/objectstore.yaml) (matching [`components/rustfs-bucket/terraform.yaml`](./components/rustfs-bucket/terraform.yaml)) and stagger `media/postgres` backup timing.

- [x] **Fix CUE Dashboard Stat Tile Threshold Coloring & `#LayoutRows` Width Sentinel Bugs**:

  - **Why it matters:** Alert count tiles on the Alerts Overview dashboard render permanently red/orange even when `0` alerts are firing, and `#LayoutRows` silently overwrites explicit `w: 12` / `h: 9` panel dimensions.
  - **Current state:**
    - `#AlertCountTile` in [`monitoring/victoria-metrics/dashboards/alerts-overview.cue`](./monitoring/victoria-metrics/dashboards/alerts-overview.cue) sets `color: { mode: "fixed", fixedColor: T.color }`, overriding its `green` → `T.color` thresholds.
    - `#LayoutRows` in [`cue/grafana/layout.cue`](./cue/grafana/layout.cue) tests `p.gridPos.w != 12` and `p.gridPos.h != 9` against upstream defaults (causing `powerHealthSection` in [`monitoring/network-ups-tools/dashboards/network-ups-tools.cue`](./monitoring/network-ups-tools/dashboards/network-ups-tools.cue) to sum to `22` instead of `24` columns) and lacks a `<= 24` row-width assertion.
  - **Changes:**
    - Switch `#AlertCountTile` to `color: mode: "thresholds"`.
    - Add `_h?: int` alongside `_w?: int` and a row-width bounds assertion in [`cue/grafana/layout.cue`](./cue/grafana/layout.cue), fix `batteryVoltsTimeseries` width in `network-ups-tools.cue`, and recompile dashboards with `build-dashboards`.

- [ ] **Reconcile Stale Documentation (`Kanidm` → `Pocket ID`, `Home Assistant`, CNPG & Vector)**:

  - **Why it matters:** Multiple READMEs and runbooks reference decommissioned operators and broken links, misleading operators and AI agents during troubleshooting or disaster recovery.
  - **Current state:**
    - [`README.md`](./README.md) still documents `Kanidm + kaniop`, `Home Assistant`, and `crds/` containing `cert-manager` and `envoy-gateway`.
    - [`apps/peek/README.md`](./apps/peek/README.md) documents a 3-node CNPG cluster and `KanidmOAuth2Client` / `backends/kanidm/http-route.yaml` instead of 2-node CNPG and `PocketIDOIDCClient` + Lua `EnvoyExtensionPolicy`.
    - [`backends/rustfs/BACKUP.md`](./backends/rustfs/BACKUP.md) links to non-existent `../kanidm/README.md` and `s3://kanidm` instead of `s3://postgres/pocket-id`.
    - [`apps/home-monitoring/README.md`](./apps/home-monitoring/README.md) describes pushing InfluxDB line protocol to VictoriaMetrics and links to deleted `../home-assistant/resources/ui-lovelace.yaml` instead of Vector → ClickHouse.
    - [`components/kopiur/README.md`](./components/kopiur/README.md), [`media/transcoder/README.md`](./media/transcoder/README.md), and [`AGENTS.md`](./AGENTS.md) contain stale paths (`crds/kopiur/`, `monitoring/victoria-metrics` Kopiur example, `50 MB` vs `500 MB` threshold, Home Assistant SOPS example).
  - **Changes:**
    - Update all seven Markdown files to reflect Pocket ID, ClickHouse/Vector pipelines, `operators/` layout, and current thresholds.

______________________________________________________________________

## 2. Security & Access Control Hardening

- [ ] **Eliminate Plaintext `root`/`root` NUT Admin Credentials on LAN LoadBalancer**:

  - **Why it matters:** Any pod in the cluster or host on the LAN can connect to `192.168.122.93:3493` (`ups.k8s.kevinastone.com`) with `root`/`root` and execute `instcmds = ALL` (including `load.off`, cutting power to the entire rack).
  - **Current state:** [`monitoring/network-ups-tools/resources/upsd.users`](./monitoring/network-ups-tools/resources/upsd.users) commits plaintext `password = root`, `actions = SET`, and `instcmds = ALL`, exposed via LoadBalancer in [`monitoring/network-ups-tools/helmrelease.yaml`](./monitoring/network-ups-tools/helmrelease.yaml) alongside exporter port `9199`, with no `NetworkPolicy`.
  - **Changes:**
    - Move `upsd.users` to a SOPS-encrypted secret (or 1Password `ExternalSecret`) with a read-only `upsmon slave` user, drop `actions = SET` / `instcmds = ALL` unless required, split metrics port `9199` onto an internal `ClusterIP` service, and add `isolate-ingress` + `allow-monitoring` + a `peanut` ingress policy.

- [ ] **Lock Down Unisolated In-Cluster Backends, `argo-workflows-server` & OTLP Gateway**:

  - **Why it matters:** Unprotected services allow any compromised pod (or Tailscale peer) to spawn arbitrary Argo Workflow pods, query 1Password Connect, publish/subscribe anonymously to Zigbee MQTT topics, or inject rows into ClickHouse.
  - **Current state:**
    - [`operators/argo/helmrelease.yaml`](./operators/argo/helmrelease.yaml) runs `argo-workflows-server` with `authModes: [server]` (no client auth) and zero `NetworkPolicy` (note `operators/argo/kustomization.yaml` also overrides `namespace: argo-events` to `argo`).
    - [`backends/one-password/`](./backends/one-password/kustomization.yaml) (`:8438`), [`backends/mqtt/pgmqtt/helmrelease.yaml`](./backends/mqtt/pgmqtt/helmrelease.yaml) (`allowAnonymous: true` on `:1883`), [`backends/clickhouse/`](./backends/clickhouse/kustomization.yaml) (`:8123`, `:9000`, `:3488`), [`backends/rustfs/`](./backends/rustfs/kustomization.yaml) (`:9000`, `:9001`), and [`monitoring/victoria-metrics/`](./monitoring/victoria-metrics/kustomization.yaml) have no namespace `isolate-ingress` `NetworkPolicy`.
    - [`monitoring/vector/gateway.yaml`](./monitoring/vector/gateway.yaml) exposes `otlp.k8s.kevinastone.com` (`:4317`, `:4318`, `:443`) with no authentication or rate limit.
  - **Changes:**
    - Copy `@repo/components/netpol/**` in [`operators/artifact.yaml`](./operators/artifact.yaml), isolate `argo`, and switch `argo-workflows-server` `authModes` to `[sso]` or `[client]`.
    - Add `isolate-ingress` + scoped consumer `NetworkPolicy` rules to `one-password` (only `external-secrets`), `mqtt` (enable auth + allow only `zigbee2mqtt` / `home-monitoring`), `clickhouse`, `rustfs`, and `victoria-metrics` (and tighten `allow-monitoring` to `vmagent` pod labels).
    - Attach an Envoy `SecurityPolicy` (bearer token / IP allowlist) and `BackendTrafficPolicy` rate limit to `vector-gateway`.

- [ ] **Scope OpenBao `tf-runner` Roles by Domain & Tighten Secret RBAC**:

  - **Why it matters:** A `tf-runner` ServiceAccount in `media` or `home-monitoring` currently has OpenBao permissions to read `internal/data/rustfs/root` (root S3 admin keys for all database backups) and `internal/data/clickhouse/provisioning`, plus wildcard Kubernetes RBAC over every `Secret` in its namespace (including `openbao-unseal-key` in `openbao`).
  - **Current state:** [`backends/openbao/tofu/main.tf`](./backends/openbao/tofu/main.tf) binds a single `tf-runner` policy to `bound_service_account_namespaces = ["*"]`, and [`components/tf-runner/rbac.yaml`](./components/tf-runner/rbac.yaml) grants `verbs: ["*"]` on all `resources: ["secrets"]`.
  - **Changes:**
    - Split OpenBao Kubernetes auth roles and policies into domain-scoped roles (`tf-runner-s3` bound to `["clickhouse", "postgres", "rustfs"]`, `tf-runner-clickhouse` bound to `["grafana", "vector", "home-monitoring"]`, and `tf-runner-media` bound to `["media"]`).
    - Scope `get`/`update`/`patch`/`delete` in [`components/tf-runner/rbac.yaml`](./components/tf-runner/rbac.yaml) via `resourceNames` to `tfstate-default-*` secrets where feasible (or move `media` `Terraform` runners out of the shared workload namespace).

- [ ] **Tighten Envoy Gateway OIDC Cookie Scope, Wildcard CORS, Session Lifetimes & Public Routes**:

  - **Why it matters:** Plaintext 1-year `IdToken-pid`/`BearerToken-pid`/`RefreshToken-pid` cookies scoped to `cookieDomain: k8s.kevinastone.com` are sent to unauthenticated `public-gateway` apps (including the `httpbox` request-echo service), and wildcard credentialed CORS lets XSS on any `*.k8s.kevinastone.com` app make authenticated cross-origin requests to admin UIs (`longhorn`, `argo`, `clickhouse-ui`).
  - **Current state:**
    - [`backends/envoy-gateway/security-policy.yaml`](./backends/envoy-gateway/security-policy.yaml) sets `cookieDomain: k8s.kevinastone.com`, `disableTokenEncryption: true`, `defaultRefreshTokenTTL: 8760h` (1 year, matching [`backends/pocket-id/instance.yaml`](./backends/pocket-id/instance.yaml)), and `cors.allowOrigins: ["https://*.k8s.kevinastone.com"]` with `allowCredentials: true`.
    - [`apps/ws4kp/http-route.yaml`](./apps/ws4kp/http-route.yaml) (containing SOPS-encrypted home coordinates) and [`apps/httpbox/http-route.yaml`](./apps/httpbox/http-route.yaml) sit on unauthenticated `public-gateway`.
    - [`apps/dao-2048/helmrelease.yaml`](./apps/dao-2048/helmrelease.yaml) pulls its Helm chart over unencrypted `http://daocloud.github.io/dao-2048/`.
  - **Changes:**
    - Move `ws4kp` and `httpbox` onto `auth-gateway` (`components/auth/any`), isolate OIDC cookie scope (or host untrusted public apps outside the OIDC cookie domain), remove global wildcard credentialed CORS from `auth-gateway-policy`, reduce 1-year token TTLs to `720h` (30d), add Envoy `BackendTrafficPolicy` rate limits / `ClientTrafficPolicy` TLS floors, and switch `dao-2048` to `https://` in `repos/helm/`.

- [ ] **Remove `10.96.0.0/12` ClusterIP Advertisement from Tailscale & Harden eBGP Peering**:

  - **Why it matters:** Advertising the `10.96.0.0/12` Service CIDR with `TS_USERSPACE: "true"` SNATs tailnet clients into the cluster network so they can hit internal `ClusterIP`s directly (bypassing Envoy Gateway OIDC); meanwhile, unauthenticated dynamic eBGP listen ranges without prefix filtering allow any host on `192.168.120.0/24` to inject routes into the upstream router.
  - **Current state:** [`backends/tailscale/connector.yaml`](./backends/tailscale/connector.yaml) advertises `10.96.0.0/12` and `192.168.0.0/16` with `TS_USERSPACE: "true"` in [`backends/tailscale/proxyclass.yaml`](./backends/tailscale/proxyclass.yaml); [`system/cilium/bgp/bgp.conf`](./system/cilium/bgp/bgp.conf) sets `no bgp ebgp-requires-policy` and `bgp listen range 192.168.120.0/24` without MD5 auth, prefix lists, or BFD (and [`system/cilium/bgp/bgp-advertisement.yaml`](./system/cilium/bgp/bgp-advertisement.yaml) uses a dummy `somekey` selector).
  - **Changes:**
    - Remove `10.96.0.0/12` from `connector.yaml` so tailnet traffic uses LoadBalancer VIPs + Envoy OIDC, and evaluate kernel TUN mode vs userspace mode.
    - Add `remote-as 65020`, inbound VIP prefix-lists (`192.168.122.0/24`, `192.168.123.0/24`), TCP-MD5 `authSecretRef`, and BFD to Cilium/FRR BGP, and clean up `bgp-advertisement.yaml`.

- [ ] **Isolate Shared SMB Storage Paths & Restrict Kopiur `ClusterRepository` Access**:

  - **Why it matters:** Every Kopiur-enabled namespace mounts `/NAS/kopiur` read-write with `0777` permissions and `KOPIA_PASSWORD` projection, and any namespace creating a `storage-nas` PVC named `rustfs-backup` mounts the unencrypted S3 backup archive on the NAS.
  - **Current state:** [`system/csi-driver-smb/storage-class.yaml`](./system/csi-driver-smb/storage-class.yaml) uses `subDir: "${pvc.metadata.name}"` (omitting `${pvc.metadata.namespace}`) with `0777` modes, and [`system/kopiur/cluster-repository.yaml`](./system/kopiur/cluster-repository.yaml) sets `allowedNamespaces.all: true`.
  - **Changes:**
    - Restrict `ClusterRepository/nas-smb` `allowedNamespaces` via a namespace label selector patched by `components/kopiur`.
    - Add `${pvc.metadata.namespace}/${pvc.metadata.name}` and `0770`/`0660` permissions to a general-purpose SMB `StorageClass` (or bind `rustfs-backup` to a static PV).

- [ ] **Harden `cloudflared`, Enforce Egress Policies & Roll Out Pod Security Standards**:

  - **Why it matters:** `cloudflared` and headless-browser scrapers (`changedetection` `trawl`, `peek` `chromium`/`trawl`) are high-exposure internet-facing/fetching workloads with unrestricted egress to LAN hosts (`192.168.0.0/16`) and cluster internals.
  - **Current state:**
    - [`system/cloudflared/helmrelease.yaml`](./system/cloudflared/helmrelease.yaml) runs `--loglevel debug` (logging Flux `/hook/<token>` paths into VictoriaLogs) with no `securityContext`, `automountServiceAccountToken: false`, `resources`, or egress `NetworkPolicy`.
    - [`monitoring/grafana/helmrelease.yaml`](./monitoring/grafana/helmrelease.yaml) sets `panels.disable_sanitize_html: true` (XSS risk) and `reloader.stakater.com/auto: "true"` with SQLite on `emptyDir` (wiping `365d` login sessions on every dashboard ConfigMap update even though the sidecar hot-reloads).
    - Zero namespaces enforce `pod-security.kubernetes.io/*`, and several `app-template` releases omit `seccompProfile: { type: RuntimeDefault }`.
  - **Changes:**
    - Switch `cloudflared` to `--loglevel info`, harden its `securityContext` + `resources`, and add an `Egress` `NetworkPolicy` permitting only `kube-dns:53`, `webhook-receiver.flux-system:80`, and non-RFC1918 internet egress.
    - Add an RFC1918-denying `Egress` `NetworkPolicy` component for `changedetection` and `peek`.
    - Set `disable_sanitize_html: false` and remove `reloader.stakater.com/auto` on Grafana.
    - Add `seccompProfile: { type: RuntimeDefault }` and enforce `pod-security.kubernetes.io/enforce: restricted` on non-privileged namespaces.

______________________________________________________________________

## 3. CI/CD, Renovate & Nix Tooling

- [ ] **Rendered Manifest Diff as Pull Request Comment**:

  - **Benefit:** Surfaces rendered Flux/Helm manifest diffs inline in the PR discussion instead of requiring a click into the GitHub Actions job summary.
  - **Current state:** The `diff` job in [`.github/workflows/ci.yaml`](./.github/workflows/ci.yaml) already runs `flate diff all -o github >> $GITHUB_STEP_SUMMARY` on non-Renovate PRs.
  - **Changes:**
    - Grant `pull-requests: write` to the `diff` job.
    - Pipe `flate diff all -o github` to both `$GITHUB_STEP_SUMMARY` (supports up to 1MB) and a truncated `diff.patch` (~60,000 chars max) to stay under GitHub's 65,536-character comment limit.
    - Use `marocchino/sticky-pull-request-comment@v3` (`header: flate-diff`, `path: diff.patch`) to upsert a single comment across PR updates.
    - *(Optional)* Re-enable the `diff` job for `renovate[bot]` PRs if rendered diffs on dependency bumps are useful.

- [ ] **Run `nix flake check` on Renovate PRs & Tighten `fix-format` / `oci-images` Workflows**:

  - **Why it matters:** Renovate automerges minor/digest and `flake.lock` updates without running `nix flake check` (skipping Vector config validation, CUE schema checks, OPA/Regal tests, `tflint`, and formatting), while `oci-images.yaml` boots Nix runners on every unrelated push to `main`.
  - **Current state:**
    - `jobs.check` in [`.github/workflows/ci.yaml`](./.github/workflows/ci.yaml) skips `renovate[bot]`, and `fix-format` runs on any `check` failure (not just formatting), lacks a same-repo fork guard, and pushes with `GITHUB_TOKEN` (which does not re-trigger CI status checks).
    - [`.github/workflows/oci-images.yaml`](./.github/workflows/oci-images.yaml) runs on every push to `main` without `paths` filters.
    - [`nix/treefmt.nix`](./nix/treefmt.nix) excludes `"**/secrets/*.encrypted"`, missing [`system/cloudflared/secrets/credentials.encrypted.json`](./system/cloudflared/secrets/credentials.encrypted.json) (ends in `.json`).
  - **Changes:**
    - Enable `jobs.check` on Renovate PRs (at least when `*.nix`, `flake.lock`, `*.tf`, `*.cue`, or Vector/OPA files change).
    - Guard `fix-format` with `github.event.pull_request.head.repo.full_name == github.repository` and only commit when `nix fmt` produces a diff.
    - Add `paths` filters (`flake.nix`, `flake.lock`, `nix/oci.nix`, `media/transcoder/**`) to `oci-images.yaml`.
    - Broaden `nix/treefmt.nix` exclude to `"**/secrets/*.encrypted*"`.

- [ ] **Close Renovate Tracking Gaps (`kubectl-kopiur`, Nix Images, Action Digests) & Prune Dead Rules**:

  - **Why it matters:** Unmonitored versions drift silently (`kubectl-kopiur` is on `0.11.2` while the cluster operator is on `0.11.6`), GitHub Actions use mutable tags, and dead rules add maintenance noise.
  - **Current state:**
    - [`.github/renovate.jsonc`](./.github/renovate.jsonc) misses [`system/kopiur/nix/sources.json`](./system/kopiur/nix/sources.json) (`0.11.2`) and `nicolaka/netshoot:v0.14` in [`nix/sofka/debug.nix`](./nix/sofka/debug.nix), and only pins digests on `docker` datasources (leaving GitHub Actions on floating `@v7`/`@v32` tags).
    - `.github/renovate.jsonc` retains obsolete rules for `kanidm.yaml`, `ghcr.io/home-assistant/home-assistant`, and unused GitHub release asset URLs in `kustomization.yaml`.
  - **Changes:**
    - Add regex `customManagers` for `system/kopiur/nix/sources.json` and `# renovate:` comments in `.nix` files, and extend `"helpers:pinGitHubActionDigests"`.
    - Remove obsolete `kanidm`, `home-assistant`, and unused CRD asset rules, then validate with `nix flake check -L`.

- [ ] **Strengthen Nix Flake Checks (`tflint` Ruleset, `bootstrap.nu` Check, CUE Cache Scope)**:

  - **Why it matters:** `tflint` runs with no preset rules enabled, Nushell bumps in `nixpkgs-unstable` can silently break `bootstrap/bootstrap.nu`, and editing any `.json` file in the repo forces a full CUE dashboard rebuild.
  - **Current state:** [`nix/tofu.nix`](./nix/tofu.nix) copies only `.tf` files with no `.tflint.hcl`; [`bootstrap/default.nix`](./bootstrap/default.nix) has no `nu-check` derivation (and [`bootstrap/bootstrap.nu`](./bootstrap/bootstrap.nu) `--dry-run` still requires live `kubectl cluster-info` and `op read`, while duplicating `writeNuBin` from [`monitoring/grafana/default.nix`](./monitoring/grafana/default.nix)); `dashboardsSrc` in `monitoring/grafana/default.nix` includes every `.json` file repo-wide.
  - **Changes:**
    - Add a `.tflint.hcl` with `preset = "recommended"` (offline built-in rules) and include it in `nix/tofu.nix`.
    - Add a `nu-check` flake check for `bootstrap.nu`, make `--dry-run` work offline without live cluster/1Password calls, and share `writeNuBin` in `nix/`.
    - Restrict `dashboardsSrc` `.json` filtering to `dashboards/` paths.

______________________________________________________________________

## 4. GitOps Orchestration, Dependency Ordering & Lifecycle

- [ ] **Break `backend-rustfs` ↔ `backend-pocket-id` ↔ `backend-postgres` Bootstrap / DR Deadlock**:

  - **Why it matters:** During full cluster recovery where `pocket-id`'s CNPG database recovers from `s3://postgres/pocket-id`, `backend-rustfs` waits for `backend-pocket-id` (`Ready`), while `backend-pocket-id` cannot restore its database until `backend-rustfs` is running.
  - **Current state:** [`backends/rustfs/ks.yaml`](./backends/rustfs/ks.yaml) depends on `backend-pocket-id` and mounts `rustfs-oidc-credentials` without `optional: true` in [`backends/rustfs/helmrelease.yaml`](./backends/rustfs/helmrelease.yaml), while [`backends/postgres/ks.yaml`](./backends/postgres/ks.yaml), [`backends/clickhouse/ks.yaml`](./backends/clickhouse/ks.yaml), and [`backends/dragonfly/ks.yaml`](./backends/dragonfly/ks.yaml) run `Terraform/rustfs-bucket` against `rustfs-main` without listing `backend-rustfs` in `dependsOn`.
  - **Changes:**
    - Decouple `backend-rustfs` startup from `backend-pocket-id` (mark `rustfs-oidc-credentials` `optional: true` or split `oauth2-client.yaml` into a sub-kustomization) and add `wait: true` to `backends/rustfs/ks.yaml`.
    - Add `backend-rustfs` to `dependsOn` in `backends/postgres/ks.yaml` and `backends/clickhouse/ks.yaml` (and add `backend-openbao` + `backend-postgres` to [`backends/mqtt/ks.yaml`](./backends/mqtt/ks.yaml)).

- [ ] **Complete Flux `dependsOn` Graph (`backend-envoy-gateway`, Storage CSIs, `crds-prometheus`)**:

  - **Why it matters:** Cold-boot reconciliations hit transient `NoMatchingParent`, missing `StorageClass`, and missing CRD failures.
  - **Current state:**
    - 16 `HTTPRoute` Kustomizations depend on `system-envoy-gateway` (controller) instead of `backend-envoy-gateway` (where `auth-gateway` and `public-gateway` are defined).
    - [`system/csi-driver-smb/ks.yaml`](./system/csi-driver-smb/ks.yaml) and [`system/openebs/ks.yaml`](./system/openebs/ks.yaml) lack `wait: true`, and consumers (`system-kopiur`, `backend-rustfs`, `backend-openbao`, `backend-clickhouse`, `media`, CNPG clusters) omit `system-csi-driver-smb`, `system-openebs`, or `system-longhorn` from `dependsOn`.
    - [`apps/home-monitoring/ks.yaml`](./apps/home-monitoring/ks.yaml) and [`backends/pocket-id/ks.yaml`](./backends/pocket-id/ks.yaml) create `PodMonitor`/`ServiceMonitor` resources without depending on `crds-prometheus`.
  - **Changes:**
    - Add `wait: true` to `backends/envoy-gateway/ks.yaml`, `system/csi-driver-smb/ks.yaml`, and `system/openebs/ks.yaml`, and wire accurate `dependsOn` entries across consuming `ks.yaml` manifests.

- [ ] **Re-enable Helm Wait on Webhook Operators & Scope `force: true` on ClickHouse Migrations**:

  - **Why it matters:** Global `disableWait: true` marks operator `HelmRelease`s `Ready` before webhook pods start serving (racing downstream CR reconciliation), while Kustomization-wide `force: true` risks destructive delete/recreate on `Gateway`s and `HelmRelease`s.
  - **Current state:**
    - [`components/helmrelease/kustomization.yaml`](./components/helmrelease/kustomization.yaml) sets `install.disableWait: true` and `upgrade.disableWait: true` globally, paired with `timeout: 2m` in [`components/flux-kustomization/kustomization.yaml`](./components/flux-kustomization/kustomization.yaml).
    - [`apps/home-monitoring/ks.yaml`](./apps/home-monitoring/ks.yaml) and [`monitoring/vector/ks.yaml`](./monitoring/vector/ks.yaml) set `force: true` on the whole Kustomization for duplicated `migrate-job.yaml` manifests that lack `ttlSecondsAfterFinished`.
  - **Changes:**
    - Override `disableWait: false` on webhook-serving operators (`cert-manager`, `envoy-gateway`, `external-secrets`, `postgres`, `pocket-id-operator`, `longhorn`) and raise `timeout: 5m` on stateful Kustomizations.
    - Deduplicate `clickhouse-migrate` `Job` into [`components/clickhouse-migrator/`](./components/clickhouse-migrator/kustomization.yaml) with `kustomize.toolkit.fluxcd.io/force: Enabled` and `ttlSecondsAfterFinished: 3600` on the `Job` only, removing `force: true` from `ks.yaml`.

- [ ] **Prevent Destructive OpenTofu Prunes & Zero-Overlap Credential Rotation Cutovers**:

  - **Why it matters:** Renaming or refactoring a Flux Kustomization triggers `tofu destroy`, deleting live S3 IAM users and OpenBao secrets for CNPG/ClickHouse; meanwhile, 30-day single-key rotations revoke the active credential up to ~60s before `ExternalSecret` updates consumers and force a full `StatefulSet/clickhouse` restart via Reloader.
  - **Current state:** [`components/rustfs-bucket/terraform.yaml`](./components/rustfs-bucket/terraform.yaml), [`components/clickhouse-user/terraform.yaml`](./components/clickhouse-user/terraform.yaml), and [`backends/rustfs/backup/terraform.yaml`](./backends/rustfs/backup/terraform.yaml) set `destroyResourcesOnDeletion: true`, and [`components/rustfs-bucket/tofu/main.tf`](./components/rustfs-bucket/tofu/main.tf) overwrites a single static `access_key = var.bucket_name` on `time_rotating` rollover.
  - **Changes:**
    - Set `destroyResourcesOnDeletion: false` on stateful bucket/user `Terraform` CRs.
    - Use epoch-suffixed `access_key`s with `create_before_destroy = true` (or dual A/B credentials) so new keys exist in RustFS before OpenBao/`ExternalSecret` cut over.

- [ ] **Harmonize `media.yaml` Layout, Scope `ArtifactGenerator` Copies & Prune Unused Dragonfly Stack**:

  - **Why it matters:** Editing any `components/*` file invalidates 5 `ExternalArtifact` tarballs simultaneously, `media.yaml` breaks the per-layer directory convention, and an unused Dragonfly operator + S3 bucket + Tofu rotation job run continuously with zero `Dragonfly` instances in the cluster.
  - **Current state:** [`media.yaml`](./media.yaml) sits at the repo root while `system`, `monitoring`, `backends`, and `apps` copy wildcard `@repo/components/**` in their `artifact.yaml` files; `operators/dragonfly-operator/`, `backends/dragonfly/`, `components/dragonfly/`, and `monitoring/dragonfly/` have zero consumers.
  - **Changes:**
    - Move `media.yaml` into `media/artifact.yaml` + per-workload or `media/ks.yaml` structure, and narrow `@repo/components/...` copies per layer (matching `crds/artifact.yaml` and `operators/artifact.yaml`).
    - Decommission the unused Dragonfly directories (or document them if a consumer is planned soon) and scope SOPS `spec.decryption` to an opt-in component for the 6 Kustomizations that actually contain encrypted secrets.

______________________________________________________________________

## 5. Backup, Disaster Recovery & Storage Resilience

- [ ] **Persist Generated App Encryption Keys (`pocket-id-encryption-key`, `peek-jwt`) for Disaster Recovery**:

  - **Why it matters:** Both keys are generated once in-namespace via `ClusterGenerator` (`refreshPolicy: CreatedOnce`) and are never backed up externally; restoring CNPG backups after cluster/namespace loss generates new random keys and permanently bricks encrypted fields in Pocket ID and Peek.
  - **Current state:** [`backends/pocket-id/external-secret.yaml`](./backends/pocket-id/external-secret.yaml) (`pocket-id-encryption-key`) and [`apps/peek/external-secret.yaml`](./apps/peek/external-secret.yaml) (`peek-jwt`) exist only in Kubernetes `etcd`.
  - **Changes:**
    - Persist both keys via SOPS bootstrap secrets or 1Password / OpenBao (`PushSecret` backed up off-cluster) so database restores remain decryptable across cluster rebuilds.

- [ ] **Eliminate ClickHouse ↔ `rustfs-backup` 4-Hour Split-Brain Window & Extend OpenBao Retention**:

  - **Why it matters:** Kopiur snapshots ClickHouse's local `s3_cold` metadata pointers at ~`02:00`, while `rustfs-backup` runs `rclone sync` at `06:00` — any cold S3 MergeTree parts merged between `02:00` and `06:00` are deleted from both `rustfs` and `/NAS/rustfs-backup`, leaving the `02:00` Kopiur snapshot pointing to missing S3 objects (`NO_SUCH_KEY`). Additionally, OpenBao only retains 3 days of Kopiur snapshots.
  - **Current state:** [`backends/clickhouse/kustomization.yaml`](./backends/clickhouse/kustomization.yaml) uses `components/kopiur/rolling` independently of [`backends/rustfs/backup/helmrelease.yaml`](./backends/rustfs/backup/helmrelease.yaml) (`rclone sync` with no `--backup-dir`), and [`backends/openbao/kustomization.yaml`](./backends/openbao/kustomization.yaml) uses 3-day `components/kopiur/rolling` instead of `components/kopiur` (7d/4w/12m).
  - **Changes:**
    - Add `--backup-dir=/backup/.archive/<date>` (retaining >=4 days of deleted/overwritten S3 objects to cover Kopiur snapshot skew, or use ClickHouse native `BACKUP DATABASE ... TO S3(...)`) in `rustfs-backup`.
    - Switch `backends/openbao/kustomization.yaml` to `../../components/kopiur` for full GFS retention.

- [ ] **Expand Kopiur Backup Coverage to Unprotected Stateful PVCs (`changedetection`, `qbittorrent`, `sabnzbd`)**:

  - **Why it matters:** Losing the Longhorn volume for `changedetection` permanently loses all configured watch definitions and snapshot history, and `qbittorrent`/`sabnzbd` lose active torrent fastresume/queue state.
  - **Current state:** Only `zigbee2mqtt`, `openbao`, and `clickhouse` enable `components/kopiur`; [`apps/changedetection/helmrelease.yaml`](./apps/changedetection/helmrelease.yaml) (`/datastore`), [`media/qbittorrent/helmrelease.yaml`](./media/qbittorrent/helmrelease.yaml), and [`media/sabnzbd/helmrelease.yaml`](./media/sabnzbd/helmrelease.yaml) have no Kopiur backup labels (and `qbittorrent`/`sabnzbd` omit `longhorn-retain`).
  - **Changes:**
    - Enable `components/kopiur` + `kopiur.home-operations.com/backup: "true"` on `changedetection`, and enable `components/kopiur/rolling` + `longhorn-retain` on `qbittorrent` and `sabnzbd` `config` PVCs.

- [ ] **Increase CNPG `walStorage`, Automate Longhorn Maintenance & Route In-Cluster S3 Directly**:

  - **Why it matters:** A `256Mi` WAL volume (~225Mi usable ext4) fills and PANICs Postgres during brief S3 hiccups; Longhorn requires manual UI engine upgrades and leaves StatefulSet pods stuck `Terminating` on dead nodes; and hairpinning S3 traffic through `https://s3.k8s.kevinastone.com` couples database WAL/tiering health to external DNS, BGP VIPs, Envoy, and Let's Encrypt.
  - **Current state:**
    - [`components/postgres/cluster.yaml`](./components/postgres/cluster.yaml) sets `walStorage.size: 256Mi` on thin-provisioned `openebs-rawfile`.
    - [`system/longhorn/helmrelease.yaml`](./system/longhorn/helmrelease.yaml) leaves `concurrentAutomaticEngineUpgradePerNodeLimit` (`0`) and `nodeDownPodDeletionPolicy` (`do-nothing`) unset.
    - [`components/postgres/objectstore.yaml`](./components/postgres/objectstore.yaml), [`backends/clickhouse/config/config.yaml`](./backends/clickhouse/config/config.yaml), and [`backends/rustfs/backup/helmrelease.yaml`](./backends/rustfs/backup/helmrelease.yaml) connect via `https://s3.k8s.kevinastone.com`, while [`backends/cert-manager/internal-ca-bundle.yaml`](./backends/cert-manager/internal-ca-bundle.yaml) distributes a 1-year root CA to every namespace with zero consumers.
  - **Changes:**
    - Raise CNPG `walStorage.size` to `1Gi`–`2Gi`.
    - Set `concurrentAutomaticEngineUpgradePerNodeLimit: "1"`, `nodeDownPodDeletionPolicy: delete-both-statefulset-and-deployment-pod`, and `orphanResourceAutoDeletion: "replica-data"` in `system/longhorn/helmrelease.yaml`.
    - Point in-cluster S3 consumers directly to `http://rustfs-main.rustfs.svc.cluster.local:9000` (or internal-CA TLS), scope `Bundle/internal-ca` with `target.namespaceSelector`, extend root CA `duration` to `87600h`, and set `spec.acme.email` on `ClusterIssuer/letsencrypt`.

______________________________________________________________________

## 6. High Availability, Resource Right-Sizing & Observability

- [ ] **Configure External `VMAlertmanager` Notifications & Enable DeadManSwitch (`Watchdog`)**:

  - **Why it matters:** Alerts evaluate in `vmalert` and appear in Grafana, but zero push notifications ever leave the cluster, and a monitoring/network outage fails silently.
  - **Current state:** [`monitoring/victoria-metrics/helmrelease.yaml`](./monitoring/victoria-metrics/helmrelease.yaml) sets `Watchdog.enabled: false` and configures `alertmanager` without any receivers or `VMAlertmanagerConfig` resources.
  - **Changes:**
    - Deploy a `VMAlertmanagerConfig` backed by a 1Password `ExternalSecret` (e.g., Pushover, Discord, or Slack), re-enable `Watchdog`, and route `Watchdog` to an external heartbeat monitor (e.g., Healthchecks.io / UptimeRobot).

- [ ] **Close Critical Alerting Gaps (`OpenBao`, `Pocket ID`, `Envoy`, `Argo`, `ClickHouse` Disk, `rustfs-backup`, `Blackbox`, `Cloudflared`)**:

  - **Why it matters:** Tier-0 auth, secrets, ingress, backup replication, and hardware probe failures currently produce no alerts.
  - **Current state:** Metrics are scraped for OpenBao, Pocket ID, Envoy Proxy, Argo Workflows/Events, ClickHouse, Blackbox/JSON exporters, and Cloudflared, but lack `PrometheusRule` coverage (and `serviceMonitor.enabled: false` is disabled on [`operators/victoria-metrics-operator/helmrelease.yaml`](./operators/victoria-metrics-operator/helmrelease.yaml)).
  - **Changes:**
    - Add `PrometheusRule` alerts for OpenBao (`vault_core_unsealed == 0` / target down), Pocket ID (down / 5xx), Envoy Gateway (upstream 5xx rate / unready clusters), Argo Workflows (`Failed`/`Error` workflows & EventBus loss), ClickHouse (15Gi hot-disk `<15%` free & part merge backlog), `CronJob/rustfs-backup` job failures/staleness (`>30h`), Blackbox (`probe_success == 0` + UniFi/GLKVM/NAS targets), Cloudflared (`cloudflared_tunnel_ha_connections == 0`), and Cilium BGP session down.
    - Fix scrape config and re-enable `serviceMonitor.enabled: true` on `victoria-metrics-operator` and `k8s-gateway`.

- [ ] **Add `PodDisruptionBudget`s, Anti-Affinity, Operator HA & Tune Descheduler Thresholds**:

  - **Why it matters:** Descheduler's ±8% utilization band and `evictLocalStoragePods: true` aggressively evict pods while almost no workloads define PDBs or anti-affinity, allowing single drains or evictions to drop ingress (`envoy-proxy`), S3 quorum (`rustfs`), SSO (`pocket-id`), or webhook admission (`k8tz`).
  - **Current state:** [`system/descheduler/helmrelease.yaml`](./system/descheduler/helmrelease.yaml) uses `thresholds`/`targetThresholds` of `8` with `evictLocalStoragePods: true` (and misplaces `reloader.stakater.com/auto` under `podAnnotations`), while only `k8s-gateway` has an active PDB. `envoy-proxy`, `pocket-id`, and `pgmqtt` lack anti-affinity and PDBs; `rustfs` and `tailscale` lack PDBs; and `cloudnative-pg`, `external-secrets`, `k8tz`, `onepassword-connect`, and `cloudflared` run single replicas.
  - **Changes:**
    - Widen Descheduler deviation bands (`15`–`20`), set `evictLocalStoragePods: false`, and move the Reloader annotation to controller metadata.
    - Add PDBs (`minAvailable: 1`, `minAvailable: 2` for `rustfs`) and hostname `topologySpreadConstraints` to `envoy-proxy`, `rustfs`, `pocket-id`, `pgmqtt`, and `tailscale`, and scale stateless tier-0 controllers (`cloudnative-pg`, `k8tz`, `onepassword-connect`, `cloudflared`) to 2 replicas.

- [ ] **Fix 14 GiB of Unintended Memory Reservations & Standardize Resource Requests / `goldilocks`**:

  - **Why it matters:** Setting `limits.memory` without `requests.memory` causes Kubernetes to default `requests.memory = limits.memory`, silently reserving 14 GiB of schedulable RAM across 12 pods while other daemonsets/apps run completely unbounded.
  - **Current state:** [`components/postgres/cluster.yaml`](./components/postgres/cluster.yaml) (`1Gi` × 10 pods) and `radarr`/`sonarr` (`2Gi` × 2 pods) omit `requests.memory`; [`monitoring/vector/helmrelease-agent.yaml`](./monitoring/vector/helmrelease-agent.yaml), `envoy-proxy`, `pocket-id`, `pgmqtt`, `qbittorrent`, `grafana`, and several web apps define no resource requests/limits; and `components/goldilocks` is attached to pod-less namespaces (`crds/prometheus`, `backends/dns`) while missing from `media`, `monitoring/vector`, and active app namespaces.
  - **Changes:**
    - Set explicit `requests.memory` (`256Mi` on baseline CNPG clusters, `256Mi`–`512Mi` on `radarr`/`sonarr`) and baseline requests/limits on `vector` agent, `envoy-proxy`, `pocket-id`, `pgmqtt`, and `cloudflared`.
    - Remove `components/goldilocks` from pod-less namespaces and enable it on active workload namespaces (`media`, `monitoring/vector`, `apps/*`).
