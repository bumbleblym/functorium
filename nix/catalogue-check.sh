# All Cabal suites are installed together. Attempt each one even if a
# sibling fails. An absent suite directory also fails the derivation.
set -eu
status=0
for suite in "$1"/libexec/*; do
  code=0
  "$suite" || code=$?
  echo "${suite##*/} exit=$code"
  if (( code )); then status=1; fi
done
exit "$status"
