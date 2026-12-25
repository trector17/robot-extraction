"""The ten container liveries: paints art/containers/liveries.webp.

    paint_containers.py OUT.webp [contact_sheet.png]

One 2048 x 1024 tile per company, stacked top to bottom in LIVERIES order.
A tile holds the long side for both lengths, the doors and the closed end
(rectangles below, the same as in build_containers.py). Colour is the paint
or stencil ink, alpha is where it goes; the box's own colour shows elsewhere
and comes from scripts/deploy/shipping_containers.gd. All names are made up,
and the owner codes end in X, which real container codes never do.
"""
import math
import os
import sys

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
FONTS = os.path.join(HERE, "..", "..", "art", "barlow")
TILE = (2048, 1024)
RECT = {"40": (0, 0, 2048, 436), "20": (0, 438, 1024, 436), "door": (1026, 438, 549, 585), "front": (1577, 438, 460, 490)}
PAD = 60
SS = 2          # drawn at twice the size, then shrunk

CREAM, WHITE, BLACK = (226, 214, 186), (232, 232, 226), (24, 24, 26)


def font(px, heavy=True):
    return ImageFont.truetype(os.path.join(FONTS, "BarlowCondensed-%s.ttf" % ("Black" if heavy else "SemiBold")), max(6, int(px)))


class Face:
    """One panel in metres: (0, 0) top left, seen from outside."""

    def __init__(self, tile, key, wide):
        x, y, w, h = RECT[key]
        self.w, self.h, self.key = wide, 2.6, key
        self.at, self.size = (x, y), (w, h)
        self.sx, self.sy = w * SS / wide, h * SS / 2.6
        self.img = Image.new("RGBA", (w * SS, h * SS), (0, 0, 0, 0))
        self.d = ImageDraw.Draw(self.img)
        self.tile = tile

    def p(self, x, y):
        return (x * self.sx, y * self.sy)

    def rect(self, x, y, w, h, c):
        self.d.rectangle([self.p(x, y), self.p(x + w, y + h)], fill=(*c, 255))

    def poly(self, pts, c):
        self.d.polygon([self.p(*q) for q in pts], fill=(*c, 255))

    def disc(self, x, y, r, c, hole=0.0):
        self.d.ellipse([self.p(x - r, y - r), self.p(x + r, y + r)], fill=(*c, 255))
        if hole:
            self.d.ellipse([self.p(x - hole, y - hole), self.p(x + hole, y + hole)], fill=(0, 0, 0, 0))

    def wipe(self, pts):
        self.d.polygon([self.p(*q) for q in pts], fill=(0, 0, 0, 0))

    def text(self, s, x, y, high, c, heavy=True, anchor="l", track=0.0, stencil=False, slant=0.0, fit=None):
        """Capitals `high` metres tall with the top of the letters at y.
        `fit` shrinks the line to that width; it is never stretched."""
        px = high * self.sy / 0.7
        f = font(px, heavy)
        def width(f):
            return sum(f.getlength(ch) for ch in s) + track * self.sx * (len(s) - 1)
        if fit and width(f) > fit * self.sx:
            k = fit * self.sx / width(f)
            y += high * (1 - k) / 2
            high *= k
            f = font(px * k, heavy)
        w = width(f)
        box = f.getbbox("H")
        layer = Image.new("L", (int(w) + 2 * PAD, int(f.size * 1.5)), 0)
        d = ImageDraw.Draw(layer)
        cx = PAD
        for ch in s:
            d.text((cx, 10 - box[1]), ch, font=f, fill=255)
            if stencil and ch in "BDOPQ0469":
                mid = cx + f.getlength(ch) / 2
                g = max(2, f.size * 0.02)
                d.rectangle([mid - g, 0, mid + g, layer.height], fill=0)
            cx += f.getlength(ch) + track * self.sx
        if slant:
            layer = layer.transform(layer.size, Image.AFFINE, (1, slant, -slant * f.size * 0.75, 0, 1, 0), Image.BICUBIC)
        X, Y = self.p(x, y)
        X -= {"l": 0, "m": w / 2, "r": w}[anchor]
        ink = Image.new("RGBA", layer.size, (*c, 255))
        ink.putalpha(layer)
        self.img.alpha_composite(ink, (max(0, int(X) - PAD), max(0, int(Y) - 10)))
        self.d = ImageDraw.Draw(self.img)
        return w / self.sx

    def done(self):
        small = self.img.resize(self.size, Image.LANCZOS)
        self.tile.paste(small, self.at)


