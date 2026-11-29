{
  perSystem =
    { pkgs, ... }:
    {
      k9sPlugins.dive = {
        shortCut = "d";
        description = "Dive image";
        scopes = [
          "containers"
        ];
        command = "dive";
        background = false;
        args = [
          "$COL-IMAGE"
        ];
      };

      devShellPackages = with pkgs; [
        dive
      ];
    };
}
