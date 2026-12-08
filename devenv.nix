{
  pkgs,
  lib,
  config,
  inputs,
  ...
}:
{
  env.DATABASE_URL = "sqlite:johnson.db";
  env.SQLX_OFFLINE = if config.container.isBuilding then "true" else "false";
  env.XDG_RUNTIME_DIR = "/run/user/1000";
  env.REGISTRY_AUTH_FILE = "${config.devenv.state}/container-auth.json";

  packages = lib.mkIf (!config.container.isBuilding) [
    pkgs.git
    pkgs.pkg-config
    pkgs.openssl
    pkgs.sqlx-cli
    pkgs.nil
  ];

  languages.rust = {
    enable = true;
    channel = "stable";
    components = lib.mkIf (!config.container.isBuilding) [
      "rustc"
      "cargo"
      "rustfmt"
      "clippy"
      "rust-analyzer"
    ];
  };

  outputs =
    let
      # Build johnson as a package
      jpkg = config.languages.rust.import (lib.cleanSourceWith {
        src = ./.;
        # Filter out target, .git, and .devenv directories
        filter =
          path: type:
          let
            baseName = baseNameOf (toString path);
          in
          !(type == "directory" && (baseName == "target" || baseName == ".git" || baseName == ".devenv"));
      }) { };
    in
    {
      johnson-bot-rs = jpkg;

      container = pkgs.dockerTools.buildLayeredImage {
        name = "johnson-bot-rs";
        tag = "latest";
        contents = [
          jpkg
          # Needed for TLS / HTTPS
          pkgs.openssl
          # Needed to find openssl
          pkgs.pkg-config
          pkgs.sqlite
        ];
        config = {
          Cmd = [ "${jpkg}/bin/johnson-nrs" ];
          Env = [
            # TODO: Maybe this should be a secret too but its most likely always gonna be a local sqlite database
            "DATABASE_URL=${config.env.DATABASE_URL}"
          ];
          WorkingDir = "/data";
        };
      };
    };

  tasks."johnson-bot:build" = {
    exec = "cargo build";
    before = [ "devenv:processes:run" ];
  };

  tasks."johnson-bot:sqlx-prepare" = {
    exec = "SQLX_OFFLINE=false cargo sqlx prepare";
    before = [ "johnson-bot:build" ];
  };

  tasks."johnson-bot:container:build" = {
    # Build the output "container". When devenv is done building it will output a json object with
    # a key called "outputs.container" with the value being the location in the nix store where
    # this container was outputted to. Parse that out with jq and load it into podman
    exec = "podman load -i \"$(devenv build outputs.container | jq -r '.[\"outputs.container\"]')\"";
    after = [ "johnson-bot:sqlx-prepare" ];
  };

  processes."johnson-bot:container:run" = {
    # Pass in the TOKEN and FRIEND_ID secrets at runtime as environment variables provided by secretspec
    exec = "secretspec run --profile default -- podman run -it -e TOKEN -e FRIEND_ID johnson-bot-rs:latest";
    after = [ "johnson-bot:container:build" ];
  };

  processes."run" = {
    exec = "secretspec run --profile default -- cargo run";
    after = [ "johnson-bot:build" ];
  };

}
