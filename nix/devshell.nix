{ flake-parts-lib, lib, ... }:
{
  options.perSystem = flake-parts-lib.mkPerSystemOption (_: {
    options.devShellPackages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [ ];
      description = "Packages to include in the default devShell";
    };
  });

  config.perSystem =
    {
      config,
      pkgs,
      ...
    }:
    {
      devShells.default = pkgs.mkShell {
        nativeBuildInputs = [ config.treefmt.build.wrapper ];
        packages =
          with pkgs;
          [
            # keep-sorted start
            age
            crane
            fluxcd
            kubectl
            kubectl-cnpg
            kubectl-view-secret
            kubernetes-helm
            kustomize
            sops
            # keep-sorted end
          ]
          ++ config.devShellPackages;
      };
    };
}
