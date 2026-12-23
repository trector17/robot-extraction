"""Foundry shift technician. Run with Blender 4.3 or later, see README.md."""

import argparse
import math
import os
import sys
from math import cos, pi, sin
from math import radians as rad

import bpy
import numpy as np
from mathutils import Euler, Matrix, Vector

V = Vector
X, Y, Z = V((1, 0, 0)), V((0, 1, 0)), V((0, 0, 1))
I = Matrix.Identity(3)
TAU = 2 * pi
parser = argparse.ArgumentParser()
parser.add_argument("--output", required=True)
parser.add_argument("--preview")
args = parser.parse_args(sys.argv[sys.argv.index("--") + 1 :])

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = "METRIC"
asset = bpy.data.collections.new("ASSET")
scene.collection.children.link(asset)


def linear(hexcode):
    return [(int(hexcode[i : i + 2], 16) / 255) ** 2.2 for i in (0, 2, 4)]


def swatch(name, base, kind):
    """Bake seamless patterned cloth, hide and chipped enamel into packed images."""
    n = 512
    gen = np.random.default_rng(708 + len(name))
    y, x = np.mgrid[:n, :n].astype(np.float32)

    def cloud(scale):
        a = gen.standard_normal((scale, scale)).astype(np.float32)
        u = x * scale / n
        v = y * scale / n
        i, j = u.astype(int), v.astype(int)
        u, v = u - i, v - j
        return sum(
            a[(j + dy) % scale, (i + dx) % scale] * (u if dx else 1 - u) * (v if dy else 1 - v)
            for dx in [0, 1]
            for dy in [0, 1]
        )

    dust = cloud(8) * 0.08 + cloud(27) * 0.045 + cloud(73) * 0.04
    grain = gen.standard_normal((n, n))
    if kind == "canvas":
        twill = np.sin((x + 2 * y) * pi / 3.2) * np.cos(y * pi / 2)
        bias = dust + grain * 0.055 + twill * 0.17
    elif kind == "hide":
        bias = dust * 1.55 + grain * 0.055 + cloud(175) * 0.11
    else:
        bias = dust * 0.4 + grain * 0.028
    rgb = np.array([int(base[i : i + 2], 16) / 255 for i in (0, 2, 4)])
    pixels = np.ones((n, n, 4), np.float32)
    pixels[:, :, :3] = rgb * (1 + bias[:, :, None])
    if kind == "enamel":
        chips = (dust * 2 + cloud(57) * 0.45 + grain * 0.09) > 0.95
        pixels[chips, :3] = [0.26, 0.24, 0.20]
    # Scuffed threads and peeling paint accumulate in short, broken streaks.
    for _ in range(550 if kind == "enamel" else 260):
        u, v = gen.integers(0, n, 2)
        t = np.arange(gen.integers(2, 23))
        a = gen.uniform(0, TAU)
        t = t[gen.random(len(t)) > 0.26]
        cols = np.int32(u + t * cos(a)) % n
        rows = np.int32(v + t * sin(a)) % n
        tint = [0.66, 0.62, 0.53] if gen.random() < 0.65 else [0.075, 0.069, 0.053]
        mix = gen.uniform(0.33, 0.76) if kind == "enamel" else gen.uniform(0.08, 0.26)
        pixels[rows, cols, :3] = pixels[rows, cols, :3] * (1 - mix) + np.array(tint) * mix
    image = bpy.data.images.new(name + "_albedo", width=n, height=n, alpha=False)
    image.pixels.foreach_set(np.clip(pixels, 0.0, 1.0).ravel())
    image.update()
    image.pack()
    return image


materials = []


def material(name, color, rough=0.58, metal=0.0, glow=0, finish=None):
    mat = bpy.data.materials.new("ST_" + name)
    mat.use_nodes = True
    mat.diffuse_color = (*linear(color), 1)
    shader = mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = mat.diffuse_color
    shader.inputs["Metallic"].default_value = metal
    shader.inputs["Roughness"].default_value = rough
    if glow:
        shader.inputs["Emission Color"].default_value = mat.diffuse_color
        shader.inputs["Emission Strength"].default_value = glow
    if finish:
        tex = mat.node_tree.nodes.new("ShaderNodeTexImage")
        tex.image = swatch(name, color, finish)
        tex.location = (-480, 280)
        mat.node_tree.links.new(tex.outputs["Color"], shader.inputs["Base Color"])
    materials.append(mat)
    return len(materials) - 1


teal = material("Waxed cotton", "246369", 0.77, finish="canvas")
slate = material("Twill", "343f49", 0.86, finish="canvas")
leather = material("Saddle leather", "84462b", 0.56, finish="hide")
orange = material("Rescue orange", "ec6118", 0.38, 0.24, finish="enamel")
black = material("Nitrile rubber", "171d24", 0.64)
charcoal = material("Anodized", "34404a", 0.36, 0.64)
steel = material("Tool steel", "a7b3b2", 0.34, 0.82)
brass = material("Brass", "cea15b", 0.34, 0.78)
web = material("Webbing", "483736", 0.82)
ivory = material("Reflective tape", "f6dba1", 0.41, 0.24)
glass = material("Blue safety glass", "0b3444", 0.16, 0.66)
light = material("Phosphor", "39e7f4", 0.31, 0.08, 3.0)
thread = material("Top stitching", "72a097", 0.81)

# One skin, indexed faces per material. Vertex weights, UVs and smooth
# normals follow the same topology in Blender and glTF.
verts, faces, uv_faces, ids, smooth, weights = [], [], [], [], [], []
joint = "Hips"
lod = 0  # 0 hero, 1 mid-distance, 2 far crowd


def vertex(point, group=None):
    verts.append(tuple(point))
    weights.append(group or joint)
    return len(verts) - 1


def face(indices, mat, uv=None, soft=True):
    faces.append(indices)
    ids.append(mat)
    smooth.append(soft)
    if uv is None:
        uv = [(verts[i][0] * 2.0, verts[i][2] * 2.0) for i in indices]
    uv_faces.extend(uv)


def shell(rings, mat, group=None, caps=True, soft=True):
    """Connect successive CCW sections, including a continuous seam in UV space."""
    n = len(rings[0])
    rows = []
    dist = 0.0
    length = sum((V(rings[0][i]) - V(rings[0][i - 1])).length for i in range(n))
    reps = max(1, round(length * 2.5))
    for k, ring in enumerate(rings):
        rows.append([vertex(p, group(k) if callable(group) else group) for p in ring])
        if not k:
            continue
        a, b = rows[-2:]
        y0 = dist
        dist += (V(ring[0]) - V(rings[k - 1][0])).length * 2.5
        for i in range(n):
            j = (i + 1) % n
            u, v = i / n * reps, (i + 1) / n * reps
            face((a[i], a[j], b[j], b[i]), mat, [(u, y0), (v, y0), (v, dist), (u, dist)], soft)
    if caps:
        face(rows[0][::-1], mat, soft=False)
        face(rows[-1], mat, soft=False)


def basis(axis, ref=X):
    c = V(axis).normalized()
    if abs(c.dot(ref)) > 0.96:
        ref = Y if abs(c.dot(Y)) < 0.96 else Z
    a = (ref - c * c.dot(ref)).normalized()
    return Matrix((a, c.cross(a), c)).transposed()


def rot(x=0, y=0, z=0):
    return Euler((rad(x), rad(y), rad(z))).to_matrix()


def box(center, dims, mat, bevel=0.003, R=I):
    """Rolled edge hardware. Clamp the bevel to the thinnest edge."""
    if lod:
        # Retain the folded edges of large pouches at mid-distance. At long
        # range the flat panels and colour breaks carry the silhouette.
        _, width, length = sorted(dims)
        if lod == 2 and (width < 0.035 or length < 0.068) and mat != light:
            return
        if width < 0.014 and mat != light:
            return
        if lod == 2 or bevel < 0.016:
            bevel = 0
    a, b, c = [s / 2 for s in dims]
    t = min(bevel, a * 0.82, b * 0.82, c * 0.82)
    profile = [(-c, t * 0.84), (-c + t, 0), (c - t, 0), (c, t * 0.84)]
    if not t:
        profile = [(-c, 0), (c, 0)]
    rings = []
    for z, d in profile:
        points = []
        for i, (sx, sy) in enumerate([(1, 1), (-1, 1), (-1, -1), (1, -1)]):
            for j in range(2 if t else 1):
                u = (i + j) * pi / 2
                points.append(
                    V(center) + R @ V((sx * (a - t) + cos(u) * (t - d), sy * (b - t) + sin(u) * (t - d), z))
                )
        rings.append(points)
    shell(rings, mat, soft=False)


