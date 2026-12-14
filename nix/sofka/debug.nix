{
  perSystem = {
    sofkaPlugins = [
      {
        name = "debug";
        key = "D";
        scopes = [ "pods" ];
        command = "bash";
        confirm = true;
        mutating = true;
        args = [
          "-c"
          # renovate: datasource=docker depName=nicolaka/netshoot
          ''kubectl debug -it --context "$1" -n "$2" "$3" --image=nicolaka/netshoot:v0.17 --profile=sysadmin --share-processes -- bash''
          "sofka"
          "$CONTEXT"
          "$NAMESPACE"
          "$NAME"
        ];
      }
    ];
  };
}