def code(prefix, serial):
    """Owner code, serial and its check digit (ISO 6346 sum)."""
    value, v = {}, 10
    for ch in "ABCDEFGHIJKLMNOPQRSTUVWXYZ":
        if v % 11 == 0:
            v += 1
        value[ch] = v
        v += 1
    body = prefix + serial
    total = sum((value[ch] if ch.isalpha() else int(ch)) * 2 ** i for i, ch in enumerate(body))
    return "%s %s" % (prefix, serial), str(total % 11 % 10)


def number(f, L, right, y, ink, high=0.115):
    """Container number with the boxed check digit, then the type code."""
    main, check = L["code"]
    cw = high * 0.75
    f.rect(right - cw - 0.03, y - 0.025, cw + 0.05, high + 0.05, ink)
    X = (right - cw - 0.012, y - 0.009)
    f.d.rectangle([f.p(*X), f.p(X[0] + cw + 0.014, y + high + 0.009)], fill=(0, 0, 0, 0))
    f.text(check, right - cw / 2, y, high, ink, False, "m")
    f.text(main, right - cw - 0.07, y, high, ink, False, "r")


WEIGHTS = [("MAX GROSS", "30,480 KG", "67,200 LB"), ("TARE", None, None), ("NET", None, None), ("CU. CAP", None, None)]


def doors(tile, L):
    f = Face(tile, "door", 2.44)
    ink = L["ink"]
    # Clear lanes between the lock rods: 0.46-0.97, 1.47-1.98 (metres).
    if L.get("door"):
        L["door"](f, L)
    number(f, L, 1.975, 0.30, ink, 0.062)
    f.text("TYPE " + L["type"], 1.975, 0.43, 0.075, ink, False, "r")
    # Text stays off the pressed ribs at 0.83-0.99 and 1.57-1.73.
    y = 1.04
    for name, kg, lb in L["weights"]:
        f.text(name, 1.475, y, 0.046, ink, False)
        f.text(kg, 1.97, y, 0.046, ink, False, "r")
        f.text(lb, 1.97, y + 0.064, 0.046, ink, False, "r")
        y += 0.155
    f.rect(1.475, 0.995, 0.50, 0.012, ink)
    f.rect(1.475, y - 0.03, 0.50, 0.012, ink)
    # Height and shock stickers low on the doors.
    f.rect(1.48, 1.85, 0.22, 0.15, (214, 168, 34))
    f.text("2.6 M", 1.59, 1.895, 0.06, BLACK, True, "m")
    f.poly([(1.86, 1.83), (1.96, 2.01), (1.76, 2.01)], (214, 168, 34))
    f.text("!", 1.86, 1.89, 0.09, BLACK, True, "m")
    f.done()


def make(L):
    tile = Image.new("RGBA", TILE, (0, 0, 0, 0))
    for key, wide in (("40", 12.2), ("20", 6.1)):
        f = Face(tile, key, wide)
        L["side"](f, L)
        number(f, L, wide - 0.32, 0.24, L["ink"])
        f.text(("42 " if key == "40" else "22 ") + L["type"], wide - 0.32, 0.42, 0.10, L["ink"], False, "r")
        f.done()
    doors(tile, L)
    f = Face(tile, "front", 2.44)
    L["front"](f, L)
    number(f, L, 2.2, 0.24, L["ink"], 0.085)
    f.done()
    # Transparent pixels take the ink's colour, so shrinking makes no halo.
    under = Image.new("RGBA", TILE, (*L["ink"], 0))
    a = tile.getchannel("A")
    rgb = Image.composite(tile.convert("RGB"), under.convert("RGB"), a.point(lambda v: 255 if v > 4 else 0))
    rgb.putalpha(a)
    return rgb


# ----------------------------------------------------------------- liveries
AMBER = (214, 138, 34)


def slashes(f, x, y, h, c, n=3, w=0.13, gap=0.10, lean=0.36):
    for i in range(n):
        a = x + i * (w + gap)
        f.poly([(a + lean * h, y), (a + lean * h + w, y), (a + w, y + h), (a, y + h)], c)


