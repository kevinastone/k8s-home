let
  argsPrefix = "kubectl cnpg --context $CONTEXT -n $NAMESPACE";
  mkCnpgPlugin =
    {
      command,
      shortCut,
      scopes ? [ "cluster" ],
      ...
    }@params:
    {
      inherit shortCut scopes;
      description = "cnpg ${command}";
      command = "bash";
      background = false;
      args = [
        "-c"
        "${argsPrefix} ${command} $NAME | less"
      ];
    }
    // (removeAttrs params [
      "command"
      "shortCut"
      "scopes"
    ]);
in
{
  perSystem = {
    k9sPlugins = {
      cnpg-logs = {
        shortCut = "l";
        description = "Logs";
        scopes = [
          "cluster"
        ];
        command = "bash";
        background = false;
        args = [
          "-c"
          "kubectl cnpg logs cluster $NAME -f -n $NAMESPACE --context $CONTEXT"
        ];
      };
      cnpg-status = mkCnpgPlugin {
        shortCut = "Shift-S";
        command = "status";
      };
    };
  };
}
