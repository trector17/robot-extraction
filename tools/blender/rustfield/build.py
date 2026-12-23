"""Build the Rustfield RF-17 yard lift. Run from Blender 4.3 in background mode."""
import argparse
import collections
import math
import pathlib
import random
import sys
import tempfile

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from PIL import Image, ImageDraw, ImageFont

V = Vector
sin, cos, pi = math.sin, math.cos, math.pi
X, Y, Z = V((1, 0, 0)), V((0, 1, 0)), V((0, 0, 1))
args = argparse.ArgumentParser()
args.add_argument("--output", type=pathlib.Path, required=True)
args.add_argument("--preview", type=pathlib.Path)
args.add_argument("--pallet", action="store_true")
args.add_argument("--rear", action="store_true")
args = args.parse_args(sys.argv[sys.argv.index("--") + 1:])
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = "METRIC"
work = tempfile.TemporaryDirectory()
materials = {}
rng = np.random.default_rng(17)
rnd = random.Random(1729)


def image_node(tree, data, name, raw=False):
    path = pathlib.Path(work.name) / (name + ".png")
    data.save(path)
    image = bpy.data.images.load(str(path))
    if raw:
        image.colorspace_settings.name = "Non-Color"
    image.pack()
    image.filepath = "//" + path.name
    node = tree.nodes.new("ShaderNodeTexImage")
    node.image = image
    node.location = (-760, -340 if raw else 230)
    return node


def finish(name, color, rough, metal, style=None, glow=0):
    """Metric brushed, rubber and chipped enamel finishes packed as glTF maps."""
    mat = bpy.data.materials.new("RF17_" + name)
    mat.use_nodes = True
    materials[name] = mat
    tree = mat.node_tree
    p = tree.nodes["Principled BSDF"]
    rgba = [((v / 255 + .055) / 1.055) ** 2.4 for v in color] + [1.0]
    mat.diffuse_color = rgba
    p.inputs["Base Color"].default_value = rgba
    p.inputs["Metallic"].default_value = metal
    p.inputs["Roughness"].default_value = rough
    if glow:
        p.inputs["Emission Color"].default_value = rgba
        p.inputs["Emission Strength"].default_value = glow
    if not style:
        return
    size = 1024 if name in ("Ochre", "Iron", "Edge") else 512

    def noise(w, h=None):
        a = rng.random((h or w, w), dtype=np.float32)
        return np.asarray(Image.fromarray(a).resize((size, size), Image.Resampling.BICUBIC))

    coarse = noise(8) * .55 + noise(31) * .25 + noise(89) * .2
    spots = noise(56) * .54 + noise(145) * .26 + noise(355) * .20
    streak = noise(170, 10)
    grain = noise(size)
    base = np.array(color, dtype=np.float32)
    tint = (coarse - .5) * .48 + (grain - .5) * .13 + (spots - .5) * .19 + (streak - .5) * .1
    if style == "rubber":
        paint = base + ((spots - .5) * 19 + tint * 50 + np.maximum(0, coarse - .45) * 90)[:, :, None]
    else:
        paint = base * (1 + tint[:, :, None])
    r = rough + (spots - .5) * .24 + (grain - .5) * .06
    m = np.full_like(grain, metal)
    # Scrape trails with the occasional secondary parallel scoring line.
    scrape = Image.new("L", (size, size))
    pen = ImageDraw.Draw(scrape)
    for _ in range(72 if style == "enamel" else 28):
        x, y = rnd.randrange(size), rnd.randrange(size)
        length = rnd.uniform(.003, .078) * size
        angle = rnd.uniform(-.2, .2) + rnd.choice([0, 0, 0, 1.3])
        for j in range(rnd.choice([1, 1, 2, 3])):
            offset = j * 2
            pen.line((x, y + offset, x + length * cos(angle), y + offset + length * sin(angle)),
                     fill=rnd.randrange(100, 250), width=rnd.choice([1, 1, 2]))
    scar = np.asarray(scrape, dtype=np.float32) / 255
    # Old lacquer breaks into a dark perimeter and a warmer oxide core.
    # The contact surfaces carry narrow parallel glints over broad rough steel.
    rub = np.clip(.86*scar + .36*(spots-.53), 0, 1)
    oxide = np.zeros_like(grain)
    if style in ("enamel", "edge"):
        pitted = spots*.59 + coarse*.24 + grain*.17 + scar*.42
        limit = .646 if style == "enamel" else .556
        oxide = np.clip((pitted - limit)*28, 0, 1)
        rim = np.clip((pitted - limit + .044)*17, 0, 1) * (1-oxide)
        paint *= (1-.35*rim)[:, :, None]
        rub *= oxide
    elif style == "metal":
        paint += ((noise(5, size) - .5)*16)[:, :, None]
        oxide = np.clip((coarse*.57 + spots*.43 - .66)*5, 0, .72)
        if name == "Oxide":
            rub *= .15
    else:
        rub.fill(0)
    rust = np.array([117, 61, 32])*(.42 + grain[:, :, None]*.68 + coarse[:, :, None]*.27)
    paint = paint*(1-oxide[:, :, None]) + rust*oxide[:, :, None]
    paint = paint*(1-rub[:, :, None]) + np.array([130, 125, 112])*rub[:, :, None]
    # These metre-projected panels repeat. Use broken dust plumes instead
    # of a hard band across each UV repeat. Deep soot stays in the pores.
    dust = np.clip((coarse*.54 + streak*.18 + spots*.28 - .44)*1.55, 0, .49)
    dust = (.055 + dust)*(1-rub) * (.63 if style == "rubber" else 1)
    soot = np.clip((.43 - coarse)*1.26 + .2*(streak-.5), 0, .29)
    paint *= (1-soot)[:, :, None]
    paint = paint*(1-dust[:, :, None]) + np.array([158, 126, 87])*dust[:, :, None]
    r = np.clip((r + oxide*.16 + dust*.27)*(1-rub) + .47*rub, .47, .96)
    m = (m*(1-oxide)*(1-rub) + rub*.76)*(1-dust)
    paint = np.clip(paint, 0, 255).astype(np.uint8)
    orm = (np.clip(np.dstack([np.ones_like(m), r, m]), 0, 1) * 255).astype(np.uint8)
    col = image_node(tree, Image.fromarray(paint), name + "_albedo")
    orm_tex = image_node(tree, Image.fromarray(orm), name + "_ORM", True)
    split = tree.nodes.new("ShaderNodeSeparateColor")
    split.location = (-410, -220)
    tree.links.new(orm_tex.outputs["Color"], split.inputs["Color"])
    tree.links.new(split.outputs["Green"], p.inputs["Roughness"])
    tree.links.new(split.outputs["Blue"], p.inputs["Metallic"])
    tree.links.new(col.outputs["Color"], p.inputs["Base Color"])