def rust_side(f, L):
    m = f.w * 0.5
    slashes(f, 0.42, 0.88, 0.95, AMBER)
    f.text("RUSTFIELD", 1.55, 0.72, 0.72, CREAM, stencil=True, fit=f.w - 2.2)
    f.text("SALVAGE & RECOVERY", 1.58, 1.62, 0.25, AMBER, track=0.03, fit=f.w - 2.2)
    if f.key == "40":
        f.text("06", 11.75, 1.35, 0.80, AMBER, anchor="r", stencil=True)
        slashes(f, 6.9, 0.88, 0.95, AMBER, 7)
    f.text("YARD 6  /  LANE C", 0.4, 2.12, 0.10, CREAM, False)


def rust_front(f, L):
    slashes(f, 0.3, 0.55, 0.42, AMBER)
    f.text("06", 1.35, 0.52, 0.50, AMBER, stencil=True)
    f.text("RUSTFIELD", 1.22, 1.22, 0.34, CREAM, anchor="m", stencil=True, fit=1.95)
    f.text("SALVAGE & RECOVERY", 1.22, 1.68, 0.13, CREAM, anchor="m", fit=1.9)


def rust_door(f, L):
    slashes(f, 0.48, 0.80, 0.30, AMBER, 3, 0.07, 0.05)
    f.text("RUSTFIELD", 0.475, 1.20, 0.17, CREAM, fit=0.455)
    f.text("06", 0.475, 0.30, 0.26, AMBER, stencil=True)


SKY = (142, 190, 214)


def waves(f, x, y, w, c, rows=3, amp=0.055, thick=0.075):
    for r in range(rows):
        top, low = [], []
        for i in range(41):
            u = i / 40
            yy = y + r * thick * 2.1 + amp * math.sin(u * math.tau * 2 + r * 0.9)
            top.append((x + u * w, yy))
            low.append((x + u * w, yy + thick))
        f.poly(top + low[::-1], c)


def oxbow_side(f, L):
    f.rect(0, 2.02, f.w, 0.16, SKY)
    waves(f, 0.4, 0.78, 1.25, SKY, 4)
    f.text("OXBOW LINE", 1.95, 0.66, 0.84, WHITE, fit=min(5.3, f.w - 2.4))
    if f.key == "40":
        f.text("RIVER  ·  RAIL  ·  ROAD".replace("·", "/"), 7.55, 1.02, 0.18, SKY, False, track=0.03)
        waves(f, 10.6, 0.78, 1.25, SKY, 4)


def oxbow_front(f, L):
    f.rect(0, 2.02, f.w, 0.16, SKY)
    waves(f, 0.52, 0.62, 1.4, SKY, 4)
    f.text("OXBOW LINE", 1.22, 1.38, 0.42, WHITE, anchor="m", fit=1.95)


def oxbow_door(f, L):
    waves(f, 0.475, 0.32, 0.48, SKY, 3, 0.025, 0.04)
    f.text("OXBOW", 0.475, 1.01, 0.20, WHITE, fit=0.455)
    f.text("LINE", 0.475, 1.25, 0.20, WHITE)


ICE, REDS = (40, 92, 138), (176, 38, 34)


def flake(f, x, y, r, c, t=0.055):
    for i in range(6):
        a = math.tau * i / 6 + math.pi / 6
        u, v = math.cos(a), math.sin(a)
        def q(d, s):
            return (x + u * d - v * s, y + v * d + u * s)
        f.poly([q(0, -t / 2), q(r, -t / 2), q(r, t / 2), q(0, t / 2)], c)
        for s in (-1, 1):
            f.poly([q(r * 0.52, 0), q(r * 0.62, 0), q(r * 0.88, s * r * 0.27), q(r * 0.78, s * r * 0.27)], c)


def tallow_side(f, L):
    f.rect(0, 0.62, f.w, 0.09, REDS)
    f.rect(0, 1.80, f.w, 0.26, REDS)
    flake(f, 0.98, 1.25, 0.46, ICE)
    f.text("TALLOWGATE", 1.75, 0.86, 0.58, ICE, fit=f.w - 2.2)
    f.text("COLD CHAIN", 1.77, 1.54, 0.17, REDS, track=0.10)
    if f.key == "40":
        f.text("-25 C", 11.6, 0.90, 0.52, ICE, anchor="r")
        flake(f, 8.7, 1.25, 0.46, ICE)
    f.text("KEEP FROZEN", 0.42, 1.855, 0.15, WHITE, track=0.05)


