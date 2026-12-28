# Setup haddock resets dist/package.conf.inplace before invoking our
# renderer. Snapshot the completed tree before either phase starts. Tests
# run from that snapshot, documentation and installation in the original.
catalogueTestRoot=$(mktemp -d)
cp -a --reflink=auto . "$catalogueTestRoot"

# Each runs outside a conditional so errexit also applies inside the phase.
(
  set -e
  cd "$catalogueTestRoot"
  TIMEFORMAT='Catalogue tests took %3R seconds'
  time eval "$catalogueTests"
) &
testPid=$!
(
  set -e
  TIMEFORMAT='Catalogue Haddock took %3R seconds'
  time runPhase haddockPhase
) &
docPid=$!

# Reap both even if the first failed. Report both statuses before install.
testStatus=0
docStatus=0
wait "$testPid" || testStatus=$?
wait "$docPid" || docStatus=$?
echo "Catalogue tests exit=$testStatus, Haddock exit=$docStatus"
(( testStatus == 0 && docStatus == 0 ))