finish("Ochre", (191, 132, 45), .70, .04, "enamel")
finish("Edge", (177, 117, 42), .68, .07, "edge")
finish("Iron", (56, 61, 64), .69, .31, "enamel")
finish("Steel", (110, 113, 113), .61, .56, "metal")
finish("Tyre", (31, 30, 28), .86, .0, "rubber")
finish("Chrome", (153, 156, 147), .46, .74)
finish("Hose", (30, 30, 28), .77, .02)
finish("Seat", (51, 48, 43), .77, .02, "rubber")
finish("Oxide", (115, 60, 32), .81, .09, "metal")
finish("Recess", (17, 19, 20), .81, .03)
finish("Brass", (151, 103, 50), .59, .47)
finish("Signal", (152, 58, 31), .71, .02)
finish("Glass", (40, 61, 66), .49, .08)
finish("Lens", (203, 179, 139), .49, .04, glow=.23)
finish("Amber", (207, 116, 33), .49, .05, glow=.14)
finish("Rear", (140, 34, 21), .51, .04, glow=.08)
finish("Tank", (150, 151, 135), .74, .11, "enamel")

# Print decals on a single atlas. All labels are opaque flush-fitting plates.
atlas = Image.new("RGB", (1024, 1024), (24, 24, 22))
draw = ImageDraw.Draw(atlas)
cream, black, orange = "#d4c6a5", "#232623", "#c68a3a"
labels = {}


def label(name, y, h, bg):
    draw.rectangle((0, y, 1023, y + h - 1), fill=bg)
    labels[name] = (y, h)


font_path = pathlib.Path("/usr/share/fonts/truetype/dejavu/DejaVuSansCondensed-Bold.ttf")
if not font_path.is_file():
    font_path = pathlib.Path(__file__).resolve().parents[3] / "art/barlow/BarlowCondensed-Black.ttf"


def text(x, y, w, h, string, ink=cream):
    font = ImageFont.truetype(str(font_path), 220)
    box = font.getbbox(string)
    glyphs = Image.new("L", (box[2] - box[0], box[3] - box[1]))
    ImageDraw.Draw(glyphs).text((-box[0], -box[1]), string, fill=255, font=font)
    atlas.paste(ink, (x, y, x + w, y + h), glyphs.resize((w, h), Image.Resampling.LANCZOS))


label("fleet", 0, 320, black)
for i in range(3):
    a = 34 + 67 * i
    draw.polygon([(a, 228), (a + 44, 228), (a + 119, 68), (a + 75, 68)], fill=orange)
text(320, 48, 639, 146, "P-044" if args.pallet else "RF-17")
text(328, 222, 632, 47, "R U S T F I E L D   •   S A L V A G E", orange)
label("hazard", 320, 112, orange)
for x in range(-80, 1100, 148):
    draw.polygon([(x, 431), (x + 73, 431), (x + 151, 320), (x + 78, 320)], fill=black)
label("cap", 432, 232, cream)
draw.rectangle((0, 432, 200, 663), fill="#9c4828")
text(75, 464, 42, 162, "!")
text(228, 461, 758, 90, "MAX 4 200 kg", black)
text(231, 581, 751, 47, "LOAD CENTRE  •  600 mm", black)
label("brand", 664, 170, black)
text(44, 689, 936, 116, "SCRAPLINE", cream)
label("warn", 834, 190, cream)
draw.rectangle((8, 842, 230, 1015), fill="#96462b")
text(100, 864, 38, 127, "!")
text(270, 859, 724, 59, "KEEP CLEAR", black)
text(270, 944, 718, 44, "SUSPENDED LOADS", black)
a = np.asarray(atlas).astype(np.float32)
a *= rng.uniform(.78, 1.06, (1024, 1024, 1))
a[rng.random((1024, 1024)) > .987] = (93, 73, 54)
finish("Plates", (1, 1, 1), .78, .02)
nodes = materials["Plates"].node_tree
atlas_node = image_node(nodes, Image.fromarray(a.clip(0, 255).astype("uint8")), "print")
nodes.links.new(atlas_node.outputs["Color"], nodes.nodes["Principled BSDF"].inputs["Base Color"])

# Partition meshes by assembly and edge radius. All transforms bake into
# metre-space vertices. Boxes, lathes and pipes share the same face builder.
parts = collections.defaultdict(lambda: [[], [], []])
prints = []
group = "Hull"
identity = Matrix.Identity(3)
rx = lambda t: Matrix.Rotation(t, 3, X)
ry = lambda t: Matrix.Rotation(t, 3, Y)
rz = lambda t: Matrix.Rotation(t, 3, Z)


def solid(mat, vertices, faces, bevel=0):
    if lod:
        bevel = bevel if lod == 1 and bevel >= .024 else 0
    vs, fs, ms = parts[group, bevel, mat == "Ochre"]
    k = len(vs)
    vs.extend(vertices)
    fs.extend(tuple(i + k for i in f) for f in faces)
    ms.extend([mat] * len(faces))


def extrude(mat, polygon, start, end, axis=0, b=0):
    def pt(a, c, d):
        return [(d, a, c), (a, d, c), (a, c, d)][axis]
    n = len(polygon)
    verts = [pt(a, c, d) for d in (start, end) for a, c in polygon]
    faces = [list(reversed(range(n))), list(range(n, 2 * n))]
    faces += [(i, (i + 1) % n, (i + 1) % n + n, i + n) for i in range(n)]
    solid(mat, verts, faces, b)


def box(mat, at, size, b=0, rotation=identity):
    if lod and max(size) < (.073 if lod == 1 else .202) and mat not in ("Lens", "Signal", "Rear"):
        return
    if lod == 2 and min(size) < .02 and max(size) < .44 and mat != "Lens":
        return
    v = [V(at) + rotation @ V((x * size[0] / 2, y * size[1] / 2, z * size[2] / 2))
         for z in [-1, 1] for x, y in [(-1, -1), (1, -1), (1, 1), (-1, 1)]]
    f = [(3, 2, 1, 0), (4, 5, 6, 7)] + [(i, (i + 1) % 4, 4 + (i + 1) % 4, i + 4) for i in range(4)]
    solid(mat, v, f, b)