def tube(points, radius, mat, n=8, scales=(1, 1), ref=X, group=None):
    if lod:
        r = max(radius) if isinstance(radius, (list, tuple)) else radius
        if r < (0.009 if lod == 1 else 0.014):
            return
        n = min(n, 6 if lod == 1 else 4)
    pts = [V(p) for p in points]
    rings = []
    for i, p in enumerate(pts):
        tangent = pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]
        R = basis(tangent, ref)
        ref = R.col[0].copy()
        r = radius[i] if isinstance(radius, (list, tuple)) else radius
        rings.append(
            [
                p + R @ V((scales[0] * cos(j * TAU / n) * r, scales[1] * sin(j * TAU / n) * r, 0))
                for j in range(n)
            ]
        )
    shell(rings, mat, group)


def rod(a, b, r, mat, n=12):
    tube([a, b], r, mat, n)


def band(center, axis, radius, depth, mat, n=16):
    h = V(axis).normalized() * depth / 2
    rod(V(center) - h, V(center) + h, radius, mat, n)


def arc(c, radius, axis, start, end, thick, mat, steps=14):
    if lod == 2 or (lod and thick < 0.006):
        return
    if lod:
        steps = 8
    R = basis(axis)
    tube(
        [
            V(c) + R @ V((radius * cos(a), radius * sin(a), 0))
            for a in np.linspace(rad(start), rad(end), steps)
        ],
        thick,
        mat,
        6,
    )


def clothing(rings, mat, group, keep):
    # Sample the original sections at the main anatomical landmarks,
    # preserving the skinning at the exact same section as the hero.
    if not lod or not keep:
        shell(rings, mat, group)
        return
    sections = keep[lod - 1]
    shell([rings[i] for i in sections], mat, (lambda k: group(sections[k])) if callable(group) else group)


def loft(profile, mat, n=20, power=1.0, flex=0.0, group=None, keep=None):
    """Tailored elliptical sections [z, x centre, y centre, rx, ry, pleat]."""
    if lod:
        n = min(n, 10 if lod == 1 else 8)
    rings = []
    for k, row in enumerate(profile):
        z, x, y, a, b = row[:5]
        fold = row[5] if len(row) > 5 else 0.0
        ring = []
        for i in range(n):
            t = TAU * i / n
            stretch = (
                1.0
                + flex * (0.023 * cos(5 * t + z * 7) + 0.018 * sin(9 * t - z * 9))
                + fold * cos(2 * t + k * 0.27)
            )
            ring.append(
                V(
                    (
                        x + math.copysign(abs(cos(t)) ** power, cos(t)) * a * stretch,
                        y + math.copysign(abs(sin(t)) ** power, sin(t)) * b * stretch,
                        z + fold * 0.16 * sin(2 * t - 0.5 * k) + flex * 0.003 * sin(t * 4 + z * 9),
                    )
                )
            )
        rings.append(ring)
    clothing(rings, mat, group, keep)


def stitch(a, b, color=ivory, step=0.011, radius=0.0009):
    if lod:
        return
    a, b = V(a), V(b)
    count = max(1, int((a - b).length / step))
    for j in range(count):
        rod(a.lerp(b, j / count), a.lerp(b, (j + 0.56) / count), radius, color, 4)


def taper(start, end, stations, mat, n=18, stretch=1.0, group=None, keep=None):
    """Anatomical sections normal to a limb, with diagonal tension folds."""
    if lod:
        n = min(n, 8 if lod == 1 else 6)
    start, end = V(start), V(end)
    R = basis(end - start)
    rings = []
    for i, row in enumerate(stations):
        f, r = row[:2]
        pleat = row[2] if len(row) > 2 else 0.0
        ring = []
        for j in range(n):
            a = j * TAU / n
            ripple = 1.0 + pleat * sin(a * 2 + f * 9) + 0.018 * sin(a * 5 + f * 3)
            ring.append(
                start.lerp(end, f)
                + R @ V((r * ripple * cos(a), r * ripple * stretch * sin(a), 0.11 * pleat * cos(a + f * 6)))
            )
        rings.append(ring)
    clothing(rings, mat, group, keep)


# Skeleton in rest position, armature local +Y along the length of each bone.
bones = {
    "Hips": ((0, 0, 0.88), (0, 0, 1.065), None),
    "Spine": ((0, 0, 1.065), (0, 0, 1.305), "Hips"),
    "Chest": ((0, 0, 1.305), (0, 0, 1.525), "Spine"),
    "Head": ((0, 0, 1.525), (0, -0.018, 1.83), "Chest"),
}


def boot(x, y, side):
    R = rot(z=side * 12)

    def at(u, v, z):
        return V((x, y, z)) + R @ V((u, v, 0))

    def foot(rows, m):
        n = (16, 10, 6)[lod]
        rings = []
        for z, w, length, mid in rows:
            ring = []
            for i in range(n):
                t = TAU * i / n
                u = math.copysign(abs(cos(t)) ** 0.75, cos(t)) * w * (1 - 0.13 * sin(t))
                v = math.copysign(abs(sin(t)) ** 0.75, sin(t)) * length + mid
                ring.append(at(u, v, z + 0.009 * max(0, -sin(t)) ** 4))
            rings.append(ring)
        shell(rings, m)

    if lod:
        # Merge the tread blocks into a continuous grounded sole.
        foot([(0.0, 0.073, 0.153, -0.055), (0.060, 0.076, 0.156, -0.055)], black)
        foot(
            [
                (0.054, 0.071, 0.152, -0.055),
                (0.106, 0.067, 0.145, -0.053),
                (0.164, 0.061, 0.084, 0),
                (0.207, 0.069, 0.078, 0),
            ],
            leather,
        )
        foot([(0.06, 0.069, 0.059, -0.154), (0.104, 0.063, 0.054, -0.145)], charcoal)
        if lod == 1:
            box(at(0, -0.107, 0.167), (0.086, 0.023, 0.118), web, 0, R @ rot(-36))
        return

    foot(
        [
            (0.014, 0.071, 0.151, -0.055),
            (0.025, 0.076, 0.156, -0.055),
            (0.05, 0.076, 0.156, -0.055),
            (0.056, 0.071, 0.152, -0.055),
        ],
        black,
    )
    for i in range(7):
        box(at(0, 0.071 - i * 0.041, 0.012), (0.118, 0.025, 0.024), black, 0.003, R @ rot(z=(-1) ** i * 9))
    foot(
        [
            (0.056, 0.071, 0.152, -0.055),
            (0.066, 0.071, 0.152, -0.055),
            (0.098, 0.068, 0.147, -0.055),
            (0.115, 0.066, 0.135, -0.044),
            (0.13, 0.064, 0.111, -0.021),
            (0.165, 0.061, 0.082, 0),
            (0.195, 0.068, 0.078, 0),
            (0.201, 0.065, 0.076, 0),
        ],
        leather,
    )
    foot([(0.055, 0.071, 0.153, -0.055), (0.06, 0.073, 0.154, -0.055), (0.064, 0.071, 0.153, -0.055)], web)
    foot(
        [
            (0.063, 0.069, 0.059, -0.154),
            (0.095, 0.068, 0.056, -0.15),
            (0.109, 0.061, 0.048, -0.145),
            (0.114, 0.04, 0.034, -0.14),
        ],
        charcoal,
    )
    foot(
        [
            (0.173, 0.067, 0.078, 0),
            (0.183, 0.072, 0.082, 0),
            (0.213, 0.071, 0.079, 0),
            (0.216, 0.062, 0.07, 0),
        ],
        black,
    )
    # A laced gusset follows the instep, with the eyelets proud of the leather.
    box(at(0, -0.107, 0.167), (0.086, 0.021, 0.118), web, 0.009, R @ rot(-36))
    for i in range(5):
        v = -0.15 + i * 0.013
        h = 0.137 + i * 0.016
        for s in [-1, 1]:
            band(at(s * 0.038, v, h), R @ V((0, -0.8, 0.6)), 0.008, 0.009, brass, 8)
            if i < 4:
                rod(at(s * 0.038, v - 0.005, h), at(-s * 0.038, v + 0.008, h + 0.016), 0.0034, ivory, 6)
    for s in [-1, 1]:
        tube(
            [
                at(s * 0.061, -0.132, 0.106),
                at(s * 0.067, -0.068, 0.105),
                at(s * 0.063, -0.041, 0.137),
                at(s * 0.056, -0.034, 0.181),
            ],
            0.004,
            web,
            6,
        )
    foot([(0.15, 0.066, 0.086, 0), (0.167, 0.067, 0.083, 0)], web)
    box(at(0, 0.076, 0.207), (0.029, 0.015, 0.062), leather, 0.004, R)
    box(at(side * 0.071, 0, 0.16), (0.012, 0.042, 0.03), steel, 0.004, R)


