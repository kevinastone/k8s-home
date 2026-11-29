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
      options.sofkaPlugins = lib.mkOption {
        type = lib.types.listOf yamlFormat.type;
        default = [ ];
        description = "sofka plugin definitions injected via a wrapped sofka binary in the devShell";
      };
    }
  );

  config.perSystem =
    {
      config,
      inputs',
      pkgs,
      ...
    }:
    let
      yamlFormat = pkgs.formats.yaml { };
      sofkaPkg = inputs'.sofka.packages.default;
      pluginsFile = yamlFormat.generate "sofka-plugins.yaml" {
        plugins_merge = "name";
        plugins = config.sofkaPlugins;
      };
      # Workaround until sofka supports XDG_DATA_DIRS / XDG_CONFIG_DIRS layering:
      # https://github.com/nklmilojevic/sofka/discussions/1134
      sofkaConfig = pkgs.runCommandLocal "sofka-config" { } ''
        mkdir -p $out/sofka/conf.d
        cp ${pluginsFile} $out/sofka/conf.d/10-k8s-home.yaml
      '';
      sofka = pkgs.symlinkJoin {
        name = "sofka";
        paths = [ sofkaPkg ];
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          wrapProgram $out/bin/sofka \
            --set XDG_CONFIG_HOME ${sofkaConfig}
        '';
      };
    in
    {
      devShellPackages = [ sofka ];

      checks.sofka-plugins =
        pkgs.runCommandLocal "sofka-plugins-check"
          {
            nativeBuildInputs = [ sofka ];
          }
          ''
            export HOME="$TMPDIR/home"
            export XDG_CONFIG_HOME="$TMPDIR/config"
            export XDG_DATA_HOME="$TMPDIR/data"
            export XDG_STATE_HOME="$TMPDIR/state"
            mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME"

            output=$(sofka info --offline)
            echo "$output"
            echo "$output" | grep -q "No config validation warnings."
            for plugin in cnpg-logs cnpg-status debug dive terminate-workflow view-workflow watch-workflow; do
              echo "$output" | grep -q "$plugin"
            done
            touch "$out"
          '';
    };
}
