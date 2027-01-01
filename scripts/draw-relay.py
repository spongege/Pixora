"""Render Pixora's original Relay Works instrument plates. Requires Pillow."""
import json
import math
from pathlib import Path
from random import Random

from PIL import Image, ImageDraw

DEST = Path(__file__).resolve().parents[1] / "Sources/PixoraCore/Resources/Collection/Skins/Relay"
# The three rows indicate the modules fitted in each console's faceplate.
PLATES = [
    ("gb", "Pocket Receiver", "olive", "dial", "meter", "vents"),
    ("gbc", "Prism Mixer", "plum", "bars", "dial", "patch"),
    ("gba", "Flight Recorder", "teal", "spools", "meter", "patch"),
    ("nes", "Studio Deck", "clay", "spools", "bars", "vents"),
    ("snes", "Polyphonic Rack", "plum", "bars", "wave", "keys"),
    ("n64", "Orbital Tracker", "teal", "radar", "dial", "vents"),
    ("nds", "Dual Trace", "slate", "wave", "wave", "patch"),
    ("genesis", "Phase Monitor", "clay", "wave", "bars", "keys"),
    ("sms", "Beacon Tuner", "olive", "meter", "dial", "patch"),
    ("gg", "Field Intercom", "ochre", "dial", "bars", "vents"),
    ("pce", "Pulse Station", "clay", "meter", "wave", "keys"),
    ("ps1", "Optical Bench", "slate", "disc", "meter", "vents"),
    ("chip8", "Logic Trainer", "ochre", "bits", "wave", "keys"),
]
PALETTES = {
    "olive": ("272e24", "79865d", "f5e7a2", "bbd983"),
    "plum": ("352c40", "92749f", "ffe6ab", "e0a9d6"),
    "teal": ("173438", "58898a", "f8d797", "85ddc4"),
    "clay": ("3d302e", "a67d69", "ffdd9a", "eea58c"),
    "slate": ("253446", "7b91a6", "f6db9e", "9ad7df"),
    "ochre": ("39332a", "9d8b67", "ffe6ac", "b8d491"),
}


