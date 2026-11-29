{
  perSystem =
    { pkgs, system, ... }:
    let
      sources = builtins.fromJSON (builtins.readFile ./nix/sources.json);
      inherit (sources) version platforms;
      platform = platforms.${system} or (throw "Unsupported system for kubectl-kopiur: ${system}");

      updateScript = pkgs.writeShellApplication {
        name = "update-kubectl-kopiur";
        runtimeInputs = with pkgs; [
          coreutils
          curl
          jq
          xxd
        ];
        text = builtins.readFile ./nix/update.sh;
      };

      kubectl-kopiur = pkgs.stdenvNoCC.mkDerivation {
        pname = "kubectl-kopiur";
        inherit version;

        src = pkgs.fetchurl {
          url = "https://github.com/home-operations/kopiur/releases/download/${version}/kubectl-kopiur_${version}_${platform.asset}.tar.gz";
          inherit (platform) hash;
        };

        sourceRoot = ".";

        dontConfigure = true;
        dontBuild = true;

        installPhase = ''
          runHook preInstall
          install -Dm755 kopiur $out/bin/kubectl-kopiur
          ln -s kubectl-kopiur $out/bin/kopiur
          runHook postInstall
        '';

        passthru = {
          inherit updateScript;
        };

        meta = {
          description = "Kubectl plugin and CLI for the Kopiur Kubernetes backup operator";
          homepage = "https://kopiur.home-operations.com/cli/";
          license = pkgs.lib.licenses.asl20;
          mainProgram = "kubectl-kopiur";
          platforms = builtins.attrNames platforms;
        };
      };
    in
    {
      packages = {
        inherit kubectl-kopiur;
      };

      devShellPackages = [ kubectl-kopiur ];
    };
}
