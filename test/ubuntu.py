"""Install the locked Playwright suite on a disposable Ubuntu 24.04 runner."""

from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import os
import re
import subprocess
import sys
from tempfile import TemporaryDirectory
from time import monotonic

from browser_plan import PLAYWRIGHT as TOOLS


def timed(label, *command, check=True, **options):
    start = monotonic()
    try:
        return subprocess.run(command, check=check, **options)
    finally:
        print(f"{label} took {monotonic()-start:.3f} seconds", flush=True)


def prefetch_lists(directory=Path("/var/lib/dpkg/info")):
    """Queue cold file lists while fetching archives, before dpkg reads them serially."""
    start = monotonic()
    count = 0
    for path in directory.glob("*.list"):
        try:
            with path.open("rb") as f:
                os.posix_fadvise(f.fileno(), 0, 0, os.POSIX_FADV_WILLNEED)
            count += 1
        except OSError as exc:
            # Readahead is advisory. Only dpkg decides if it can use the database.
            print(f"Skipping further readahead: {exc}", flush=True)
            break
    print(f"Queued {count} dpkg lists in {monotonic()-start:.3f} seconds", flush=True)


def dependencies(probe, config):
    # The pinned CLI simulates apt-get install --no-install-recommends.
    # Its Inst lines include upgrades, transitive dependencies and fonts.
    result = timed("Dependency probe", *probe, env={**os.environ, "APT_CONFIG": str(config)},
                   stdout=subprocess.PIPE, text=True, check=False)
    if result.returncode == 0 and result.stdout.strip() == "All system dependencies are installed.":
        return []
    header, _, body = result.stdout.partition("\n")
    count = re.fullmatch(r"Missing system dependencies \(([0-9]+)\):", header)
    packages = body.split()
    if (result.returncode != 1 or not count or not packages or len(packages) != int(count[1])
            or len(set(packages)) != len(packages)
            or not all(re.fullmatch(r"[a-z0-9][a-z0-9.+-]*(:amd64)?", p) for p in packages)):
        raise RuntimeError(f"Unexpected Playwright dependency plan ({result.returncode})\n{result.stdout}")
    return packages


class MirrorTimeout(TimeoutError):
    pass


def fetch(label, seconds, *args):
    # A socket timeout alone won't catch a mirror still sending a trickle.
    try:
        timed(label, "sudo", "timeout", str(seconds), *args)
    except subprocess.CalledProcessError as exc:
        if exc.returncode != 124:
            raise
        raise MirrorTimeout(f"{label} exceeded {seconds}s") from exc


def install(engine, envdir, directory):
    config = directory / "apt.conf"
    apt = ["apt-get", "-c", config]
    playwright = [envdir / "bin/python", "-m", "playwright"]
    probe = [*playwright, "install-deps", "--dry-run", engine]
    # Use the runner's Ubuntu mirror and existing indexes first. Scope the
    # source selection to these commands, leaving system configuration alone.
    runner = Path("/etc/apt/sources.list.d/ubuntu.sources")
    primary = directory / "archive.sources"
    primary.write_text("""Types: deb
URIs: https://archive.ubuntu.com/ubuntu/
Suites: noble noble-updates noble-security noble-backports
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
""")
    with ThreadPoolExecutor(max_workers=2) as pool:
        wheels = pool.submit(timed, "Wheels", sys.executable, "-m", "pip", "--python", envdir,
                             "install", "--only-binary=:all:", "--require-hashes",
                             "-r", TOOLS.requirements)
        browser = None
        for sources, seconds in [(runner, 45), (primary, 90)]:
            if sources == runner and not runner.is_file():
                continue
            config.write_text(f'''Dir::Etc::sourcelist "{sources}";
Dir::Etc::sourceparts "-";
Acquire::Languages "none";
APT::Get::List-Cleanup "false";
''')
            try:
                fetch("Indexes", seconds, *apt, "update", "--error-on=any")
                wheels.result()
                packages = dependencies(probe, config)
                if packages:
                    # Neither the signed archives nor a mirror switch affect
                    # the locked browser. Start it once, even on a retry.
                    if browser is None:
                        node = envdir / "lib/python3.12/site-packages/playwright/driver/node"
                        browser = pool.submit(timed, "Browser download", node, TOOLS.installer, engine)
                        lists = pool.submit(prefetch_lists)
                    plan = [*apt, "install", "-y", "--no-install-recommends", *packages]
                    fetch("Archives", seconds, *plan, "--download-only")
                break
            except MirrorTimeout:
                if sources == primary:
                    raise
                print("Ubuntu mirror timed out. Retrying from the signed primary archive.", flush=True)
        # The second simulation reads the installed package database.
        # It can overlap the normal CLI's independent host validation.
        if packages:
            lists.result()
            timed("Native", "sudo", *plan, "--no-download")
            verify = pool.submit(dependencies, probe, config)
        if browser is not None:
            browser.result()
        timed("Playwright", *playwright, "install", "--only-shell", engine)
        if packages and (missing := verify.result()):
            raise RuntimeError(f"Unmet Playwright dependencies after installation: {missing}")


if __name__ == "__main__":
    with TemporaryDirectory() as tmp:
        install(sys.argv[1], Path(sys.argv[2]), Path(tmp))