def draw_plate(index, system, palette, modules):
    ink, metal, lamp, signal = ["#" + v for v in PALETTES[palette]]
    shadow = "#122027"
    rng = Random(126 + index)
    im = Image.new("RGB", (384, 208), ink)
    d = ImageDraw.Draw(im)
    # Folded sheet metal, mounting screws and fine perforations around the instrument face.
    for y in range(0, 208, 3):
        for x in range(rng.randrange(13), 384, 19):
            if rng.randrange(3) == 0:
                d.line((x, y, x + rng.randrange(1, 5), y), fill=shadow)
    d.rounded_rectangle((9, 13, 375, 195), 12, fill=metal, outline=shadow, width=3)
    d.rounded_rectangle((13, 16, 371, 191), 10, outline=ink, width=1)
    for x in (21, 362):
        for y in (25, 182):
            d.ellipse((x - 3, y - 3, x + 3, y + 3), fill=ink)
            d.line((x - 1, y + 1, x + 1, y - 1), fill=metal)
    for x in range(43, 343, 6):
        d.line((x, 26, x, 31 if x % 18 == 7 else 28), fill=ink)

    def module(kind, box):
        x0, y0, x1, y1 = box
        w, h = x1 - x0, y1 - y0
        cx, cy = (x0 + x1) // 2, (y0 + y1) // 2
        d.rounded_rectangle(box, 5, fill=shadow, outline=ink, width=3)
        if kind in ("dial", "disc", "radar"):
            r = min(w, h) // 2 - 6
            for rr in [r, int(r * .76), int(r * .45)]:
                d.ellipse((cx - rr, cy - rr, cx + rr, cy + rr), outline=metal)
            if kind == "radar":
                d.line((cx-r, cy, cx+r, cy), fill=ink)
                d.line((cx, cy-r, cx, cy+r), fill=ink)
                d.pieslice((cx-r,cy-r,cx+r,cy+r), 298, 325, fill=metal)
                for dx, dy in [(8, -4), (-12, 10), (14, 13)]:
                    d.ellipse((cx+dx,cy+dy,cx+dx+2,cy+dy+2),fill=lamp)
            elif kind == "disc":
                d.arc((cx-r,cy-r,cx+r,cy+r), 198, 250, fill=signal, width=5)
                d.arc((cx-r+4,cy-r+4,cx+r-4,cy+r-4), 20, 61, fill=lamp, width=3)
                d.ellipse((cx-4,cy-4,cx+4,cy+4),fill=ink,outline=lamp)
            else:
                for i in range(18):
                    a = math.radians(125 + i * 18)
                    d.line((cx+(r-3)*math.cos(a),cy+(r-3)*math.sin(a),
                            cx+r*math.cos(a),cy+r*math.sin(a)),fill=lamp)
                d.line((cx,cy,cx+r//2,cy-r//2),fill=signal,width=3)
                d.ellipse((cx-3,cy-3,cx+3,cy+3),fill=metal)
        elif kind == "spools":
            r = min(w//4, h//2) - 7
            for x in [cx-r-5, cx+r+5]:
                d.ellipse((x-r,cy-r,x+r,cy+r),fill=ink,outline=lamp,width=2)
                for turn in range(6):
                    a = turn * math.pi / 3
                    xx, yy = x + .58*r*math.cos(a), cy + .58*r*math.sin(a)
                    d.ellipse((xx-3, yy-3, xx+3, yy+3),fill=metal)
            d.line((cx-r-5,cy+r,cx+r+5,cy+r),fill=signal)
        elif kind == "meter":
            d.arc((x0+7,y0+7,x1-7,y1+h//2), 210, 330, fill=lamp, width=3)
            d.line((cx,y1-6,cx+w//5,y0+h//4),fill=signal,width=2)
            d.ellipse((cx-3,y1-9,cx+3,y1-3),fill=metal)
        elif kind == "wave":
            for x in range(x0+7, x1-4, 9): d.line((x,y0+4,x,y1-4),fill=ink)
            for y in range(y0+6, y1-4, 9): d.line((x0+4,y,x1-4,y),fill=ink)
            wave = [(x, cy + (.28*math.sin(x*.10+index)+.09*math.sin(x*.27))*h)
                    for x in range(x0+5,x1-4)]
            d.line(wave,fill=signal,width=2)
        elif kind in ("bits","bars"):
            for x in range(x0+6,x1-7,7):
                top = rng.randint(y0+5,y1-10)
                for y in range(y1-7,y0+4,-4):
                    on = rng.random() > .4 if kind == "bits" else y >= top
                    d.rectangle((x,y,x+3,y+1),fill=signal if on else ink)
        elif kind == "keys":
            for x in range(x0+6,x1-9,11):
                d.rectangle((x,y0+5,x+8,y1-4),fill=lamp)
                if (x-x0)//11 % 7 not in (2,6):
                    d.rectangle((x+6,y0+4,x+10,cy),fill=ink)
        elif kind == "patch":
            for x in range(x0+9,x1-6,14):
                d.ellipse((x-3,cy-3,x+3,cy+3),outline=metal,width=2)
            d.arc((x0+9,cy-6,x0+36,cy+8),0,180,fill=signal,width=2)
        else:
            for x in range(x0+8,x1-6,5): d.line((x,cy-4,x-3,cy+4),fill=metal)

    module(modules[0], (43, 40, 218, 149))
    module(modules[1], (225, 40, 340, 112))
    module(modules[2], (225, 119, 340, 149))
    # A row of illuminated pads and two knurled transport wheels.
    for i in range(7):
        x = 45+i*18
        d.rounded_rectangle((x,158,x+13,174),2,fill=ink)
        d.rectangle((x+2,161,x+11,164),fill=signal if i <= index%7 else metal)
    for x in (277, 310):
        d.ellipse((x-9,158,x+9,176),fill=ink,outline=shadow)
        d.line((x,166,x+3,160),fill=lamp,width=2)
    im.save(DEST / (system + ".png"), optimize=True)


if __name__ == "__main__":
    DEST.mkdir(parents=True, exist_ok=True)
    skins = {}
    for i, (system, name, palette, *modules) in enumerate(PLATES):
        draw_plate(i, system, palette, modules)
        ink, _, lamp, signal = PALETTES[palette]
        skins[system] = dict(name=name, deck="#"+ink, light="#"+lamp, key="#"+signal)
    (DEST / "atlas.json").write_text(json.dumps(skins, indent=2) + "\n")
