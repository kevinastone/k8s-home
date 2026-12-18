{ flake-parts-lib, lib, ... }:
{
  imports = [
    ./argo-workflows.nix
    ./cnpg.nix
    ./debug.nix
    ./dive.nix
    ./view-secret.nix
  ];

  options.perSystem = flake-parts-lib.mkPerSystemOption (
    { pkgs, ... }:
    let
      yamlFormat = pkgs.formats.yaml { };
    in
    {
      options.sofkaPlugins = lib.mkOption {
        type = lib.types.listOf yamlFormat.type;
        default = [ ];
        description = "sofka plugin definitions installed into the devShell via XDG_DATA_DIRS";
      };
    }
  );

  config.perSystem =
    {
      config,
      pkgs,
      ...
    }:
    let
      yamlFormat = pkgs.formats.yaml { };
      inherit (pkgs) sofka;
      pluginsFile = yamlFormat.generate "sofka-plugins.yaml" {
        plugins_merge = "name";
        plugins = config.sofkaPlugins;
      };
      sofka-plugins = pkgs.runCommandLocal "sofka-plugins" { } ''
        mkdir -p $out/share/sofka/conf.d
        cp ${pluginsFile} $out/share/sofka/conf.d/10-k8s-home.yaml
      '';
    in
    {
      devShellPackages = [
        sofka
        sofka-plugins
      ];

      checks.sofka-plugins =
        pkgs.runCommandLocal "sofka-plugins-check"
          {
            nativeBuildInputs = [
              sofka
              sofka-plugins
            ];
          }
          ''
            export HOME="$TMPDIR/home"
            export XDG_CONFIG_HOME="$TMPDIR/config"
            export XDG_DATA_HOME="$TMPDIR/data"
            export XDG_STATE_HOME="$TMPDIR/state"
            export XDG_DATA_DIRS="${sofka-plugins}/share"
            mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME"

            output=$(sofka info --offline)
            echo "$output"
            echo "$output" | grep -q "No config validation warnings."
            for plugin in cnpg-logs cnpg-status debug dive terminate-workflow view-secret view-workflow watch-workflow; do
              echo "$output" | grep -q "$plugin"
            done
            touch "$out"
          '';
    };
}
