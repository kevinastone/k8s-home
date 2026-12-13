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
