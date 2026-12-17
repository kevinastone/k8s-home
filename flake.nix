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
        # keep-sorted start
        ./.github
        ./apps/home-monitoring
        ./bootstrap
        ./media/sabnzbd
        ./media/transcoder
        ./monitoring/grafana
        ./monitoring/vector
        ./nix/devshell.nix
        ./nix/nushell.nix
        ./nix/oci.nix
        ./nix/sofka
        ./nix/tofu.nix
        ./nix/treefmt.nix
        ./operators/tofu-controller
        ./system/cert-manager
        ./system/cilium
        # keep-sorted end
      ];
    };
}