def build_leg(side, suffix):
    global joint
    x, y = (0.192, -0.061) if side > 0 else (-0.168, 0.051)
    knee = V((side * 0.154, y * 0.65 - 0.045, 0.503))
    hip = V((side * 0.094 - 0.013, 0.012, 0.908))
    ankle = V((x, y, 0.129))
    thigh, shin, foot = "Thigh" + suffix, "Shin" + suffix, "Boot" + suffix
    bones[thigh] = (hip, knee, "Hips")
    bones[shin] = (knee, ankle, thigh)
    bones[foot] = (ankle, (x + 0.03 * side, y - 0.18, 0.073), shin)
    joint = foot
    boot(x, y, side)
    joint = shin

    def leg_row(z, w, d, fold=0.0):
        p = ankle.lerp(knee, (z - 0.129) / 0.374) if z < 0.503 else knee.lerp(hip, (z - 0.503) / 0.405)
        return z, p.x, p.y, w, d, fold

    def leg_weight(i):
        return {
            6: {shin: 0.8, thigh: 0.2},
            7: {shin: 0.5, thigh: 0.5},
            8: {shin: 0.15, thigh: 0.85},
            14: {thigh: 0.6, "Hips": 0.4},
            15: "Hips",
        }.get(i, shin if i < 7 else thigh)

    loft(
        [
            leg_row(*row)
            for row in [
                (0.183, 0.055, 0.064),
                (0.227, 0.077, 0.087, 0.044),
                (0.24, 0.068, 0.073, 0.077),
                (0.273, 0.078, 0.082, -0.059),
                (0.36, 0.081, 0.085, 0.024),
                (0.43, 0.074, 0.079, 0.02),
                (0.467, 0.082, 0.086, 0.048),
                (0.503, 0.08, 0.097),
                (0.549, 0.092, 0.102, -0.04),
                (0.568, 0.085, 0.088, 0.054),
                (0.608, 0.087, 0.095, -0.03),
                (0.665, 0.095, 0.103),
                (0.74, 0.103, 0.113),
                (0.815, 0.105, 0.121, 0.062),
                (0.902, 0.106, 0.122, -0.032),
                (0.98, 0.092, 0.105),
            ]
        ],
        slate,
        20,
        0.91,
        1.0,
        leg_weight,
        keep=((0, 1, 3, 4, 5, 7, 8, 11, 13, 14, 15), (0, 3, 4, 7, 10, 13, 15)),
    )
    # The far model keeps the single largest stripe, pad and pocket.
    if lod == 2:
        loft([leg_row(0.302, 0.094, 0.1), leg_row(0.328, 0.094, 0.1)], ivory)
        box(knee + V((0, -0.091, 0)), (0.145, 0.064, 0.155), charcoal)
        joint = thigh
        box(knee.lerp(hip, 0.51) + V((0.087 * side, 0.008, 0)), (0.07, 0.146, 0.185), teal)
        return
    # The striped gaiter sits outside even the widest pleats.
    loft(
        [
            leg_row(0.272, 0.084, 0.091),
            leg_row(0.286, 0.091, 0.097),
            leg_row(0.339, 0.091, 0.097),
            leg_row(0.347, 0.082, 0.089),
        ],
        black,
        20,
    )
    for z, color in [(0.293, teal), (0.315, ivory)]:
        loft([leg_row(z, 0.093, 0.099), leg_row(z + 0.011, 0.093, 0.099)], color, 20)
    p = ankle.lerp(knee, 0.494)
    box(p + V((side * 0.092, 0, 0)), (0.013, 0.043, 0.066), charcoal, 0.003)
    box(p + V((side * 0.101, 0, 0)), (0.009, 0.028, 0.042), brass, 0.003)
    # Removable kneepads, with two web straps and a replaceable split shell.
    if not lod:
        for z in [0.444, 0.554]:
            loft([leg_row(z, 0.093, 0.105), leg_row(z + 0.025, 0.094, 0.106)], black, 16)
    box(knee + V((0, -0.088, 0)), (0.156, 0.052, 0.167), black, 0.025)
    for i in [-1, 1]:
        box(knee + V((0, -0.113, i * 0.036)), (0.135, 0.024, 0.066), charcoal, 0.011, rot(i * -15))
        for s in [-1, 1]:
            band(knee + V((s * 0.053, -0.128, i * 0.028)), Y, 0.005, 0.005, steel, 8)
    box(knee + V((0, -0.129, 0.045)), (0.063, 0.004, 0.009), orange, 0.001)
    joint = thigh
    # Outside seam, diagonal pocket zip and short pull tab.
    tube(
        [
            knee.lerp(hip, t) + V((side * d, -f, 0))
            for t, d, f in [
                (0.2, 0.062, 0.074),
                (0.36, 0.067, 0.077),
                (0.55, 0.071, 0.086),
                (0.73, 0.075, 0.09),
                (0.93, 0.084, 0.096),
            ]
        ],
        0.0034,
        black,
        6,
    )
    a = knee.lerp(hip, 0.552) + V((-side * 0.047, -0.104, 0))
    b = knee.lerp(hip, 0.64) + V((side * 0.056, -0.106, 0))
    tube([a, a.lerp(b, 0.5) - Y * 0.009, b], 0.008, black, 8)
    tube([a - Y * 0.007, a.lerp(b, 0.5) - Y * 0.016, b - Y * 0.007], 0.0028, steel, 6)
    box(a - Y * 0.012, (0.015, 0.01, 0.019), brass, 0.002)
    box(a - Y * 0.017 - Z * 0.027, (0.011, 0.009, 0.042), orange, 0.003, rot(0, side * 12))
    p = knee.lerp(hip, 0.51) + V((0.087 * side, 0.008, 0))
    box(p, (0.065, 0.146, 0.178), teal, 0.019)
    box(p + V((0.029 * side, 0, 0.048)), (0.033, 0.157, 0.074), slate, 0.012)
    box(p + V((0.047 * side, -0.009, 0.021)), (0.007, 0.041, 0.085), web, 0.003)
    band(p + V((0.052 * side, -0.009, 0.005)), X, 0.011, 0.009, brass)
    stitch(p + V((0.035 * side, -0.061, -0.073)), p + V((0.035 * side, 0.061, -0.073)), thread)


