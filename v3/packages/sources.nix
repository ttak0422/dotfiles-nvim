{ pkgs, inputs' }:
let
  inherit (pkgs) lib stdenv vimUtils;
  # Keep pinned source downloads in fixed-output derivations, not evaluation.
  # The graph and editor profiles use the same plugin output identities.
  sources = builtins.mapAttrs (_: source: source { inherit pkgs; }) (
    import ../../npins-sources.nix ../npins
  );
  getSrc = name: builtins.getAttr name sources;
  buildPlugin = name: source: {
    name = builtins.replaceStrings [ "." ] [ "-" ] name;
    value = vimUtils.buildVimPlugin {
      pname = builtins.replaceStrings [ "." ] [ "-" ] name;
      version = source.revision;
      src = source;
      doCheck = false;
    };
  };
  plugins = lib.mapAttrs' buildPlugin sources;
in
plugins
// {
  hud-nvim = plugins.hud-nvim.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ../patches/hud-nvim-modified.patch ];
  });

  komado-nvim = plugins.komado-nvim.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ../patches/komado-nvim-buffer.patch ];
  });

  # Keep the parser/query versions paired with the pinned nixpkgs grammars.
  nvim-treesitter = pkgs.vimPlugins.nvim-treesitter.overrideAttrs {
    runtimeDeps = [ pkgs.tree-sitter ];
  };
  cmp_luasnip = pkgs.vimPlugins.cmp_luasnip;
  goda-skk = import ./skk/package.nix { inherit pkgs sources; };

  LuaSnip = vimUtils.buildVimPlugin rec {
    pname = "LuaSnip";
    version = src.revision;
    src = getSrc pname;
    nativeBuildInputs = [ pkgs.gcc ];
    buildPhase = ''
      ${lib.optionalString stdenv.hostPlatform.isDarwin "LUA_LDLIBS='-undefined dynamic_lookup -all_load'"}
      JSREGEXP_PATH=deps/jsregexp
      make "INCLUDE_DIR=-I $PWD/deps/lua51_include" LDLIBS="$LUA_LDLIBS" -C $JSREGEXP_PATH
      cp $JSREGEXP_PATH/jsregexp.so lua/luasnip-jsregexp.so
    '';
  };

  telescope-fzf-native-nvim = vimUtils.buildVimPlugin rec {
    pname = "telescope-fzf-native-nvim";
    version = src.revision;
    src = getSrc "telescope-fzf-native.nvim";
    buildPhase = "make";
  };

  # Native packages use the pinned v3 inputs.
  inherit (inputs'.v3-pterm.packages) pterm pterm-daemon;
  inherit (inputs'.v3-meian.packages) meian;
  inherit (inputs'.v3-glyph.packages) glyph;
  inherit (inputs'.v3-slackbuf.packages) slackbuf;
  inherit (inputs'.v3-track.packages) track track-cli;
}
