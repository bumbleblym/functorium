"""Identify an already provisioned Actions browser without launching it.

Only the normal clean hosted image and setup are eligible. The caller runs
fresh when any part of the runtime cannot be identified.
"""
from hashlib import file_digest, sha256
from pathlib import Path
import json
import os
import platform
import re
import shutil
import stat
import subprocess
import sys
import sysconfig

from browsers import ENGINES


CHROME = Path("/opt/google/chrome/google-chrome")


def digest(value):
    return sha256(json.dumps(value, sort_keys=True, separators=(",", ":")).encode()).hexdigest()


def binary(path):
    with path.open("rb") as f:
        return file_digest(f, "sha256").hexdigest()


def tree(root, *, wheels=False):
    """Include libraries, assets, modes and links. Never follow a link out of the tree."""
    def entry(path):
        mode = path.lstat().st_mode
        if stat.S_ISLNK(mode):
            path.resolve(strict=True).relative_to(root)
            content = os.readlink(path)
        elif stat.S_ISDIR(mode):
            # Fresh pip bytecode is a cache of these sources with install timestamps.
            content = {p.name: entry(p) for p in path.iterdir()
                       if not (wheels and p.name == "__pycache__")}
        elif stat.S_ISREG(mode):
            content = binary(path)
        else:
            raise ValueError(f"Unidentified runtime file {path}")
        return mode, content

    return digest(entry(root))


def python_packages(engine):
    if engine == "chrome":
        # The installed Chrome harness imports only the system standard library.
        if sys.prefix != sys.base_prefix:
            raise ValueError("Expected system Python")
        return None
    import playwright
    site = Path(sysconfig.get_path("purelib")).resolve(strict=True)
    if (sys.prefix == sys.base_prefix or not site.is_relative_to(Path(sys.prefix).resolve())
            or not Path(playwright.__file__).resolve(strict=True).is_relative_to(site)
            or site != Path(sysconfig.get_path("platlib")).resolve(strict=True)):
        raise ValueError("Expected isolated Playwright wheels")
    return site


def registry(engine):
    # Resolve exactly the downloads selected in prepare-browser.cjs, including
    # auxiliary binaries. Do not run install, validation or a browser version probe.
    import playwright
    node = Path(playwright.__file__).parent / "driver/node"
    script = """
const {join, dirname} = require('node:path')
const {registry} = require(join(dirname(process.execPath), 'package/lib/coreBundle.js')).registry
const selected = registry.resolveBrowsers([process.argv[1]], {shell: 'only'})
console.log(JSON.stringify(selected.map(x =>
  [x.browserName, x.browserVersion, x.directory, x.executablePath()])))
"""
    return json.loads(subprocess.check_output([node, "-e", script, engine], timeout=15))


def installations(engine, native):
    if engine == "chrome":
        path = Path(shutil.which("google-chrome") or "").resolve(strict=True)
        if path != CHROME:
            raise ValueError("Unknown Chrome installation")
        rows = [[engine, native["google-chrome-stable"], str(path.parent), str(path)]]
    else:
        rows = registry(engine)
    if [name for name, *_ in rows if name] != [engine]:
        raise ValueError("Unexpected browser selection")
    for name, version, directory, executable in rows:
        root = Path(directory).resolve(strict=True)
        path = Path(executable)
        if (name and not version) or not path.is_file() or not os.access(path, os.X_OK):
            raise ValueError("Unknown browser version or executable")
        yield name, version, root.name, str(path.relative_to(root)), tree(root)


def native_packages():
    # Version the complete installed closure, including fonts and packages
    # upgraded by the Playwright dependency plan, on top of the exact image.
    data = subprocess.check_output(
        ["dpkg-query", "-W", "-f=${binary:Package}\\t${Version}\\t${db:Status-Status}\\n"],
        text=True, timeout=15)
    installed = {}
    for line in data.splitlines():
        name, version, status = line.split("\t")
        if status == "installed":
            if not version or name in installed:
                raise ValueError("Ambiguous native package version")
            installed[name] = version
    if "libc6:amd64" not in installed:
        raise ValueError("Missing native package manifest")
    return installed


def runtime_fingerprint(engine):
    env = os.environ
    hosted = dict(GITHUB_ACTIONS="true", RUNNER_OS="Linux", RUNNER_ARCH="X64", ImageOS="ubuntu24")
    if (engine not in ENGINES or any(env.get(k) != v for k, v in hosted.items())
            or (platform.system(), platform.machine()) != ("Linux", "x86_64")
            or not re.fullmatch(r"[0-9]+(?:\.[0-9]+)+", env.get("ImageVersion", ""))):
        raise ValueError("Unidentified hosted browser or image")
    if any(k in env for k in (engine.upper(), "PYTHONPATH", "PYTHONHOME", "LD_PRELOAD", "LD_LIBRARY_PATH",
                              "NODE_OPTIONS", "PLAYWRIGHT_NODEJS_PATH", "PLAYWRIGHT_BROWSERS_PATH",
                              "PLAYWRIGHT_HOST_PLATFORM_OVERRIDE")):
        raise ValueError("Runtime override")
    settings = {k: v for k, v in env.items()
                if k in {"LANG", "LANGUAGE", "TZ", "DISPLAY", "WAYLAND_DISPLAY", "CI"}
                or k.startswith(("LC_", "LD_", "PYTHON", "PLAYWRIGHT_", "PW_", "MOZ_", "WEBKIT_",
                                 "CHROME_", "XDG_", "GDK_", "GTK_", "MESA_", "LIBGL_", "FONTCONFIG_"))}
    native = native_packages()
    site = python_packages(engine)
    return digest(dict(engine=engine, image=(env["ImageOS"], env["ImageVersion"]),
                       platform=(platform.system(), platform.machine(), platform.release()),
                       settings=settings, native=native, python=(sys.version, binary(Path(sys.executable))),
                       wheels=tree(site, wheels=True) if site else None,
                       browsers=list(installations(engine, native))))
