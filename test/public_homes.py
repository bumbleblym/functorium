"""Check the declaration splice with two installed units exposing one module."""

from pathlib import Path
import os
import shutil
import subprocess
import tempfile


def check(root):
    evidence = Path("src/evidence")
    for file in ["import-modules", "ImportModules.hs", "Functorium/ClassNames.hs"]:
        (root / file).parent.mkdir(exist_ok=True)
        shutil.copy(evidence / file, root / file)
    (root / "functorium-evidence.cabal").write_text("common ecosystem\n  build-depends: probe-root\n")

    def run(*command, **options):
        return subprocess.run(command, cwd=root, text=True, check=True, **options)

    module = "Probe.Internal.Shared"
    db = root / "packages"
    run("ghc-pkg", "init", db)
    base = run("ghc-pkg", "field", "base", "id", "--simple-output", stdout=subprocess.PIPE).stdout.strip()

    def register(unit, name, version, exports, depends):
        run("ghc-pkg", "--package-db", db, "register", "-", input=f"""name: {name}
version: {version}
id: {unit}
key: {unit}
exposed: False
exposed-modules: {exports}
import-dirs: {root / unit}
depends: {depends}
""")

    for version in ("1", "2"):
        unit = "twins-" + version
        source = root / (unit + ".hs")
        source.write_text(f"module {module} where\nclass Sample a where value :: a -> a\n")
        run("ghc", "-v0", "-this-unit-id", unit, "-c", source, "-outputdir", unit)
        register(unit, "twins", version, module, base)
    # Both units are in the inventory. The compiler imports only one
    # at a time so a package name alone cannot decide which one it saw.
    (root / "Root.hs").write_text("module Probe.Root where\n")
    run("ghc", "-v0", "-this-unit-id", "probe-root", "-c", "Root.hs", "-outputdir", "probe-root")
    register("probe-root", "probe-root", "1", "Probe.Root", "twins-1 twins-2 " + base)

    (root / "Read.hs").write_text(f"""{{-# LANGUAGE QuasiQuotes, DeriveDataTypeable, DeriveGeneric #-}}
module Read where
import qualified {module}
import Functorium.ClassNames (declareClasses)
[declareClasses| {module}.Sample |]
""")

    def compile(unit, database):
        return subprocess.run(["ghc", "-v0", "-fforce-recomp", "-fno-code", "-package-db", db,
                               "-package-id", unit, "Read.hs"], cwd=root, text=True,
                              capture_output=True, env={**os.environ, "FUNCTORIUM_PACKAGE_DB": str(database)})

    for unit in ["twins-1", "twins-2"]:
        result = compile(unit, db)
        if result.returncode:
            raise AssertionError(result.stderr)
    # The same compiler still imports unit 1. Give the splice an
    # inconsistent inventory where only its sibling exposes the module.
    missing = root / "missing"
    shutil.copytree(db, missing)
    record, = missing.glob("twins-1*.conf")
    record.write_text(record.read_text().replace(module, "Probe.Other"))
    run("ghc-pkg", "--package-db", missing, "recache")
    result = compile("twins-1", missing)
    if result.returncode == 0 or "Class import not exposed by twins-1" not in result.stderr:
        raise AssertionError("Expected unit-specific rejection\n" + result.stderr)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        check(Path(tmp))
    print("The declaration splice distinguished installed units of the same package")
