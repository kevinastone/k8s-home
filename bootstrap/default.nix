{
  perSystem =
    { pkgs, writeNuBin, ... }:
    let
      bootstrap-cluster = writeNuBin {
        name = "bootstrap-cluster";
        script = ./bootstrap.nu;
        runtimeInputs = with pkgs; [
          fluxcd
          kubectl
          kubernetes-helm
        ];
      };
    in
    {
      packages = {
        inherit bootstrap-cluster;
      };

      checks.bootstrap-nu-check =
        pkgs.runCommandLocal "bootstrap-nu-check"
          {
            nativeBuildInputs = [ pkgs.nushell ];
          }
          ''
            set -o pipefail
            nu --commands "nu-check --debug ${./bootstrap.nu}" | tee $out
          '';

      devShellPackages = [ bootstrap-cluster ];
    };
}
