# Agent Guidelines & Repository Knowledge

This file documents important architectural decisions, configurations, and caveats in the `k8s-home` repository. AI agents and developers should refer to this to maintain system stability and prevent regressions.

## Cluster Operations & Deployments

### GitOps-Only Operations (No Direct `kubectl apply`)

This cluster is managed entirely via GitOps. All infrastructure and application configurations are synchronized automatically from this repository.

- **Rule:** AI agents and developers must **never** run manual mutation or deployment commands directly against the cluster.
  - Do **not** run commands like `kubectl apply`, `kubectl delete`, `kubectl patch`, or `helm install`.
  - Do **not** manually create, edit, or delete namespace resources on the live cluster.
- **Workflow:** Any desired state changes must be declared via configuration files in this Git repository. The GitOps controller will automatically synchronize and apply the changes once pushed.
- **Version Control (`jj`):** Prefer Jujutsu (`jj`) over `git` for all version control operations (checking status/history, creating/describing commits, etc.).
- **Commit Rule:** AI agents must always commit their changes locally using `jj` once a task is finished (after formatting with `nix fmt` and running any relevant validation).
- **Push Rule:** AI agents must **never** run `jj git push` (or `git push`) without explicit user consent. Always verify and ask the user before pushing changes to remote.
- **Troubleshooting:** Read-only commands (e.g., `kubectl get`, `kubectl describe`, `kubectl logs`, `kubectl top`) are fully permitted for troubleshooting and inspection.
  - Always place the `kubectl` verb immediately after `kubectl` and put flags like `-n <namespace>` after the verb (e.g., `kubectl get pods -n <ns>`, not `kubectl -n <ns> get pods`) so prefix-based command approvals match.

______________________________________________________________________

## Code Style & Formatting

### File Formatting (`nix fmt`)

This repository uses `treefmt` via Nix to enforce style consistency across files (including Markdown, YAML, and Nix).

- **Rule:** AI agents and developers must format all modified files using `nix fmt` in the repository root before staging or committing changes.

### Building Grafana Dashboards (`build-dashboards`)

Grafana dashboards modeled in CUE must be compiled to JSON whenever `.cue` files are modified:

```bash
nix develop --command build-dashboards <path-to-dashboards-dir>
```

### Running CUE Schema Tests Locally

To run unit tests and constraint validation for the Grafana CUE library via the `cue-vet` flake check:

```bash
nix flake check -L
```

*(Or run just `cue-vet` with `nix build -L --no-link .#checks.<system>.cue-vet`.)*

### Running OPA Tests Locally

To run the OPA policy tests locally via the Nix development shell:

```bash
nix develop --command opa test media/transcoder/policy/ -v
```

### Running Regal Lint Locally

To run the Regal linter locally via the Nix development shell:

```bash
nix develop --command regal lint media/transcoder/policy
```

### Validating Renovate Configuration Locally

Whenever `.github/renovate.jsonc` is modified, validate it using `nix flake check` before committing:

```bash
nix flake check -L
```

### OPA / Rego Style Guidelines

- **Rule:** AI agents and developers must prefer string interpolation (`$""`) over `sprintf` for formatting strings in Rego policy files.
  - *Example:* Use `$"Unsupported target_codec: {target_codec}."` instead of `sprintf("Unsupported target_codec: %s.", [target_codec])`.

______________________________________________________________________

## Secrets Management Architecture

This repository intentionally maintains three distinct secret management patterns:

- **SOPS / Age:** Used strictly for static, immutable, or one-way configuration secrets (e.g., Zigbee network coordinator keys, weather station coordinates, Cloudflare tunnel credentials, OpenBao static auto-unseal key, bootstrap credentials). These are versioned directly in Git alongside the code and must **not** be migrated to 1Password or OpenBao.
- **1Password (`ClusterSecretStore/one-password`):** Used for external, human-managed, or third-party credentials (e.g., Cloudflare API tokens, Tailscale auth keys, VPN credentials, NZBGeek API keys, SMB credentials).
- **1Password Stores:** Both `one-password` (Connect server) and `one-password-sdk` (Service Account SDK) are deployed; active `ExternalSecret` manifests currently point to `one-password`. Deciding between Connect and the SDK is deferred.
- **OpenBao (`ClusterSecretStore/openbao`, KV v2 `internal/`):** Used for **in-cluster ephemeral, auto-generated, and rotating credentials** (e.g., RustFS/S3 bucket and backup credentials rotated via OpenTofu + `time_rotating`, and cross-namespace internal secrets). Prefer OpenBao over creating new per-namespace `kubernetes`-provider `ClusterSecretStore`s.
