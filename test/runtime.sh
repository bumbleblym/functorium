#!/usr/bin/env bash
# Run the installed exporter on damaged copies of its run-time inputs.
# Every failure must identify the file we replaced. A cached splice or
# an unrelated missing input cannot satisfy the control.
set -euo pipefail
exporter=$1
root=$(cd "${FUNCTORIUM_DATA:-.}" && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch"/src/{laws,Functorium,evidence} "$scratch"/web
files=(src/Functorium/{findings,review,journey}.json src/laws/{judgements,readings,passage-migration}.json
       src/evidence/exclusions.jsonl web/renames.json flake.lock)
for file in "${files[@]}"; do
  ln -s "$root/$file" "$scratch/$file"
done
for file in "${files[@]}"; do
  rm "$scratch/$file"
  echo false > "$scratch/$file"
  if FUNCTORIUM_DATA=$scratch "$exporter" > /dev/null 2> "$scratch/error"; then
    echo "Exporter ignored invalid $file" >&2
    exit 1
  fi
  if ! grep -Fq "$file" "$scratch/error"; then
    echo "Expected failure in $file" >&2
    cat "$scratch/error" >&2
    exit 1
  fi
  rm "$scratch/$file"
  ln -s "$root/$file" "$scratch/$file"
done