def build_torso():
    global joint
    joint = "Hips"
    loft(
        [
            (0.837, -0.01, 0, 0.139, 0.082),
            (0.864, -0.01, 0, 0.176, 0.112),
            (0.916, -0.01, 0.009, 0.195, 0.133),
            (0.981, 0, 0.01, 0.185, 0.128),
            (1.075, 0, 0, 0.158, 0.114),
        ],
        slate,
        24,
        0.86,
        1.0,
    )

    # Tailored storm jacket, narrow waist up to a broad shoulder yoke.
    def jacket_weight(i):
        if i <= 1:
            return "Hips"
        if i <= 4:
            return {"Hips": 0.3, "Spine": 0.7}
        if i <= 7:
            return "Spine"
        if i == 8:
            return {"Spine": 0.5, "Chest": 0.5}
        return "Chest"

    loft(
        [
            (0.958, 0, 0.009, 0.195, 0.136),
            (1.008, 0, 0.01, 0.187, 0.137),
            (1.057, 0, 0.01, 0.175, 0.122),
            (1.089, 0, 0.00, 0.183, 0.128, 0.06),
            (1.113, 0, 0.00, 0.174, 0.121, -0.032),
            (1.148, 0, 0.00, 0.18, 0.123, 0.043),
            (1.181, 0, 0.0, 0.171, 0.117, -0.025),
            (1.234, 0, 0.0, 0.176, 0.123),
            (1.292, 0, 0.00, 0.193, 0.136, 0.02),
            (1.364, 0, 0.00, 0.218, 0.141),
            (1.424, 0, 0.003, 0.237, 0.138),
            (1.469, 0, 0.01, 0.239, 0.121),
            (1.501, 0, 0.012, 0.212, 0.102),
            (1.532, 0, 0.012, 0.139, 0.084),
            (1.546, 0, 0.007, 0.099, 0.076),
        ],
        teal,
        28,
        0.86,
        1.0,
        jacket_weight,
        keep=((0, 2, 3, 6, 8, 9, 11, 13), (0, 2, 6, 8, 10, 12, 13)),
    )

    joint = "Chest"
    loft(
        [
            (1.438, 0, 0.004, 0.238, 0.138),
            (1.473, 0, 0.007, 0.249, 0.127),
            (1.506, 0, 0.012, 0.217, 0.108),
            (1.54, 0, 0.012, 0.13, 0.092),
        ],
        slate,
        24,
        0.85,
    )
    loft(
        [
            (1.476, 0, 0.01, 0.145, 0.119),
            (1.50, 0, 0.006, 0.145, 0.124),
            (1.566, 0, 0.007, 0.126, 0.112),
            (1.581, 0, 0.006, 0.125, 0.113),
            (1.59, 0, 0.006, 0.104, 0.103),
        ],
        teal,
        24,
        0.87,
    )
    loft(
        [(1.56, 0, 0.008, 0.13, 0.117), (1.568, 0, 0.008, 0.132, 0.117), (1.581, 0, 0.009, 0.127, 0.115)],
        orange,
        24,
    )
    loft([(1.521, 0, 0.0, 0.098, 0.095), (1.65, 0, 0.0, 0.093, 0.095)], black, 20)
    # Backplate, breather tank and its protective rails.
    box((0, 0.147, 1.303), (0.292, 0.144, 0.406), charcoal, 0.031)
    box((0, 0.22, 1.324), (0.247, 0.048, 0.307), orange, 0.019)
    box((0, 0.247, 1.307), (0.178, 0.013, 0.203), black, 0.007)
    for i in range(8):
        box((0, 0.256, 1.23 + i * 0.021), (0.145, 0.018, 0.01), steel, 0.002)
    # Unit stencil 07 on the service pack, readable from behind.
    box((0, 0.246, 1.445), (0.146, 0.008, 0.068), black, 0.003)
    for offset, indices in [(0.028, "abcdef"), (-0.028, "abc")]:
        bars = {"a": (0, 1), "b": (1, 0.5), "c": (1, -0.5), "d": (0, -1), "e": (-1, -0.5), "f": (-1, 0.5)}
        for index in indices:
            u, v = bars[index]
            dims = (0.007, 0.004, 0.017) if u else (0.022, 0.004, 0.007)
            box((offset - u * 0.015, 0.252, 1.445 + v * 0.023), dims, ivory, 0)
    for s in [-1, 1]:
        tube(
            [
                (s * 0.091, 0.22, 1.101),
                (s * 0.139, 0.231, 1.135),
                (s * 0.139, 0.231, 1.457),
                (s * 0.093, 0.217, 1.498),
            ],
            0.012,
            web,
            10,
        )
        tube(
            [
                (s * 0.143, 0.153, 1.49),
                (s * 0.171, 0.159, 1.46),
                (s * 0.171, 0.159, 1.184),
                (s * 0.148, 0.137, 1.171),
            ],
            [0.023, 0.039, 0.039, 0.027],
            brass,
            12,
        )
        # Harness follows the front, top and back of the shoulders.
        points = [
            (s * 0.127, -0.103, 1.067),
            (s * 0.135, -0.098, 1.186),
            (s * 0.151, -0.109, 1.339),
            (s * 0.157, -0.11, 1.429),
            (s * 0.159, -0.086, 1.491),
            (s * 0.158, -0.046, 1.527),
            (s * 0.161, 0.018, 1.535),
            (s * 0.16, 0.09, 1.506),
            (s * 0.149, 0.136, 1.403),
        ]
        if lod:
            points = [points[i] for i in (0, 1, 3, 5, 7)]
        tube(points, 0.032, web, 10, (1, 0.35), X, lambda k: "Spine" if k < 2 else "Chest")
        box((s * 0.159, -0.124, 1.414), (0.069, 0.021, 0.06), charcoal, 0.007, rot(0, 0, s * 23))
        box((s * 0.164, -0.136, 1.415), (0.054, 0.012, 0.019), brass, 0.004, rot(0, 0, s * 23))
        for j in [-1, 1]:
            stitch((s * 0.157 + 0.018 * j, -0.123, 1.368), (s * 0.147 + 0.018 * j, -0.12, 1.297), ivory)
        joint = "Spine"
        for j in range(3):
            box(
                (s * (0.139 - 0.004 * j), -0.113, 1.221 - j * 0.043),
                (0.058, 0.016, 0.028),
                web,
                0.005,
                rot(0, s * 7, s * 19),
            )
        joint = "Chest"
        box((s * 0.17, -0.122, 1.457), (0.049, 0.009, 0.013), orange, 0.002, rot(-12, 0, s * 22))
    tube(
        [
            (0, -0.122, 1.061),
            (0, -0.135, 1.12),
            (0, -0.128, 1.2),
            (0, -0.147, 1.36),
            (0, -0.145, 1.443),
            (0, -0.122, 1.52),
            (0, -0.115, 1.57),
        ],
        0.012,
        black,
        8,
        (1, 0.46),
        X,
        lambda k: "Spine" if k < 3 else "Chest",
    )
    for i in range(35):
        z = 1.08 + i * 0.013
        joint = "Chest" if z > 1.29 else "Spine"
        y = -0.138 if z < 1.25 else (-0.151 if z < 1.46 else -0.125)
        box((0, y, z), (0.011, 0.005, 0.005), brass, 0)
    joint = "Chest"
    box((0, -0.149, 1.441), (0.027, 0.011, 0.041), steel, 0.004)
    arc((0, -0.161, 1.414), 0.013, Y, 0, 360, 0.003, brass)
    box((0.075, -0.137, 1.323), (0.105, 0.04, 0.133), slate, 0.01, rot(0, 0, 13))
    box((0.076, -0.16, 1.361), (0.112, 0.021, 0.052), teal, 0.008, rot(0, 0, 13))
    box((0.062, -0.173, 1.358), (0.069, 0.004, 0.022), ivory, 0.001, rot(0, 0, 13))
    for i in range(4):
        box((0.041 + 0.012 * i, -0.182 + i * 0.002, 1.358), (0.006, 0.005, 0.013), black, 0)
    for i in range(3):
        box((-0.082, -0.144, 1.307 + i * 0.035), (0.106, 0.031, 0.025), web, 0.003, rot(0, 0, -13))
    # Removable belt and service tools.
    joint = "Hips"
    loft(
        [
            (0.977, 0, 0.002, 0.201, 0.147),
            (0.983, 0, 0.002, 0.209, 0.153),
            (1.056, 0, 0.002, 0.208, 0.151),
            (1.065, 0, 0.002, 0.198, 0.144),
        ],
        leather,
        26,
        0.89,
    )
    box((0, -0.154, 1.025), (0.139, 0.027, 0.081), charcoal, 0.01)
    box((0, -0.172, 1.025), (0.081, 0.017, 0.055), brass, 0.007)
    if lod == 2:
        box((0, -0.183, 1.025), (0.07, 0.008, 0.039), black)
    else:
        box((0, -0.183, 1.025), (0.041, 0.008, 0.023), black, 0.004)
    for side in [-1, 1]:
        box((side * 0.097, -0.145, 0.984), (0.081, 0.066, 0.138), leather, 0.012, rot(0, 0, side * 22))
        box((side * 0.103, -0.173, 1.015), (0.09, 0.029, 0.059), web, 0.007, rot(0, 0, side * 22))
        if lod == 2:
            band((side * 0.104, -0.191, 1.006), Y, 0.015, 0.01, brass, 6)
        else:
            band((side * 0.104, -0.191, 1.006), Y, 0.011, 0.009, brass, 10)
        box((side * 0.19, 0.055, 0.975), (0.091, 0.13, 0.156), web, 0.015, rot(0, 0, -side * 16))
        box((side * 0.221, 0.041, 1.014), (0.053, 0.145, 0.071), leather, 0.011, rot(0, 0, -side * 16))
        for j in [-1, 1]:
            box((side * 0.241, 0.045 + j * 0.035, 0.979), (0.012, 0.018, 0.085), black, 0.004)
            box((side * 0.247, 0.045 + j * 0.035, 0.97), (0.011, 0.033, 0.022), brass, 0.002)
    # Open-ended spanner in a leather loop and two insulated screwdrivers.
    if lod == 2:
        # Graphic highlights in place of individual wrench heads and driver bits.
        rod((0.169, -0.135, 0.843), (0.201, -0.125, 1.105), 0.014, steel)
        rod((-0.177, -0.135, 0.988), (-0.177, -0.135, 1.13), 0.022, orange)
        return
    rod((0.169, -0.135, 0.843), (0.201, -0.125, 1.105), 0.012, steel, 8)
    arc((0.204, -0.125, 1.126), 0.026, Y, 139, 411, 0.010, steel)
    arc((0.167, -0.135, 0.84), 0.018, Y, 0, 360, 0.007, steel)
    box((0.189, -0.139, 0.999), (0.05, 0.046, 0.046), web, 0.007, rot(0, 0, 23))
    for i in range(2):
        p = V((-0.161 - i * 0.038, -0.131 + i * 0.024, 1.044))
        rod(p, p - Z * 0.177, 0.006, steel, 8)
        tube(
            [p - Z * 0.014, p, p + Z * 0.011, p + Z * 0.078, p + Z * 0.09],
            [0.015, 0.018, 0.012, 0.019, 0.014],
            orange if i else black,
            10,
        )
        band(p + Z * 0.067, Z, 0.019, 0.008, ivory)
    box((-0.18, -0.126, 0.991), (0.092, 0.055, 0.066), leather, 0.009, rot(0, 0, -25))


