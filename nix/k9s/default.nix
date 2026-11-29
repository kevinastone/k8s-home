{ flake-parts-lib, lib, ... }:
{
  imports = [
    ./argo-workflows.nix
    ./cnpg.nix
    ./debug.nix
    ./dive.nix
  ];

  options.perSystem = flake-parts-lib.mkPerSystemOption (
    { pkgs, ... }:
    let
      yamlFormat = pkgs.formats.yaml { };
    in
    {
      options.k9sPlugins = lib.mkOption {
        type = lib.types.attrsOf yamlFormat.type;
        default = { };
        description = "k9s plugin definitions installed into the devShell via XDG_DATA_DIRS";
      };
    }
  );

  config.perSystem =
    { config, pkgs, ... }:
    let
      yamlFormat = pkgs.formats.yaml { };
      pluginsFile = yamlFormat.generate "k9s-plugins.yaml" {
        plugins = config.k9sPlugins;
      };
      k9s-plugins = pkgs.runCommandLocal "k9s-plugins" { } ''
        mkdir -p $out/share/k9s/plugins
        cp ${pluginsFile} $out/share/k9s/plugins/k8s-home.yaml
      '';
    in
    {
      devShellPackages = [
        pkgs.k9s
        k9s-plugins
      ];
    };
}
