{ pkgs, inputs' }:
import ./neovide.nix {
  inherit pkgs inputs';
  profile = "neovide-biz";
  slackbufAuthMode = "oauth";
}