def beam(mat, a, b, w, t=None, edge=0):
    delta = V(b) - V(a)
    box(mat, (V(a) + V(b)) / 2, (w, t or w, delta.length), edge, delta.to_track_quat("Z", "Y").to_matrix())


def lathe(mat, center, axis, profile, n=24, cap=True, b=0):
    if lod:
        n = max(6, round(n * (.52 if lod == 1 else .30)))
    axis = V(axis).normalized()
    u = axis.cross(Z if abs(axis.z) < .95 else Y).normalized()
    v = axis.cross(u)
    verts = [V(center) + axis * t + (u * cos(i * 2 * pi / n) + v * sin(i * 2 * pi / n)) * r
             for t, r in profile for i in range(n)]
    faces = []
    for j in range(len(profile) - (1 if cap else 0)):
        lo, hi = j * n, (j + 1) % len(profile) * n
        for i in range(n):
            k = (i + 1) % n
            faces.append((lo + i, lo + k, hi + k, hi + i))
    if cap:
        faces += [list(reversed(range(n))), list(range(len(verts) - n, len(verts)))]
    solid(mat, verts, faces, b)


def cyl(mat, a, b, radius, n=16, edge=0):
    if lod and radius < (.014 if lod == 1 else .041):
        return
    d = V(b) - V(a)
    lathe(mat, a, d, [(0, radius), (d.length, radius)], n, b=edge)


def hoop(mat, at, axis, radius, wire, n=24, segments=6):
    if lod and (wire < .015 or lod == 2):
        return
    lathe(mat, at, axis, [(sin(t * 2 * pi / segments) * wire, radius + cos(t * 2 * pi / segments) * wire)
                          for t in range(segments)], n, False)


def hose(mat, points, r, sides=7, steps=4):
    if lod == 2:
        return
    if lod == 1:
        steps, sides = 1, 5
    # Catmull-Rom path through anchor points, transported tube section.
    p = list(map(V, points))
    p = [p[0]] + p + [p[-1]]
    line = []
    for a, b, c, d in zip(p, p[1:], p[2:], p[3:]):
        for j in range(steps):
            t = j / steps
            line.append((2*b + (c-a)*t + (2*a-5*b+4*c-d)*t*t + (3*b-a-3*c+d)*t*t*t) * .5)
    line.append(p[-2])
    u = (line[1] - line[0]).orthogonal().normalized()
    verts, faces = [], []
    for i, point in enumerate(line):
        axis = (line[min(i+1, len(line)-1)] - line[max(i-1, 0)]).normalized()
        u = (u - u.dot(axis)*axis).normalized()
        v = axis.cross(u)
        k = i * sides
        for j in range(sides):
            t = 2*pi*j/sides
            verts.append(point + (u*cos(t) + v*sin(t))*r)
            h = (j + 1) % sides
            if i:
                faces.append((k+j-sides, k+h-sides, k+h, k+j))
    solid(mat, verts, faces)


def plate(label_name, at, width, height, normal, up=Z):
    h, w, center = up * height / 2, up.cross(normal) * width / 2, V(at)
    prints.append((label_name, [center-w-h, center+w-h, center+w+h, center-w+h]))


def bolts(pos, direction, r=.014, mat="Steel"):
    if lod:
        return
    cyl(mat, V(pos)-direction*.005, V(pos)+direction*.01, r, 6)


def wheels():
    global group
    for front in (True, False):
        group = "Drive axle" if front else "Steering axle"
        y, r, cx, thick = (-.91, .46, .669, .338) if front else (1.014, .354, .619, .312)
        cyl("Iron", (-cx, y, r), (cx, y, r), r*.37, 20)
        box("Iron", (0, y, r), (.74, .43, r*.82), .058)
        for s in [-1, 1]:
            o = V((s*cx, y, r))
            axis = X*s
            # Heavy solid tyres, stepped bead and angled split treads.
            profile = [(-.49, .51), (-.51, .69), (-.484, .85), (-.381, .94), (.381, .94),
                       (.484, .85), (.51, .69), (.49, .51)]
            if lod:
                profile = [(-.49,.51),(-.49,.86),(-.381,1),(.381,1),(.49,.86),(.49,.51)]
            lathe("Tyre", o, axis, [(a*thick, b*r) for a, b in profile], 40, False)
            count = 26 if front else 22
            for i in range(0 if lod else count):
                for side in [-1, 1]:
                    angle = 2*pi*(i + .5 + side*.085)/count
                    verts = []
                    for level in [0, 1]:
                        for u, v in [(0,-1), (1,-1), (1,1), (0,1)]:
                            x = (.017 + u*(.444 - level*.052)) * side * thick
                            shift = v * (.407 - .066*level) + u * .32
                            a = angle + shift * 2*pi / count
                            radius = r*(.878 + .122*level) * (.98 if u else 1)
                            verts.append(o + V((x, radius*sin(a), -radius*cos(a))))
                    solid("Tyre", verts, [(3,2,1,0), (4,5,6,7)] +
                          [(i, (i+1)%4, 4+(i+1)%4, i+4) for i in range(4)])
            hoop("Tyre", o + axis * thick*.499, axis, r*.77, .0055, 36, 4)
            hoop("Tyre", o + axis * thick*.495, axis, r*.59, .006, 36, 4)
            lathe("Ochre", o, axis, [(a*thick, b*r) for a, b in
                  [(-.44,.51), (.465,.526), (.522,.534), (.536,.5), (.5,.468), (.321,.426), (.262,.37)]], 32)
            hub = o + axis * thick*.265
            if lod == 2:
                cyl("Iron", hub-axis*.01,hub+axis*.09,r*.255,20)
                continue
            cyl("Iron", hub-axis*.01, hub+axis*.025, r*.326, 24, .005)
            cyl("Ochre", hub+axis*.014, hub+axis*.084, r*.255, 24, .008)
            cyl("Iron", hub+axis*.074, hub+axis*.103, r*.125, 20, .006)
            for j in range(0 if lod else 8):
                a = j*pi/4
                off = V((0, cos(a), sin(a))) * r
                cyl("Recess", hub+off*.389, hub+off*.389+axis*.017, r*.051, 10)
                bolts(hub+off*.2+axis*.087, axis, r*.037, "Chrome")


