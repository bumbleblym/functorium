"""Exercise the same local-link renaming used by the Nix documentation build."""

from pathlib import Path
from runpy import run_path
from subprocess import run
from tempfile import TemporaryDirectory

stable_source = run_path("nix/haddock.py")["stable_source"]


def page(x, y):
    # Forward reference, repeated use and two shadowing declarations.
    return (f'<a href="#local-{y}">a</a><span id="local-{x}">a</span>'
            f'<span id="local-{y}"><a href="#local-{y}">a</a></span>'
            f'<a href="#local-{x}">a</a><a href="M.html#t:Var">local-73</a>').encode()


expected = page(1, 2)
for source in [page(73, 831), page(2, 1), expected]:
    assert stable_source(source) == expected
for invalid in [page(12, 12), b'<a href="#local-9">x</a>', b'<a href="M.html#local-9">x</a>']:
    try:
        stable_source(invalid)
    except ValueError:
        continue
    raise AssertionError(invalid)
print("Verified Haddock binder links and rejected malformed anchors")

# Capture two components with Cabal reusing the same scratch paths.
with TemporaryDirectory() as tmp:
    root = Path(tmp)
    queue = root / "dist/haddock-jobs"
    queue.mkdir(parents=True)
    launcher = Path("nix/haddock.sh").resolve()
    for component in ["core", "functorium-laws"]:
        prologue = root / "prologue"
        prologue.write_text(component)
        args = ["--prologue=prologue", "--hyperlinked-source", "--optghc=-j1"]
        for kind in ["objs", "his"]:
            scratch = "dist/haddock-" + kind + "-999"
            (root / scratch).mkdir(exist_ok=True)
            assert not list((root / scratch).iterdir())
            (root / scratch / kind).write_text(component)
            args.append("--optghc=" + scratch)
        (root / "response").write_text("\n".join(args))
        run(["bash", launcher, "@response", "-j1", "a b"], cwd=root, check=True)
    jobs = list(queue.iterdir())
    assert sorted((j / "prologue").read_text() for j in jobs) == ["core", "functorium-laws"]
    for job in jobs:
        assert (job / "command").read_bytes().split(b"\0") == [
            b"@" + str(job.relative_to(root) / "args").encode(), b"-j1", b"a b", b""]
        saved = (job / "args").read_text().splitlines()
        assert saved[1:3] == args[1:3]
        assert root / saved[0].split("=", 1)[1] == job / "prologue"
        for kind, opt in zip(["objs", "his"], saved[3:], strict=True):
            path = root / opt.split("=", 1)[1]
            assert path.parent == job
            assert (path / kind).read_text() == (job / "prologue").read_text()
print("Verified isolated Haddock inputs and argument boundaries")

# Tests now run against the installed library, after Haddock. No failing
# sibling can be hidden by the last command of this phase.
with TemporaryDirectory() as tmp:
    suites = Path(tmp, "libexec")
    suites.mkdir()
    def check(*statuses):
        for i, code in enumerate(statuses):
            script = suites / str(i)
            script.write_text(f"#!/bin/sh\nexit {code}\n")
            script.chmod(0o755)
        result = run(["bash", "nix/catalogue-check.sh", tmp], capture_output=True, text=True)
        assert result.returncode == int(not statuses or any(statuses))
        for i, code in enumerate(statuses):
            assert f"{i} exit={code}" in result.stdout
    check()
    check(17, 0)
    check(0, 23)
    check(0, 0)
    check(17, 23)
