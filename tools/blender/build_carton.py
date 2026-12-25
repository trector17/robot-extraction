"""Cardboard box: `carton` (box with one shut flap) and `carton_flap` (the flap
that opens when the box is searched; its origin is on the hinge).

0.70 x 0.70 x 0.55 m. Printed side towards -Y (the game's front), hinge at +X."""
import math, os, sys, tempfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import prop_kit as k
import bpy
from PIL import Image, ImageDraw, ImageFilter, ImageFont

STEM = sys.argv.pop(1)
W, H, T = 0.35, 0.528, 0.0065
k.reset()
tmp = tempfile.mkdtemp()


def font(px):
    for name in ("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",):
        if os.path.exists(name):
            return ImageFont.truetype(name, px)
    return ImageFont.load_default(px)


def centred(d, x, y, text, px, ink=255):
    f = font(px)
    w = d.textlength(text, font=f)
    d.text((x - w / 2, y), text, ink, font=f)


def front_print():
    """Ink mask, 1400 x 1056 px = 0.70 x 0.528 m."""
    im = Image.new("L", (1400, 1056), 0)
    d = ImageDraw.Draw(im)
    for x in (980, 1180):   # this way up
        d.polygon([(x, 250), (x + 75, 350), (x + 28, 350), (x + 28, 500), (x - 28, 500), (x - 28, 350), (x - 75, 350)], fill=255)
    d.rectangle((880, 530, 1280, 548), fill=255)
    centred(d, 1080, 565, "THIS SIDE UP", 52)
    # A wine glass, the usual fragile mark.
    d.pieslice((700, 150, 840, 420), 0, 180, fill=255)
    d.rectangle((700, 250, 840, 290), fill=0); d.rectangle((762, 410, 778, 520), fill=255); d.rectangle((715, 520, 825, 540), fill=255)
    centred(d, 700, 700, "FRAGILE", 190)
    d.rectangle((250, 920, 1150, 932), fill=255)
    centred(d, 700, 945, "FOUNDRY SPARES   DO NOT STACK OVER 4 HIGH", 34)
    return im


def side_print():
    im = Image.new("L", (1400, 1056), 0)
    d = ImageDraw.Draw(im)
    d.ellipse((540, 230, 860, 550), outline=255, width=26)
    for i in range(10):
        a = math.tau * i / 10
        x, y = 700 + 182 * math.cos(a), 390 + 182 * math.sin(a)
        d.ellipse((x - 26, y - 26, x + 26, y + 26), fill=255)
    centred(d, 700, 345, "SF", 90)
    centred(d, 700, 640, "SCRAPLINE", 130)
    centred(d, 700, 785, "MACHINE PARTS  12 PCS", 56)
    return im


def label_print():
    """Shipping label, 480 x 360 px: 1 = ink."""
    im = Image.new("L", (480, 360), 0)
    d = ImageDraw.Draw(im)
    d.rectangle((6, 6, 473, 353), outline=255, width=5)
    d.rectangle((6, 100, 473, 104), fill=255); d.rectangle((250, 6, 254, 100), fill=255)
    d.text((22, 20), "TO: BAY 14", 255, font=font(30)); d.text((22, 58), "RUST TOWN", 255, font=font(26))
    d.text((270, 26), "7-C", 255, font=font(56))
    x, i = 40, 0
    while x < 430:
        w = 3 + (i * 7 % 5) * 2
        d.rectangle((x, 135, x + w, 270), fill=255)
        x += w + 4 + (i * 5 % 3) * 3; i += 1
    d.text((90, 285), "4406 2219 0817", 255, font=font(34))
    return im


