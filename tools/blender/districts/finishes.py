"""Deterministic PBR sheets and instrument printing for Blender district assets."""

import random
import tempfile
from math import cos, radians, sin
from pathlib import Path

import bpy
import numpy as np
from PIL import Image, ImageDraw, ImageFont

FONT = Path(__file__).resolve().parents[3] / "art/barlow/BarlowCondensed-Black.ttf"
# sRGB paint, surface roughness, metalness, susceptibility to oxidation.
PAINTS = {
    "red": ("b63321", 117, 34, 0.91),
    "orange": ("e26017", 123, 31, 0.74),
    "yellow": ("efaa26", 124, 35, 0.69),
    "ivory": ("e3d6b9", 116, 27, 0.52),
    "teal": ("1a8689", 115, 32, 0.62),
    "blue": ("265b8f", 120, 37, 0.72),
    "plum": ("8c2e58", 107, 27, 0.55),
    "olive": ("657853", 134, 15, 0.63),
    "iron": ("414953", 131, 122, 0.56),
    "rubber": ("232627", 201, 3, 0),
    "rust": ("8d452d", 190, 45, 1),
    "bronze": ("c27939", 102, 178, 0.38),
    "alloy": ("b9c3ca", 80, 204, 0.21),
    "steel": ("818d99", 116, 167, 0.35),
    "black": ("171d26", 134, 51, 0.14),
    "glass": ("235067", 36, 108, 0),
}
LIGHTS = {
    "ice": "#5ce8ff",
    "honey": "#ffb033",
    "white": "#f7e6cd",
    "red": "#ff3b2a",
    "pink": "#ff478e",
    "green": "#53ffbc",
    "blue": "#5395ff",
    "lemon": "#fff258",
}


def raw(color):
    return np.frombuffer(bytes.fromhex(color), dtype=np.uint8).astype(np.float32)


def pixels(data):
    return Image.fromarray(np.clip(data, 0, 255).astype(np.uint8))


def surface_sheet(yard):
    """Enamel loss, drawn rolling marks, oxidized runs and anisotropic scuffs."""
    n = 384
    base = Image.new("RGB", (n * 4, n * 4))
    orm = Image.new("RGB", base.size, (255, 127, 0))
    rng = np.random.default_rng(442 if yard else 976)
    ink = random.Random(81)
    cells = {}

    def cloud(w, h=None):
        tile = rng.random((h or w, w), dtype=np.float32)
        return np.asarray(Image.fromarray(tile).resize((n, n), Image.Resampling.BICUBIC))

    for index, (name, (hex_color, rough, metal, wear)) in enumerate(PAINTS.items()):
        u, v = index % 4 * n, index // 4 * n
        cells[name] = (
            (u + 6) / base.width,
            (v + 6) / base.height,
            (n - 12) / base.width,
            (n - 12) / base.height,
        )
        grain = cloud(n)
        bloom = cloud(6) * 0.45 + cloud(17) * 0.32 + cloud(41) * 0.23
        roughness = cloud(42) * 0.39 + cloud(115) * 0.30 + grain * 0.31
        streak = cloud(69, 6) * 0.7 + cloud(165, 13) * 0.3
        brush = cloud(9, n)
        scratches = Image.new("L", (n, n))
        leaks = Image.new("L", (n, n))
        for _ in range(34 if yard else 13):
            x, y = ink.randrange(n), ink.randrange(n)
            dx, dy = ink.uniform(12, 99), ink.uniform(-21, 22)
            for j in range(ink.choice([1, 1, 2, 4])):
                ImageDraw.Draw(scratches).line(
                    (x, y + j * 2, x + dx, y + j * 2 + dy), fill=ink.randint(80, 223)
                )
        for _ in range(26):
            x, y, dy = ink.randrange(n), ink.randrange(n), ink.randint(14, 111)
            ImageDraw.Draw(leaks).polygon([(x - 3, y), (x + 4, y), (x + 1, y + dy)], ink.randint(55, 181))
        scratch = np.array(scratches, dtype=np.float32) / 255
        drip = np.array(leaks, dtype=np.float32) / 255
        stress = bloom * 0.33 + roughness * 0.43 + streak * 0.16 + grain * 0.08 + 0.23 * drip + 0.29 * scratch
        wear *= 1 if yard else 0.49
        oxide = np.clip((stress - 0.823 + 0.20 * wear) * 28, 0, 1) * min(wear * 2, 1)
        edge = np.clip((stress - 0.893 + 0.19 * wear) * 35, 0, 1) * min(wear * 2, 1)
        tone = (bloom - 0.5) * 0.52 + (streak - 0.5) * 0.21 + (grain - 0.5) * 0.15 + (roughness - 0.5) * 0.28
        if name in ("steel", "alloy", "bronze"):
            tone += (brush - 0.5) * 0.24
        if name == "glass":
            tone = (cloud(9, 2) - 0.5) * 0.29 + (grain - 0.5) * 0.045
        if name == "rubber":
            tone += (cloud(9) - 0.5) * 0.31
        if name == "rust":
            edge *= 0.08
            tone += (roughness - 0.5) * 0.59
        patina = raw("9b4826") * (0.31 + bloom * 0.65 + grain * 0.62)[:, :, None]
        finish = raw(hex_color) * (1 + tone * (1.16 if yard else 0.61))[:, :, None]
        finish += ((scratch * 51 - drip * 31) * wear)[:, :, None]
        finish = finish * (1 - oxide[:, :, None]) + patina * oxide[:, :, None]
        finish = finish * (1 - edge[:, :, None]) + (edge * (83 + grain * 105))[:, :, None]
        r = rough + (grain - 0.5) * 22 + (bloom - 0.5) * 32 + oxide * 55 - edge * 80
        m = metal * (1 - oxide) + edge * 178
        base.paste(pixels(finish), (u, v))
        orm.paste(pixels(np.dstack([np.ones_like(m) * 255, r, m])), (u, v))
    return base, orm, cells


