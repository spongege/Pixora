"""Draw Pixora's Night Atlas plates. Optional development dependency: Pillow."""
import json
import math
from pathlib import Path
from random import Random

from PIL import Image, ImageDraw

DEST = Path(__file__).resolve().parents[1] / "Sources/PixoraCore/Resources/Collection/Skins"
# System, plate, subject, sky, horizon, distant relief, foreground, light, secondary key
PLATES = [
    ("gb", "Fern Signal", "tower", "182f34", "a6c681", "617d5b", "213d37", "e5eea2", "72c59a"),
    ("gbc", "Koi Crossing", "bridge", "36385f", "e5b09a", "8d718b", "363454", "ffe39e", "ed8478"),
    ("gba", "Solar Ferry", "sail", "294c68", "ffc67c", "788d91", "233e52", "ffdb78", "60cad5"),
    ("nes", "Last Tram", "tram", "302f54", "f2aa95", "946778", "382d46", "ffd095", "e37c83"),
    ("snes", "Violet Summit", "gondola", "373661", "f0b5cc", "927dba", "393653", "ffdb9d", "bd9ee9"),
    ("n64", "Orbital Pass", "planet", "142e52", "6aa6a4", "496c91", "1b3454", "fbd595", "72d4ab"),
    ("nds", "Twin Domes", "domes", "253665", "b3b9d6", "626c9c", "263855", "e7e6ab", "8bd3ec"),
    ("genesis", "Night Express", "train", "202f57", "b96b99", "644e85", "28223f", "ffa663", "77c9d9"),
    ("sms", "Ember Mill", "mill", "493c53", "edb384", "a17e76", "473947", "ffe1ac", "b4d392"),
    ("gg", "Drift Balloon", "balloon", "2c5272", "f6c995", "7d97a4", "2a4a61", "ffe6a4", "f19870"),
    ("pce", "Coral Beacon", "lighthouse", "34496b", "eeaaa3", "a17c8b", "394457", "ffdfa1", "e8837a"),
    ("ps1", "Silver Array", "dish", "233d57", "abc0bf", "697d91", "2a354e", "e5dfbe", "9dcbd0"),
    ("chip8", "Binary Rise", "arch", "172b38", "6aab93", "426e76", "203a44", "ceefaa", "6ed4b6"),
]


def blend(a, b, t):
    a, b = (bytes.fromhex(v) for v in (a, b))
    return tuple(round(x + (y - x) * t) for x, y in zip(a, b))


def landmark(d, subject, ink, light, mid):
    # All plates share a horizon; the silhouette and its light source distinguish each machine.
    if subject in ("sail", "lighthouse"):
        if subject == "sail":
            d.polygon([(209, 129), (238, 79), (238, 129)], fill=light)
            d.polygon([(242, 94), (268, 129), (242, 129)], fill=mid)
            d.polygon([(203, 132), (273, 132), (261, 140), (216, 140)], fill=ink)
        else:
            d.polygon([(221, 138), (227, 83), (239, 83), (247, 138)], fill=ink)
            d.rectangle((224, 77, 242, 87), fill=light)
            d.polygon([(219, 77), (233, 67), (247, 77)], fill=ink)
            d.rectangle((225, 101, 241, 108), fill=mid)
    elif subject in ("tram", "train", "bridge"):
        d.arc((135, 100, 300, 177), 180, 360, fill=ink, width=4)
        d.line((121, 127, 320, 127), fill=ink, width=5)
        for x in range(144, 311, 20):
            d.line((x, 128, x, 153), fill=ink, width=3)
        if subject != "bridge":
            for x in range(168, 246, 26):
                d.rounded_rectangle((x, 111, x+24, 123), radius=3, fill=ink)
                for i in range(3): d.rectangle((x+3+i*7, 114, x+6+i*7, 118), fill=light)
            if subject == "tram":
                d.line((100, 93, 307, 93), fill=mid)
                d.line([(204,111),(210,99),(207,93)],fill=ink,width=2)
        else:
            for x in (162, 272):
                d.line((x, 88, x, 129), fill=ink, width=3)
                d.line([(125,125),(x,89),(216,122),(272,89),(311,125)],fill=ink,width=2)
    elif subject in ("planet", "balloon"):
        if subject == "planet":
            d.ellipse((196, 43, 250, 97), fill=light)
            d.polygon([(168,91),(219,72),(276,59),(256,69),(204,86)],fill=mid)
            d.line((174,90,274,58),fill=light,width=2)
        else:
            d.ellipse((205, 44, 245, 83),fill=light)
            d.ellipse((217, 44, 234, 83),fill=mid)
            d.polygon([(208,75),(243,75),(230,91),(222,91)],fill=mid)
            d.line([(219,85),(223,99),(231,99),(235,85)],fill=ink)
            d.rectangle((223,97,231,102),fill=ink)
    elif subject == "gondola":
        for x,y in [(139,78),(227,96)]:
            d.line((0,48,320,114),fill=ink,width=2)
            d.line((x,y,x,y+11),fill=ink,width=2)
            d.rounded_rectangle((x-12,y+10,x+12,y+25),radius=4,fill=ink)
            d.rectangle((x-8,y+13,x-1,y+18),fill=light)
            d.rectangle((x+2,y+13,x+8,y+18),fill=mid)
    elif subject == "domes":
        for x,y,r in [(190,122,28),(252,126,19)]:
            d.pieslice((x-r,y-r,x+r,y+r),180,360,fill=ink)
            d.rectangle((x-r+3,y,x+r-3,145),fill=ink)
            d.line((x-6,y-r+3,x+7,y-3),fill=light,width=2)
    elif subject == "mill":
        d.polygon([(214,143),(222,91),(235,91),(245,143)],fill=ink)
        for i in range(4):
            a=i*math.pi/2+.4
            x,y=math.cos(a),math.sin(a)
            d.polygon([(229,94),(229+31*x,94+31*y),(229+28*x-7*y,94+28*y+7*x)],fill=ink)
        d.ellipse((226,91,232,97),fill=light)
    elif subject == "tower":
        d.polygon([(213,145),(229,67),(233,67),(249,145)],fill=ink)
        for y in (90,107,123): d.line((217,y,244,y),fill=mid,width=2)
        d.line((231,51,231,82),fill=ink,width=2)
        d.ellipse((229,49,233,53),fill=light)
        for r in (9,15): d.arc((231-r,51-r,231+r,51+r),311,48,fill=light)
    elif subject == "dish":
        d.polygon([(213,141),(229,109),(240,141)],fill=ink)
        d.polygon([(199,83),(260,102),(250,112),(237,116),(222,112),(210,102)],fill=ink)
        d.line([(226,100),(235,78),(242,99)],fill=mid,width=2)
        d.ellipse((233,76,237,80), fill=light)
    else:
        for x,y in [(201,85),(216,71),(231,75),(246,90)]:
            d.rectangle((x,y,x+12,143), fill=ink)
            d.rectangle((x,y,x+12,y+4), fill=light)


