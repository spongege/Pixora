"""Run the shipped cores with test-only homebrew in an isolated temporary directory."""
import hashlib
import io
import zipfile
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from urllib.error import URLError
from urllib.request import urlopen
from time import sleep

fixtures = (
    ("colortest.nds", "test.nds",
     "https://raw.githubusercontent.com/andrade824/Homebrew-NDS-Development/f3c0f31faf0ce9931c4effc1eb551626ba051dbe/ColorTest/ColorTest.nds",
     "347c19688244cfa6c31fc400f02e145c7d327fa52198eedd3df458f51d9c11ab"),
    ("junkrunner64-v2.1.z64", "test.z64",
     "https://github.com/lambertjamesd/n64brew2025/releases/download/v2.1/junkrunner64-v2.1.z64",
     "cfa90d80f5a66339d3dc5e6b8e773243b0828ba8b7ad31ea2064e9922e050d6a"),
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
            for attempt in range(3):
                try:
                    with urlopen(upstream, timeout=60) as response:
                        data = response.read()
                    break
                except (OSError, URLError) as error:
                    if attempt == 2:
                        raise SystemExit(f"Could not fetch test fixture {name}: {error}")
                    sleep(2 ** attempt)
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
    if os.environ.get("PIXORA_VERIFY_REPAIR") == "1":
        core = core_dir / "pcsx_rearmed_libretro.dylib"
        assert core.is_file()
        env = dict(os.environ, PIXORA_TEST_DISC_SET=scratch, PIXORA_TEST_PS1_CORE=str(core))
        subprocess.run(["swift", "test", "--filter", "testRepairAndResumeUsingPackagedPlayStationCore"],
                       env=env, check=True, timeout=300)