def chassis():
    global group
    group = "Cast body"
    box("Iron", (0,.11,.43), (.95, 2.76, .42), .046)
    box("Iron", (0,.034,.38), (1.415, 1.027, .36), .042)
    box("Ochre", (0,.012,.517), (1.523, .994, .17), .024)
    # Massive rounded counterweight with a tow eye below the service grille.
    box("Ochre", (0, 1.052, 1.014), (1.506, 1.265, .528), .146)
    box("Iron", (0, 1.514, .714), (1.39, .392, .294), .094)
    box("Ochre", (0, 1.527, .52), (1.36, .318, .321), .075)
    box("Recess", (0, 1.694, .54), (.364, .032, .214), .014)
    cyl("Steel", (0,1.745,.43), (0,1.745,.672), .036, 16)
    for z in [.421, .658]:
        box("Iron", (0,1.729,z), (.256,.151,.048), .012)
    box("Iron", (0,1.676,1.05), (1.03,.045,.297), .021)
    for i in range(5):
        box("Recess", (0,1.704,.956+i*.046), (.887,.025,.025), .006)
    plate("brand", (0, 1.712, .804), .723, .121, Y)
    # Step, engine cowl, access panels, slotted vents and front mudguards.
    box("Ochre", (0,.426,.871), (1.426, .937, .554), .072)
    box("Iron", (0,.421,1.13), (1.334,.965,.097), .031)
    box("Iron", (0,-.299,.597), (1.3,.619,.105), .018)
    box("Ochre", (0,-.925,.744), (.964,.725,.791), .047)
    for s in [-1,1]:
        outward = X*s
        box("Iron", (s*.738,.317,.796), (.069,.633,.459), .028)
        box("Ochre", (s*.768,.322,.809), (.027,.6,.414), .011)
        plate("fleet", (s*.783,.336,.85), .535,.166,outward)
        for z in [.647,.977]:
            for y in [.083,.551]:
                bolts((s*.782,y,z),outward,.012)
        for i in range(6):
            box("Recess", (s*.783,.139+i*.069,.701), (.014,.029,.085), .004, rx(-.29))
        box("Iron", (s*.764,1.064,1.051), (.049,.726,.228), .022)
        for k in range(5):
            box("Steel", (s*.795,1.069,.974+k*.04), (.033,.595,.018), .003, ry(.22*s))
        # A steel lip and open-grating steps directly below the operator.
        for k in range(2):
            step = V((s*(.759-.057*k),-.207,.319+.258*k))
            box("Steel",step,(.232,.467,.069),.012)
            for i in range(8):
                box("Iron",step+V((0,-.177+i*.05,.034)),(.205,.023,.013))
        # Folded front arches with a dark rubber flap and riveted end cap.
        outline = [(-1.329,.877),(-1.145,1.038),(-.627,1.038),(-.393,.78),(-.445,.735),
                   (-.66,.956),(-1.114,.956),(-1.286,.812)]
        extrude("Ochre",outline, .445*s, .868*s, b=.018)
        box("Hose",(s*.667,-.428,.632),(.333,.031,.315),.009,rx(-.06))
        for y in [-1.132,-.661]:
            bolts((s*.867,y,.995),outward,.016)
        box("Signal",(s*.562,1.642,1.055),(.163,.122,.169),.023)
        for z in [1.025,1.094]:
            box("Rear" if z < 1.05 else "Amber",(s*.563,1.707,z),(.122,.018,.053),.006)
    # LPG bottle and cradle with two straps, fill neck, valve guard and fuel line.
    group = "Fuel bottle"
    p = V((0,1.236,1.475))
    lathe("Tank", p, X, [(-.525,.072),(-.491,.134),(-.435,.174),(-.389,.185),(.389,.185),
                          (.435,.174),(.491,.134),(.525,.072)], 32)
    for s in [-1,1]:
        box("Iron", (s*.292,1.234,1.301), (.097,.404,.121), .014)
        lathe("Iron", p+X*s*.292, X, [(-.033,.183),(-.033,.197),(.033,.197),(.033,.183)], 28, False)
        box("Steel",p+X*s*.292+Y*.194,(.094,.03,.058),.009)
        hoop("Steel",p+X*s*.453,X,.161,.008,28)
    cyl("Brass",p+X*.506,p+X*.614,.041,12)
    hoop("Signal",p+X*.568+Z*.08,Z,.058,.009,16)
    cyl("Brass",p+X*.568,p+X*.568+Z*.085,.017,10)
    for i in range(3):
        a = i*2*pi/3
        center = p+X*.568+Z*.08
        cyl("Signal",center,center+(X*cos(a)+Y*sin(a))*.058,.006,7)
    for i in range(4):
        a = i*pi*.5
        d = (Y*sin(a)+Z*cos(a))*.139
        cyl("Steel",p+X*.477+d,p+X*.666+d,.011,9)
    hoop("Steel",p+X*.666,X,.139,.013)
    hose("Hose",[p+X*.609,p+X*.692,p+X*.703-Y*.22-Z*.082,(.68,.886,1.146)],.015)
    # Red diamond flammability marker on the cylinder band.
    box("Signal",(0,1.422,1.481),(.086,.009,.086),.003,ry(pi/4))