def tallow_front(f, L):
    f.rect(0, 1.80, f.w, 0.26, REDS)
    flake(f, 1.22, 0.92, 0.42, ICE)
    f.text("TALLOWGATE", 1.22, 1.46, 0.26, ICE, anchor="m", fit=1.95)


def tallow_door(f, L):
    f.rect(0, 1.80, f.w, 0.26, REDS)
    flake(f, 0.72, 0.52, 0.24, ICE, 0.035)
    f.text("TALLOWGATE", 0.475, 1.01, 0.13, ICE, fit=0.455)
    f.text("COLD CHAIN", 0.475, 1.17, 0.09, REDS, fit=0.455)


def ingot(f, x, y, s, c):
    for a, b in ((0, 1), (1, 1), (0.5, 0)):
        X, Y = x + a * s * 1.02, y + b * s * 0.56
        f.poly([(X + 0.18 * s, Y), (X + 0.80 * s, Y), (X + 0.98 * s, Y + 0.5 * s), (X, Y + 0.5 * s)], c)


def brack_side(f, L):
    ingot(f, 0.42, 0.72, 0.62, CREAM)
    f.text("BRACKWATER", 2.0, 0.62, 0.62, CREAM, stencil=True, fit=f.w - 2.45)
    f.text("ORE & METALS", 2.02, 1.38, 0.34, CREAM, stencil=True, fit=f.w - 2.4)
    for i in range(int(f.w / 0.44) + 1):     # loader stripes on the foot
        f.poly([(i * 0.44 + 0.18, 2.06), (i * 0.44 + 0.40, 2.06), (i * 0.44 + 0.22, 2.28), (i * 0.44, 2.28)], CREAM)
    if f.key == "40":
        f.text("BULK 14", 11.7, 1.02, 0.50, CREAM, anchor="r", stencil=True)


def brack_front(f, L):
    ingot(f, 0.62, 0.55, 0.60, CREAM)
    f.text("BRACKWATER", 1.22, 1.38, 0.34, CREAM, anchor="m", stencil=True, fit=1.95)


def brack_door(f, L):
    ingot(f, 0.48, 0.32, 0.26, CREAM)
    f.text("BRACKWATER", 0.475, 1.01, 0.14, CREAM, fit=0.455)


LEMON = (226, 196, 62)


def mast(f, x, y, h, c):
    f.rect(x - 0.035 * h, y, 0.07 * h, h, c)
    f.poly([(x - 0.09 * h, y + 0.06 * h), (x - 0.09 * h, y + 0.80 * h), (x - 0.58 * h, y + 0.80 * h)], c)
    f.poly([(x + 0.09 * h, y + 0.20 * h), (x + 0.09 * h, y + 0.80 * h), (x + 0.42 * h, y + 0.80 * h)], c)
    f.poly([(x - 0.62 * h, y + 0.87 * h), (x + 0.50 * h, y + 0.87 * h), (x + 0.36 * h, y + h), (x - 0.46 * h, y + h)], c)


def green_side(f, L):
    mast(f, 1.22, 0.42, 1.55, LEMON)
    f.text("greenmast".upper(), 2.35, 0.78, 0.56, WHITE, slant=0.18, fit=f.w - 2.95)
    f.text("CARRIERS", 2.35, 1.48, 0.28, LEMON, slant=0.18, track=0.12)
    if f.key == "40":
        f.rect(6.9, 1.02, 4.9, 0.10, LEMON)
        f.rect(6.6, 1.22, 5.2, 0.10, LEMON)
        f.text("SERVICE 3 NORTH", 11.8, 1.48, 0.26, WHITE, False, "r")


def green_front(f, L):
    mast(f, 1.26, 0.45, 1.10, LEMON)
    f.text("GREENMAST", 1.22, 1.68, 0.28, WHITE, anchor="m", slant=0.18, fit=1.85)


def green_door(f, L):
    mast(f, 0.76, 0.28, 0.52, LEMON)
    f.text("GREENMAST", 0.475, 1.01, 0.14, WHITE, fit=0.455)
    f.text("CARRIERS", 0.475, 1.17, 0.10, LEMON, fit=0.455)


PEARL = (214, 224, 220)


