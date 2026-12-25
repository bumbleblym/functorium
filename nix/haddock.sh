# Cabal resolves dependencies in order. Each invocation of Haddock reads
# the compiled libraries and writes a distinct set of pages and interfaces.
# Save the original flags and temporary inputs before Setup removes them.
set -euo pipefail
if [[ $1 != @* ]]; then
  exec haddock "$@"
fi
response=${1:1}
shift
job=$(mktemp -d dist/haddock-jobs/job.XXXXXX)
while IFS= read -r arg || [[ -n $arg ]]; do
  case "$arg" in
    --prologue=*)
      cp "${arg#*=}" "$job/prologue"
      arg="--prologue=$job/prologue" ;;
    --optghc=dist/haddock-objs-*|--optghc=dist/haddock-his-*)
      # Cabal reuses PID-based paths. Transfer each directory to its
      # own job without a second copy of the object and interface trees.
      dir=${arg#*=}
      mv "$dir" "$job/"
      mkdir "$dir"
      arg="--optghc=$job/${dir##*/}" ;;
  esac
  printf '%s\n' "$arg"
done < "$response" > "$job/args"
printf '%s\0' "@$job/args" "$@" > "$job/command"