# Sleeves and gauntlets. Right palm closed on a radio, left fingers
# naturally staggered and curled toward the leg.
def build_arm(s, suffix):
    global joint
    upper, lower, hand = "UpperArm" + suffix, "Forearm" + suffix, "Hand" + suffix
    shoulder = V((s * 0.226, 0.001, 1.454))
    elbow = V((-0.324, -0.043, 1.16)) if s < 0 else V((0.318, 0.049, 1.165))
    wrist = V((-0.281, -0.273, 1.286)) if s < 0 else V((0.352, -0.055, 0.912))
    palm = V((-0.262, -0.306, 1.372)) if s < 0 else V((0.352, -0.087, 0.821))
    bones[upper] = (shoulder, elbow, "Chest")
    bones[lower] = (elbow, wrist, upper)
    bones[hand] = (wrist, palm, lower)
    joint = upper
    taper(
        shoulder,
        elbow,
        [
            (-0.215, 0.038),
            (-0.153, 0.077),
            (-0.064, 0.092),
            (0.06, 0.093),
            (0.181, 0.09),
            (0.258, 0.083),
            (0.415, 0.078),
            (0.56, 0.081, 0.062),
            (0.657, 0.069, -0.046),
            (0.721, 0.076, 0.046),
            (0.764, 0.067, -0.014),
            (0.867, 0.074, 0.065),
            (0.99, 0.069),
            (1.068, 0.05),
            (1.15, 0.022),
        ],
        teal,
        20,
        1.09,
        lambda i: {
            0: {"Chest": 0.5, upper: 0.5},
            1: {"Chest": 0.25, upper: 0.75},
            12: {lower: 0.3, upper: 0.7},
            13: {lower: 0.5, upper: 0.5},
            14: lower,
        }.get(i, upper),
        keep=((0, 2, 4, 6, 7, 10, 12, 13, 14), (0, 3, 6, 12, 14)),
    )
    taper(
        shoulder,
        elbow,
        [(-0.21, 0.056), (-0.169, 0.075), (-0.089, 0.094), (0.01, 0.102), (0.118, 0.099), (0.154, 0.092)],
        slate,
        18,
        1.06,
        keep=((0, 2, 3, 5), (0, 3, 5)),
    )
    for t, c in [(0.23, orange), (0.34, ivory)]:
        if lod == 2 and c == ivory:
            continue
        taper(shoulder, elbow, [(t, 0.092), (t + 0.066, 0.089)], c, 18, 1.04)
    # Unit patch on each sleeve.
    p = shoulder.lerp(elbow, 0.425) + X * s * 0.082 - Y * 0.012
    box(p, (0.014, 0.092, 0.098), web, 0.006, rot(0, -s * 16))
    for i in range(3):
        box(
            p + V((s * 0.009, 0, 0.022 - 0.022 * i)),
            (0.006, 0.062 - 0.014 * i, 0.01),
            orange if i == 0 else ivory,
            0.002,
            rot(0, -s * 16),
        )
    joint = lower
    taper(
        elbow,
        wrist,
        [
            (-0.12, 0.043),
            (-0.065, 0.065),
            (0.025, 0.074),
            (0.092, 0.068, -0.035),
            (0.189, 0.073, 0.05),
            (0.255, 0.068, -0.065),
            (0.337, 0.077, 0.034),
            (0.462, 0.071),
            (0.604, 0.061, -0.029),
            (0.688, 0.065, 0.047),
            (0.77, 0.054, -0.029),
            (0.83, 0.061, 0.016),
            (0.98, 0.044),
        ],
        teal,
        18,
        1.06,
        lambda i: {0: upper, 1: {upper: 0.55, lower: 0.45}, 2: {upper: 0.26, lower: 0.74}}.get(i, lower),
        keep=((0, 2, 4, 6, 8, 10), (0, 2, 6, 9)),
    )
    taper(
        elbow,
        wrist,
        [
            (0.608, 0.072),
            (0.641, 0.077),
            (0.705, 0.075),
            (0.742, 0.073),
            (0.814, 0.069),
            (0.944, 0.058),
            (1.01, 0.051),
            (1.078, 0.044),
        ],
        leather,
        16,
        keep=((0, 1, 4, 6, 7), (0, 1, 7)),
    )
    taper(elbow, wrist, [(0.692, 0.078), (0.742, 0.077)], orange, 16)
    if lod != 2:
        taper(elbow, wrist, [(0.823, 0.072), (0.926, 0.068)], black, 16)
    if s > 0:
        R = basis(elbow - wrist)
        p = elbow.lerp(wrist, 0.807)
        if not lod:
            for t in [-0.055, 0.049]:
                band(p + R @ V((0, 0, t)), elbow - wrist, 0.071, 0.019, web)
        for u, dims, col in [
            (0.061, (0.028, 0.095, 0.129), charcoal),
            (0.075, (0.008, 0.077, 0.106), steel),
            (0.08, (0.006, 0.069, 0.095), glass),
        ]:
            box(p + R @ V((u, 0, 0)), dims, col, 0.005, R)
        if lod:
            box(p + R @ V((0.084, 0, 0)), (0.005, 0.035, 0.015), light, 0.001, R)
        for i in range(0 if lod else 4):
            box(
                p + R @ V((0.084, -0.005 * i, 0.029 - 0.015 * i)),
                (0.005, 0.047 - i * 0.008, 0.006),
                light,
                0.001,
                R,
            )
        box(p + R @ V((0.087, 0.01, -0.033)), (0.008, 0.026, 0.012), orange, 0.001, R)
    joint = hand
    if lod:
        # A single curled leather glove replaces four separate finger
        # chains. Keep the handset, screen and antenna in both silhouettes.
        if s > 0:
            tube([wrist, palm, palm + V((-0.031, 0, -0.083))], [0.04, 0.041, 0.019], leather, 8, (1, 1.46))
            if lod == 1:
                tube(
                    [(0.349, -0.105, 0.874), (0.317, -0.146, 0.831), (0.312, -0.147, 0.805)],
                    [0.023, 0.018, 0.01],
                    leather,
                )
        else:
            tube([wrist, palm, palm + V((0, 0, 0.023))], [0.041, 0.047, 0.032], leather)
            radio = V((-0.229, -0.338, 1.391))
            box(radio, (0.088, 0.069, 0.194), black)
            box(radio - Y * 0.031, (0.081, 0.023, 0.167), orange)
            box(radio + V((0, -0.045, 0.045)), (0.071, 0.011, 0.075), black)
            box(radio + V((0, -0.053, 0.056)), (0.045, 0.006, 0.014), light)
            rod(radio + V((-0.023, 0, 0.086)), radio + V((-0.023, 0, 0.236)), 0.014, black, 5)
            tube(
                [(-0.284, -0.341, 1.349), (-0.272, -0.381, 1.349), (-0.229, -0.389, 1.349)],
                [0.038, 0.038, 0.031],
                leather,
                7,
                (1, 0.54),
                ref=Z,
            )
        return
    if s > 0:
        taper(wrist, palm, [(-0.11, 0.038), (0.28, 0.039), (0.8, 0.04), (1.06, 0.032)], leather, 14, 1.35)
        box((0.387, -0.079, 0.856), (0.017, 0.071, 0.06), web, 0.006, rot(-16))
        for i in range(3):
            box((0.396, -0.099 + i * 0.014, 0.859), (0.005, 0.008, 0.035), leather, 0.002, rot(-16))
        for i in range(4):
            y = -0.121 + i * 0.024
            l = [0.082, 0.091, 0.086, 0.069][i]
            p = V((0.354, y, 0.829 - i * 0.003))
            tube(
                [
                    p,
                    p + V((0.003, -0.002, -0.024)),
                    p + V((-0.009, -0.001, -l * 0.63)),
                    p + V((-0.026, -0.002, -l * 0.90)),
                    p + V((-0.037, -0.002, -l)),
                    p + V((-0.043, 0, -l)),
                ],
                [0.014, 0.014, 0.012, 0.012, 0.009, 0.003],
                leather,
                8,
            )
            band(p + X * 0.012 - Z * 0.012, X, 0.009, 0.008, web, 8)
        tube(
            [
                (0.349, -0.105, 0.874),
                (0.331, -0.129, 0.855),
                (0.317, -0.146, 0.831),
                (0.312, -0.147, 0.805),
                (0.313, -0.146, 0.797),
            ],
            [0.023, 0.022, 0.018, 0.014, 0.006],
            leather,
            10,
        )
    else:
        # Hardened polymer field radio. The thumb rests against the PTT.
        taper(
            wrist,
            palm,
            [(-0.13, 0.034), (0.35, 0.044), (0.82, 0.047), (1.0, 0.041), (1.18, 0.026)],
            leather,
            14,
            1.12,
        )
        radio = V((-0.229, -0.338, 1.391))
        box(radio, (0.088, 0.069, 0.194), black, 0.011)
        box(radio - Y * 0.031, (0.081, 0.023, 0.167), orange, 0.007)
        box(radio + V((0, -0.044, 0.048)), (0.069, 0.008, 0.046), charcoal, 0.003)
        box(radio + V((0, -0.05, 0.051)), (0.055, 0.004, 0.023), glass, 0.001)
        for i in range(3):
            box(
                radio + V((-0.018 + i * 0.013, -0.053, 0.05)), (0.008, 0.003, 0.009 + i * 0.003), light, 0.001
            )
        for i in range(4):
            box(radio + V((0, -0.046, 0.014 - 0.008 * i)), (0.055, 0.006, 0.005), black, 0.001)
        for i in [-1, 1]:
            band(radio + V((i * 0.022, 0, 0.104)), Z, 0.015, 0.023, charcoal, 10)
        tube(
            [radio + V((-0.023, 0, h)) for h in [0.107, 0.128, 0.15, 0.228, 0.236]],
            [0.012, 0.011, 0.006, 0.005, 0.003],
            black,
            8,
        )
        band(radio + V((-0.022, 0, 0.22)), Z, 0.0055, 0.012, orange)
        for i in range(4):
            p = radio + V((-0.047, -0.005, -0.075 + i * 0.023))
            tube(
                [
                    p,
                    p + V((-0.007, -0.027, 0.002)),
                    p + V((0.005, -0.044, 0.004)),
                    p + V((0.023, -0.049, 0.003)),
                    p + V((0.041, -0.05, 0.002)),
                    p + V((0.052, -0.05, 0)),
                ],
                [0.017, 0.015, 0.013, 0.012, 0.011, 0.004],
                leather,
                8,
            )
        tube(
            [
                wrist + V((0.011, -0.016, 0.044)),
                radio + V((0.023, 0.044, -0.021)),
                radio + V((0.047, 0.024, 0.003)),
                radio + V((0.049, 0.012, 0.023)),
            ],
            [0.024, 0.021, 0.016, 0.011],
            leather,
            10,
        )


