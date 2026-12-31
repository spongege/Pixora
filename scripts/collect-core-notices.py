"""Collect the notices shipped with a pinned core into its app resource directory."""
import pathlib
import re
import shutil
import subprocess
import sys

source, destination = map(pathlib.Path, sys.argv[1:3])
slug, revision = sys.argv[3:]
destination.mkdir(parents=True, exist_ok=True)
files = subprocess.check_output(["git", "-C", str(source), "ls-files", "-z"]).decode().split("\0")
copied = []
for path in map(pathlib.Path, files):
    if not re.match(r"^(copying|copyright|licen[cs]e|notice)([._-].*)?$", path.name, re.I):
        continue
    if not (source / path).is_file():
        continue
    output = destination / path
    output.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source / path, output)
    copied.append(path)
if not copied:
    raise SystemExit(f"No license files found in {source}")
(destination / "Source.txt").write_text(f"https://github.com/{slug}/tree/{revision}\n")
