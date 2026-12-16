{ pkgs, inputs' }:
let
  shared = import ./shared.nix {
    inherit pkgs inputs';
    environment = "nagi";
  };
in
shared // {
  startupConfig = shared.startupConfig + ''
    if vim.g.nagi then
      vim.o.guifont = "PlemolJP Console NF:h15"
    end
  '';
}
