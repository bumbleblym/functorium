# Select bytes from the actual unpacked Pages archive. Neither the revision
# stamp nor the derivation of the rest of the site belongs to this group.
{ engine, group, root ? ../. }:
let
  project = builtins.getFlake (toString ../.);
  system = builtins.currentSystem;
  pkgs = project.inputs.nixpkgs.legacyPackages.${system};
  runtime = project.packages.${system}."browser-node-${engine}";
  fs = pkgs.lib.fileset;
  # The server rejects a missing request and checks the reverse inclusion
  # at teardown. Include the reader modules imported by the test itself.
  assets = {
    coordinates = [
      "app.js" "appearance.js" "articles.js" "atlas.css" "atlas.js" "branches.js"
      "camera.js" "columns.js" "coordinates.js" "data.js" "edges.js" "facts.js"
      "formula.js" "guide.json" "hierarchy.js" "icons.js" "identities.js" "index.html"
      "labels.js" "laws.js" "light.js" "mark.svg" "markup.js" "model.js"
      "operations.css" "operations.js" "orion.json" "pluralize.js" "preferences.js"
      "settings.js" "sheet.js" "space.js" "start.js" "study.js" "style.css"
      "surfaces.js" "toggles.js" "views.json" "workspace.js"
    ];
  };
  files = map (file: root + "/dist/${file}") assets.${group} ++
    map (file: root + "/test/${file}.mjs") [ group "playwright" "authored" "counts" ];
in pkgs.runCommand "browser-${engine}-${group}" {
  src = fs.toSource { inherit root; fileset = fs.unions files; };
  FUNCTORIUM_CHECK_INPUTS = "1";
} ''
  export HOME="$TMPDIR/home" XDG_RUNTIME_DIR="$TMPDIR/run"
  mkdir -m700 "$HOME" "$XDG_RUNTIME_DIR"
  cd "$src"
  ${runtime}/bin/browser node test/${group}.mjs ${engine}
  touch "$out"
''
