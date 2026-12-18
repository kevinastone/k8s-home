{
  perSystem = {
    sofkaPlugins = [
      {
        name = "view-secret";
        key = "v";
        scopes = [ "secrets" ];
        command = "kubectl";
        mutating = false;
        output = "popup";
        args = [
          "view-secret"
          "$NAME"
          "--all"
          "--namespace"
          "$NAMESPACE"
          "--context"
          "$CONTEXT"
        ];
      }
    ];
  };
}