def moon(f, x, y, r, c):
    f.disc(x, y, r, c)
    f.d.ellipse([f.p(x - r * 0.45, y - r * 0.98), f.p(x + r * 1.35, y + r * 0.82)], fill=(0, 0, 0, 0))


def selene_side(f, L):
    f.poly([(0, 1.95), (f.w, 1.55), (f.w, 1.68), (0, 2.12)], PEARL)
    moon(f, 1.12, 1.10, 0.60, PEARL)
    f.disc(1.42, 0.94, 0.07, AMBER)
    f.text("SELENE", 2.15, 0.60, 0.70, PEARL, track=0.10, fit=f.w - 3.4)
    f.text("DEEP FREIGHT", 2.18, 1.42, 0.17, AMBER, track=0.12, fit=f.w - 2.6)
    if f.key == "40":
        moon(f, 9.4, 1.0, 0.42, PEARL)
        f.text("LUNAR SERVICE", 6.7, 0.94, 0.20, PEARL, False, track=0.05)


def selene_front(f, L):
    moon(f, 1.12, 1.00, 0.48, PEARL)
    f.disc(1.38, 0.88, 0.055, AMBER)
    f.text("SELENE", 1.22, 1.62, 0.32, PEARL, anchor="m", track=0.05, fit=1.8)


def selene_door(f, L):
    moon(f, 0.70, 0.52, 0.23, PEARL)
    f.text("SELENE", 0.475, 1.01, 0.17, PEARL, fit=0.455)
    f.text("DEEP FREIGHT", 0.475, 1.20, 0.08, AMBER, fit=0.455)


def hollis_side(f, L):
    f.disc(0.92, 1.18, 0.52, BLACK, 0.34)
    f.disc(1.52, 1.18, 0.52, BLACK, 0.34)
    f.text("HOLLIS & DRUMM", 2.35, 0.72, 0.66, BLACK, fit=f.w - 2.75)
    f.text("CONTRACT HAULAGE", 2.37, 1.50, 0.20, BLACK, False, track=0.06, fit=f.w - 2.8)
    if f.key == "40":
        f.rect(8.9, 0.86, 2.85, 0.80, BLACK)
        f.text("H&D 217", 10.32, 1.04, 0.44, (222, 172, 40), anchor="m")


def hollis_front(f, L):
    f.disc(0.92, 0.98, 0.42, BLACK, 0.27)
    f.disc(1.42, 0.98, 0.42, BLACK, 0.27)
    f.text("HOLLIS & DRUMM", 1.22, 1.60, 0.24, BLACK, anchor="m", fit=1.95)


def hollis_door(f, L):
    f.disc(0.60, 0.48, 0.15, BLACK, 0.095)
    f.disc(0.82, 0.48, 0.15, BLACK, 0.095)
    f.text("HOLLIS", 0.475, 1.01, 0.17, BLACK, fit=0.455)
    f.text("& DRUMM", 0.475, 1.21, 0.17, BLACK, fit=0.455)


def pike_side(f, L):
    a, w = (f.w * 0.60, 1.5) if f.key == "40" else (3.2, 1.0)
    f.poly([(a, 0), (a + w, 0), (a + w - 1.15, 2.6), (a - 1.15, 2.6)], WHITE)
    f.wipe([(a + 0.2, 0), (a + 0.34, 0), (a - 0.81, 2.6), (a - 0.95, 2.6)])
    if f.key == "40":
        f.text("PIKE STREET", 0.45, 0.72, 0.72, WHITE, slant=0.12, fit=5.7)
        f.text("HAULAGE", 0.45, 1.62, 0.30, BLACK, slant=0.12, track=0.08)
        f.text("52", 10.9, 0.95, 0.95, WHITE, anchor="m", slant=0.12)
    else:
        f.text("PIKE", 0.42, 0.56, 0.46, WHITE, slant=0.12)
        f.text("STREET", 0.42, 1.16, 0.46, WHITE, slant=0.12)
        f.text("HAULAGE", 0.42, 1.80, 0.24, BLACK, slant=0.12, track=0.05)
        f.text("52", 4.95, 1.05, 0.68, WHITE, anchor="m", slant=0.12)


