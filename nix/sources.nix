# The source exporter shares the law record's decoders. Its runtime
# inputs are independent of the compiler and the site's publication.
{ pkgs, exporter, packages, data }:
let
  inherit (pkgs) lib;
  hs = pkgs.haskellPackages;
  ghc = lib.splitVersion hs.ghc.version;
  projectVersion = lib.concatStrings [ (builtins.head ghc) "." (builtins.elemAt ghc 1)
    (lib.fixedWidthString 2 "0" (builtins.elemAt ghc 2)) ];
  # Supply the declared ecosystem. The typed record selects its own
  # dependencies, including the boot libraries behind public re-exports.
  sources = lib.genAttrs packages (name: hs.${name}.src) // {
    base = "${hs.ghc.src}/libraries/base";
    ghc-internal = "${hs.ghc.src}/libraries/ghc-internal";
  };
  unpack = name: src: pkgs.runCommand "source-${name}" {} ''
    mkdir "$out"
    if [[ -d ${src} ]]; then
      cp -r ${src}/. "$out/"
    else
      tar -xf ${src} --strip-components=1 -C "$out"
    fi
    cabal="$out/${name}.cabal"
    if [[ ! -f "$cabal" ]]; then
      sed 's/@ProjectVersionForLib@/${projectVersion}/g' "$cabal.in" > "$cabal"
    fi
  '';
  reader = pkgs.runCommand "source-info" { nativeBuildInputs = [ hs.ghc ]; } ''
    mkdir -p "$out/bin"
    ghc -Wall -dynamic -package ghc -package Cabal -outputdir . ${./Source.hs} -o "$out/bin/source-info"
  '';
  certificates = ''
    export SSL_CERT_FILE="${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
    if [[ -s "''${NIX_SSL_CERT_FILE:-}" && -r "$NIX_SSL_CERT_FILE" ]]; then
      cat "$SSL_CERT_FILE" "$NIX_SSL_CERT_FILE" > "$TMPDIR/roots.crt"
      export SSL_CERT_FILE="$TMPDIR/roots.crt"
    fi
  '';
  digest = "841ebda5649d42aefb15eabffc661acb7065926aa49e436d66cfb631fb958c71";
  file = "external-editions.json";
  transport = pkgs.writeShellScript "transport" ''
    exec ${pkgs.python3.withPackages (p: [ p.pymupdf ])}/bin/python -B ${./transport.py} "$@"
  '';
  collect = pkgs.writeShellScript "collect-editions" ''
    set -euo pipefail
    cd ${data}
    export FUNCTORIUM_FETCH=${transport}
    ${exporter} --bundle | ${transport} format
  '';
  # A hosted runner may trust issuers absent from the sandbox. Fetch
  # with the same exporter and check the exact fixed-output path.
  installEdition = get: hash: pkgs.writeShellScriptBin "fetch-editions" ''
    set -eu
    expected=$(nix-store --print-fixed-path sha256 ${hash} ${file})
    if nix-store --check-validity "$expected" 2>/dev/null; then exit 0; fi
    dir=$(mktemp -d)
    trap 'rm -rf "$dir"' EXIT
    ${get} > "$dir/${file}"
    stored=$(nix-store --add-fixed sha256 "$dir/${file}")
    if [[ "$stored" != "$expected" ]]; then
      echo "Source edition changed. Expected $expected, got $stored" >&2
      exit 1
    fi
  '';
  fetch = installEdition collect digest;
  control = text: installEdition "printf '%s' ${lib.escapeShellArg text}" (builtins.hashString "sha256" "pinned");
  external = pkgs.runCommand file {
    impureEnvVars = lib.fetchers.proxyImpureEnvVars;
    outputHashAlgo = "sha256";
    outputHash = digest;
  } ''
    ${certificates}
    ${collect} > "$out"
  '';
  manifest = pkgs.writeText "source-manifest.json" (builtins.toJSON [
    "${reader}/bin/source-info" (lib.mapAttrs unpack sources) ./windows.json external
  ]);
  locate = ./positions.json;
  footprint = pkgs.writeText "source-footprint.json" (builtins.toJSON {
    prover = map (builtins.hashFile "sha256") [
      ../flake.lock ./Source.hs ./transport.py ./sources.nix ./receipts.py
      ../src/laws/source/Main.hs ../src/laws/Functorium/Law/Source.hs
      ../src/laws/Functorium/Law/Locate.hs ../src/laws/Functorium/Law/Reading.hs
    ];
    editions = { inherit digest; packages = lib.mapAttrs (_: src: src.outputHash or src.src.outputHash)
      (lib.genAttrs packages (name: hs.${name}.src) // { ghc = hs.ghc.src; }); };
  });
  proof = pkgs.runCommand "local-source-proof" {
    FUNCTORIUM_PROOF = manifest;
    FUNCTORIUM_LOCATE = locate;
  } ''
    cd ${data}
    ${exporter} --source-check > "$TMPDIR/verified"
    ${exporter} --subjects > "$TMPDIR/subjects"
    ${pkgs.python3}/bin/python -B ${./receipts.py} record ${footprint} "$TMPDIR/subjects" \
      ${./windows.json} ${locate} "$TMPDIR/verified" > "$out"
  '';
in pkgs.runCommand "functorium-source-check" {
  nativeBuildInputs = [ pkgs.nix ];
  passthru = { inherit reader locate proof fetch transport manifest; };
  inherit projectVersion;
  FUNCTORIUM_LOCATE = locate;
} ''
  # A daemon can pass a host path that is not mounted in the sandbox.
  ( export NIX_SSL_CERT_FILE="$TMPDIR/unmounted.crt"
    ${certificates}
    test -s "$SSL_CERT_FILE"
  )
  # Drive the real fixed-output installer against a disposable Nix store.
  export NIX_REMOTE="local?root=$TMPDIR/store"
  export NIX_CONFIG="build-users-group ="
  if ${control "changed"}/bin/fetch-editions 2> error; then
    echo "Accepted an unpinned external edition" >&2
    exit 1
  fi
  grep -qF "Source edition changed." error
  ${control "pinned"}/bin/fetch-editions
  cd ${data}
  ${exporter} --source-controls ${reader}/bin/source-info
  ${exporter} --subjects > "$TMPDIR/subjects"
  ${pkgs.python3}/bin/python -B ${./receipts.py} check ${footprint} "$TMPDIR/subjects" \
    ${./windows.json} ${locate} ${./receipts.json}
  touch "$out"
''