# Composite helmet. Curved glass under a projecting brow, segmented
# ear protection and a twin-cartridge respirator.
def build_helmet():
    global joint
    joint = "Head"
    loft(
        [
            (1.553, 0, -0.042, 0.069, 0.091),
            (1.584, 0, -0.021, 0.097, 0.112),
            (1.662, 0, -0.012, 0.108, 0.111),
            (1.769, 0, -0.016, 0.111, 0.115),
            (1.823, 0, -0.008, 0.087, 0.102),
        ],
        black,
        24,
        0.86,
    )
    loft(
        [
            (1.672, 0, -0.052, 0.106, 0.091),
            (1.686, 0, -0.051, 0.119, 0.115),
            (1.755, 0, -0.049, 0.124, 0.121),
            (1.773, 0, -0.047, 0.111, 0.113),
        ],
        charcoal,
        24,
        0.72,
    )

    def glass_strip(rows, mat):
        if lod and mat not in (glass, light):
            return
        segments = (12, 5, 3)[lod]
        sections = []
        for z, w, d, peak in rows:
            ring = []
            for i in range(segments * 2 + 1):
                t = (i - segments) * rad(5.8) * (12 / segments)
                ring.append((w * sin(t), -0.041 - d * cos(t), z + peak * (1 - cos(t))))
            for i in range(segments * 2, -1, -1):
                t = (i - segments) * rad(5.8) * (12 / segments)
                ring.append(((w - 0.006) * sin(t), -0.041 - (d - 0.006) * cos(t), z + peak * (1 - cos(t))))
            sections.append(ring)
        if lod:
            # Only the front skin of the visor is visible.
            prev = None
            for row in sections:
                strip = [vertex(p) for p in row[: 2 * segments + 1]]
                if prev:
                    for j in range(2 * segments):
                        face((prev[j], prev[j + 1], strip[j + 1], strip[j]), mat)
                prev = strip
        else:
            shell(sections, mat)

    glass_strip(
        [
            (1.666, 0.116, 0.131, 0.027),
            (1.679, 0.124, 0.139, 0.022),
            (1.735, 0.13, 0.144, 0.011),
            (1.756, 0.128, 0.138, 0.007),
        ],
        glass,
    )
    if lod:
        glass_strip([(1.704, 0.132, 0.15, 0.023), (1.715, 0.132, 0.15, 0.023)], light)
    else:
        glass_strip([(1.706, 0.129, 0.145, 0.023), (1.713, 0.129, 0.145, 0.023)], light)
    glass_strip([(1.676, 0.124, 0.14, 0.021), (1.68, 0.124, 0.141, 0.021)], steel)
    glass_strip([(1.744, 0.131, 0.145, 0.012), (1.748, 0.131, 0.143, 0.012)], brass)
    loft(
        [
            (1.54, 0, -0.101, 0.044, 0.041),
            (1.562, 0, -0.113, 0.076, 0.058),
            (1.622, 0, -0.121, 0.084, 0.063),
            (1.661, 0, -0.128, 0.061, 0.061),
            (1.687, 0, -0.128, 0.019, 0.043),
        ],
        charcoal,
        12,
        0.75,
    )
    box((0, -0.184, 1.605), (0.079, 0.015, 0.083), black, 0.007, rot(-8))
    if lod:
        # One inset filter plate under the visor at a distance.
        box((0, -0.195, 1.606), (0.071, 0.01, 0.038), steel, 0, rot(-8))
    for i in range(5):
        box(
            (0, -0.192 - 0.0015 * i, 1.576 + 0.013 * i),
            (0.047 + 0.004 * i, 0.01, 0.006),
            steel,
            0.002,
            rot(-8),
        )
    box((0, -0.189, 1.651), (0.032, 0.009, 0.012), orange, 0.002)
    for s in [-1, 1]:
        p = V((s * 0.082, -0.133, 1.6))
        axis = V((s * 0.794, -0.6, -0.12)).normalized()
        if lod:
            # One orange housing with a dark inset, instead of stacked
            # cylinders, grille rings and screws.
            band(p + axis * 0.014, axis, 0.049, 0.059, orange)
            band(p + axis * 0.044, axis, 0.038, 0.019, charcoal)
            ear = V((s * 0.128, -0.004, 1.699))
            band(ear, X, 0.06, 0.052, black)
            band(ear + X * s * 0.027, X, 0.047, 0.026, orange)
            if lod == 1:
                band(ear + X * s * 0.042, X, 0.032, 0.009, charcoal)
            continue
        for off, r, d, m in [
            (0, 0.045, 0.028, black),
            (0.019, 0.05, 0.026, orange),
            (0.036, 0.046, 0.015, black),
            (0.044, 0.039, 0.01, steel),
            (0.051, 0.033, 0.009, charcoal),
        ]:
            band(p + axis * off, axis, r, d, m, 16)
        arc(p + axis * 0.056, 0.024, axis, 0, 360, 0.0025, black, 18)
        arc(p + axis * 0.056, 0.015, axis, 0, 360, 0.003, black, 12)
        band(p + axis * 0.057, axis, 0.009, 0.006, brass, 8)
        p = V((s * 0.117, -0.004, 1.699))
        for dx, r, d, m in [
            (0, 0.063, 0.039, black),
            (0.019, 0.057, 0.024, slate),
            (0.034, 0.047, 0.021, orange),
            (0.046, 0.037, 0.011, charcoal),
            (0.053, 0.022, 0.005, steel),
        ]:
            band(p + X * dx * s, X, r, d, m, 16)
        box(p + X * 0.057 * s, (0.008, 0.027, 0.01), light, 0.002)
        tube(
            [p + V((s * 0.017, -0.04, -0.015)), (s * 0.125, -0.09, 1.663), (s * 0.105, -0.118, 1.616)],
            0.014,
            web,
        )
        for t in [-1, 1]:
            tube(
                [
                    p + V((s * 0.031, t * 0.033, 0.022)),
                    (s * 0.149, t * 0.033, 1.76),
                    (s * 0.114, t * 0.033, 1.809),
                ],
                0.006,
                steel,
                8,
            )
    # Helmet skirt, curved sun shade, crown ribs and protected inspection lamp.
    loft(
        [
            (1.751, 0, -0.022, 0.131, 0.157),
            (1.762, 0, -0.024, 0.145, 0.17),
            (1.797, 0, -0.012, 0.138, 0.15),
            (1.828, 0, -0.006, 0.127, 0.144),
            (1.857, 0, -0.005, 0.098, 0.12),
            (1.877, 0, -0.006, 0.055, 0.075),
            (1.881, 0, -0.007, 0.02, 0.041),
        ],
        orange,
        24,
        0.87,
    )
    loft(
        [
            (1.75, 0, -0.044, 0.146, 0.184),
            (1.756, 0, -0.044, 0.151, 0.188),
            (1.764, 0, -0.038, 0.146, 0.183),
            (1.77, 0, -0.032, 0.135, 0.166),
        ],
        orange,
        24,
        0.87,
    )
    loft([(1.746, 0, -0.044, 0.144, 0.184), (1.751, 0, -0.044, 0.147, 0.185)], black, 24, 0.87)
    loft([(1.778, 0, -0.012, 0.146, 0.161), (1.801, 0, -0.01, 0.141, 0.152)], web, 24, 0.87)
    for s in [-1, 1]:
        tube(
            [
                (s * 0.054, -0.141, 1.8),
                (s * 0.055, -0.095, 1.857),
                (s * 0.057, -0.043, 1.877),
                (s * 0.055, 0.051, 1.87),
                (s * 0.053, 0.099, 1.849),
                (s * 0.051, 0.131, 1.803),
            ],
            0.011,
            orange,
            8,
            (1.2, 0.71),
        )
        box((s * 0.141, -0.035, 1.791), (0.011, 0.046, 0.021), ivory, 0.002)
    box((0, -0.174, 1.805), (0.111, 0.043, 0.057), charcoal, 0.009, rot(-6))
    box((0, -0.199, 1.802), (0.089, 0.019, 0.041), black, 0.007, rot(-6))
    if lod:
        box((0, -0.212, 1.803), (0.071, 0.009, 0.036), ivory)
    else:
        for t in [-1, 0, 1]:
            band((0.027 * t, -0.212, 1.802), Y, 0.012, 0.014, brass, 12)
            band((0.027 * t, -0.222, 1.802), Y, 0.009, 0.008, ivory, 12)
    # Braided air hose with ferrules from right filter to rear pack.
    points = [
        (0.112, -0.135, 1.59),
        (0.149, -0.114, 1.56),
        (0.166, -0.055, 1.551),
        (0.166, 0.026, 1.56),
        (0.16, 0.099, 1.567),
        (0.139, 0.145, 1.551),
        (0.139, 0.184, 1.479),
    ]
    if lod == 2:
        return
    tube(
        points,
        0.016,
        black,
        10,
        group=lambda k: "Head" if k < 2 else ("Chest" if k > 4 else {"Head": 0.45, "Chest": 0.55}),
    )
    if lod:
        return
    for i in range(6):
        a, b = V(points[i]), V(points[i + 1])
        joint = "Head" if i < 2 else "Chest"
        for f in np.linspace(0.1, 0.9, 5):
            band(a.lerp(b, f), b - a, 0.017, 0.006, brass if i in [0, 5] else charcoal, 8)