def pike_front(f, L):
    f.text("PIKE", 1.22, 0.55, 0.42, WHITE, anchor="m", slant=0.12)
    f.text("STREET", 1.22, 1.10, 0.42, WHITE, anchor="m", slant=0.12)
    f.text("52", 1.22, 1.68, 0.40, BLACK, anchor="m", slant=0.12)


def pike_door(f, L):
    f.text("PIKE", 0.475, 0.32, 0.20, WHITE)
    f.text("STREET", 0.475, 0.60, 0.20, WHITE, fit=0.455)
    f.text("52", 0.475, 1.02, 0.26, BLACK)


GREY = (44, 49, 55)


def bars(f, x, y, h, c, seed=7):
    v = seed
    while x < f.w and v < seed + 34:
        w = 0.022 + 0.030 * ((v * v * 7) % 5) / 4
        f.rect(x, y, w, h, c)
        x += w + 0.020 + 0.028 * ((v * 13) % 4) / 3
        v += 1
    return x


def null_side(f, L):
    f.rect(0.40, 0.70, 0.95, 0.95, GREY)
    f.wipe([(0.62, 0.92), (1.13, 0.92), (1.13, 1.43), (0.62, 1.43)])
    f.poly([(0.44, 1.58), (0.60, 1.62), (1.31, 0.77), (1.15, 0.73)], GREY)
    f.text("NULLPORT", 1.70, 0.74, 0.52, GREY, fit=f.w - 2.1)
    f.text("LEASING / POOL UNIT", 1.72, 1.42, 0.16, GREY, False, track=0.03, fit=f.w - 2.2)
    x0 = 9.0 if f.key == "40" else 3.55
    bars(f, x0, 1.86, 0.32, GREY)
    f.text("RETURN EMPTY TO ANY DEPOT", 0.42, 2.02, 0.10, REDS, False)


def null_front(f, L):
    f.rect(0.72, 0.52, 1.0, 1.0, GREY)
    f.wipe([(0.95, 0.75), (1.49, 0.75), (1.49, 1.29), (0.95, 1.29)])
    f.poly([(0.76, 1.45), (0.93, 1.49), (1.68, 0.59), (1.51, 0.55)], GREY)
    f.text("NULLPORT", 1.22, 1.72, 0.24, GREY, anchor="m")


def null_door(f, L):
    f.text("NULLPORT", 0.475, 0.32, 0.16, GREY, fit=0.455)
    f.text("LEASING", 0.475, 0.52, 0.09, GREY, False)
    bars_f = [0.016, 0.026, 0.010, 0.022, 0.032, 0.010, 0.018, 0.026, 0.012, 0.022, 0.016, 0.030]
    x = 0.475
    for b in bars_f:
        f.rect(x, 0.65, b, 0.16, GREY)
        x += b + 0.02


SAND = (222, 200, 148)


def flask(f, x, y, s, c):
    f.poly([(x + 0.36 * s, y), (x + 0.64 * s, y), (x + 0.64 * s, y + 0.08 * s), (x + 0.59 * s, y + 0.08 * s), (x + 0.59 * s, y + 0.36 * s),
            (x + s, y + s), (x, y + s), (x + 0.41 * s, y + 0.36 * s), (x + 0.41 * s, y + 0.08 * s), (x + 0.36 * s, y + 0.08 * s)], c)
    f.wipe([(x + 0.50 * s - 0.11 * s, y + 0.55 * s), (x + 0.61 * s, y + 0.55 * s), (x + 0.68 * s, y + 0.68 * s), (x + 0.32 * s, y + 0.68 * s)])


def diamond(f, x, y, r, c, n):
    f.poly([(x, y - r), (x + r, y), (x, y + r), (x - r, y)], BLACK)
    q = r * 0.92
    f.poly([(x, y - q), (x + q, y), (x, y + q), (x - q, y)], c)
    q = r * 0.80
    f.poly([(x - r * 0.20, y - r * 0.18), (x + r * 0.20, y - r * 0.18), (x + r * 0.30, y + r * 0.06), (x - r * 0.30, y + r * 0.06)], BLACK)
    f.text(n, x, y + r * 0.34, r * 0.30, BLACK, anchor="m")


