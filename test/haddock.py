"""Exercise the same local-link renaming used by the Nix documentation build."""

from runpy import run_path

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
