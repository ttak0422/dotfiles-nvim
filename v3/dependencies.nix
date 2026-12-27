{ stable }:
_: prev:
let
  inherit (prev) lib;
  # Semgrep 1.187 declares mcp==1.29.0 and tomli~=2.4.0. Keep its Python
  # closure on the existing 26.11 input, which provides both versions.
  inherit (stable) python3Packages;
  version = "1.187.0";
  changelog = "https://github.com/semgrep/semgrep/blob/v${version}/CHANGELOG.md";
  srcHash = "sha256-dBEQPD8HNiDaF7DXxPqJFfN2Wqz9p4wyNU9rK6vfSc4=";
  pythonWheelTag = "cp310.cp311.cp312.cp313.cp314.py310.py311.py312.py313.py314";
  corePlatforms = {
    aarch64-darwin = {
      platform = "macosx_11_0_arm64";
      hash = "sha256-pEqPSGcZ5p/jjEUccLSAi+1VMrvLTCWo3QSnRhffzKA=";
    };
    aarch64-linux = {
      platform = "manylinux_2_34_aarch64";
      hash = "sha256-efCj3GNgf62kriIlWZq17vgAUSSoSEgUGE33KAWvz8A=";
    };
    x86_64-linux = {
      platform = "manylinux_2_34_x86_64";
      hash = "sha256-rRYO1Se9FTuWYWgUNmptF/RR03ur9132cFMnrt4MyL0=";
    };
  };

  semgrepCore = stable.semgrep.semgrep-core.overrideAttrs (old: {
    inherit version;
    src = prev.fetchPypi {
      pname = "semgrep";
      inherit version;
      format = "wheel";
      dist = pythonWheelTag;
      python = pythonWheelTag;
      inherit (corePlatforms.${prev.stdenv.hostPlatform.system}) platform hash;
    };
    meta = old.meta // {
      inherit changelog;
    };
  });
in
{
  # nixpkgs builds the gitlint-core distribution. The metadata check
  # looks up its PyPI name, while the executable remains "gitlint".
  gitlint = prev.gitlint.overridePythonAttrs (_: {
    pname = "gitlint-core";
  });

  # Remove this release override when the v3 nixpkgs pin packages 1.187.0+
  # with its declared MCP dependency. Do not relax mcp across its major API break.
  # https://github.com/semgrep/semgrep/blob/v1.187.0/cli/pyproject.toml
  semgrep = python3Packages.toPythonApplication (
    (python3Packages.semgrep.override {
      mcp = python3Packages.mcp_1;
      semgrep-core = semgrepCore;
    }).overridePythonAttrs
      (old: {
        inherit version;
        src = prev.fetchFromGitHub {
          owner = "semgrep";
          repo = "semgrep";
          tag = "v${version}";
          hash = srcHash;
        };
        # Keep upstream's executable lookup and missing-core behavior intact.
        # Install the shared native binary in the standard wheel layout instead
        # of rewriting Python sources to return its Nix store path unconditionally.
        postPatch = "";
        postInstall = (old.postInstall or "") + ''
          coreDir="$out/${python3Packages.python.sitePackages}/semgrep/bin"
          mkdir -p "$coreDir"
          ln -s ${lib.getExe semgrepCore} "$coreDir/semgrep-core"
          if [ -d ${semgrepCore}/bin/libs ]; then
            ln -s ${semgrepCore}/bin/libs "$coreDir/libs"
          fi
        '';
        pythonRelaxDeps = lib.remove "mcp" old.pythonRelaxDeps;
        dependencies = old.dependencies ++ [
          python3Packages.certifi
          python3Packages.structlog
        ];
        passthru = old.passthru // {
          # The release now includes generated interfaces directly.
          submodulesSubset = { };
          common = old.passthru.common // {
            inherit version srcHash pythonWheelTag;
            submodules = { };
            core = corePlatforms;
            meta = old.passthru.common.meta // {
              inherit changelog;
            };
          };
        };
        meta = old.meta // {
          inherit changelog;
        };
      })
  );

  # Nagi targets .NET 11. The pinned FsAutoComplete targets .NET 10.
  dotnet-sdk-combined =
    with prev.dotnetCorePackages;
    combinePackages [
      sdk_11_0
      sdk_10_0
    ];
}
