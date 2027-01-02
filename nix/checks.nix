# Project check metadata without forcing the derivations. Nix decides the
# dependency order. The graph controls use requires as an independent oracle.
builtins.mapAttrs (name: check: {
  lane = check.lane or "native";
  rebuild = check.rebuild or name;
  alsoRebuild = check.alsoRebuild or [];
  requires = check.requires or [];
})
