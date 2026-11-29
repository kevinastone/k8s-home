{
  perSystem =
    { pkgs, ... }:
    {
      sofkaPlugins = [
        {
          name = "dive";
          key = "V";
          scopes = [ "pods" ];
          command = "bash";
          mutating = false;
          args = [
            "-c"
            ''exec dive "$(kubectl get pod "$1" -n "$2" --context "$3" -o jsonpath='{.spec.containers[0].image}')"''
            "sofka"
            "$NAME"
            "$NAMESPACE"
            "$CONTEXT"
          ];
        }
      ];

      devShellPackages = with pkgs; [
        dive
      ];
    };
}
