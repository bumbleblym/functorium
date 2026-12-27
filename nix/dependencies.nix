# A pure projection of this project's Cabal fields. Avoid building a
# generator during flake evaluation (including for foreign systems).
{ lib, ghc, text }:
let
  inherit (builtins) match elemAt head;
  lines = lib.splitString "\n" text;
  step = state: line:
    let
      stanza = match "(library|executable|test-suite|common)([ ]+([^ ]+))?" line;
      field = match "  +([a-z-]+): *(.*)" line;
      cond = match "  if impl\\(ghc (>=|<) ([0-9.]+)\\)" line;
      key = if field == null then state.key else head field;
      body = if field == null then line else elemAt field 1;
      active = lib.hasPrefix "  " line && (!lib.hasPrefix "    " line || state.active);
      dep = item:
        let m = match "[ ]*([a-zA-Z0-9-]+)([ ]+[<>=&0-9. ]+)?" item;
        in if m == null then throw "Unsupported dependency: ${item}" else head m;
      values = map dep (builtins.filter (s: lib.trim s != "") (lib.splitString "," body));
      group = state.group;
    in if lib.trim line == "" || lib.hasPrefix "--" (lib.trim line) then state
       else if stanza != null then state // {
         group = if head stanza == "common" then elemAt stanza 2 else head stanza;
         key = ""; active = true;
       }
       else if cond != null then state // {
         active = (head cond == ">=") == lib.versionAtLeast ghc (elemAt cond 1);
         key = "";
       }
       else if match "  +(if .*|else)" line != null then throw "Unsupported Cabal conditional: ${line}"
       else if !active || !(builtins.elem key [ "build-depends" "import" ])
         then state // { inherit key; }
       else state // {
         inherit key;
         groups = state.groups // {
           ${group} = (state.groups.${group} or []) ++
             (if key == "import" then lib.concatMap (k: state.groups.${k}) values else values);
         };
       };
  result = lib.foldl' step { group = ""; key = ""; groups = {}; active = true; } lines;
in lib.mapAttrs (_: lib.unique) result.groups
