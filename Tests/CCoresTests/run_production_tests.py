"""Run the shipped cores with test-only homebrew in an isolated temporary directory."""
import hashlib
import io
import zipfile
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from urllib.request import urlopen

fixtures = (
    ("colortest.nds", "test.nds",
     "https://raw.githubusercontent.com/andrade824/Homebrew-NDS-Development/f3c0f31faf0ce9931c4effc1eb551626ba051dbe/ColorTest/ColorTest.nds",
     "347c19688244cfa6c31fc400f02e145c7d327fa52198eedd3df458f51d9c11ab"),
    ("slipstream.z64", "test.z64",
     "https://raw.githubusercontent.com/hal1984/n64_demos/a50f487d485fca8a418aab8c6a06462d663dc370/demos/01-slipstream/rom/slipstream.z64",
     "29c8530d0e96245772cb60cdaded4a28ee487081f00e6745f212ce267395451a"),
    ("PadTest.zip", "test.m3u",
     "https://github.com/ShendoXT/padtest/releases/download/1.1/PadTest.1.1.zip",
     "bca8d600da8be31510c724812e693d5edbe116dd8370554f5a1e243790d99258"),
)

binary, core_dir = (Path(arg).resolve() for arg in sys.argv[1:])
local = os.environ.get("PIXORA_TEST_ROM_DIR")
with tempfile.TemporaryDirectory(prefix="pixora-cores-") as scratch:
    for name, target, upstream, checksum in fixtures:
        if local:
            data = (Path(local) / name).read_bytes()
        else:
            with urlopen(upstream, timeout=45) as response:
                data = response.read()
        if hashlib.sha256(data).hexdigest() != checksum:
            raise SystemExit(f"Checksum mismatch for test-only fixture {name}")
        dest = Path(scratch) / target
        if name == "PadTest.zip":
            # Two separate paths allow the core to open, eject and reinsert the disc.
            with zipfile.ZipFile(io.BytesIO(data)) as bundle:
                for disc in ("Disc 1", "Disc 2"):
                    directory = Path(scratch) / disc
                    directory.mkdir()
                    for member in ("padtest.bin", "padtest.cue"):
                        (directory / member).write_bytes(bundle.read("PadTest 1.1/" + member))
            dest.write_text("Disc 1/padtest.cue\nDisc 2/padtest.cue\n")
        else:
            dest.write_bytes(data)
    subprocess.run([str(binary), str(core_dir), scratch], check=True, timeout=180)
