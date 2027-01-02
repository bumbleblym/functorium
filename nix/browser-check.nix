# Expand the observed request roots against this exact Pages archive.
# The graph traversal can see the whole site. Its result selects the
# only files the individual checks can see or depend on.
{ engine, group ? null, root ? ../. }:
let
  project = builtins.getFlake ("git+file://" + toString ../.);
  system = builtins.currentSystem;
  pkgs = project.inputs.nixpkgs.legacyPackages.${system};
  runtime = project.packages.${system}."browser-node-${engine}";
  fs = pkgs.lib.fileset;
  graph = pkgs.runCommandLocal "browser-imports.json" {
    src = fs.toSource { inherit root; fileset = fs.unions [
      (root + "/dist")
      (fs.fileFilter (f: f.hasExt "mjs" || f.hasExt "html" || f.hasExt "json") (root + "/test"))
    ]; };
  } ''
    cd "$src"
    ${pkgs.nodejs_24}/bin/node --experimental-vm-modules test/inputs.mjs > "$out"
  '';
  inputs = builtins.fromJSON (builtins.readFile graph);
  check = name: data: pkgs.runCommand "browser-${engine}-${name}" {
    src = fs.toSource {
      inherit root;
      fileset = fs.unions (map (file: root + "/${file}") data.files);
    };
    FUNCTORIUM_REQUESTS = builtins.toJSON data.requests;
  } ''
    export HOME="$TMPDIR/home" XDG_RUNTIME_DIR="$TMPDIR/run"
    mkdir -m700 "$HOME" "$XDG_RUNTIME_DIR"
    cd "$src"
    set -o pipefail
    ${runtime}/bin/browser node ${if name == "native" then "test/native.mjs" else
      "test/group.mjs ${engine} ${name}"} | tee "$TMPDIR/check.log"
    test "$(grep -Fxc 'Harness finished ${engine} ${name}' "$TMPDIR/check.log")" = 1
    touch "$out"
  '';
  selected = if engine == "chrome" then { native = inputs.native; }
    else builtins.removeAttrs inputs [ "native" ];
  checks = builtins.mapAttrs check selected;
in if group == null then { paths = builtins.mapAttrs (_: drv: drv.drvPath) checks; } else checks.${group}
