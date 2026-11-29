{
  pkgs,
  inputs',
  profile ? "neovide",
  slackbufAuthMode ? "session",
}:
let
  shared = import ./shared.nix {
    inherit pkgs inputs' profile slackbufAuthMode;
    environment = "neovide";
  };
  settings = import ./neovide-settings.nix;
in
shared // { startupConfig = shared.startupConfig + settings.startupConfig; }
