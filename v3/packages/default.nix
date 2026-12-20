{
  pkgs,
  inputs',
  environment ? "default",
  profile ? environment,
}:
let
  sources = import ./sources.nix { inherit pkgs inputs'; };
  configurations = import ./configurations { inherit pkgs sources inputs' environment profile; };
  core = import ./core {
    inherit pkgs;
    nginxPlugin = sources.nginx-vim;
  };
in
{
  inherit core configurations sources;
}
