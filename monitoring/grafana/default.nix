{ lib, ... }:
{
  perSystem =
    { pkgs, writeNuBin, ... }:
    let
      root = ../..;
      cueSrc = lib.fileset.toSource {
        inherit root;
        fileset = lib.fileset.unions [
          (root + "/cue")
          (root + "/cue.mod")
        ];
      };
      dashboardsSrc = lib.sources.cleanSourceWith {
        src = root;
        filter =
          path: type:
          let
            rel = lib.removePrefix (toString root + "/") path;
          in
          type == "directory"
          || lib.hasPrefix "cue/" rel
          || lib.hasPrefix "cue.mod/" rel
          || lib.hasSuffix ".cue" rel
          || (lib.hasInfix "/dashboards/" rel && lib.hasSuffix ".json" rel);
      };

      build-dashboards = writeNuBin {
        name = "build-dashboards";
        script = ./scripts/build_dashboards.nu;
        runtimeInputs = with pkgs; [
          cue
          diffutils
        ];
      };

      download-dashboards = pkgs.writeShellApplication {
        name = "download-dashboards";
        runtimeInputs = [ pkgs.python3 ];
        text = ''
          python3 "${./scripts/download_dashboards.py}" "$@"
        '';
      };

      grafana-dashboards = pkgs.writeShellApplication {
        name = "grafana-dashboards";
        runtimeInputs = [
          download-dashboards
          pkgs.fd
        ];
        text = ''
          fd --type f --glob grafana_dashboards.toml "$@" --exec-batch download-dashboards
        '';
      };
    in
    {
      treefmt = {
        programs.cue.enable = true;
        settings.formatter.nufmt = {
          command = "${pkgs.nufmt}/bin/nufmt";
          includes = [ "*.nu" ];
        };
      };

      packages = {
        inherit build-dashboards download-dashboards grafana-dashboards;
      };

      checks = {
        cue-vet =
          pkgs.runCommandLocal "cue-vet"
            {
              nativeBuildInputs = [ pkgs.cue ];
            }
            ''
              set -o pipefail
              cue --chdir ${cueSrc} vet --concrete ./cue/grafana/ | tee $out
            '';

        dashboards-in-sync =
          pkgs.runCommandLocal "dashboards-in-sync"
            {
              nativeBuildInputs = [ build-dashboards ];
            }
            ''
              build-dashboards --check ${dashboardsSrc}
              touch $out
            '';
      };

      devShellPackages = [
        build-dashboards
        download-dashboards
        grafana-dashboards
      ];
    };
}
