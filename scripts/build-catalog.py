"""Build the offline edition index. Input versions and data terms are in Collection/NOTICE.txt."""
import hashlib
import re
import sqlite3
import sys
import zipfile
from collections import defaultdict
from pathlib import Path

SYSTEMS = {
    "nes": "Nintendo - Nintendo Entertainment System", "snes": "Nintendo - Super Nintendo Entertainment System",
    "gb": "Nintendo - Game Boy", "gbc": "Nintendo - Game Boy Color", "gba": "Nintendo - Game Boy Advance",
    "nds": "Nintendo - Nintendo DS", "n64": "Nintendo - Nintendo 64", "genesis": "Sega - Mega Drive - Genesis",
    "gg": "Sega - Game Gear", "sms": "Sega - Master System - Mark III", "pce": "NEC - PC Engine - TurboGrafx 16",
}
# Carry ordinary single-player assists whose effect and native code grammar are known.
EFFECT = re.compile(r"\b(lives|life|health|energy|hearts?|coins?|rings?|points?|score|time[r]?|credits?|money|gold|jumps?|stamina|continues?|invincib\w*|invulnerab\w*)\b", re.I)
EXCLUDE = re.compile(r"master|enable code|must be on|protect|piracy|security|encrypt|bypass|online|network|debug|crash|corrupt|checksum|activator|requires|with code", re.I)
FORMATS = {
    "nes": [("gameGenie", r"[APZLGITYEOXUKSVN]{6}(?:[APZLGITYEOXUKSVN]{2})?"), ("raw", r"[0-9A-F]{4}:[0-9A-F]{2}")],
    "snes": [("gameGenie", r"[DF4709156BC8A23E]{4}-[DF4709156BC8A23E]{4}"), ("actionReplay", r"7[EF][0-9A-F]{6}")],
    "gb": [("gameGenie", r"[0-9A-F]{3}-[0-9A-F]{3}(?:-[0-9A-F]{3})?"), ("gameShark", r"01[0-9A-F]{6}")],
    "genesis": [("gameGenie", r"[A-HJ-NPR-Z0-9]{4}-[A-HJ-NPR-Z0-9]{4}"), ("raw", r"[0-9A-F]{6}:[0-9A-F]{4}")],
    "n64": [("gameShark", r"8[01][0-9A-F]{6}\+[0-9A-F]{4}")],
    "nds": [("actionReplay", r"[012]2[0-9A-F]{6}\+[0-9A-F]{8}")],
    "gba": [("codeBreaker", r"[38][23][0-9A-F]{6}\+[0-9A-F]{4}")],
}
FORMATS["gbc"] = FORMATS["gb"]
for system in ("gg", "sms"):
    FORMATS[system] = [FORMATS["gb"][0]]
FORMAT_SUFFIX = re.compile(r" \((?:Game Genie|Pro Action Replay|Action Replay|GameShark|Game Genie Codes|Code Breaker)\)$", re.I)


def native_codes(data, system):
    fields = defaultdict(dict)
    for line in data.decode("utf-8-sig", errors="replace").splitlines():
        match = re.fullmatch(r'\s*cheat(\d+)_(desc|code|handler)\s*=\s*"?([^"]*?)"?\s*', line)
        if match:
            index, key, value = match.groups()
            fields[index][key] = value.strip()
    for field in fields.values():
        name = field.get("desc", "")
        if not EFFECT.search(name) or EXCLUDE.search(name) or field.get("handler", "0") != "0":
            continue
        code = re.sub(r"\s+", "+", field.get("code", "").upper())
        for fmt, pattern in FORMATS.get(system, []):
            if re.fullmatch(pattern, code):
                # VBA Next expects a complete 12-digit CodeBreaker line as one token.
                yield (name, code.replace("+", "") if fmt == "codeBreaker" else code, fmt)
                break


def build(source, output):
    with zipfile.ZipFile(source / "cheats.zip") as archive:
        if hashlib.sha256((source / "cheats.zip").read_bytes()).hexdigest() != "1f5ab9ab994baf7c05db73c6de290cee61ec1bfdfae8baa5d9248ef160ef2f74":
            raise ValueError("Unexpected cheat collection revision")
        with sqlite3.connect(output) as db:
            db.executescript("""
                CREATE TABLE edition(system TEXT, sha1 TEXT, name TEXT NOT NULL, PRIMARY KEY(system,sha1)) WITHOUT ROWID;
                CREATE TABLE assist(system TEXT, name TEXT, code TEXT, label TEXT NOT NULL, format TEXT NOT NULL,
                                    PRIMARY KEY(system,name,code)) WITHOUT ROWID;
            """)
            for system, directory in SYSTEMS.items():
                editions = {}
                for game in (source / (system + ".dat")).read_text().split("\ngame (")[1:]:
                    name = re.search(r'^\s*name "(.+)"\s*$', game, re.M)
                    digest = re.search(r"\bsha1 ([0-9A-Fa-f]{40})\b", game)
                    if name and digest:
                        editions.setdefault(digest[1].upper(), name[1])
                db.executemany("INSERT INTO edition VALUES(?,?,?)", ((system, k, v) for k, v in sorted(editions.items())))
                names = {v.casefold(): v for v in editions.values()}
                for path in sorted(archive.namelist()):
                    folder, _, filename = path.partition("/")
                    if folder != directory or "/" in filename or not filename.endswith(".cht"):
                        continue
                    edition = names.get(FORMAT_SUFFIX.sub("", filename[:-4]).casefold())
                    if edition:
                        rows = ((system, edition, code, label, fmt) for label, code, fmt in native_codes(archive.read(path), system))
                        db.executemany("INSERT OR IGNORE INTO assist VALUES(?,?,?,?,?)", rows)
            db.commit()
            db.execute("VACUUM")


if __name__ == "__main__":
    build(Path(sys.argv[1]), Path(sys.argv[2]))
