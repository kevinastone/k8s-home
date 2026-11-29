{
  perSystem =
    { pkgs, ... }:
    {
      sofkaPlugins = [
        {
          name = "view-workflow";
          key = "v";
          scopes = [ "workflows" ];
          command = "sh";
          mutating = false;
          args = [
            "-c"
            ''
              argo -n "$1" get "$2"
              printf '\nPress enter to return to sofka...' && read -r _
            ''
            "sofka"
            "$NAMESPACE"
            "$NAME"
          ];
        }
        {
          name = "watch-workflow";
          key = "ctrl-w";
          scopes = [ "workflows" ];
          command = "sh";
          mutating = false;
          args = [
            "-c"
            ''hwatch -n 3 -c argo -n "$1" get "$2"''
            "sofka"
            "$NAMESPACE"
            "$NAME"
          ];
        }
        {
          name = "terminate-workflow";
          key = "ctrl-t";
          scopes = [ "workflows" ];
          command = "argo";
          confirm = true;
          mutating = true;
          args = [
            "-n"
            "$NAMESPACE"
            "terminate"
            "$NAME"
          ];
        }
      ];

      devShellPackages = with pkgs; [
        argo-workflows
        hwatch
      ];
    };
}
