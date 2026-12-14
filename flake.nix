{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    flake-parts.inputs.nixpkgs-lib.follows = "nixpkgs";
    treefmt-nix.url = "github:numtide/treefmt-nix";
    treefmt-nix.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];

      imports = [
        inputs.treefmt-nix.flakeModule
        ./nix/treefmt.nix
        ./nix/devshell.nix
        ./nix/nushell.nix
        ./nix/oci.nix
        ./nix/sofka
        ./nix/tofu.nix
        ./.github
        ./apps/home-monitoring
        ./bootstrap
        ./media/sabnzbd
        ./media/transcoder
        ./monitoring/grafana
        ./monitoring/vector
        ./operators/tofu-controller
        ./system/cert-manager
        ./system/cilium
        ./system/kopiur
      ];

      perSystem =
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
    };
}
