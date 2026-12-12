{ flake-parts-lib, lib, ... }:
{
  options.perSystem = flake-parts-lib.mkPerSystemOption (
    { config, pkgs, ... }:
    let
      imageSubmodule = lib.types.submodule (
        { name, ... }:
        {
          options = {
            name = lib.mkOption {
              type = lib.types.str;
              default = name;
              description = "OCI image name embedded in the image tarball.";
            };
            architecture = lib.mkOption {
              type = lib.types.str;
              default = "amd64";
              description = "Target CPU architecture for the OCI image.";
            };
            compressor = lib.mkOption {
              type = lib.types.str;
              default = "none";
              description = "Compression applied to the output tarball.";
            };
            copyToRoot = lib.mkOption {
              type = lib.types.nullOr (lib.types.either lib.types.package (lib.types.listOf lib.types.package));
              default = null;
              description = "Derivation(s) copied to the root of the OCI image.";
            };
            description = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = "Value for the org.opencontainers.image.description label.";
            };
            source = lib.mkOption {
              type = lib.types.str;
              default = "https://github.com/kevinastone/k8s-home";
              description = "Value for the org.opencontainers.image.source label.";
            };
            labels = lib.mkOption {
              type = lib.types.attrsOf lib.types.str;
              default = { };
              description = "Additional OCI image labels.";
            };
            config = lib.mkOption {
              type = lib.types.attrsOf lib.types.anything;
              default = { };
              description = "Additional OCI image config attributes (e.g. Cmd, Entrypoint, Env).";
            };
            extraArgs = lib.mkOption {
              type = lib.types.attrsOf lib.types.anything;
              default = { };
              description = "Additional arguments passed to pkgs.dockerTools.buildImage.";
            };
          };
        }
      );

      mkOciImage =
        imgCfg:
        let
          defaultLabels = {
            "org.opencontainers.image.source" = imgCfg.source;
          }
          // lib.optionalAttrs (imgCfg.description != null) {
            "org.opencontainers.image.description" = imgCfg.description;
          };
        in
        pkgs.dockerTools.buildImage (
          {
            inherit (imgCfg)
              name
              architecture
              compressor
              ;
            config = imgCfg.config // {
              Labels = defaultLabels // imgCfg.labels // (imgCfg.config.Labels or { });
            };
          }
          // lib.optionalAttrs (imgCfg.copyToRoot != null) {
            inherit (imgCfg) copyToRoot;
          }
          // imgCfg.extraArgs
        );
    in
    {
      options.ociImages = lib.mkOption {
        type = lib.types.attrsOf imageSubmodule;
        default = { };
        description = "OCI images to build and expose as `legacyPackages.ociImages.<name>`.";
      };

      config = {
        legacyPackages.ociImages = lib.mapAttrs (_: mkOciImage) config.ociImages;

        packages.push-oci-image = pkgs.writeShellApplication {
          name = "push-oci-image";
          runtimeInputs = [ pkgs.crane ];
          text = ''
            if [ "$#" -ne 2 ]; then
              echo "Usage: push-oci-image <image-tarball> <image-ref>" >&2
              exit 1
            fi

            PREV_DIGEST=$(crane digest "$2" 2>/dev/null || true)
            DIGEST=$(crane push "$1" "$2")
            NEW_DIGEST="''${DIGEST#*@}"

            if [ -n "''${GITHUB_SHA:-}" ] && [ "$NEW_DIGEST" != "$PREV_DIGEST" ]; then
              crane tag "$DIGEST" "$GITHUB_SHA"
            fi
          '';
        };
      };
    }
  );
}