class PrintShop:
    """Bleed areas hold the colours of the plate up to each UV border."""

    def __init__(self, panels, yard):
        self.base = Image.new("RGB", (2048, 2048), "#11171a")
        self.emission = Image.new("RGB", self.base.size, "black")
        self.cells = {}
        self.font = ImageFont.truetype(str(FONT), 172)
        if len(panels) > 40:
            raise ValueError("One sheet accommodates 40 plates")
        for i, (key, spec) in enumerate(panels.items()):
            self.plate(key, (i % 4 * 512, i // 4 * 144), *spec)
        self.markings()
        self.gauge()
        self.clock()
        self.screen()
        self.radial()
        self.facings()
        for i, (name, color) in enumerate(LIGHTS.items()):
            lamp = Image.new("RGB", (256, 256), color)
            self.put("lamp_" + name, ((i + 4) * 256 % 2048, 1536 + (i + 4) // 8 * 256), lamp, 0.93)
        # The emissive print and LEDs remain legible under changing light.
        rng = np.random.default_rng(870)
        surface = np.array(self.base, dtype=np.float32)
        height = 1536
        detail = rng.uniform(0.89, 1.06, (height, self.base.width, 1))
        surface[:height] *= detail
        if yard:
            surface[:height][rng.random((height, self.base.width)) > 0.982] = [90, 73, 52]
        self.base = pixels(surface)

    def put(self, key, origin, image, light=0, border=6):
        if key in self.cells:
            raise ValueError(f"Duplicate print plate {key}")
        x, y = origin
        w, h = image.size
        self.base.paste(image, origin)
        if light:
            self.emission.paste(image.point(lambda v: v * light), origin)
        self.cells[key] = tuple(a / 2048 for a in (x + border, y + border, w - 2 * border, h - 2 * border))

    def lettering(self, layer, at, size, text, color):
        x, y = at
        bbox = self.font.getbbox(text)
        ink = Image.new("L", (bbox[2] - bbox[0], bbox[3] - bbox[1]))
        ImageDraw.Draw(ink).text((-bbox[0], -bbox[1]), text, font=self.font, fill=255)
        layer.paste(color, (x, y, x + size[0], y + size[1]), ink.resize(size, Image.Resampling.LANCZOS))

    def plate(self, key, at, title, subtitle, color, illuminated=False):
        tag = Image.new("RGB", (512, 144), "#0b1620")
        accent = LIGHTS[color] if color in LIGHTS else "#" + PAINTS[color][0]
        d = ImageDraw.Draw(tag)
        d.rounded_rectangle((9, 8, 502, 135), radius=9, outline=accent, width=3)
        if subtitle:
            d.rectangle((19, 17, 92, 126), fill=accent)
            for i in range(3):
                x = i * 16 + 24
                d.polygon([(x, 82), (x + 9, 82), (x + 27, 43), (x + 18, 43)], fill="#09151b")
            self.lettering(tag, (106, 23), (378, 65), title, "#f5eacf")
            self.lettering(tag, (109, 98), (371, 23), subtitle, accent)
        else:
            self.lettering(tag, (28, 23), (454, 96), title, accent)
        self.put(key, at, tag, 0.74 if illuminated else 0)

    def markings(self):
        for i, (key, color) in enumerate(
            (("hazard", "#e9ab33"), ("safety", "#e9e1c2"), ("dash", "#36d0c8"), ("danger", "#d84836"))
        ):
            a = Image.new("RGB", (512, 96), color)
            d = ImageDraw.Draw(a)
            for x in range(-96, 537, 84):
                d.polygon([(x, 96), (x + 42, 96), (x + 105, 0), (x + 63, 0)], fill="#192121")
            self.put(key, (512 * i, 1440), a, 0.18 if key == "dash" else 0)

    def gauge(self):
        tag = Image.new("RGB", (256, 256), "#e7d9b4")
        d = ImageDraw.Draw(tag)
        for k in range(41):
            a = radians(135 + k * 6.75)
            color = "#293237" if k < 34 else "#ae3320"

            def radial(r, a=a):
                return (128 + cos(a) * r, 128 + sin(a) * r)

            d.line((radial(110), radial(91 if k % 5 else 81)), fill=color, width=3)
            if k % 10 == 0:
                x, y = radial(65)
                self.lettering(tag, (int(x) - 9, int(y) - 8), (18, 17), str(k // 5), color)
        self.lettering(tag, (97, 172), (62, 22), "BAR", "#1a2227")
        self.put("dial", (0, 1536), tag, 0.12)

    def clock(self):
        tag = Image.new("RGB", (256, 256), "#152337")
        d = ImageDraw.Draw(tag)
        for k in range(60):
            a = radians(k * 6 - 90)

            def radial(r, a=a):
                return (128 + cos(a) * r, 128 + sin(a) * r)

            d.line(
                (radial(117), radial(107 if k % 5 else 99)),
                fill="#ffce6d" if k % 5 == 0 else "#55babb",
                width=2 if k % 5 else 5,
            )
            if k % 5 == 0:
                num = str(k // 5 or 12)
                x, y = radial(82)
                self.lettering(tag, (int(x) - 8 * len(num), int(y) - 11), (16 * len(num), 22), num, "#f9efd6")
        self.lettering(tag, (81, 159), (94, 12), "FOUNDRY", "#e9a33b")
        self.put("clock", (256, 1536), tag, 0.82)

    def screen(self):
        tag = Image.new("RGB", (256, 256), "#061e33")
        d = ImageDraw.Draw(tag)
        for i in range(0, 256, 16):
            d.line((0, i, 256, i), fill="#113d4b")
            d.line((i, 0, i, 256), fill="#113d4b")
        self.lettering(tag, (19, 15), (123, 23), "ZONE  04", "#ffba4e")
        self.lettering(tag, (172, 15), (61, 22), "1UP", "#6cf5ea")
        d.line((16, 47, 240, 47), fill="#4be3d6", width=3)
        for x, y in ((63, 94), (194, 86), (129, 143)):
            d.rectangle((x - 24, y - 16, x + 24, y + 9), fill="#7eeff6")
            d.rectangle((x - 16, y - 10, x + 16, y - 2), fill="#251a1f")
            d.rectangle((x - 28, y + 9, x + 28, y + 17), fill="#edab38")
            for j in (-1, 1):
                d.rectangle((x + j * 28 - 4, y - 6, x + j * 28 + 4, y + 8), fill="#df6064")
        d.polygon([(128, 184), (151, 218), (105, 218)], fill="#ffb842")
        d.rectangle((124, 168, 132, 178), fill="#ffffff")
        d.rectangle((13, 232, 179, 237), fill="#5ed4c5")
        d.rectangle((180, 232, 241, 237), fill="#df4852")
        self.put("screen", (512, 1536), tag, 0.98)

    def radial(self):
        tag = Image.new("RGB", (256, 256), "#0a2735")
        d = ImageDraw.Draw(tag)
        for r in [30, 55, 82, 110]:
            d.ellipse((128 - r, 128 - r, 128 + r, 128 + r), outline="#3f94a3", width=2)
        for a in range(0, 360, 30):
            d.line((128, 128, 128 + 111 * cos(radians(a)), 128 + 111 * sin(radians(a))), fill="#316072")
        for x, y in [(92, 106), (175, 155), (148, 57)]:
            d.rectangle((x - 5, y - 5, x + 5, y + 5), fill="#ffb032")
        d.polygon([(128, 108), (141, 141), (128, 133), (115, 141)], fill="#62fff6")
        self.put("radar", (768, 1536), tag, 0.83)

    def facings(self):
        for i, name in enumerate(["mesh", "cooler", "panel", "switches"]):
            tag = Image.new("RGB", (256, 256), "#0f191c")
            d = ImageDraw.Draw(tag)
            if i == 0:
                for k in range(-256, 512, 14):
                    d.line((k, 0, k + 256, 256), fill="#47555c", width=4)
                    d.line((k, 0, k - 256, 256), fill="#384954", width=3)
            elif i == 1:
                for x in range(3, 256, 9):
                    d.rectangle((x, 4, x + 4, 249), fill="#38444a")
                    d.line((x + 2, 7, x + 2, 245), fill="#70878c")
            else:
                for j in range(8):
                    y = 17 + 28 * j
                    d.rectangle((22, y, 48, y + 15), fill="#88989b")
                    d.rectangle((62, y, 224, y + 8), fill="#46565f")
                    d.rectangle((62, y, 75 + j % 3 * 54, y + 8), fill="#49dbdc" if j != 3 else "#fea939")
                    d.ellipse((193, y, 210, y + 17), fill="#db5c30" if j % 3 == 0 else "#55b6aa")
            self.put(name, ((4 + i) * 256, 1792), tag, 0.63 if i >= 2 else 0)


def material(name, base, second, glow=False):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    tree = mat.node_tree
    bsdf = tree.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = 0.42
    with tempfile.TemporaryDirectory() as tmp:
        for channel, image in (("Finish", base), ("Light" if glow else "ORM", second)):
            path = Path(tmp) / f"{name}_{channel}.png"
            image.save(path, compress_level=4)
            tex = tree.nodes.new("ShaderNodeTexImage")
            tex.image = bpy.data.images.load(str(path))
            tex.image.pack()
            tex.image.filepath = "//" + path.name
            tex.location = (-805, 240 if channel == "Finish" else -145)
            tex.label = channel
            if channel == "Finish":
                tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
            elif glow:
                tree.links.new(tex.outputs["Color"], bsdf.inputs["Emission Color"])
                bsdf.inputs["Emission Strength"].default_value = 1.35
            else:
                tex.image.colorspace_settings.name = "Non-Color"
                split = tree.nodes.new("ShaderNodeSeparateColor")
                split.location = (-412, -80)
                tree.links.new(tex.outputs["Color"], split.inputs["Color"])
                tree.links.new(split.outputs["Green"], bsdf.inputs["Roughness"])
                tree.links.new(split.outputs["Blue"], bsdf.inputs["Metallic"])
    return mat


def prepare(yard, labels):
    base, orm, cells = surface_sheet(yard)
    shop = PrintShop(labels, yard)
    family = "Foundry" if yard else "City"
    mats = [
        material(family + "Enamel", base, orm),
        material(family + "Graphics", shop.base, shop.emission, True),
    ]
    return mats, cells, shop.cells
