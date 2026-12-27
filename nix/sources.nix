# Package sources only. No compiled library, site or exporter as an input.
{ pkgs, readings }:
let
  inherit (pkgs) lib;
  hs = pkgs.haskellPackages;
  rows = (builtins.fromJSON (builtins.readFile readings)).readings;
  names = lib.unique (map (r: r.package) (builtins.filter (r: r ? module) rows));
  ghc = lib.splitVersion hs.ghc.version;
  # GHC's ProjectVersionForLib uses a zero-padded patch number.
  internal = lib.concatStrings [ (builtins.head ghc) "." (builtins.elemAt ghc 1)
    (lib.fixedWidthString 2 "0" (builtins.elemAt ghc 2)) ".0" ];
  sources = lib.genAttrs names (name:
    if name == "base" then "${hs.ghc.src}/libraries/base" else hs.${name}.src) // {
    ghc-internal = pkgs.fetchurl {
      url = "https://hackage-content.haskell.org/package/ghc-internal-${internal}/ghc-internal-${internal}.tar.gz";
      sha256 = "06feac5adc9875abc3a80eaceebfacbff6ec08253794bfcba51758722cdea096";
    };
  };
in pkgs.runCommand "functorium-source-check" { nativeBuildInputs = [ pkgs.python3 ]; } ''
  mkdir nix
  cp ${./source-check.py} nix/source-check.py
  python -B ${../test/sources.py}
  python -B nix/source-check.py ${readings} ${pkgs.writeText "package-sources.json" (builtins.toJSON sources)} > "$out"
  cat "$out"
''
