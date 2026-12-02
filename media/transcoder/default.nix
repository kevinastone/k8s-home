{ lib, ... }:
let
  policySrc = lib.fileset.toSource {
    root = ./.;
    fileset = ./policy;
  };
  scriptsSrc = lib.fileset.toSource {
    root = ./.;
    fileset = ./scripts;
  };
  policyImageName = "ghcr.io/kevinastone/k8s-home/transcoder-policy";
  policyImageTag = "main";
in
{
  perSystem =
    {
      config,
      pkgs,
      ...
    }:
    {
      treefmt.programs.opa.enable = true;

      packages = {
        transcoder-policy-bundle =
          pkgs.runCommandLocal "transcoder-policy-bundle"
            {
              nativeBuildInputs = [ pkgs.open-policy-agent ];
            }
            ''
              mkdir -p $out
              cd ${policySrc}/policy
              opa build -b . --ignore '*_test.rego' -o $out/bundle.tar.gz
            '';
        transcoder-policy-image = pkgs.dockerTools.buildImage {
          name = policyImageName;
          tag = policyImageTag;
          architecture = "amd64";
          compressor = "none";
          copyToRoot = config.packages.transcoder-policy-bundle;
          config = {
            Labels = {
              "org.opencontainers.image.source" = "https://github.com/kevinastone/k8s-home";
              "org.opencontainers.image.description" = "Compiled OPA bundle for media transcoder policy";
            };
          };
        };

        push-transcoder-policy-image = pkgs.writeShellApplication {
          name = "push-transcoder-policy-image";
          runtimeInputs = [ pkgs.crane ];
          text = ''
            IMAGE="${policyImageName}:${policyImageTag}"
            DIGEST=$(crane push "${config.packages.transcoder-policy-image}" "$IMAGE")

            if [ -n "''${GITHUB_SHA:-}" ]; then
              crane tag "$DIGEST" "$GITHUB_SHA"
            fi
          '';
        };
      };
      checks = {
        transcoder-opa-test =
          pkgs.runCommandLocal "transcoder-opa-test"
            {
              nativeBuildInputs = [ pkgs.open-policy-agent ];
            }
            ''
              set -o pipefail
              opa test ${policySrc}/policy --verbose | tee $out
            '';

        transcoder-regal-lint =
          pkgs.runCommandLocal "transcoder-regal-lint"
            {
              nativeBuildInputs = [ pkgs.regal ];
            }
            ''
              set -o pipefail
              regal lint ${policySrc}/policy | tee $out
            '';

        transcoder-shellcheck =
          pkgs.runCommandLocal "transcoder-shellcheck"
            {
              nativeBuildInputs = [ pkgs.shellcheck ];
            }
            ''
              set -o pipefail
              shellcheck ${scriptsSrc}/scripts/*.sh | tee $out
            '';
      };

      devShellPackages = with pkgs; [
        open-policy-agent
        regal
        shellcheck
        jq
      ];
    };
}
