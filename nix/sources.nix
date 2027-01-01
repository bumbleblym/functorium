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
  manifest = pkgs.writeText "package-sources.json" (builtins.toJSON sources);
  documents = map (r: r.document) (builtins.filter
    (r: r ? document && !(builtins.elem r.document.pin.kind [ "release" "releaseFile" "moduleSource" ]))
    (record.readings ++ record.archive));
  scripts = lib.fileset.toSource { root = ./.; fileset = lib.fileset.unions
    [ ./record.py ./windows.py ./windows.json ./source-check.py ./external.py ]; };
  certificates = ''
    export SSL_CERT_FILE="${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
    if [[ -s "''${NIX_SSL_CERT_FILE:-}" && -r "$NIX_SSL_CERT_FILE" ]]; then
      cat "$SSL_CERT_FILE" "$NIX_SSL_CERT_FILE" > "$TMPDIR/roots.crt"
      export SSL_CERT_FILE="$TMPDIR/roots.crt"
    fi
  '';
  # Only pinned texts enter the locator. Live checks fetch the sources
  # again and compare the reviewed windows independently.
  external = pkgs.runCommand "external-editions.json" {
    nativeBuildInputs = [ (pkgs.python3.withPackages (p: [ p.pymupdf ])) ];
    impureEnvVars = lib.fetchers.proxyImpureEnvVars;
    outputHashAlgo = "sha256";
    outputHash = "841ebda5649d42aefb15eabffc661acb7065926aa49e436d66cfb631fb958c71";
  } ''
    ${certificates}
    python -B ${scripts}/external.py --bundle ${pkgs.writeText "documents.json" (builtins.toJSON documents)} > "$out"
  '';
  locate = pkgs.writeShellScript "locate-readings" ''
    export PATH=${reader}/bin:$PATH
    export projectVersion=${projectVersion}
    exec ${pkgs.python3}/bin/python -B ${scripts}/source-check.py --locate "$1" ${manifest} ${external}
  '';
in pkgs.runCommand "functorium-source-check" {
  nativeBuildInputs = [ pkgs.python3 reader ];
  passthru = { inherit reader locate external; };
  inherit projectVersion;
} ''
  # A daemon can pass a host path that is not mounted in the sandbox.
  ( export NIX_SSL_CERT_FILE="$TMPDIR/unmounted.crt"
    ${certificates}
    test -s "$SSL_CERT_FILE"
  )
  mkdir nix
  cp ${./windows.json} nix/windows.json
  cp ${./windows.py} nix/windows.py
  cp ${./record.py} nix/record.py
  cp ${./source-check.py} nix/source-check.py
  python -B ${../test/sources.py}
  python -B nix/source-check.py ${readings} ${manifest} > "$out"
  cat "$out"
''