def cinder_side(f, L):
    flask(f, 0.42, 0.62, 1.12, SAND)
    f.text("CINDERHOOK", 1.85, 0.70, 0.54, SAND, fit=f.w - 3.4)
    f.text("CHEMICAL CO.", 1.87, 1.40, 0.24, SAND, False, track=0.06, fit=f.w - 3.4)
    diamond(f, f.w - 0.95, 1.55, 0.42, (214, 122, 34), "8")
    if f.key == "40":
        f.text("CORROSIVE / STOW ON DECK", 10.6, 1.92, 0.13, SAND, False, "r")


def cinder_front(f, L):
    diamond(f, 1.22, 0.92, 0.42, (214, 122, 34), "8")
    f.text("CINDERHOOK", 1.22, 1.52, 0.28, SAND, anchor="m", fit=1.95)


def cinder_door(f, L):
    flask(f, 0.48, 0.32, 0.40, SAND)
    f.text("CINDERHOOK", 0.475, 1.01, 0.14, SAND, fit=0.455)
    diamond(f, 0.72, 1.36, 0.19, (214, 122, 34), "8")


def tare(kg):
    def pair(v):
        return ("{:,} KG".format(v), "{:,} LB".format(round(v * 2.20462 / 10) * 10))
    return [("MAX GROSS", *pair(30480)), ("TARE", *pair(kg)), ("NET", *pair(30480 - kg))]


# Order matters: shipping_containers.gd names the tiles in the same order.
LIVERIES = [
    dict(id="rustfield", bg=(43, 44, 46), ink=CREAM, code=code("RSFX", "205117"), type="S6", side=rust_side, front=rust_front, door=rust_door, weights=tare(2280)),
    dict(id="oxbow", bg=(29, 62, 110), ink=WHITE, code=code("OXBX", "731402"), type="G1", side=oxbow_side, front=oxbow_front, door=oxbow_door, weights=tare(2230)),
    dict(id="tallowgate", bg=(196, 194, 182), ink=ICE, code=code("TGCX", "118850"), type="R1", side=tallow_side, front=tallow_front, door=tallow_door, weights=tare(2960)),
    dict(id="brackwater", bg=(122, 50, 32), ink=CREAM, code=code("BWOX", "440936"), type="B3", side=brack_side, front=brack_front, door=brack_door, weights=tare(2510)),
    dict(id="greenmast", bg=(38, 86, 54), ink=WHITE, code=code("GMCX", "902753"), type="G1", side=green_side, front=green_front, door=green_door, weights=tare(2190)),
    dict(id="selene", bg=(28, 104, 108), ink=PEARL, code=code("SDFX", "360078"), type="L4", side=selene_side, front=selene_front, door=selene_door, weights=tare(2340)),
    dict(id="hollis", bg=(196, 142, 28), ink=BLACK, code=code("HDCX", "217564"), type="G1", side=hollis_side, front=hollis_front, door=hollis_door, weights=tare(2250)),
    dict(id="pike", bg=(186, 82, 26), ink=WHITE, code=code("PSHX", "880219"), type="G0", side=pike_side, front=pike_front, door=pike_door, weights=tare(2200)),
    dict(id="nullport", bg=(134, 142, 146), ink=GREY, code=code("NPLX", "000641"), type="G1", side=null_side, front=null_front, door=null_door, weights=tare(2270)),
    dict(id="cinderhook", bg=(96, 34, 52), ink=SAND, code=code("CHKX", "586325"), type="T8", side=cinder_side, front=cinder_front, door=cinder_door, weights=tare(3080)),
]

if __name__ == "__main__":
    tiles = [make(L) for L in LIVERIES]
    sheet = Image.new("RGBA", (TILE[0], TILE[1] * len(tiles)))
    for i, t in enumerate(tiles):
        sheet.paste(t, (0, i * TILE[1]))
    sheet.save(sys.argv[1], quality=90, method=4, exact=True)
    print("sheet", os.path.getsize(sys.argv[1]) // 1024, "KB")
    if len(sys.argv) > 2:
        out = Image.new("RGB", (TILE[0], TILE[1] * 5 // 1), (90, 90, 90))
        for i, (t, L) in enumerate(zip(tiles, LIVERIES)):
            bg = Image.new("RGBA", TILE, (*L["bg"], 255))
            bg.alpha_composite(t)
            out.paste(bg.convert("RGB").resize((TILE[0] // 2, TILE[1] // 2), Image.LANCZOS), ((i % 2) * 1024, (i // 2) * 512))
        out.crop((0, 0, 2048, 2560)).save(sys.argv[2])
