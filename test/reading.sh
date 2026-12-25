#!/bin/sh
# Compare a reused Cabal tree with a fresh compilation under the same GHC.
# Keep this independent of the frontend stamp and the Nix package comparison.
set -eu
clean=$(mktemp -d)
trap 'rm -rf "$clean"' EXIT
target=exe:functorium-catalogue
cabal build "$target"
current=$(cabal list-bin "$target")
cabal build --builddir="$clean/build" "$target"
fresh=$(cabal list-bin --builddir="$clean/build" "$target")
"$current" > "$clean/incremental.json"
"$fresh" > "$clean/fresh.json"
cmp "$clean/incremental.json" "$clean/fresh.json"
echo "Clean and incremental catalogue exports agree byte for byte"
