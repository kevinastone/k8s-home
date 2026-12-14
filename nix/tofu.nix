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
