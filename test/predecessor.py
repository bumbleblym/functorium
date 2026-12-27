"""Check release order using the first-parent pin history, also on a release tag."""
from hashlib import sha256
import json
from pathlib import Path
from subprocess import check_output


def git(*args):
    return check_output(['git', *args], text=True).strip()


def check(pin, current, prior):
    if pin['tag'] == current or pin['tag'] != prior or pin['sha256'] == current:
        raise ValueError(f"Expected the immediately preceding publication {prior}, got {pin}")


def history():
    path = 'published/export.json'
    current = json.loads(Path(path).read_text())['sha256']
    previous = json.loads(Path('published/previous.json').read_text())
    for commit in git('log', '--first-parent', '--format=%H', '--', path).splitlines():
        prior = json.loads(git('show', commit + ':' + path))['sha256']
        if prior != current:
            break
    else:
        raise ValueError("No earlier publication in checkout. Fetch full history and release tags.")
    check(previous, current, prior)
    for wrong in (current, '0'*64):
        try:
            check(dict(previous, tag=wrong), current, prior)
        except ValueError:
            continue
        raise AssertionError("Accepted a non-predecessor")
    ref = 'refs/tags/catalogue-' + prior
    revision = git('rev-parse', '--verify', ref)
    git('merge-base', '--is-ancestor', revision, 'HEAD')
    if (sha256(f'{revision}\t{ref}\n'.encode()).hexdigest() != previous['refHash'] or
            json.loads(git('show', revision + ':' + path))['sha256'] != prior):
        raise ValueError("Previous tag does not publish the preceding pin")
    print("Verified previous publication", revision)


if __name__ == '__main__':
    history()
