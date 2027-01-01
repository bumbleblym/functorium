# Register real packages in opposite orders. Copying .conf files in reverse
# can still give the same directory enumeration on both runs.
cat > Dependencies.hs <<'HS'
module Dependencies where
import Data.Bifunctor.Assoc (assoc)
import Data.Tagged (Tagged(..), unTagged)

value :: Int
value = case assoc ((True, Tagged 42), False) of
  (_, (n, _)) -> unTagged n
HS
cat > Main.hs <<'HS'
{-# LANGUAGE TemplateHaskell #-}
module Main where
import Dependencies (value)
import Language.Haskell.TH.Syntax (lift)

main :: IO ()
main = print ($(lift value) == value)
HS

# Use the same source paths in two clean builds. The splice records both
# packages in Main's interfaces and the link steps consume the same units.
compileProbe() (
    dest=$1
    shift
    mkdir build
    cd build
    cp ../Dependencies.hs ../Main.hs .
    packageConfDir="$PWD/db"
    setupPackageConfDir="$PWD/setup"
    ghc-pkg init "$packageConfDir"
    for dep in "$@"; do
        ghc-pkg --package-db="$packageConfDir" register "$dep"/lib/ghc-*/lib/package.conf.d/*.conf
    done
    cp -R db setup
    ghc-pkg --package-db="$packageConfDir" dump | awk '$1 == "id:" {print $2}' > ids
    runHook postSetupCompilerEnvironment
    ghc-pkg --package-db="$packageConfDir" dump | awk '$1 == "id:" {print $2}' > ordered
    flags=(-hide-all-packages -package-db "$packageConfDir"
           -package base -package template-haskell -package assoc -package tagged)
    ghc "${flags[@]}" -j1 -fobject-determinism -dynamic-too -fPIC --make -no-link Main.hs
    ghc "${flags[@]}" -dynamic -shared Dependencies.dyn_o -o libProbe.so
    ghc "${flags[@]}" -dynamic Main.dyn_o Dependencies.dyn_o -o probe
    result=$(./probe)
    test "$result" = True
    cd ..
    mv build "$dest"
)
compileProbe forward "$assoc" "$tagged"
compileProbe reverse "$tagged" "$assoc"
test "$(wc -l < forward/ids)" -eq 2
if cmp -s forward/ids reverse/ids; then
    echo "Registration did not change order" >&2
    exit 1
fi
tac forward/ids | cmp - reverse/ids
status=0
for file in Main.hi Main.dyn_hi Dependencies.hi Dependencies.dyn_hi libProbe.so probe; do
    cmp "forward/$file" "reverse/$file" || status=1
done
test "$status" -eq 0

# These checks apply while the private cache workaround is in place.
LC_ALL=C sort forward/ids | cmp - forward/ordered
cmp forward/ordered reverse/ordered
cmp forward/db/package.cache reverse/db/package.cache
cmp forward/db/package.cache forward/setup/package.cache
cmp reverse/db/package.cache reverse/setup/package.cache
echo "Reversed registrations produced identical interfaces and linked binaries"
