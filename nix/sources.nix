{ pkgs, exporter, packages, data, prover }:
let
  inherit (pkgs) lib;
  hs = pkgs.haskellPackages;
  ghc = lib.splitVersion hs.ghc.version;
  projectVersion = lib.concatStrings [ (builtins.head ghc) "." (builtins.elemAt ghc 1)
    (lib.fixedWidthString 2 "0" (builtins.elemAt ghc 2)) ];
  # A boot module's distribution and pin both come from the compiler source.
  packageSources = lib.genAttrs packages (name: hs.${name}.src) // {
    base = hs.ghc.src;
    ghc-internal = hs.ghc.src;
  };
  sources = packageSources // {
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
  locate = ./positions.json;
  json = name: x: pkgs.writeText name (builtins.toJSON x);
  # Commit to portable source inputs. Store paths of compiled executables
  # would make the same proof different on each architecture.
  footprint = json "source-footprint.json" {
    inherit prover;
    packages = lib.mapAttrs (_: src: src.outputHash or src.src.outputHash) packageSources;
    external = builtins.fromJSON (builtins.readFile ./editions.json);
  };
  fetch = pkgs.writeShellScript "source-fetch" ''
    export PATH=${lib.makeBinPath [ pkgs.coreutils pkgs.curl pkgs.libxml2 ]}
    export FUNCTORIUM_CA=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt
    ${builtins.readFile ./fetch.sh}
  '';
  extract = pkgs.writeShellScript "source-extract" ''
    export PATH=${lib.makeBinPath [ pkgs.mupdf pkgs.gnused ]}
    ${builtins.readFile ./extract.sh}
  '';
  # Resolve both tools together, even for a shell used only for inventory.
  tools = pkgs.runCommand "source-tools" { nativeBuildInputs = [ pkgs.makeWrapper ]; } ''
    makeWrapper ${exporter} "$out/bin/functorium-sources" \
      --set FUNCTORIUM_FETCH ${fetch} --set FUNCTORIUM_EXTRACT ${extract}
    BASH="$BASH" ${pkgs.nodejs_24}/bin/node ${./source-tools.mjs} ${exporter} \
      "$out/bin/functorium-sources" ${fetch} ${extract} \
      ${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt ${lib.getBin pkgs.mupdf}/bin/mutool
  '';
  # The planner uses the same typed inventory as CI. No source bodies
  # or paths to package trees occur in this output.
  plan = pkgs.runCommand "source-proof-plan" {} ''
    mkdir "$out"
    cd ${data}
    ${exporter} --subjects > "$out/subjects.json"
    cp ${footprint} "$out/footprint.json"
    ln -s ${tools}/bin/functorium-sources "$out/reader"
  '';
  # The planner passes just one source as a value, never a dependency on
  # the full inventory, its positions or another source's proof checksum.
  proofFor = observed: part:
    let
      inherit (part) subject edition windows;
      roots = lib.optionalAttrs (edition ? package) {
        ${edition.package} = unpack edition.package sources.${edition.package};
      };
      proof = json "proof-manifest.json" [
        "${reader}/bin/source-info" roots (json "context.json" windows)
        (if edition ? package then "" else builtins.path {
          name = "external-edition.json";
          path = /. + part.file;
          recursive = false;
          sha256 = edition.sha256;
        })
      ];
    in pkgs.runCommand "quotation-proof" {
      FUNCTORIUM_PROOF = proof;
      inherit (part) prover;
    } ''
      mkdir "$out"
      echo ${lib.escapeShellArg part.key} > "$out/key"
      ${exporter} ${if observed then "--observed" else "--prove"} ${json "source.json" subject} > "$out/positions.json"
    '';
in pkgs.runCommand "functorium-source-check" {
  passthru = { inherit reader locate tools plan proofFor prover; };
  inherit projectVersion;
} ''
  ${exporter} --source-controls ${reader}/bin/source-info
  ${pkgs.python3}/bin/python -B ${./source_proofs.py} ${plan}/subjects.json ${footprint} \
    ${./windows.json} ${locate} ${./source-proofs.json}
  touch "$out"
''
