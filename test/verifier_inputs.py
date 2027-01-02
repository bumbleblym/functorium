"""Observe the promotion policy loading in a fresh interpreter."""
import json
import os
from pathlib import Path
import sys


# Even a warm bytecode cache must report the source file Git tracks.
sys.pycache_prefix = os.devnull
sys.path.insert(0, str(Path(sys.argv[1]).parent))
root = Path.cwd()
inputs = set()


def observe(event, args):
    if event != "open" or isinstance(args[0], int):
        return
    path = Path(os.fsdecode(args[0])).resolve()
    if path.is_relative_to(root):
        inputs.add(str(path.relative_to(root)))


sys.addaudithook(observe)
import promote

print(json.dumps(sorted(inputs)))