def build_mesh(collection, suffix=""):
    for buffer in [verts, faces, uv_faces, ids, smooth, weights]:
        buffer.clear()
    build_leg(-1, ".R")
    build_leg(1, ".L")
    build_torso()
    build_arm(-1, ".R")
    build_arm(1, ".L")
    build_helmet()
    mesh = bpy.data.meshes.new("ShiftTech" + suffix)
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    if mesh.validate():
        raise ValueError("Unexpected topology repair in technician mesh")
    if lod == 0:
        for m in materials:
            mesh.materials.append(m)
        mesh.polygons.foreach_set("material_index", np.array(ids, np.int32))
        mesh.uv_layers.new(name="UVMap").data.foreach_set("uv", np.asarray(uv_faces, np.float32).ravel())
    else:
        dye_workwear(mesh)
    mesh.polygons.foreach_set("use_smooth", np.array(smooth, bool))
    model = bpy.data.objects.new("ShiftTech_Workwear" + suffix, mesh)
    collection.objects.link(model)
    print(collection.name, len(verts), "verts", sum(len(f) - 2 for f in faces), "triangles", flush=True)
    return model


model = build_mesh(asset)
rig_data = bpy.data.armatures.new("ShiftTech_Skeleton")
rig = bpy.data.objects.new("ShiftTech", rig_data)
asset.objects.link(rig)
bpy.context.view_layer.objects.active = rig
rig.select_set(True)
bpy.ops.object.mode_set(mode="EDIT")
for name, (head, tail, parent) in bones.items():
    bone = rig_data.edit_bones.new(name)
    bone.head = head
    bone.tail = tail
    if parent:
        bone.parent = rig_data.edit_bones[parent]
bpy.ops.object.mode_set(mode="OBJECT")


