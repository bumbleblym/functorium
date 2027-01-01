# The reader needs the compiler's lexer and Cabal parser, but no application library.
{ pkgs, readings }:
let
  inherit (pkgs) lib;
  hs = pkgs.haskellPackages;
  record = builtins.fromJSON (builtins.readFile readings);
  packages = lib.unique (map (r: r.package) (builtins.filter (r: r ? module) record.readings));
  ghc = lib.splitVersion hs.ghc.version;
  projectVersion = lib.concatStrings [ (builtins.head ghc) "." (builtins.elemAt ghc 1)
    (lib.fixedWidthString 2 "0" (builtins.elemAt ghc 2)) ];
  sources = lib.genAttrs packages (name: hs.${name}.src) // {
    base = "${hs.ghc.src}/libraries/base";
    ghc-internal = "${hs.ghc.src}/libraries/ghc-internal";
  };
  reader = pkgs.runCommand "source-info" { nativeBuildInputs = [ hs.ghc ]; } ''
    mkdir -p "$out/bin"
    ghc -Wall -dynamic -package ghc -package Cabal -outputdir . ${./Source.hs} -o "$out/bin/source-info"
  '';
in pkgs.runCommand "functorium-source-check" {
  nativeBuildInputs = [ pkgs.python3 reader ];
  passthru = { inherit reader; };
  inherit projectVersion;
} ''
  mkdir nix
  cp ${./windows.json} nix/windows.json
  cp ${./windows.py} nix/windows.py
  cp ${./record.py} nix/record.py
  cp ${./source-check.py} nix/source-check.py
  python -B ${../test/sources.py}
  python -B nix/source-check.py ${readings} ${pkgs.writeText "package-sources.json" (builtins.toJSON sources)} > "$out"
  cat "$out"
''
