{
  perSystem = {
    sofkaPlugins = [
      {
        name = "cnpg-logs";
        key = "ctrl-l";
        scopes = [ "cluster" ];
        command = "bash";
        mutating = false;
        args = [
          "-c"
          ''kubectl cnpg logs cluster "$1" -f -n "$2" --context "$3"''
          "sofka"
          "$NAME"
          "$NAMESPACE"
          "$CONTEXT"
        ];
      }
      {
        name = "cnpg-status";
        key = "ctrl-s";
        scopes = [ "cluster" ];
        command = "bash";
        mutating = false;
        args = [
          "-c"
          ''kubectl cnpg --context "$1" -n "$2" status "$3" | less''
          "sofka"
          "$CONTEXT"
          "$NAMESPACE"
          "$NAME"
        ];
      }
    ];
  };
}