def cabin():
    global group
    group = "Overhead guard"
    for s in [-1,1]:
        # Rear pillars tilt in toward the seat. The front pair rake back.
        beam("Iron",(s*.633,.718,1.054),(s*.61,.636,2.429),.102,.119,.015)
        beam("Iron",(s*.619,-.826,1.01),(s*.61,-.586,2.429),.096,.1,.013)
        box("Ochre",(s*.61,.022,2.455),(.139,1.521,.151),.027)
        box("Iron",(s*.623,.699,1.189),(.137,.153,.244),.016)
        for z in [1.135,1.242]:
            bolts((s*.694,.699,z),X*s,.018)
        hose("Steel",[(s*.652,-.795,1.208),(s*.703,-.713,1.246),
              (s*.711,-.641,1.613),(s*.663,-.708,1.662)],.018)
        # Mirror, steel bracket and a caged work light.
        cyl("Steel",(s*.593,-.631,2.174),(s*.801,-.69,2.203),.015,10)
        box("Iron",(s*.822,-.687,2.185),(.136,.068,.216),.024,rz(.39*s))
        box("Glass",(s*.808,-.651,2.185),(.113,.008,.179),.003,rz(.39*s))
        box("Iron",(s*.486,-.781,2.389),(.231,.182,.168),.027)
        box("Lens",(s*.486,-.876,2.395),(.183,.019,.116),.008)
        for j in [-1,0,1]:
            box("Steel",(s*.486,-.895,2.395+j*.048),(.235,.024,.011))
        for j in [-1,1]:
            box("Iron",(s*.486+j*.112,-.848,2.395),(.018,.119,.176),.006)
    for y in [-.655,.683]:
        box("Iron",(0,y,2.434),(1.29,.14,.143),.018)
    for k in range(-4,5):
        box("Iron",(k*.121,.016,2.467),(.052,1.242,.066),.009)
    box("Ochre",(0,.139,2.51),(1.142,.652,.041),.015)
    plate("brand",(0,-.727,2.44),.581,.097,-Y)
    plate("warn",(0,.756,2.441),.586,.11,Y)
    beacon = V((-.449,.631,2.503))
    cyl("Iron",beacon,beacon+Z*.066,.103,20,.008)
    lathe("Amber",beacon,Z,[(.063,.085),(.177,.077),(.2,.063)],20)
    hoop("Steel",beacon+Z*.17,Z,.096,.008,20)
    for i in range(4):
        d = (X*cos(i*pi*.5)+Y*sin(i*pi*.5))*.096
        cyl("Steel",beacon+d+Z*.05,beacon+d+Z*.178,.008,7)
    # Emergency equipment clipped to the left rear cab upright.
    fire = V((-.744,.676,1.258))
    lathe("Signal",fire,Z,[(0,.061),(.02,.074),(.345,.074),(.378,.057),(.402,.024)],16)
    for z in [.065,.289]:
        cyl("Iron",fire+Z*z,fire+Z*(z+.027),.079,16)
        box("Iron",fire+Z*z+X*.079,(.065,.082,.056),.005)
    cyl("Brass",fire+Z*.39,fire+Z*.45,.025,12)
    box("Iron",fire+Z*.451+Y*.042,(.046,.132,.023),.005)
    box("Signal",fire+Z*.468+Y*.042,(.035,.128,.013),.003,rx(.1))
    hose("Hose",[fire+Z*.43,fire+Z*.41-Y*.092,fire+Z*.307-Y*.105,
                 fire+Z*.122-Y*.093],.012)
    cyl("Hose",fire+Z*.122-Y*.093,fire+Z*.05-Y*.093,.017,10)
    # Sprung seat with bolsters, seams, lap-belt buckle and headrest.
    group = "Operator"
    box("Recess",(0,.321,1.22),(.486,.428,.117),.021)
    for i in range(3):
        box("Iron",(0,.321,1.19+i*.04),(.502,.44,.021),.007)
    box("Seat",(0,.28,1.334),(.595,.545,.144),.062)
    box("Seat",(0,.521,1.595),(.526,.146,.541),.052,rx(-.17))
    box("Seat",(0,.591,1.956),(.381,.147,.182),.056)
    for s in [-1,1]:
        cyl("Steel",(s*.119,.56,1.82),(s*.119,.59,1.924),.013,10)
        box("Hose",(s*.258,.273,1.394),(.102,.468,.104),.044,rx(-.08))
        box("Hose",(s*.235,.465,1.606),(.119,.149,.467),.046,rx(-.17))
        box("Iron",(s*.327,.383,1.496),(.064,.081,.295),.014)
        box("Seat",(s*.324,.288,1.628),(.095,.303,.068),.024)
    for i in range(4):
        box("Hose",(0,.421+i*.015,1.493+i*.078),(.364,.015,.01),.004)
    box("Signal",(-.301,.196,1.424),(.064,.075,.105),.011,ry(-.29))
    # Footboard, pedals, dashboard, steering and hand controls.
    for i in range(-5,6):
        box("Hose",(i*.078,-.254,.656),(.044,.53,.018))
    for x in [-.24,.193]:
        box("Iron",(x,-.443,.754),(.132,.179,.048),.009,rx(-.45))
    box("Iron",(0,-.806,1.156),(1.011,.364,.226),.044)
    plate("cap",(0,-.621,1.175),.49,.111,Y)
    cyl("Iron",(-.104,-.761,1.17),(-.104,-.433,1.547),.058,18)
    wheel = V((-.104,-.416,1.563))
    axis = V((0,.661,.751)).normalized()
    hoop("Hose",wheel,axis,.211,.019,32,8)
    cyl("Iron",wheel-axis*.041,wheel+axis*.038,.066,16,.007)
    for i in range(3):
        d = Matrix.Rotation(i*2*pi/3,3,axis) @ X
        beam("Steel",wheel,wheel+d*.208,.026,.012)
    box("Iron",(.469,.079,1.192),(.228,.475,.172),.033)
    for i in range(3):
        p = V((.381+i*.081,-.031,1.255))
        q = p+V((0,-.166+i*.042,.261-i*.024))
        cyl("Steel",p,q,.014,10)
        cyl("Iron",p,p+Z*.044,.034,10)
        box("Amber" if i == 0 else "Hose",q,(.059,.071,.094),.025,rx(.28))


