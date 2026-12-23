"""Link chair materials, die-cut labels, leather grain and readout atlas."""

from math import sin, pi
from pathlib import Path
import bpy
import numpy as np
from PIL import Image, ImageDraw, ImageFont

from grid_mesh import V, X, Z, Mesh, rgb, dye

FRAME, BLUE, WHITE, STEEL, BRASS, GOLD, HOSE, RUBBER, VINYL, PIPING, LENS, ICE, WARM, PRINT, DISPLAY = range(15)
FINISH = (
    ("Structure", "283942", 0.48, 0.61),
    ("Enamel", "214e60", 0.4, 0.38),
    ("Fairings", "e5deca", 0.37, 0.25),
    ("Alloy", "a6b9b9", 0.31, 0.8),
    ("Bearing", "b8834f", 0.35, 0.69),
    ("Safety", "f1a72a", 0.47, 0.18),
    ("Conduit", "b64826", 0.58, 0.1),
    ("Boot", "131c23", 0.71, 0.03),
    ("Seat", "7e3930", 0.61, 0.0),
    ("Binding", "c68a58", 0.54, 0.0),
    ("Optical", "0c2834", 0.16, 0.67),
    ("Readout", "54ecff", 0.24, 0.12),
    ("Amber", "ffb244", 0.27, 0.15),
    ("Identification", "25323b", 0.6, 0.03),
    ("Telemetry", "124552", 0.36, 0.07),
)
FONT_DIR = Path(__file__).resolve().parents[3] / "art" / "barlow"
# The printed atlas uses 1024 x 1024 pixels with a narrow bleed between labels.
PAGE = {
    "title": (8, 8, 1016, 210),
    "bay": (8, 218, 402, 494),
    "plate": (412, 218, 1016, 494),
    "warning": (8, 504, 1016, 626),
    "stripe": (8, 636, 1016, 722),
    "button": (8, 732, 428, 864),
    "escape": (440, 732, 1016, 864),
    "side": (8, 876, 1016, 1016),
}


def sheet(display):
    size = (768, 432) if display else (1024, 1024)
    ink, cream, amber, teal = "#10212b", "#f2ebd9", "#ffb038", "#6deeff"
    im = Image.new("RGB", size, ink)
    g = ImageDraw.Draw(im)

    def line(x, y, message, h, color=cream, bold=False, anchor="lm"):
        face = "BarlowCondensed-Black.ttf" if bold else "BarlowCondensed-SemiBold.ttf"
        g.text((x, y), message, fill=color, font=ImageFont.truetype(str(FONT_DIR / face), h), anchor=anchor)

    if display:
        # High-contrast diagnostic screen. The electromechanical bar below
        # is modelled separately and changes in phase with the reader.
        g.rectangle((0, 0, 767, 431), fill="#052535")
        line(21, 49, "PILOT LINK", 65, cream, True)
        line(738, 49, "05", 87, amber, True, "rm")
        g.line((22, 95, 741, 95), fill=teal, width=3)
        for x in range(20, 760, 42):
            g.line((x, 120, x, 303), fill="#114150")
        for y in range(120, 310, 30):
            g.line((20, y, 738, y), fill="#114150")
        curve = []
        for i in range(718):
            a = (i + 88) % 208
            spike = (
                57 * np.exp(-(((a - 51) / 5) ** 2))
                - 96 * np.exp(-(((a - 61) / 4) ** 2))
                + 35 * np.exp(-(((a - 71) / 7) ** 2))
            )
            curve.append((i + 20, 216 + spike - 18 * sin(i * pi / 65) - 9 * sin(i * pi / 21)))
        g.line(curve, fill=teal, width=6)
        line(22, 365, "BIOMETRICS", 44, teal)
        for x, b in [(313, "ECG"), (517, "O₂")]:
            line(x, 352, b if x < 500 else "SAT", 32)
            line(x + 70, 365, "068" if x < 500 else "99", 69, cream, True)
        g.rounded_rectangle((670, 342, 733, 386), radius=6, fill="#144759")
        g.rectangle((691, 359, 711, 366), fill=teal)
        g.rectangle((698, 352, 704, 373), fill=teal)
        return im
    g.rectangle(PAGE["title"], fill=ink)
    g.rectangle((22, 22, 220, 196), fill=amber)
    line(120, 112, "05", 171, ink, True, "mm")
    line(250, 100, "LINK STATION", 134, cream, True)
    g.rectangle((252, 175, 993, 183), fill=amber)
    g.rounded_rectangle(PAGE["bay"], radius=18, outline=amber, width=9)
    line(202, 344, "05", 265, cream, True, "mm")
    g.rectangle(PAGE["plate"], fill=cream)
    line(436, 285, "SL  /  POD 05", 94, ink, True)
    line(436, 353, "PUBLIC SERVICE    •    48 V", 39, ink)
    rng = np.random.default_rng(95)
    x = 438
    while x < 988:
        w = int(rng.integers(2, 9))
        g.rectangle((x, 395, x + w, 462), fill=ink)
        x += w + int(rng.integers(2, 9))
    g.rectangle(PAGE["warning"], fill=amber)
    g.polygon([(29, 605), (74, 520), (119, 605)], fill=ink)
    line(74, 573, "!", 65, amber, True, "mm")
    line(144, 559, "KEEP CLEAR   /   POWERED HOOD", 70, ink, True)
    for x in range(-52, 1050, 158):
        g.polygon([(x, 722), (x + 64, 636), (x + 139, 636), (x + 75, 722)], fill=amber)
    line(218, 792, "LINK", 112, teal, True, "mm")
    line(720, 792, "RELEASE", 109, cream, True, "mm")
    g.rectangle(PAGE["side"], fill=cream)
    for n in range(3):
        x = 40 + n * 77
        g.polygon([(x, 897), (x + 48, 897), (x + 84, 946), (x + 48, 995), (x, 995), (x + 37, 946)], fill=ink)
    line(311, 942, "05  /  DIRECT DRIVE", 87, ink, True)
    return im


