"""Identify an already provisioned Actions browser without launching it.

Only the normal clean hosted image and setup are eligible. The caller runs
fresh when any part of the runtime cannot be identified.
"""
from hashlib import sha256
from pathlib import Path
import json
import os
import platform
import re
import shutil
import subprocess
import sys

from browsers import ENGINES


def digest(value):
    return sha256(json.dumps(value, sort_keys=True, separators=(",", ":")).encode()).hexdigest()


def closure(engine, paths):
    """Use the installed store metadata, including symlink targets and native libraries."""
    env = os.environ
    if env["FUNCTORIUM_BROWSER_ENGINE"] != engine:
        raise ValueError("Unexpected browser selection")
    root = env["FUNCTORIUM_BROWSER_RUNTIME"]
    store = json.loads(subprocess.check_output([
        "nix", "path-info", "--recursive", "--json", "--json-format", "1", root], timeout=30))
    hashes = {name: row["narHash"] for name, row in store.items()}
    if root not in hashes or not all(re.fullmatch(r"sha256-[A-Za-z0-9+/]{43}=", h) for h in hashes.values()):
        raise ValueError("Incomplete Nix runtime")
    for path in paths:
        resolved = Path(path).resolve(strict=True)
        if not any(str(p) in hashes for p in [resolved, *resolved.parents]):
            raise ValueError(f"Input outside the browser closure: {path}")
    return root, hashes


def runtime_paths(engine):
    yield sys.executable
    yield os.environ["FONTCONFIG_FILE"]
    if engine == "chrome":
        yield shutil.which("google-chrome")
    else:
        import playwright
        yield playwright.__file__
        yield os.environ["FUNCTORIUM_DRIVER"]
        yield os.environ["PLAYWRIGHT_BROWSERS_PATH"]


def native_packages():
    # Version the complete installed closure, including fonts and packages
    # provided by the host, on top of the exact image.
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


def chrome_helper():
    # This is the one Chrome file that must live outside the store.
    helper = Path("/opt/google/chrome/chrome-sandbox")
    info = helper.stat()
    return info.st_uid, info.st_mode, sha256(helper.read_bytes()).hexdigest()


def runtime_fingerprint(engine):
    env = os.environ
    hosted = dict(GITHUB_ACTIONS="true", RUNNER_OS="Linux", RUNNER_ARCH="X64", ImageOS="ubuntu24")
    if (engine not in ENGINES or any(env.get(k) != v for k, v in hosted.items())
            or (platform.system(), platform.machine()) != ("Linux", "x86_64")
            or not re.fullmatch(r"[0-9]+(?:\.[0-9]+)+", env.get("ImageVersion", ""))):
        raise ValueError("Unidentified hosted browser or image")
    if any(k in env for k in (engine.upper(), "PYTHONPATH", "PYTHONHOME", "LD_PRELOAD", "LD_LIBRARY_PATH",
                              "NODE_OPTIONS", "PLAYWRIGHT_NODEJS_PATH",
                              "PLAYWRIGHT_HOST_PLATFORM_OVERRIDE")):
        raise ValueError("Runtime override")
    settings = {k: v for k, v in env.items()
                if k in {"__EGL_VENDOR_LIBRARY_FILENAMES", "LANG", "LANGUAGE", "TZ", "DISPLAY", "WAYLAND_DISPLAY", "CI"}
                or k.startswith(("LC_", "LD_", "PYTHON", "PLAYWRIGHT_", "PW_", "MOZ_", "WEBKIT_",
                                 "CHROME_", "XDG_", "GDK_", "GTK_", "MESA_", "LIBGL_", "FONTCONFIG_"))}
    native = native_packages()
    return digest(dict(engine=engine, image=(env["ImageOS"], env["ImageVersion"]),
                       platform=(platform.system(), platform.machine(), platform.release()),
                       settings=settings, native=native, python=sys.version,
                       sandbox=chrome_helper() if engine == "chrome" else None,
                       runtime=closure(engine, runtime_paths(engine))))
