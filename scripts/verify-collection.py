"""Verify the actual installed resources in a Mac bundle or packaged iPhone IPA."""
import json
import sqlite3
import sys
import tempfile
import zipfile
from pathlib import Path

SYSTEMS = set("gb gbc gba nes snes n64 nds genesis sms gg pce ps1 chip8".split())


def verify(read, db_file):
    for directory in ("Skins/", "Skins/Relay/"):
        assert set(json.loads(read(directory + "atlas.json"))) == SYSTEMS
        for system in SYSTEMS:
            assert read(directory + system + ".png").startswith(b"\x89PNG\r\n\x1a\n")
    assert b"CC BY-SA" in read("NOTICE.txt") and read("DATA-LICENSE.txt")
    db_file.write_bytes(read("catalog.sqlite"))
    with sqlite3.connect(db_file) as db:
        assert db.execute("PRAGMA integrity_check").fetchone()[0] == "ok"
        assert db.execute("SELECT COUNT(*) FROM edition").fetchone()[0] >= 39000
        assert db.execute("SELECT COUNT(*) FROM assist").fetchone()[0] >= 30000
        assert db.execute("SELECT COUNT(DISTINCT system) FROM assist").fetchone()[0] >= 10


path = Path(sys.argv[1])
with tempfile.TemporaryDirectory() as scratch:
    dest = Path(scratch) / "verify.sqlite"
    if path.is_dir():
        verify(lambda name: (path / name).read_bytes(), dest)
    else:
        with zipfile.ZipFile(path) as archive:
            roots = [n[:-len("catalog.sqlite")] for n in archive.namelist()
                     if n.startswith("Payload/Pixora.app/") and n.endswith("/Collection/catalog.sqlite")]
            assert len(roots) == 1, roots
            verify(lambda name: archive.read(roots[0] + name), dest)
print("Verified 26 skin plates, edition index and offline cheat library.")