def finish_map(material):
    rng = np.random.default_rng(113 + material)
    n = 512
    y, x = np.mgrid[:n, :n]
    grain = rng.normal(0.0, 1.0, (n, n))
    base = np.array(rgb(FINISH[material][1])) ** (1 / 2.2)
    if material == LENS:
        # Curved blue gradient in the polished glass, with faint conductor
        # lines around the top and bottom of the scan window.
        v, u = y / n, x / n
        light = 0.55 + 0.38 * u + 0.25 * np.cos(6.28 * v) + 0.42 * np.exp(-(((v - 0.82 - 0.22 * u) / 0.085) ** 2))
        light += 0.27 * np.exp(-(((v - 0.29 + 0.12 * u) / 0.014) ** 2)) + 0.015 * np.sin(2 * pi * 90 * v)
        return light[:, :, None] * base
    if material == VINYL:
        # Worn grain with short directional creases.
        cells = np.cos(0.67 * x + 0.5 * np.sin(0.82 * y)) * np.cos(0.61 * y + 0.18 * grain)
        tones = 1 + 0.048 * grain + 0.06 * cells + 0.027 * np.sin(0.53 * x + 0.427 * y) * np.cos(0.6 * y)
    elif material == STEEL:
        tones = 1 + 0.032 * grain + 0.044 * rng.normal(0, 1, (n, 1))
    else:
        tones = 1 + 0.023 * grain + 0.013 * np.sin(0.11 * x) * np.cos(0.037 * y)
    values = tones[:, :, None] * base
    for _ in range(310):
        i, j = rng.integers(3, n - 16, size=2)
        w = int(rng.integers(1, 11))
        row = values[i : i + 1, j : j + w]
        edge = np.array([0.47, 0.44, 0.4]) if material != VINYL else np.array([0.71, 0.43, 0.26])
        amount = rng.uniform(0.06, 0.42)
        row[:] = row * (1 - amount) + edge * amount
    return values


