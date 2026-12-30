{
  nixConfig = {
    extra-substituters = [
      "https://nix-community.cachix.org"
      "https://ttak0422.cachix.org"
      "https://ttak0422-pterm.cachix.org"
    ];
    extra-trusted-public-keys = [
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      "ttak0422.cachix.org-1:8+SW9jr2e4ieB9eaXAiuoS2wKnTqiMf30XdOi6hTIu8="
      "ttak0422-pterm.cachix.org-1:s0zSh4J7l8NrisVESCYNxcSw7rz2vLsGa5fh+E42NDY="
    ];
    extra-experimental-features = "nix-command flakes";
  };

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs?ref=nixos-unstable";
    nixpkgs-stable.url = "github:nixos/nixpkgs/nixos-26.11";
    systems.url = "github:nix-systems/default";
    flake-parts.url = "github:hercules-ci/flake-parts";
    nix-vscode-extensions = {
      url = "github:nix-community/nix-vscode-extensions";
      inputs.nixpkgs.follows = "nixpkgs-stable";
    };

    git-worktree-runner = {
      url = "github:coderabbitai/git-worktree-runner";
      flake = false;
    };

    skk-dict = {
      url = "github:skk-dev/dict";
      flake = false;
    };

    # javaPackages
    junit-console = {
      # Run the console on JDK 17+ (the default project JDK is 21).
      # It can still discover tests compiled for Java 8 and 11.
      url = "https://repo.maven.apache.org/maven2/org/junit/platform/junit-platform-console-standalone/6.1.3/junit-platform-console-standalone-6.1.3.jar";
      flake = false;
    };
    jol = {
      url = "https://repo.maven.apache.org/maven2/org/openjdk/jol/jol-cli/0.17/jol-cli-0.17-full.jar";
      flake = false;
    };

    divine = {
      url = "github:ttak0422/divine";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.nixpkgs-stable.follows = "nixpkgs-stable";
    };

    v3-glyph = {
      url = "github:ttak0422/glyph.nvim";
      inputs.nixpkgs.follows = "v3-nixpkgs";
    };

    v3-mcp-hub = {
      url = "github:ravitemer/mcp-hub";
      inputs.nixpkgs.follows = "nixpkgs-stable";
    };
    v3-mimori = {
      url = "github:ttak0422/mimori";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    v3-meian = {
      url = "github:ttak0422/meian.nvim";
      inputs.nixpkgs.follows = "nixpkgs-stable";
    };
    v3-nagi.url = "github:ttak0422/nagi";
    v3-nixpkgs.url = "github:nixos/nixpkgs?ref=nixos-unstable";
    v3-pterm.url = "github:ttak0422/pterm";
    v3-slackbuf = {
      url = "github:ttak0422/slackbuf.nvim";
      inputs.nixpkgs.follows = "v3-nixpkgs";
    };
    v3-track = {
      url = "github:ttak0422/track";
      inputs.nixpkgs.follows = "v3-nixpkgs";
    };
  };

  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } ({ withSystem, ... }: {
      systems = builtins.filter (system: system != "x86_64-darwin") (import inputs.systems);
      perSystem =
        {
          inputs',
          system,
          pkgs,
          lib,
          ...
        }:
        let
          regressionChecks = import ./tests/checks.nix { inherit pkgs; } // {
            inherit (v3Pkgs) git-gtr;
          };
          v3Base = import inputs.v3-nixpkgs { inherit system; };
          v3Pkgs = import inputs.v3-nixpkgs {
            inherit system;
            overlays = (import ./overlays.nix { inherit inputs inputs'; }) ++ [
              (import ./v3/dependencies.nix { stable = inputs'.nixpkgs-stable.legacyPackages; })
              (_: _: {
                # Keep editor and language-server closures on the pinned upstream recipes.
                inherit (v3Base) neovim-unwrapped jdt-language-server;
              })
            ];
            config.allowUnfreePredicate =
              pkg:
              builtins.elem (lib.getName pkg) [
                "copilot-language-server"
                "intellij-idea"
                "terraform"
              ];
          };
          v3Configurations = lib.genAttrs [ "default" "biz" "nagi" "neovide" "neovide-biz" ] (environment:
            import (./v3/environments + "/${environment}.nix") {
              pkgs = v3Pkgs;
              inherit inputs';
            }
          );
          v3Bundles = lib.mapAttrs (_: configuration: inputs.divine.lib.mkBundle {
            pkgs = v3Pkgs;
            inherit configuration;
          }) v3Configurations;
          v3Bundle = v3Bundles.default;
          v3Graph = inputs.divine.lib.mkGraph {
            # Render on the host, but always describe the Apple Silicon editor.
            pkgs = v3Pkgs;
            configuration = withSystem "aarch64-darwin" ({ v3Configuration, ... }: v3Configuration);
          };
          v3GraphApp = v3Pkgs.writeShellApplication {
            name = "v3-default-graph";
            runtimeInputs = [ v3Pkgs.coreutils ];
            text = ''
              if [[ "''${1:-}" == "--help" || "''${1:-}" == "-h" ]]; then
                printf 'Usage: nix run .#v3/graph -- [OUTPUT.html]\n'
                printf 'Write the v3/default dependency graph (default: v3-default-graph.html).\n'
                printf 'Existing files are never overwritten. No browser is opened.\n'
                exit 0
              fi
              if (( $# > 1 )); then
                echo "Expected at most one output path; see --help." >&2
                exit 2
              fi
              output="''${1:-v3-default-graph.html}"
              if [[ -e "$output" || -L "$output" ]]; then
                printf 'Refusing to overwrite: %s\n' "$output" >&2
                exit 1
              fi
              # Keep the regular-file race protected after the explicit path check.
              set -o noclobber
              cat ${v3Graph} > "$output"
              printf '%s\n' "$output"
            '';
          };
          v3Editors = lib.mapAttrs (environment: bundle:
            v3Pkgs.writeShellScriptBin "nvim" ''
              # Meian uses macOS defaults; retain Nix tools before the OS fallback.
              export PATH="$PATH:/usr/bin"
              export NVIM_APPNAME=nvim-v3-${environment}
              export NVIM_V3_INIT=${bundle}/init.lua
              exec ${v3Pkgs.neovim-unwrapped}/bin/nvim -u ${bundle}/init.lua "$@"
            ''
          ) v3Bundles;
          v3Neovim = v3Editors.default;
          v3Nagi = v3Pkgs.writeShellScript "nagi-v3" ''
            export NAGI_NVIM=${v3Editors.nagi}/bin/nvim
            exec ${lib.getExe inputs'.v3-nagi.packages.default} "$@"
          '';
          v3Neovide = v3Pkgs.writeShellScript "neovide-v3" ''
            exec ${v3Pkgs.neovide}/bin/neovide --neovim-bin ${v3Editors.neovide}/bin/nvim "$@"
          '';

        in
        {
          _module.args.v3Configuration = v3Configurations.default;
          packages = {
            # Also expose the CLI to flakes consuming dotfiles-nvim, on every
            # supported system, independently of the macOS-only Neovim profile.
            inherit (v3Pkgs) git-gtr;
            "v3/graph" = v3Graph;
          } // lib.optionalAttrs (system == "aarch64-darwin") {
            "v3/default" = v3Neovim;
            "v3/hobby" = v3Neovim;
            "v3/biz" = v3Editors.biz;
            "v3/bundle" = v3Bundle;
            "v3/nagi" = v3Editors.nagi;
            "v3/neovide" = v3Editors.neovide;
            "v3/neovide-biz" = v3Editors.neovide-biz;
          };
          apps = lib.optionalAttrs (system == "aarch64-darwin") {
            "v3/nagi" = {
              type = "app";
              program = toString v3Nagi;
            };
            "v3/neovide" = {
              type = "app";
              program = "${v3Neovide}";
            };
            "v3/graph" = {
              type = "app";
              program = lib.getExe v3GraphApp;
            };
          };
          _module.args.pkgs = import inputs.nixpkgs {
            inherit system;
            overlays = import ./overlays.nix { inherit inputs inputs'; };
            config.allowUnfreePredicate =
              pkg:
              builtins.elem (lib.getName pkg) [
                "copilot-language-server"
                "terraform"
              ];
          };
          # CI selects only these pre-existing focused checks. Keeping a separate
          # output avoids evaluating the full v3 packages or v3 inline checks.
          legacyPackages.ci-checks = pkgs.linkFarm "dotfiles-nvim-ci-checks" (
            lib.mapAttrsToList (name: path: { inherit name path; }) regressionChecks
          );
          checks =
            regressionChecks
            // (lib.optionalAttrs (system == "aarch64-darwin") (
              lib.foldlAttrs (checks: environment: configuration:
                checks // lib.mapAttrs' (name: value:
                  lib.nameValuePair (if environment == "default" then name else "${environment}-${name}") value
                ) (inputs.divine.lib.mkChecks {
                  pkgs = v3Pkgs;
                  inherit configuration;
                  bundle = v3Bundles.${environment};
                  neovim = v3Editors.${environment};
                })
              ) {} v3Configurations
              // {
                nagi-markdown-preview = (import ./v3/packages/plugin-check.nix {
                  name = "nagi-markdown-preview";
                  ui = true;
                  preInit = ''
                    vim.opt.runtimepath:append("${inputs.v3-nagi}/src/Nagi/Runtime")
                    require("nagi.bootstrap")(nil, {
                      markdown_auto = true,
                      markdown_heading_scale = { h1 = 1, h2 = 1, h3 = 1, h4 = 1, h5 = 1, h6 = 1 },
                    })
                  '';
                  script = builtins.readFile ./v3/packages/checks/nagi-markdown-preview.lua;
                }) {
                  pkgs = v3Pkgs;
                  bundle = v3Bundles.nagi;
                  neovim = v3Editors.nagi;
                };
              }
            ));
          devShells.default = pkgs.mkShell {
            packages = [ pkgs.npins ];
          };
        };
    });
}