def draw_plate(index, plate):
    system, name, subject, sky, dusk, ridge, dark, glow, key = plate
    rng = Random(77 + index)
    im = Image.new("RGB", (320, 168))
    d = ImageDraw.Draw(im)
    for y in range(168): d.line((0,y,320,y), fill=blend(sky,dusk,min(1,(y//3)*3/126)))
    for _ in range(60):
        x,y=rng.randrange(320),rng.randrange(6,75)
        d.point((x,y),fill=blend(sky,glow,rng.uniform(.24,.70)))
    sun_x, sun_y, radius = [(73,50,15),(61,73,18),(122,64,22),(90,59,12),(55,37,17),
                            (94,53,6),(87,64,10),(123,72,21),(61,69,19),(88,42,13),
                            (103,68,19),(68,41,10),(116,53,14)][index]
    d.ellipse((sun_x-radius,sun_y-radius,sun_x+radius,sun_y+radius),fill="#"+glow)
    for _ in range(14):
        x,y=rng.randrange(320),rng.randrange(47,87)
        d.line((x,y,x+rng.randrange(4,30),y),fill=blend(sky,dusk,y/125+.10))
    for level in range(3):
        y=98+level*15
        peaks=[(x,y+rng.randint(-17,9)) for x in range(-8,346,15+index%8)]
        d.polygon(peaks+[(345,168),(-8,168)],fill=blend(ridge,dark,level*.28))
    if subject in ("sail", "lighthouse", "bridge"):
        d.rectangle((0,123,320,168),fill=blend(ridge,sky,.4))
        for _ in range(180):
            x,y=rng.randrange(320),rng.randrange(125,168)
            d.line((x,y,x+rng.randrange(2,13),y),fill=blend(ridge,dusk,rng.uniform(.05,.62)))
        for y in range(127,160,4):
            x=sun_x+rng.randrange(-10,9)
            d.line((x-8,y,x+9,y),fill=blend(dusk,glow,.40))
    elif subject in ("train", "tram"):
        for x in range(-4,320,9):
            roof=rng.randint(76,112)
            d.rectangle((x,roof,x+8,146),fill=blend(dark,ridge,.48))
            for y in range(roof+3,126,5):
                if rng.random()<.6: d.rectangle((x+3,y,x+4,y+1),fill=blend(ridge,glow,.55))
    elif subject == "tower":
        for x in range(-4,328,7):
            y=rng.randint(92,123)
            d.polygon([(x,y),(x-6,y+22),(x+6,y+22)],fill=blend(dark,ridge,.24))
            d.line((x,y+19,x,y+35),fill=blend(dark,ridge,.24),width=2)
    elif subject == "gondola":
        for x,y in [(33,65),(110,59),(174,83),(269,67)]:
            d.polygon([(x-47,119),(x,y),(x+51,117)],fill=blend(sky,ridge,.73))
            d.polygon([(x-12,y+14),(x,y),(x+16,y+15),(x+6,y+11),(x+2,y+14),(x-3,y+9)],fill=blend(dusk,glow,.52))
    elif subject in ("planet","domes","dish"):
        for _ in range(11):
            x,y=rng.randrange(315),rng.randrange(120,153)
            d.arc((x-13,y-3,x+13,y+3),0,180,fill=blend(dark,ridge,.65),width=1)
    elif subject == "mill":
        for x in range(-180,460,14):
            d.line((171,124,x,168),fill=blend(ridge,dark,.68),width=2)
    landmark(d,subject,"#"+dark,"#"+glow,blend(ridge,glow,.54))
    bank=[(x,150+round(5*math.sin(x/34+index))+rng.randrange(4)) for x in range(0,330,7)]
    d.polygon(bank+[(330,168),(0,168)], fill="#"+dark)
    for _ in range(94):
        x,y=rng.randrange(320),rng.randrange(146,168)
        if im.getpixel((x,y))!=tuple(bytes.fromhex(dark)):
            d.line((x,y,x+rng.randrange(2,8),y),fill=blend(ridge,dusk,.25))
    im.save(DEST / (system + ".png"), optimize=True)
    return {"name":name, "deck":"#"+dark, "light":"#"+glow, "key":"#"+key}


if __name__ == "__main__":
    DEST.mkdir(parents=True,exist_ok=True)
    skins={plate[0]:draw_plate(index,plate) for index,plate in enumerate(PLATES)}
    (DEST / "atlas.json").write_text(json.dumps(skins,indent=2)+"\n")
