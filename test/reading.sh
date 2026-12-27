#!/bin/sh
# Compare the normal Cabal tree, a clean full build, and the same build
# with just the reading splice rerun against already loaded interfaces.
set -eu
clean=$(mktemp -d)
trap 'rm -rf "$clean"' EXIT
target=exe:functorium-catalogue
cabal build "$target"
"$(cabal list-bin "$target")" > "$clean/incremental.json"

# Work in a private source tree so a failed probe cannot leave an edit.
cp -R app src test functorium.cabal cabal.project LICENSE README.md THIRD_PARTY_NOTICES.txt "$clean/"
mkdir "$clean/web"
cp web/renames.json "$clean/web/"
for config in cabal.project.local cabal.project.freeze; do
    if [ -f "$config" ]; then cp "$config" "$clean/"; fi
done
cd "$clean"
cabal build all
"$(cabal list-bin "$target")" > fresh.json
cmp incremental.json fresh.json

# Cabal hashes the source as well as checking mtime. A timestamp alone
# can report "Up to date" without executing any Template Haskell.
reading=src/evidence/Functorium/Reading.hs
touch "$reading"
printf '\n-- Recheck instance discovery after a full build.\n' >> "$reading"
if ! cabal build "$target" > rebuild.log 2>&1; then
    cat rebuild.log >&2
    exit 1
fi
cat rebuild.log
"$(cabal list-bin "$target")" > rebuilt.json
cmp fresh.json rebuilt.json
awk '/] Compiling / { count++; if ($0 ~ /] Compiling Functorium\.Reading /) reading++ }
     /^Reading: / { splice++ }
     END { if (count != 1 || reading != 1 || splice != 1) {
         print "Expected only Functorium.Reading to recompile and run its splice"
         exit 1
     } }' rebuild.log
echo "Clean, incremental and Reading-only exports agree byte for byte"