def bind_skin(model, rig):
    for name in bones:
        model.vertex_groups.new(name=name)
    weight_bins = {}
    for i, link in enumerate(weights):
        for name, weight in (link if isinstance(link, dict) else {link: 1.0}).items():
            weight_bins.setdefault((name, weight), []).append(i)
    for (name, weight), indices in weight_bins.items():
        model.vertex_groups[name].add(indices, weight, "REPLACE")
    model.parent = rig
    model.modifiers.new("Deform", "ARMATURE").object = rig


bind_skin(model, rig)
scene.frame_start, scene.frame_end = 1, 145
scene.render.fps = 24


# Express small rotations about world axes in each joint's own rest frame.
def pose(name, angles, frame):
    bone = rig.pose.bones[name]
    basis = bone.bone.matrix_local.to_3x3()
    bone.rotation_mode = "QUATERNION"
    bone.rotation_quaternion = (basis.inverted() @ rot(*angles) @ basis).to_quaternion()
    bone.keyframe_insert(data_path="rotation_quaternion", frame=frame)


for frame, breath, radio, nod in [
    (1, 0.0, 0.0, 0.0),
    (21, 0.9, 0.04, 0.0),
    (41, 0.17, 0.72, 0.54),
    (55, -0.72, 1.0, 1.0),
    (69, -0.54, 0.97, 0.73),
    (79, 0.04, 1.0, 1.0),
    (99, 1.0, 0.34, 0.2),
    (116, 0.3, 0.0, 0.0),
    (131, -0.75, 0.0, 0.0),
    (145, 0.0, 0.0, 0.0),
]:
    pose("Spine", (-0.85 * breath, 0.45 * breath, -1.5 * radio), frame)
    pose("Chest", (0.83 * breath, 0.0, -2.0 * radio), frame)
    pose("Head", (2.0 + nod * 10.0, -1.0 - nod * 3.0, -6.0 - radio * 14.0 + breath * 2.0), frame)
    pose("UpperArm.R", (-5.0 * radio, -1.0 * radio, 0.9 * breath), frame)
    pose("Forearm.R", (-12.0 * radio + 0.9 * breath, -3.0 * radio, 1.6 * radio), frame)
    pose("Hand.R", (9.0 * radio, 0.0, 3.0 * radio), frame)
    pose("UpperArm.L", (0.73 * breath, -0.9 * breath, 1.4 * radio), frame)
    pose("Forearm.L", (-1.6 * breath, 0.0, 0.8 * radio), frame)
    pose("Hand.L", (-1.0 * breath, 0.0, 1.7 * breath), frame)
radio_action = rig.animation_data.action
radio_action.name = "Radio_Check"
radio_action.use_fake_user = True
# Off channel, keep the handset clear of the belt and scan the work floor.
# Keep the idle on its own muted strip for glTF action discovery.
idle = bpy.data.actions.new("Shift_Idle")
idle.use_fake_user = True
rig.animation_data.action = idle
for frame, breath, look, sway in [
    (1, 0.0, 0.0, 0.0),
    (19, 1.0, 0.09, 0.23),
    (34, 0.27, 0.75, 0.45),
    (45, -0.57, 1.0, 0.68),
    (59, -0.9, 0.86, 1.0),
    (76, 0.24, 0.63, 0.7),
    (91, 1.0, -0.27, -0.43),
    (105, 0.31, -0.57, -0.84),
    (125, -0.87, -0.21, -0.28),
    (145, 0.0, 0.0, 0.0),
]:
    pose("Spine", (-1.1 * breath, 0.9 * sway, 1.8 * sway), frame)
    pose("Chest", (0.46 * breath, -0.37 * sway, 0.8 * look), frame)
    pose("Head", (2.7 + 2.1 * look - 0.76 * breath, 1.7 * sway, 22.0 * look), frame)
    pose("UpperArm.R", (6.0 + 0.75 * breath, -0.43 * sway, 1.5 * breath), frame)
    pose("Forearm.R", (25.0 - 2.3 * breath, 3.7, -3.0 * sway), frame)
    pose("Hand.R", (-15.0 + 1.1 * breath, -3.0, -5.0), frame)
    pose("UpperArm.L", (0.67 * breath, -0.9 * sway, 0.7 * look), frame)
    pose("Forearm.L", (-2.0 - 1.78 * breath, 1.0 * sway, -0.6 * look), frame)
    pose("Hand.L", (0.67 * breath, -1.3 * look, -1.6 * sway), frame)
track = rig.animation_data.nla_tracks.new()
track.name = idle.name
track.strips.new(idle.name, 1, idle)
track.mute = True
rig.animation_data.action = radio_action


def vertex_finish(name, roughness, metallic):
    mat = bpy.data.materials.new("ST_" + name)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Metallic"].default_value = metallic
    color = mat.node_tree.nodes.new("ShaderNodeVertexColor")
    color.layer_name = "Dye"
    mat.node_tree.links.new(color.outputs["Color"], shader.inputs["Base Color"])
    return mat


cloth = vertex_finish("Crowd cloth", 0.7, 0.0)
metal = vertex_finish("Crowd hardware", 0.4, 0.55)


def dye_workwear(mesh):
    # One opaque palette at long range, an additional metallic finish in the
    # middle distance. Both keep the illuminated visor on its own surface.
    mesh.materials.append(cloth)
    mesh.materials.append(materials[light])
    if lod == 1:
        mesh.materials.append(metal)
    slots = []
    palette = []
    for f, m in zip(faces, ids):
        hard = m in (steel, brass, charcoal, glass)
        slots.append(1 if m == light else (2 if lod == 1 and hard else 0))
        palette.extend([materials[m].diffuse_color[:]] * len(f))
    mesh.polygons.foreach_set("material_index", np.array(slots, np.int32))
    color = mesh.color_attributes.new(name="Dye", type="BYTE_COLOR", domain="CORNER")
    color.data.foreach_set("color", np.asarray(palette, np.float32).ravel())


# Separate skeletons keep the collections independently selectable at
# export. Both reference the same named actions and have identical rests.
for lod in (1, 2):
    suffix = f"_LOD{lod}"
    collection = bpy.data.collections.new(f"LOD{lod}")
    scene.collection.children.link(collection)
    crowd_rig = rig.copy()
    crowd_rig.data = rig.data.copy()
    crowd_rig.name = rig.name + suffix
    collection.objects.link(crowd_rig)
    crowd_model = build_mesh(collection, suffix)
    bind_skin(crowd_model, crowd_rig)
    collection.hide_render = True
    collection.hide_viewport = True
scene.frame_set(1)
bpy.context.view_layer.update()
bpy.ops.object.select_all(action="DESELECT")
os.makedirs(os.path.dirname(os.path.abspath(args.output)), exist_ok=True)
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(args.output), compress=True)


# Create temporary preview elements only AFTER the production .blend is saved.
if args.preview:
    scene.render.engine = "CYCLES"
    scene.cycles.use_denoising = False
    scene.cycles.samples = 5
    scene.cycles.max_bounces = 3
    scene.render.resolution_x = 520
    scene.render.resolution_y = 840
    scene.render.resolution_percentage = 100
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"
    scene.world = bpy.data.worlds.new("Studio")
    scene.world.color = (0.16, 0.19, 0.22)

    def aim(o, point):
        o.rotation_euler = (V(point) - o.location).to_track_quat("-Z", "Y").to_euler()

    def area(p, power, size, color):
        bpy.ops.object.light_add(type="AREA", location=p)
        lamp = bpy.context.object
        lamp.data.energy = power
        lamp.data.shape = "DISK"
        lamp.data.size = size
        lamp.data.color = color
        aim(lamp, (0, 0, 1.0))

    area((-2.1, -3.4, 3.8), 490, 2.3, (1, 0.78, 0.65))
    area((3.0, -2.0, 2.2), 235, 2.6, (0.58, 0.82, 1))
    area((1.0, 1.8, 2.7), 540, 1.8, (0.55, 0.81, 1))
    bpy.ops.mesh.primitive_plane_add(size=80)
    bpy.context.object.data.materials.append(materials[black])
    bpy.ops.object.camera_add(location=(1.66, -5.0, 1.89))
    cam = bpy.context.object
    cam.data.lens = 89
    aim(cam, (0, 0, 0.955))
    scene.camera = cam
    scene.render.filepath = args.preview
    bpy.ops.render.render(write_still=True)
