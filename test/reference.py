"""On demand, package the deployed main for a same-runner WebKit comparison."""
from hashlib import sha256
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
from time import monotonic


def fetch(url):
    return subprocess.check_output(['curl', '-fsSL', '--retry', '2', '--max-time', '20', url])


def installer(workflow):
    # Reuse the workflow's Nix pin on the browser runner. The probe
    # already has this Nix and its populated store.
    (url, digest), = re.findall(r'install_url: (https://\S+)\s+install_sha256: ([0-9a-f]{64})\b', workflow)
    script = fetch(url)
    if sha256(script).hexdigest() != digest:
        raise ValueError('Reference Nix installer digest mismatch')
    return script


def nix():
    executable = shutil.which('nix')
    if executable:
        return executable
    script = installer(Path('.github/workflows/ci.yml').read_text())
    subprocess.run(['sh', '-s', '--', '--no-daemon', '--yes', '--no-channel-add', '--no-modify-profile'],
                   input=script, stdout=sys.stderr, check=True)
    return Path.home() / '.nix-profile/bin/nix'


def pin(source, published, candidate):
    main = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=source, text=True).strip()
    if main != published or main == candidate:
        raise ValueError(f'No distinct published main: {main=}, {published=}, {candidate=}')
    subprocess.run(['git', 'merge-base', '--is-ancestor', main, candidate], cwd=source, check=True)
    return main


def build():
    start = monotonic()
    owner, repo = os.environ['GITHUB_REPOSITORY'].split('/')
    root = Path(os.environ['RUNNER_TEMP'])
    source = root / 'published-main'
    # The browser checkout is shallow. Include the candidate's history
    # independently so the comparison cannot use an unrelated release.
    subprocess.run(['git', 'clone', '--branch', 'main', '--no-tags',
                    f'https://github.com/{owner}/{repo}.git', source], stdout=sys.stderr, check=True)
    published = fetch(f'https://{owner}.github.io/{repo}/revision.txt').decode().strip()
    rev = pin(source, published, os.environ['GITHUB_SHA'])
    subprocess.run([nix(), '--extra-experimental-features', 'nix-command flakes',
                    'build', '--no-update-lock-file', '-L', '.#web'], cwd=source, stdout=sys.stderr, check=True)
    site = source / 'result/share/functorium'
    if (site / 'revision.txt').read_text() != rev + '\n':
        raise ValueError('Reference built at the wrong revision')
    shutil.copytree(site, root / 'reference')
    print(f'WebKit reference {rev} prepared in {monotonic() - start:.1f}s', file=sys.stderr)
    return rev


def controls():
    from unittest.mock import patch

    # A reference must be the deployed main and a strict ancestor of the
    # tested commit. A stale page, a self-comparison and a fork all fail.
    main_revision, sha = 'a' * 40, 'e' * 40
    with patch('subprocess.check_output', return_value=main_revision + '\n'), patch('subprocess.run') as git:
        assert pin('.', main_revision, sha) == main_revision
        git.assert_called_once_with(['git', 'merge-base', '--is-ancestor', main_revision, sha],
                                    cwd='.', check=True)
        for published, tested in [(sha, sha), (main_revision, main_revision)]:
            try:
                pin('.', published, tested)
            except ValueError:
                continue
            raise AssertionError('Compared against the wrong revision')
        git.side_effect = subprocess.CalledProcessError(1, 'git')
        try:
            pin('.', main_revision, sha)
        except subprocess.CalledProcessError:
            pass
        else:
            raise AssertionError('Compared against an unrelated release')

    with patch(__name__ + '.fetch', return_value=b'changed'):
        try:
            installer('install_url: https://example.org/install\ninstall_sha256: ' + 'f' * 64)
        except ValueError as error:
            assert 'digest mismatch' in str(error)
        else:
            raise AssertionError('Used an unverified reference installer')


if __name__ == '__main__':
    print(build())