def mast():
    global group
    group = "Mast"
    for s in [-1,1]:
        x = s*.411
        # Telescoping channels and the polished wear strip.
        box("Iron",(x,-1.344,1.349),(.115,.196,2.364),.013)
        box("Steel",(x+s*.061,-1.349,1.354),(.012,.105,2.277),.004)
        plate("hazard",(x+s*.069,-1.349,1.867),.548,.068,X*s,Y)
        box("Steel",(s*.319,-1.398,1.403),(.076,.135,2.33),.008)
        box("Iron",(s*.331,-1.492,1.409),(.117,.074,2.351),.009)
        box("Chrome",(s*.331,-1.532,1.39),(.065,.01,2.244),.002)
        for z in [.346,1.08]:
            cyl("Iron",(x-s*.164,-1.344,z),(x+s*.08,-1.344,z),.089,18,.006)
            bolts((x+s*.085,-1.344,z),X*s,.041)
        # Twin cylinders drive a roller each. The chain returns to the carriage.
        x = s*.222
        cyl("Iron",(x,-1.32,.312),(x,-1.32,1.573),.072,20,.007)
        for z in [.409,1.46,1.566]:
            cyl("Steel",(x,-1.32,z-.032),(x,-1.32,z+.032),.081,20)
        cyl("Chrome",(x,-1.32,1.521),(x,-1.32,2.323),.042,20)
        cyl("Steel",(x-.063,-1.32,2.305),(x+.063,-1.32,2.305),.121,22,.006)
        for k in [-1,1]:
            cyl("Iron",(x+k*.055,-1.32,2.305),(x+k*.082,-1.32,2.305),.061,12)
        for j in range(8):
            a = j*pi/8
            b = (j+1)*pi/8
            beam("Hose",(x,-1.32-.131*cos(a),2.305+.131*sin(a)),
                 (x,-1.32-.131*cos(b),2.305+.131*sin(b)),.074,.032)
        for y, low in [(-1.452, .873),(-1.188,.389)]:
            box("Hose",(x,y,(2.308+low)/2),(.041,.031,2.308-low))
            for i in range(0 if lod else int((2.31-low)/.064)):
                z = low+.032+.064*i
                box("Steel" if i%2 else "Iron",(x,y,z),(.061 if i%2 else .078,.04,.062))
                cyl("Oxide",(x-.044,y,z),(x+.044,y,z),.012,7)
        # Hydraulic lines return to the distributor behind the lifting frame.
        hose("Hose",[(s*.38,-1.105,.72),(s*.181,-1.157,.884),(s*.124,-1.201,1.965),
              (s*.127,-1.238,2.15),(s*.127,-1.358,2.177),(s*.127,-1.438,2.094),
              (s*.124,-1.479,.969),(s*.206,-1.542,.813)],.022)
        cyl("Brass",(s*.125,-1.48,.944),(s*.125,-1.475,1.036),.031,8)
        for z in [1.49,2.09]:
            box("Iron",(s*.427,-1.458,z),(.086,.032,.125),.005)
            bolts((s*.427,-1.482,z),-Y)
    for z in [.308,2.476]:
        box("Iron",(0,-1.321,z),(.868,.147,.135),.012)
    box("Ochre",(0,-1.465,2.536),(.814,.139,.125),.009)
    plate("warn",(0,-1.537,2.535),.512,.095,-Y)
    # Freight backrest, guides and retaining pins.
    group = "Carriage"
    for z in [.317,.812,1.307]:
        box("Iron",(0,-1.602,z),(1.532,.154,.142),.012)
    for s in [-1,1]:
        box("Iron",(s*.724,-1.602,.816),(.09,.13,1.077),.012)
        for z in [.312,.815,1.301]:
            bolts((s*.721,-1.683,z),-Y,.023)
        box("Ochre",(s*.691,-1.589,.813),(.173,.183,.143),.015)
        for k in range(3):
            box("Steel",(s*(k+.5)*.205,-1.601,.809),(.05,.067,.946),.006)
    plate("hazard",(0,-1.681,1.306),1.293,.129,-Y)
    plate("cap",(0,-1.681,.814),.466,.105,-Y)
    for s in [-1,1]:
        x = s*.409
        # Forged heel and tapered blade. Tip and heel rise slightly off ground.
        extrude("Steel",[(-1.663,.93),(-1.791,.93),(-1.791,.191),(-1.823,.136),
                          (-2.87,.114),(-3.136,.074),(-3.165,.049),(-1.774,.046),
                          (-1.715,.074),(-1.678,.127)],x-.091,x+.091,b=.01)
        for z in [.32,.897]:
            box("Iron",(x,-1.643,z),(.209,.181,.073),.009)
        cyl("Steel",(x,-1.604,.889),(x,-1.604,1.004),.026,10)
        box("Ochre",(x,-1.604,1.012),(.091,.053,.035),.009)
        for j in range(4):
            box("Chrome",(x+(j-1.5)*.032,-2.381,.1255),(.005,.765,.002),0,rx(.021))


def stillage():
    global group
    group = "Stillage"
    # Two 278 mm slots line up with the lift's 182 mm blades. The 143 mm
    # opening clears both the thin tip and the forged shoulder at z=.136.
    box("Iron", (0,0,.203), (1.36,1.26,.074), .011)
    for s in [-1,1]:
        p = s*.409
        box("Steel",(p,0,.011),(.348,1.248,.022),.005)
        for j in [-1,1]:
            box("Steel",(p+j*.155,0,.094),(.032,1.245,.162),.005)
        box("Ochre",(s*.631,0,.101),(.093,1.232,.202),.009)
        box("Oxide",(0,s*.591,.252),(1.333,.072,.066),.005)
        box("Iron",(s*.635,0,.284),(.074,1.241,.101),.005)
        box("Iron",(0,s*.624,.108),(.508,.042,.17),.008)
        plate("fleet",(0,s*.646,.108),.465,.143,Y*s)
        plate("hazard",(s*.68,0,.103),.765,.083,X*s)
        # Square hollow sections, welded gussets and lashing posts.
        for j in [-1,1]:
            post = V((s*.635,j*.579,0))
            box("Iron",post+Z*.536,(.082,.083,.729),.006)
            box("Ochre",post+Z*.838,(.089,.09,.149),.006)
            box("Recess",post+Z*.914,(.066,.067,.004))
            for z in [.267,.812]:
                bolts(post+Z*z+X*s*.042,X*s,.013)
        box("Steel",(s*.635,0,.744),(.063,1.157,.046),.006)
        box("Iron",(s*.635,0,.408),(.038,1.154,.05),.004)
        for y in [-.39,.39]:
            beam("Steel",(s*.64,y,.285),(s*.64,y*1.43,.494),.054,.037,.004)
    for z in [.451,.698]:
        box("Iron",(0,.576,z),(1.26,.043,.042),.004)
    # Chocks retain the parts on a perforated deck.
    for x in range(-5,6):
        box("Recess",(x*.103,0,.241),(.037,1.101,.004))
    for x in [-.49,-.129,.209,.456]:
        box("Steel",(x,-.061,.26),(.08,1.007,.042),.006)
    motor()
    wire_reel()
    gearbox()
    # A bundle of cut pipe tucked behind the salvaged motor.
    group = "Cut conduit"
    for i, (y,z) in enumerate([(.329,.372),(.485,.372),(.405,.512)]):
        p = V((-.255,y,z))
        length = [.58,.605,.53][i]
        lathe("Oxide",p,X,[(-length/2,.069),(-length/2,.079),(length/2,.079),
                          (length/2,.068)],18,False)
        cyl("Recess",p-X*.17,p+X*.17,.068,16)
        for s in [-1,1]:
            lathe("Steel",p+X*s*(length/2-.02),X,[(-.012,.068),(-.012,.083),
                  (.012,.083),(.012,.068)],16,False)
    group = "Lashings"
    # Each webbing strap takes the shortest path across its load.
    strap(-.28,[(-.689,.234),(-.68,.485),(-.516,.771),(-.389,.873),(-.281,.903),
                (-.173,.903),(.139,.803),(.531,.767),(.673,.478),(.689,.234)])
    strap(.331,[(-.689,.234),(-.643,.406),(-.422,.602),(-.158,.607),
                (.262,.824),(.396,.824),(.545,.754),(.661,.575),(.689,.234)])