def inked(mat, mask, u, v, ink, strength=0.86):
    """Print `mask` on a kit material. u, v: (object axis, scale, offset)."""
    path = os.path.join(tmp, "%d.png" % len(os.listdir(tmp)))
    mask.filter(ImageFilter.GaussianBlur(0.8)).save(path)
    t = mat.node_tree
    p = t.nodes["surface"]
    new = t.nodes.new
    sep, com, tex = new("ShaderNodeSeparateXYZ"), new("ShaderNodeCombineXYZ"), new("ShaderNodeTexImage")
    coord = new("ShaderNodeTexCoord")
    t.links.new(coord.outputs["Object"], sep.inputs[0])
    for slot, (axis, scale, offset) in enumerate((u, v)):
        m = new("ShaderNodeMath"); m.operation = "MULTIPLY_ADD"
        m.inputs[1].default_value, m.inputs[2].default_value = scale, offset
        t.links.new(sep.outputs[axis], m.inputs[0]); t.links.new(m.outputs[0], com.inputs[slot])
    tex.image = bpy.data.images.load(path); tex.image.colorspace_settings.name = "Non-Color"; tex.extension = "CLIP"
    t.links.new(com.outputs[0], tex.inputs[0])
    # Rubbed ink: a fine noise thins it out.
    n = new("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = 38; n.inputs["Detail"].default_value = 6
    t.links.new(coord.outputs["Object"], n.inputs["Vector"])
    r = new("ShaderNodeMapRange"); r.inputs[1].default_value, r.inputs[2].default_value, r.inputs[3].default_value, r.inputs[4].default_value = 0.36, 0.52, 0.15, strength
    t.links.new(n.outputs[0], r.inputs[0])
    f = new("ShaderNodeMath"); f.operation = "MULTIPLY"
    t.links.new(tex.outputs[0], f.inputs[0]); t.links.new(r.outputs[0], f.inputs[1])
    mix = new("ShaderNodeMix"); mix.data_type = "RGBA"
    t.links.new(f.outputs[0], mix.inputs[0]); mix.inputs[7].default_value = (*ink, 1)
    src = p.inputs["Base Color"].links[0].from_socket
    t.links.new(src, mix.inputs[6]); t.links.new(mix.outputs[2], p.inputs["Base Color"])
    return mat


INK = (0.055, 0.030, 0.022)
RED = (0.30, 0.035, 0.022)
plain = k.cardboard("card")
tape = k.plastic("tape", (0.37, 0.235, 0.105), 0.32, 0.55)


def board(x0, x1, y0, y1, bend=0.0, z=0.0):
    """A flap: a sheet of board with a soft bend and thickness."""
    nx, ny = 6, 8
    g = k.grid([[(x0 + (x1 - x0) * i / nx, y0 + (y1 - y0) * j / ny, z + bend * math.sin(math.pi * i / nx) + 0.004 * math.sin(j * 1.8 + i * 0.6)) for j in range(ny + 1)] for i in range(nx + 1)], plain)
    k.modifier(g, "SOLIDIFY", thickness=T, offset=-1)
    return g


def strip(points, width, across, mat=tape, thick=0.0012, notch=True):
    """Parcel tape along `points`, torn at the last end."""
    from mathutils import Vector
    rows = []
    n = 7
    for i, p in enumerate(points):
        torn = 0.012 if notch and i == len(points) - 1 else 0.0
        way = (Vector(points[i]) - Vector(points[i - 1])).normalized() if i else Vector((0, 0, 0))
        rows.append([Vector(p) + Vector(across) * width * (j / (n - 1) - 0.5) + way * torn * ((j * 5) % 3 - 1) for j in range(n)])
    g = k.grid(rows, mat)
    k.modifier(g, "SOLIDIFY", thickness=thick, offset=0)
    return g


if STEM == "carton":
    front = inked(k.cardboard("front"), front_print(), (0, 1 / 0.70, 0.5), (2, 1 / H, 0), RED)
    back = inked(k.cardboard("back"), front_print(), (0, -1 / 0.70, 0.5), (2, 1 / H, 0), RED)
    left = inked(k.cardboard("left"), side_print(), (1, -1 / 0.70, 0.5), (2, 1 / H, 0), INK)
    right = inked(k.cardboard("right"), side_print(), (1, 1 / 0.70, 0.5), (2, 1 / H, 0), INK)
    paper = inked(k.plastic("paper", (0.62, 0.58, 0.50), 0.85, 0.35), label_print(), (0, 1 / 0.20, 1.5), (2, 1 / 0.15, -2.1667), (0.03, 0.03, 0.035), 0.95)
    walls = []
    n = 8
    # Walls bow out a little in the middle: the box is full and has been wet.
    def wall(at, mat, flip):
        rows = [[at(i / n * 2 - 1, j / n) for i in range(n + 1)] for j in range(n + 1)]
        g = k.grid(rows, mat)
        k.modifier(g, "SOLIDIFY", thickness=T, offset=1 if flip else -1)
        return g
    def bow(u, v, much):
        return much * (1 - u * u) * math.sin(math.pi * v)
    R = W - 0.010
    walls.append(wall(lambda u, v: (u * R, -W - bow(u, v, 0.009), v * H), front, False))
    walls.append(wall(lambda u, v: (u * R, W + bow(u, v, 0.006), v * H), back, True))
    walls.append(wall(lambda u, v: (-W - bow(u, v, 0.007), u * R, v * H), left, True))
    walls.append(wall(lambda u, v: (W + bow(u, v, 0.010), u * R, v * H), right, False))
    for sx in (-1, 1):   # rounded, creased corners
        for sy in (-1, 1):
            walls.append(wall(lambda u, v, sx=sx, sy=sy: (sx * (R + 0.010 * math.sin((u + 1) * math.pi / 4)), sy * (R + 0.010 * math.cos((u + 1) * math.pi / 4)), v * H), plain, sx * sy > 0))
    walls.append(k.box((2 * W - 0.01, 2 * W - 0.01, T), (0, 0, 0.006), plain, 0.002))
    # Short flaps folded in from the front and back, under the long ones.
    for s in (-1, 1):
        f = board(-0.24, 0, -W + 0.02, W - 0.02, 0.01)
        f.rotation_euler, f.location = (0, -0.10 if s > 0 else -0.20, 0 if s > 0 else 0), (0, 0, 0)
        k.bake_transform(f)
        from mathutils import Matrix
        f.matrix_world = Matrix.Translation((0, s * W, H - 0.010)) @ Matrix.Rotation(s * math.pi / 2, 4, "Z")
        k.bake_transform(f)
        walls.append(f)
    shut = board(-W, -0.004, -W, W, -0.006, H + 0.010)
    walls.append(shut)
    # Packing paper showing through once the flap is up.
    fill = k.grid([[(x / 9 * 0.27, y / 9 * 0.27, 0.36) for y in range(-9, 10)] for x in range(-9, 10)], k.cardboard("wrap", (0.46, 0.33, 0.19)))
    k.noise_displace(fill, 0.07, 0.12, 3)
    walls.append(fill)
    y0 = -W
    walls.append(strip([(-0.028, W - 0.05 - 0.06 * i, H + 0.0125 - 0.006 * math.sin(math.pi * 0.98)) for i in range(11)] + [(-0.028, -W - 0.002, H + 0.012), (-0.028, -W - 0.0125, H - 0.005), (-0.028, -W - 0.0125, H - 0.06), (-0.028, -W - 0.0135, H - 0.115)], 0.050, (1, 0, 0)))
    walls.append(strip([(-0.028, W + 0.004, H + 0.010), (-0.028, W + 0.0105, H - 0.01), (-0.028, W + 0.0105, H - 0.13)], 0.050, (1, 0, 0)))
    label = k.box((0.20, 0.0016, 0.15), (-0.20, -W - 0.0085, 0.40), paper, 0)
    walls.append(label)
    ob = k.join(walls, STEM)
    k.modifier(ob, "WELD", merge_threshold=0.0004)
    # The corner somebody dropped it on, and a boot mark in the side.
    k.dent(ob, (W, -W, 0.0), 0.16, 0.045, (-0.6, 0.6, 0.7))
    k.dent(ob, (-W, 0.10, 0.30), 0.17, 0.022, (1, 0, 0))
    k.dent(ob, (-W, W, H), 0.12, 0.028, (0.5, -0.5, -0.7))
    k.shade(ob, 40)
    k.build(ob, STEM, 1024, (1.05, -1.5, 1.25), (0, 0, 0.26), ratios=(1.0, 0.35, 0.10))
else:
    f = board(-W + 0.004, 0.0, -W, W, 0.012, 0.004)
    bits = [f, strip([(-W + 0.024, W - 0.03 - 0.0615 * i, 0.0065 + 0.012 * 0.08 + 0.0) for i in range(8)], 0.040, (1, 0, 0))]
    ob = k.join(bits, STEM)
    k.dent(ob, (-W, W, 0), 0.13, 0.03, (0, 0, 1))
    k.dent(ob, (-W, -W, 0), 0.10, 0.02, (0, 0, -1))
    k.shade(ob, 40)
    k.build(ob, STEM, 512, (0.4, -0.9, 0.7), (-0.17, 0, 0), ratios=(1.0, 0.35, 0.12))


def pale(out):
    """Second colour of the same box: bleached, greyer board."""
    im = Image.open(os.path.join(out, STEM + "_albedo.webp")).convert("RGBA")
    r, g, b, a = im.split()
    grey = Image.merge("RGB", (r, g, b)).convert("L")
    rgb = Image.blend(Image.merge("RGB", (r, g, b)), Image.merge("RGB", (grey.point(lambda v: min(255, int(v * 1.10))), grey, grey.point(lambda v: int(v * 0.86)))), 0.62)
    rgb.putalpha(a)
    rgb.save(os.path.join(out, STEM + "_pale_albedo.webp"), quality=92, method=4, exact=True)


if sys.argv[1] != "--draft":
    pale(sys.argv[1])