def texture(mat, color, emission=False):
    array = np.asarray(color, dtype=np.float32)
    h, w = array.shape[:2]
    rgba = np.ones((h, w, 4), np.float32)
    rgba[:, :, :3] = np.flipud(array / 255) if isinstance(color, Image.Image) else np.clip(array, 0, 1)
    image = bpy.data.images.new(mat.name + "_albedo", width=w, height=h, alpha=False)
    image.pixels.foreach_set(rgba.ravel())
    image.update()
    image.pack()
    tree = mat.node_tree
    node = tree.nodes.new("ShaderNodeTexImage")
    node.location = (-480, 242)
    node.image = image
    shader = tree.nodes["Principled BSDF"]
    tree.links.new(node.outputs["Color"], shader.inputs["Base Color"])
    if emission:
        tree.links.new(node.outputs["Color"], shader.inputs["Emission Color"])
        shader.inputs["Emission Strength"].default_value = 1.75


def finishes():
    result = []
    for k, (name, code, rough, metal) in enumerate(FINISH):
        mat = bpy.data.materials.new("Link_" + name)
        mat.use_nodes = True
        mat.diffuse_color = (*rgb(code), 1)
        inputs = mat.node_tree.nodes["Principled BSDF"].inputs
        inputs["Base Color"].default_value = mat.diffuse_color
        inputs["Roughness"].default_value = rough
        inputs["Metallic"].default_value = metal
        if k in (FRAME, BLUE, WHITE, STEEL, VINYL, LENS):
            texture(mat, finish_map(k))
        if k in (PRINT, DISPLAY):
            texture(mat, sheet(k == DISPLAY), k == DISPLAY)
        if k in (ICE, WARM):
            inputs["Emission Color"].default_value = mat.diffuse_color
            inputs["Emission Strength"].default_value = 2.4
        result.append(mat)
    return result


class Hardware(Mesh):
    def __init__(self, lod):
        super().__init__(lod)
        self.plates = {}

    def badge(self, role, center, width, height, basis):
        # +X runs to screen right. -Y is the face normal before rotation.
        shade = DISPLAY if role == "live" else PRINT
        if self.lod == 2:
            return
        x, y, r, b = PAGE[role] if role != "live" else (1, 1, 1023, 1023)
        face, uv = [], []
        for i, j in [(-1, -1), (1, -1), (1, 1), (-1, 1)]:
            p = V(center) + basis @ (X * i * width / 2 + Z * j * height / 2)
            face.append(self.v(p))
            uv.append(((r if i > 0 else x) / 1024, 1 - (y if j > 0 else b) / 1024))
        self.plates[len(self.faces)] = uv
        self.face(face, shade, False, uv)

    def build(self, layer, rig, materials, suffix):
        if not self.lod:
            return self.finish("LinkChair" + suffix, layer, materials, rig=rig)
        slots = [0] * len(materials)
        crowd = [dye("Link_Housing" + suffix, 0.58, 0.22), dye("Link_Instruments" + suffix, 0.32, 0.18)]
        if self.lod == 1:
            crowd.extend([dye("Link_Fittings" + suffix, 0.36, 0.69), materials[PRINT], materials[DISPLAY]])
            for k in (STEEL, BRASS, LENS):
                slots[k] = 2
            slots[PRINT] = 3
            slots[DISPLAY] = 4
        for k in (ICE, WARM):
            slots[k] = 1
        shader = crowd[1].node_tree.nodes["Principled BSDF"].inputs
        shader["Emission Color"].default_value = (0.068, 0.31, 0.34, 1)
        shader["Emission Strength"].default_value = 1.25
        obj = self.finish(
            "LinkChair" + suffix,
            layer,
            crowd,
            rig=rig,
            slots=slots,
            palette=[m.diffuse_color[:] for m in materials],
        )
        if self.plates:
            mesh = obj.data
            coords = np.zeros((len(mesh.loops), 2), np.float32)
            for index, uv in self.plates.items():
                coords[mesh.polygons[index].loop_start : mesh.polygons[index].loop_start + 4] = uv
            mesh.uv_layers.new(name="UVMap").data.foreach_set("uv", coords.ravel())
        return obj