def motor():
    global group
    group = "Induction motor"
    o = V((-.247,-.15,.585))
    for s in [-1,1]:
        box("Marine",o+X*s*.159-Z*.216,(.078,.471,.196),.008)
        box("Marine",o+X*s*.168-Z*.283,(.141,.511,.039),.008)
    lathe("Marine",o,Y,[(-.326,.214),(-.295,.251),(-.24,.263),(.241,.263),(.28,.249),(.32,.201)],32)
    for i in range(22 if lod == 0 else 12):
        a = i*2*pi/(22 if lod == 0 else 12)
        d = ry(a)
        box("Marine",o+d@V((0,0,.279)),(.022,.466,.058),.006,d)
    for s in [-1,1]:
        v = o+Y*s*.249
        cyl("Marine",v-Y*.019,v+Y*.019,.299,32,.006)
        if lod == 0:
            for i in range(12):
                b = ry(i*pi/6)@Z
                bolts(v+b*.276+Y*s*.019,Y*s,.011)
    # Vented fan guard and projecting drive shaft.
    face = o-Y*.334
    cyl("Recess",face-Y*.013,face+Y*.013,.21,28)
    for r in [.091,.132,.174,.206]:
        if lod == 0:
            hoop("Steel",face-Y*.023,Y,r,.006,24,4)
    for i in range(4):
        box("Steel",face-Y*.024,(.413,.018,.015),.003,ry(i*pi/4))
    cyl("Marine",face-Y*.042,face-Y*.012,.068,20,.005)
    cyl("Brass",face-Y*.053,face-Y*.039,.039,14)
    cyl("Steel",o+Y*.295,o+Y*.392,.071,14)
    # Brass glands feed two cut cables. Separate textured terminal cover.
    box("Marine",o+V((0,.105,.321)),(.292,.222,.136),.018)
    box("Steel",o+V((0,.105,.396)),(.307,.233,.023),.005)
    plate("brand",o+V((0,.105,.409)),.239,.047,Z,Y)
    for j in [-1,1]:
        k = o+V((.146,.102+j*.049,.334))
        cyl("Brass",k,k+X*.046,.024,8)
        tip = k+V((.177,.123+j*.012,-.205))
        hose("Hose",[k+X*.035,k+V((.133,.011,.005)),k+V((.18,.065,-.058)),tip],.016)
        cyl("Copper",tip,tip-Z*.038,.011,9)


def wire_reel():
    global group
    group = "Armature wire"
    o = V((.339,-.268,.517))
    cyl("Copper",o-X*.218,o+X*.218,.197,24)
    for i in range(19 if not lod else 0):
        hoop("Copper",o+X*(i-9)*.0217,X,.195,.011,22,4)
    for s in [-1,1]:
        f = o+X*.208*s
        lathe("Steel",f,X,[(-.013,.042),(-.013,.241),(.013,.241),(.013,.042)],24,False,.005)
        for i in range(6):
            a = rx(i*pi/3)
            box("Oxide",f+a@V((s*.018,0,.136)),(.013,.023,.179),.003,a)
        cyl("Iron",f+X*s*.014,f+X*s*.036,.067,14)
        cyl("Recess",f+X*s*.032,f+X*s*.037,.038,14)
    # One loose end coils over the rows of tightly wound copper.
    hose("Copper",[o+V((-.147,-.193,0)),o+V((-.11,-.151,.146)),o+V((.079,-.024,.211)),
                    o+V((.129,.154,.168)),o+V((.139,.201,.048))],.009)


def gearbox():
    global group
    group = "Spur gear"
    o = V((.324,.316,.546))
    # Straight-cut ring, web, keyway and tooth blocks. A second ring of
    # narrower turned shoulders makes the machined metal catch the light.
    lathe("Brass",o,Y,[(-.083,.192),(-.083,.241),(.083,.241),(.083,.192)],36,False,.004)
    if lod == 2:
        cyl("Steel",o-Y*.056,o+Y*.056,.214,28)
    else:
        for i in range(24):
            a = ry(i*pi/12)
            box("Brass",o+a@V((0,0,.255)),(.037,.158,.044),.004,a)
        for i in range(6):
            a = ry(i*pi/3)
            box("Steel",o+a@V((0,0,.141)),(.056,.084,.147),.008,a)
    lathe("Steel",o,Y,[(-.113,.043),(-.113,.088),(.113,.088),(.113,.043)],20,False,.005)
    box("Hose",o+Z*.047,(.021,.225,.014))


def strap(y, xz):
    for a, b in zip(xz,xz[1:]):
        start, end = V((a[0],y,a[1])), V((b[0],y,b[1]))
        center = (start+end)/2
        delta = end-start
        angle = -math.atan2(delta.z,delta.x)
        box("Webbing",center,(delta.length+.007,.061,.009),.002,ry(angle))
        if not lod:
            for s in [-1,1]:
                box("Hose",center+Y*s*.024,(delta.length+.007,.003,.01),0,ry(angle))
    for s in [-1,1]:
        base = V((s*.684,y,.251))
        box("Steel",base,(.044,.082,.094),.004)
        bolts(base+X*s*.022,X*s,.015)
    latch = V((.692,y,.365))
    box("Iron",latch,(.043,.079,.125),.006)
    for s in [-1,1]:
        box("Brass",latch+Y*s*.044,(.037,.014,.122),.004)
        cyl("Steel",latch+Z*s*.036-Y*.057,latch+Z*s*.036+Y*.057,.016,10)
    box("Steel",latch+X*.026-Z*.021,(.013,.078,.12),.004,ry(-.14))


