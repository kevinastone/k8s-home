# Media Transcoder Workflow

This directory contains the automated media transcoding pipeline running inside Kubernetes. It orchestrates file probing, rule evaluation via Open Policy Agent (OPA), GPU-accelerated video transcoding, and cleanup.

______________________________________________________________________

## 🎥 Architecture & Workflow

The pipeline is built on **Argo Workflows** (`WorkflowTemplate`) and follows a Directed Acyclic Graph (DAG) pattern:

```mermaid
graph TD
    A[Incoming Media File] --> C[probe-file]
    C -->|Extracts metadata| D[evaluate-rules]
    D -->|OPA Decision| E{Should Transcode?}
    E -->|Yes + software| FS[transcode-software]
    E -->|Yes + hardware| FH[transcode-hardware]
    E -->|No + no error| H[move-file]
    FS --> G[delete-original]
    FH --> G
    G -->|Cleanup| I[Done]
    H --> I
```

### Workflow Steps:

1. **`probe-file`**: Runs `ffprobe` on the input media to output structural JSON metadata containing codec, size, height, width, bitrate, and BPP (Bits Per Pixel). Exits non-zero on missing/unreadable files so Argo's `retryStrategy` retries transient SMB copies.
1. **`evaluate-rules`**: Invokes the **Open Policy Agent (OPA)** engine (using `policy/main.rego`) to make a declarative decision on whether the file needs transcoding (`should_transcode`, `has_error`, `transcode_params`, `output_filepath`).
1. **`transcode-software` / `transcode-hardware`**: Runs **FFmpeg** via CPU software encoding (default, no GPU lock) or VAAPI hardware acceleration (`device/vaapi: 1`) to convert the video while preserving audio tracks and MKV subtitles.
1. **`move-file`**: Moves or copies skipped files (preserving original extensions) to the destination when `should_transcode == false` and `has_error == false`.
1. **`delete-original`**: Safely cleans up the input file after transcoding completes, ensuring the output is valid and not overwriting itself.

______________________________________________________________________

## 🛡️ OPA Transcoding Policy (`policy/main.rego`)

The rule engine makes decisions based on the following criteria:

- **Skip Conditions**: Avoids transcoding if the file is already encoded using an efficient codec (`hevc`, `h265`, `av1`, `vp9`) or if the file is too small (under 500 MB).
- **Resolution Eligibility**: Matches the video against specific resolution tiers (4K, 1080P, 720P, SD) and triggers a transcode if the bitrate or BPP is higher than defined targets (meaning the file is bloated/inefficiently encoded):
  - **4K**: `bpp >= 0.03` or `bitrate >= 10M`
  - **1080P**: `bpp >= 0.04` or `bitrate >= 4M`
  - **720P**: `bpp >= 0.05` or `bitrate >= 2M`
  - **SD**: `bpp >= 0.08` or `bitrate >= 1.5M`

______________________________________________________________________

## 🧪 Testing and Linting the Policy

Testing is fully automated and written in `policy/main_test.rego`.

### Running Tests Locally via Nix (Recommended)

Run the policy tests directly using the Nix development shell:

```bash
nix develop --command opa test media/transcoder/policy/ -v
```

To run Regal policy linter:

```bash
nix develop --command regal lint media/transcoder/policy
```

______________________________________________________________________

## 📁 Directory Structure

- `workflow-template.yaml` — Argo Workflow pipeline definition.
- `policy/` — Rego rules and test suites.
  - `main.rego` — OPA decision rules.
  - `main_test.rego` — Declarative regression tests.
- `scripts/` — Helper scripts running inside the pipeline.
  - `transcode.sh` — FFmpeg transcoding logic.
