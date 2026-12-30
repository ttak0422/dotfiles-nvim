{ pkgs }:
{
  workflows = pkgs.runCommand "workflow-lint" { nativeBuildInputs = [ pkgs.actionlint ]; } ''
    actionlint ${../.github/workflows/flake-check.yml}
    touch "$out"
  '';
}
// pkgs.lib.optionalAttrs pkgs.stdenv.isDarwin {
  mr-history =
    let
      runtime = pkgs.linkFarm "mr-runtime" (
        pkgs.lib.mapAttrsToList (name: text: {
          inherit name;
          path = pkgs.writeText (builtins.baseNameOf name) text;
        }) (import ../v3/packages/core/mr.nix)
      );
    in
    pkgs.runCommand "mr-history" { } ''
      export HOME="$TMPDIR/home"
      mkdir -p "$HOME"
      ${pkgs.neovim-unwrapped}/bin/nvim --headless -n -i NONE -u NONE -l ${./mr-history.lua} ${runtime}
      touch "$out"
    '';
}
