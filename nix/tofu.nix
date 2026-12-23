{ lib, ... }:
let
  tfSrc = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.fileFilter (file: file.hasExt "tf") ../.;
  };
in
{
  perSystem =
    { pkgs, ... }:
    let
      tflintConfig = pkgs.writeText "tflint.hcl" ''
        plugin "terraform" {
          enabled = true
          preset  = "recommended"
        }
      '';
    in
    {
      treefmt.programs.terraform.enable = true;

      packages.mirror-tofu-providers = pkgs.writeShellApplication {
        name = "mirror-tofu-providers";
        runtimeInputs = with pkgs; [
          coreutils
          fd
          opentofu
        ];
        text = ''
          if [ "$#" -ne 1 ]; then
            echo "Usage: mirror-tofu-providers <output-dir>" >&2
            exit 1
          fi

          OUT_DIR=$(realpath -m "$1")
          mkdir -p "$OUT_DIR/plugins"

          mapfile -t PROVIDER_DIRS < <(
            fd --type f --glob 'providers.tf' --format '{//}' | sort -u
          )

          if [ "''${#PROVIDER_DIRS[@]}" -eq 0 ]; then
            echo "No providers.tf files found" >&2
            exit 1
          fi

          TMP_DATA_DIR=$(mktemp -d)
          trap 'rm -rf "$TMP_DATA_DIR"' EXIT

          for dir in "''${PROVIDER_DIRS[@]}"; do
            echo "Mirroring providers from $dir..."
            DATA_DIR="$TMP_DATA_DIR/$dir"
            mkdir -p "$DATA_DIR"
            TF_DATA_DIR="$DATA_DIR" tofu -chdir="$dir" get
            TF_DATA_DIR="$DATA_DIR" tofu -chdir="$dir" providers mirror -platform=linux_amd64 "$OUT_DIR/plugins"
          done

          cat > "$OUT_DIR/cli.tfrc" <<'EOF'
          provider_installation {
            filesystem_mirror {
              path    = "/etc/tofu-providers/plugins"
              include = ["registry.opentofu.org/*/*"]
            }
            direct {}
          }
          EOF

          chmod -R a+rX "$OUT_DIR"
        '';
      };

      checks.tofu-lint =
        pkgs.runCommandLocal "tofu-lint"
          {
            nativeBuildInputs = [ pkgs.tflint ];
          }
          ''
            set -o pipefail
            tflint --config=${tflintConfig} --recursive --chdir=${tfSrc}
            touch $out
          '';
    };
}
