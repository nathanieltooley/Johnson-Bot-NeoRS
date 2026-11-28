{
  pkgs,
  lib,
  config,
  inputs,
  ...
}:

{
  # https://devenv.sh/basics/
  env.GREET = "devenv";

  languages.rust = {
    enable = true;
    channel = "stable";
    components = [ "rustc" "cargo" "rustfmt" "clippy"];
  };

}
