_: {
  perSystem =
    { pkgs, ... }:
    {
      devShellPackages = with pkgs; [
        cilium-cli
        hubble
      ];
    };
}