def assemble():
    assemblies = collections.defaultdict(list)
    for (section, radius, painted), (verts, faces, names) in parts.items():
        mesh = bpy.data.meshes.new(section)
        mesh.from_pydata(verts, [], faces)
        slots = list(dict.fromkeys(names))
        if painted and radius:
            slots.append("Edge")
        for key in slots:
            mesh.materials.append(materials[key])
        for poly, key in zip(mesh.polygons, names):
            poly.material_index = slots.index(key)
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        for edge in bm.edges:
            edge.smooth = edge.calc_face_angle(0) < .74
        bm.to_mesh(mesh)
        bm.free()
        obj = bpy.data.objects.new(section, mesh)
        asset.objects.link(obj)
        assemblies[section].append(obj)
        bpy.context.view_layer.objects.active = obj
        if radius:
            bevel = obj.modifiers.new("Rolled edges","BEVEL")
            bevel.width = radius
            bevel.segments = 1 if lod or (args.pallet and radius <= .008) else (3 if radius >= .04 else 2)
            bevel.angle_limit = .74
            bevel.harden_normals = True
            bevel.material = slots.index("Edge") if painted else -1
            bpy.ops.object.modifier_apply(modifier=bevel.name)
        mesh = obj.data
        uv = mesh.uv_layers.new()
        for poly in mesh.polygons:
            poly.use_smooth = True
            axis = max(range(3), key=lambda i: abs(poly.normal[i]))
            for k in poly.loop_indices:
                v = mesh.vertices[mesh.loops[k].vertex_index].co
                uv.data[k].uv = (v[1 if axis == 0 else 0]*.65+.18, v[1 if axis == 2 else 2]*.65+.03)
        weighted = obj.modifiers.new("Area normals", "WEIGHTED_NORMAL")
        weighted.keep_sharp = True
        bpy.ops.object.modifier_apply(modifier=weighted.name)
    # Keep one editable object per mechanical assembly with shared shaders.
    for section, objects in assemblies.items():
        bpy.ops.object.select_all(action="DESELECT")
        for obj in objects:
            obj.select_set(True)
        bpy.context.view_layer.objects.active = objects[0]
        if len(objects) > 1:
            bpy.ops.object.join()
        objects[0].name = asset.name + "_" + section
        objects[0].data.name = objects[0].name
    bpy.ops.object.select_all(action="DESELECT")
    mesh = bpy.data.meshes.new("Identification plates")
    mesh.from_pydata([pt for _, face in prints for pt in face], [],
                     [tuple(range(i*4,i*4+4)) for i in range(len(prints))])
    mesh.materials.append(materials["Plates"])
    uv = mesh.uv_layers.new()
    for poly, (name, _) in zip(mesh.polygons, prints):
        y, h = labels[name]
        for k, (u, v) in zip(poly.loop_indices, [(2,y+h-2),(1022,y+h-2),(1022,y+2),(2,y+2)]):
            uv.data[k].uv = (u/1024, 1-v/1024)
    asset.objects.link(bpy.data.objects.new(asset.name + "_Identification plates", mesh))


def preview():
    # Disposable studio for checking the saved asset. Never saved to the .blend.
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 6
    scene.cycles.use_denoising = False
    scene.cycles.max_bounces = 4
    scene.render.resolution_x = 960
    scene.render.resolution_y = 800
    scene.render.resolution_percentage = 100
    world = bpy.data.worlds.new("Studio")
    scene.world = world
    world.color = (.25,.28,.35)
    bpy.ops.mesh.primitive_plane_add(size=200, location=(0,0,-.003))
    floor = bpy.context.object
    finish("Floor", (94,95,97), .83, .04)
    floor.data.materials.append(materials["Floor"])
    for pos, power, size, tint in [((4,-3,6),760,4,(1,.88,.74)),((-3,2,4),573,3,(.85,.92,1)),
                                   ((-1,-5,4),212,3,(1,.89,.81)),((4,3,3),330,2,(1,.83,.71))]:
        bpy.ops.object.light_add(type="AREA", location=pos)
        lamp = bpy.context.object
        lamp.data.energy = power
        lamp.data.size = size
        lamp.data.color = tint
        lamp.rotation_euler = (V((0,0,1))-V(pos)).to_track_quat("-Z","Y").to_euler()
    pos = V((-5.4,5.9,3.6) if args.rear else (6.7,-6.2,3.8))
    target = V((0,-.5,1.19))
    if args.pallet:
        pos = V((-2.7,2.6,2.15) if args.rear else (2.54,-2.82,2.1))
        target = V((0,0,.485))
    pos += shift
    bpy.ops.object.camera_add(location=pos)
    scene.camera = bpy.context.object
    scene.camera.data.lens = 53
    scene.camera.rotation_euler = (target+shift-pos).to_track_quat("-Z","Y").to_euler()
    scene.render.filepath = str(args.preview)
    bpy.ops.render.render(write_still=True)


if args.pallet:
    finish("Marine", (37, 101, 109), .49, .26, "enamel")
    finish("Copper", (195, 94, 41), .35, .76, "metal")
    finish("Webbing", (214, 64, 27), .76, .01, "rubber")

for lod, name in enumerate(["ASSET", "LOD1", "LOD2"]):
    asset = bpy.data.collections.new(name)
    scene.collection.children.link(asset)
    parts.clear()
    prints.clear()
    if args.pallet:
        stillage()
    else:
        wheels()
        chassis()
        cabin()
        mast()
    assemble()
    # Use the same footprint origin across all levels. Seat the tyre contact
    # patches on the floor despite differences in radial tessellation.
    if not lod:
        bpy.context.view_layer.update()
        bounds = [V(corner) for obj in asset.objects for corner in obj.bound_box]
        shift = V(tuple(-(min(v[i] for v in bounds)+max(v[i] for v in bounds))/2 for i in range(2)) + (0,))
    for obj in asset.objects:
        for vert in obj.data.vertices:
            vert.co += shift
            if vert.co.z < .002:
                vert.co.z = 0
        obj.data.update()
    triangles = sum(len(o.data.loop_triangles) for o in asset.objects)
    print(name, "Triangles:", triangles, "Objects:", len(asset.objects), flush=True)
    asset.hide_render = asset.hide_viewport = lod != 0
bpy.context.view_layer.objects.active = None
bpy.data.orphans_purge(do_recursive=True)
bpy.context.preferences.filepaths.save_version = 0
args.output.parent.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=str(args.output),compress=True)
if args.preview:
    preview()
work.cleanup()
