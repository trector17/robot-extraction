"""Shipping containers, 6.1 m and 12.2 m, for scripts/deploy/shipping_containers.gd.

    build_containers.py 20|40 OUT_DIR            bake and export
    build_containers.py 20|40 --draft pic.png    quick look at the shape

Origin at the centre, doors at +X, outer size exactly L x 2.44 x 2.6 m.

Unlike the other props these don't bake a finished colour. The game paints
each box itself, so ten liveries and every wear level share one bake:

    container_NN_base.webp    rust or bare colour; alpha 1 where paint can go
    container_NN_fields.webp  red how readily rust breaks out here, green how
                              readily paint chips, blue where dirt settles
    container_NN_orm.webp     occlusion, roughness, metal of the bare parts
    container_NN_normal.png
UV 1 is that bake. UV 2 is the lettering sheet (paint_containers.py): one
panel each for the long side, the doors and the closed end, laid so the
words read left to right from outside on every face.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import prop_kit as k  # noqa: E402  (loads bpy)
import bmesh  # noqa: E402
import bpy  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Vector  # noqa: E402

SIZE = sys.argv[1]
L = {"20": 6.1, "40": 12.2}[SIZE]
W, H = 2.44, 2.6
HX, HY, HZ = L / 2, W / 2, H / 2
STEM = "container_" + SIZE
PX = 2048

# Lettering sheet: pixel rectangles (x, y, w, h), top row first. Shared with
# paint_containers.py.
SHEET = (2048, 1024)
DECAL = {"40": (0, 0, 2048, 436), "20": (0, 438, 1024, 436), "door": (1026, 438, 549, 585), "front": (1577, 438, 460, 490)}
BLANK = (2044.0, 1020.0)

k.reset(4)


# --------------------------------------------------------------- materials
def finish(n, base, fields, rough, metal, paintable, height, bump=0.0016):
    n.finish(base, rough, metal, paintable, height, bump, 0.007)
    c = n.add("CombineColor", {0: fields[0], 1: fields[1], 2: fields[2]})
    c.name = "fields"
    return n.mat


def paint_steel(name):
    n = k.Nodes(name)
    z = n.add("SeparateXYZ", {0: n.coord}).outputs[2]
    up = n.add("SeparateXYZ", {0: n.geo.outputs["Normal"]}).outputs[2]
    cav, edge, wide = n.cavity(0.09), n.edges(), n.edges(0.05, 0.01, 0.12)
    streak = n.ramp(n.noise(5, 4, 0.5, stretch=(1, 1, 0.05), offset=9), 0.5, 0.68)
    foot = n.ramp(z, -0.75, -1.25)     # water sits on the bottom rail
    head = n.ramp(z, 0.75, 1.25)       # and runs down from the top one
    creep = n.math("MULTIPLY_ADD", wide, 0.24, n.math("MULTIPLY", cav, 0.36))
    creep = n.math("ADD", creep, n.math("MULTIPLY", foot, 0.13))
    creep = n.math("ADD", creep, n.math("MULTIPLY", streak, n.mixf(head, 0.05, 0.17)))
    patchy = n.math("MULTIPLY_ADD", n.ramp(n.noise(2.3, 8, 0.66, offset=5), 0.4, 0.66), 0.32,
                    n.math("MULTIPLY", n.ramp(n.noise(15, 7, 0.7, offset=6), 0.36, 0.64), 0.30))
    rust = n.math("MULTIPLY", n.math("ADD", creep, patchy), 1 / 1.5)
    ragged = n.math("MULTIPLY_ADD", n.ramp(n.noise(55, 5, 0.65), 0.35, 0.65), 0.4,
                    n.math("MULTIPLY", n.ramp(n.noise(7, 6, 0.6, offset=8), 0.38, 0.64), 0.35))
    chip = n.math("MULTIPLY", n.math("MULTIPLY_ADD", edge, 0.6, ragged), 1 / 1.35)
    grime = n.math("ADD", n.math("MULTIPLY", cav, 0.5), n.math("MULTIPLY", n.ramp(up, 0.4, 1.0), 0.32))
    grime = n.math("ADD", grime, n.math("MULTIPLY", n.ramp(n.noise(6, 4, 0.5, stretch=(1, 1, 0.06), offset=2), 0.42, 0.7), 0.34))
    grime = n.math("ADD", grime, n.math("MULTIPLY", foot, 0.25))
    grime = n.math("MULTIPLY", grime, n.ramp(n.noise(4, 7, 0.6, offset=2), 0.2, 0.7))
    h = n.math("ADD", n.math("MULTIPLY", n.noise(1.6, 2, 0.4, offset=1), 5.0), n.math("MULTIPLY", n.noise(70, 4, 0.6), 0.25))
    return finish(n, k._rust_color(n), (rust, chip, grime), 0.93, 0.05, 1.0, h, 0.0022)


def fixed(name, color, rough, metal, rust=0.0):
    """Parts nobody paints: galvanised gear, seals, plates, dark hollows."""
    n = k.Nodes(name)
    base = n.mix(n.ramp(n.noise(6, 6), 0.35, 0.7), tuple(c * 0.7 for c in color), color)
    base = n.mix(n.math("MULTIPLY", n.edges(0.008), 0.5), base, tuple(min(1, c * 1.4 + 0.03) for c in color))
    grime = n.math("MULTIPLY", n.cavity(0.09), 0.7)
    if rust:
        r = n.ramp(n.math("MULTIPLY_ADD", n.cavity(0.09), 0.5, n.math("MULTIPLY", n.ramp(n.noise(9, 8, 0.7, offset=5), 0.36, 0.66), 0.6)), 1 - rust, 1.08 - rust)
        base = n.mix(r, base, k._rust_color(n))
        metal = n.mixf(r, metal, 0.05)
        rough = n.mixf(r, rough, 0.93)
    return finish(n, base, (0.0, 0.0, grime), rough, metal, 0.0, n.noise(90, 3))


PAINT = paint_steel("paint")
GALV = fixed("galv", (0.36, 0.36, 0.35), 0.5, 0.75, 0.5)
SEAL = fixed("seal", (0.018, 0.018, 0.02), 0.8, 0.0)
PLATE = fixed("plate", (0.50, 0.49, 0.44), 0.45, 0.6)
DARK = fixed("dark", (0.022, 0.017, 0.014), 0.95, 0.0)

# Every part joins a list with the last detail level that still shows it.
body = []      # planar charts by facing
details = []   # small parts, packed on their own


def add(ob, group, level):
    k.bake_transform(ob)
    a = ob.data.attributes.new("last_level", "INT", "FACE")
    a.data.foreach_set("value", [level] * len(ob.data.polygons))
    group.append(ob)
    return ob


def panel(a0, a1, b0, b1, pitch, depth, at, crest=0.27, slope=0.23):
    """Trapezoid sheet: ribs run along b, `at(a, b, inset)` places a point."""
    count = max(2, round((a1 - a0) / pitch))
    step = (a1 - a0) / count
    prof = []
    for i in range(count):
        s = a0 + i * step
        prof += [(s, 0.0 if i else depth), (s + step * crest * 0.5, 0.0 if i else depth)]
        prof += [(s + step * (crest * 0.5 + slope), depth), (s + step * (1 - crest * 0.5 - slope), depth), (s + step * (1 - crest * 0.5), 0.0 if i < count - 1 else depth)]
    prof.append((a1, depth))
    clean = [prof[0]]
    for i in range(1, len(prof)):   # drop points in the middle of a flat
        same = i + 1 < len(prof) and abs(prof[i][1] - clean[-1][1]) < 1e-6 and abs(prof[i + 1][1] - prof[i][1]) < 1e-6
        if not same:
            clean.append(prof[i])
    return k.grid([[at(a, b, d) for a, d in clean] for b in (b0, b1)], PAINT, "panel", smooth=20)


# -------------------------------------------------------------- structure
CX, CY, CZ = 0.178, 0.162, 0.118      # corner casting
POST = 0.15
RAIL_LO, RAIL_HI = 0.16, 0.075
in0, in1 = -HZ + RAIL_LO, HZ - RAIL_HI
for s in (-1, 1):
    # Long side: ribs face out, flush 6 mm inside the posts.
    add(panel(-HX + POST, HX - POST, in0, in1, 0.278, 0.036,
              lambda a, b, d, s=s: (a, s * (HY - 0.008 - d), b)), body, 1)
    add(k.box((L - 2 * CX, 0.06, RAIL_HI), (0, s * (HY - 0.034), HZ - RAIL_HI / 2 - 0.004), PAINT, 0.006, 1), body, 1)
    add(k.box((L - 2 * CX, 0.05, 0.03), (0, s * (HY - 0.029), -HZ + 0.019), PAINT, 0.005, 1), body, 1)
    rail_y = s * (HY - 0.036)
    if SIZE == "20":
        pocket, half = 1.03, 0.18
        spans = [(-HX + CX, -pocket - half), (-pocket + half, pocket - half), (pocket + half, HX - CX)]
        for sx in (-1, 1):
            add(k.box((half * 2 + 0.01, 0.02, 0.10), (sx * pocket, s * (HY - 0.09), -HZ + 0.085), DARK, 0), details, 1)
            for e in (-1, 1):
                add(k.box((0.02, 0.10, 0.11), (sx * pocket + e * half, s * (HY - 0.062), -HZ + 0.085), PAINT, 0.004, 1), details, 0)
    else:
        spans = [(-HX + CX, HX - CX)]
    for a, b in spans:
        add(k.box((b - a, 0.046, RAIL_LO - 0.02), ((a + b) / 2, rail_y, -HZ + 0.02 + (RAIL_LO - 0.02) / 2 + 0.004), PAINT, 0.006, 1), body, 1)
    if SIZE == "20":
        add(k.box((L - 2 * CX, 0.05, 0.025), (0, rail_y, -HZ + RAIL_LO - 0.012), PAINT, 0.004, 1), body, 1)
    for e in (-1, 1):
        add(k.box((POST, 0.13, H - 2 * CZ), (e * (HX - POST / 2 - 0.006), s * (HY - 0.071), 0), PAINT, 0.012, 1), body, 1)

# Roof: shallow cross ribs, sunk a little under the castings.
add(panel(-HX + 0.12, HX - 0.12, -HY + 0.05, HY - 0.05, 0.30, 0.022,
          lambda a, b, d: (a, b, HZ - 0.012 - d), 0.42, 0.10), body, 1)
floor = k.box((L - 0.1, W - 0.1, 0.02), (0, 0, -HZ + 0.075), DARK, 0)
add(floor, details, 1)
for i in range(int(L / 0.9)):
    add(k.box((0.05, W - 0.12, 0.05), ((i - (int(L / 0.9) - 1) / 2) * 0.9, 0, -HZ + 0.045), DARK, 0), details, 0)

# End frames: header and sill.
for e in (-1, 1):
    add(k.box((0.09, W - 2 * CY, 0.10), (e * (HX - 0.055), 0, HZ - 0.056), PAINT, 0.008, 1), body, 1)
    add(k.box((0.09, W - 2 * CY, 0.14), (e * (HX - 0.055), 0, -HZ + 0.076), PAINT, 0.008, 1), body, 1)

# Closed end.
add(panel(-HY + 0.12, HY - 0.12, -HZ + 0.14, HZ - 0.10, 0.25, 0.045,
          lambda a, b, d: (-HX + 0.02 + d, a, b)), body, 1)


def casting(sx, sy, sz):
    """Corner casting with the three slots a twist-lock or hook goes in."""
    c = Vector((sx * (HX - CX / 2), sy * (HY - CY / 2), sz * (HZ - CZ / 2)))
    half = (CX / 2, CY / 2, CZ / 2)
    bm = bmesh.new()
    for axis, sign in ((0, sx), (1, sy), (2, sz)):
        u, v = [i for i in range(3) if i != axis]
        hu, hv = half[u], half[v]
        ru, rv = (hu * 0.58, hv * 0.52) if axis != 2 else (hu * 0.62, hv * 0.40)
        def at(p, q, d):
            co = [0, 0, 0]
            co[u], co[v], co[axis] = p, q, sign * (half[axis] - d)
            return bm.verts.new(c + Vector(co))
        n = 12
        ang = [math.tau * (i + 0.5) / n for i in range(n)]
        def rim(t):
            x, y = math.cos(t), math.sin(t)
            m = max(abs(x), abs(y))
            return hu * x / m, hv * y / m
        outer = [at(*rim(t), 0.0) for t in ang]
        hole = [at(ru * math.copysign(abs(math.cos(t)) ** 0.6, math.cos(t)), rv * math.copysign(abs(math.sin(t)) ** 0.6, math.sin(t)), 0.0) for t in ang]
        deep = [at(h.co[u] - c[u], h.co[v] - c[v], 0.035) for h in hole]
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((outer[i], outer[j], hole[j], hole[i])).material_index = 0
            bm.faces.new((hole[i], hole[j], deep[j], deep[i])).material_index = 0
        bm.faces.new(deep).material_index = 1
        # rim() cuts the square's corners; fill them back in.
        for cu, cv in ((1, 1), (-1, 1), (-1, -1), (1, -1)):
            near = [o for o in outer if (o.co[u] - c[u]) * cu > hu * 0.3 and (o.co[v] - c[v]) * cv > hv * 0.3]
            on_u = max((o for o in near if abs(abs(o.co[u] - c[u]) - hu) < 1e-6), key=lambda o: abs(o.co[v] - c[v]), default=None)
            on_v = max((o for o in near if abs(abs(o.co[v] - c[v]) - hv) < 1e-6), key=lambda o: abs(o.co[u] - c[u]), default=None)
            if on_u and on_v and on_u != on_v:
                bm.faces.new((on_u, at(cu * hu, cv * hv, 0.0), on_v))
    # The three faces that meet the rails.
    for axis, sign in ((0, -sx), (1, -sy), (2, -sz)):
        u, v = [i for i in range(3) if i != axis]
        q = []
        for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            co = [0, 0, 0]
            co[u], co[v], co[axis] = a * half[u], b * half[v], sign * half[axis]
            q.append(bm.verts.new(c + Vector(co)))
        bm.faces.new(q)
    for f in bm.faces:   # outward, per face: the slots are hollows
        f.normal_update()
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new("casting")
    bm.to_mesh(me)
    bm.free()
    me.materials.append(PAINT)
    me.materials.append(DARK)
    ob = bpy.data.objects.new("casting", me)
    bpy.context.collection.objects.link(ob)
    return k.shade(ob, 20)


for sx in (-1, 1):
    for sy in (-1, 1):
        for sz in (-1, 1):
            add(casting(sx, sy, sz), details, 1)

# ------------------------------------------------------------------ doors
DX = HX - 0.055                    # face of the door sheet
D0, D1 = -HZ + 0.15, HZ - 0.112
for s in (-1, 1):
    y0, y1 = 0.012, HY - 0.135     # leaf from the middle seam to the post
    prof = [(D0, 0.0)]
    for i in range(3):             # three wide pressed bays
        a = D0 + 0.10 + i * (D1 - D0 - 0.10) / 3
        b = a + (D1 - D0 - 0.10) / 3 - 0.10
        prof += [(a, 0.0), (a + 0.03, 0.026), (b - 0.03, 0.026), (b, 0.0)]
    prof.append((D1, 0.0))
    add(k.grid([[(DX - d, s * y, z) for y in (y0 + 0.055, y1 - 0.055)] for z, d in prof], PAINT, "leaf", smooth=20), body, 1)
    for y in (y0 + 0.03, y1 - 0.03):
        add(k.box((0.045, 0.06, D1 - D0), (DX - 0.012, s * y, (D0 + D1) / 2), PAINT, 0.006, 1), body, 1)
    add(k.box((0.02, 0.022, D1 - D0), (DX - 0.004, s * (y1 + 0.006), (D0 + D1) / 2), SEAL, 0), details, 1)
    for z in (D0 - 0.008, D1 + 0.006):
        add(k.box((0.02, y1 - y0, 0.02), (DX - 0.004, s * (y0 + y1) / 2, z), SEAL, 0), details, 0)
    for z in (-0.92, -0.32, 0.32, 0.92):   # hinges
        add(k.box((0.026, 0.13, 0.085), (DX + 0.016, s * (y1 - 0.03), z), PAINT, 0.004, 1), details, 0)
        add(k.cyl(0.017, 0.13, (DX + 0.028, s * (y1 + 0.028), z), GALV, 8), details, 0)
    for y in (0.22, 0.80):                 # lock rods
        rx = DX + 0.034
        add(k.cyl(0.0175, D1 - D0 + 0.10, (rx, s * y, (D0 + D1) / 2 - 0.005), GALV, 8), details, 1)
        for z in (D0 + 0.03, -0.62, 0.0, 0.62, D1 - 0.04):   # guides
            add(k.box((0.034, 0.10, 0.055), (DX + 0.016, s * y, z), PAINT, 0.004, 1), details, 0)
        for z, e in ((D0 - 0.045, -1), (D1 + 0.040, 1)):     # cams in keepers
            add(k.box((0.042, 0.085, 0.036), (rx - 0.004, s * y, z), GALV, 0.004, 1), details, 0)
            for f in (-1, 1):
                add(k.box((0.040, 0.022, 0.075), (rx - 0.010, s * y + f * 0.055, z + e * 0.004), PAINT, 0.003, 1), details, 0)
        # Handle folds flat toward the hinge side, into its catch.
        hz = -0.30 if y < 0.5 else -0.42
        hand = 1 if y < 0.5 else -1
        end = y + hand * 0.43
        add(k.box((0.012, 0.44, 0.040), (rx + 0.004, s * (y + end) / 2, hz), GALV, 0.004, 1), details, 0)
        add(k.cyl(0.027, 0.10, (rx, s * y, hz), GALV, 10), details, 0)
        add(k.box((0.030, 0.07, 0.11), (DX + 0.012, s * (end - hand * 0.07), hz), PAINT, 0.004, 1), details, 0)
        add(k.box((0.016, 0.045, 0.028), (rx + 0.004, s * (end - hand * 0.07), hz + 0.045), GALV, 0.003, 1), details, 0)
add(k.box((0.018, 0.030, D1 - D0), (DX + 0.004, 0, (D0 + D1) / 2), SEAL, 0), details, 1)
add(k.box((0.006, 0.20, 0.145), (DX + 0.014, -0.50, -0.80), PLATE, 0.001, 1), details, 0)   # safety plate
for z in (-0.755, -0.785, -0.815):
    add(k.box((0.007, 0.15, 0.010), (DX + 0.0148, -0.50, z), DARK, 0), details, 0)
for y in (-0.62, -0.38):
    for z in (-0.74, -0.86):
        add(k.cyl(0.006, 0.006, (DX + 0.018, y + (0.012 if y < -0.5 else -0.012), z), GALV, 6, rot=(0, math.pi / 2, 0)), details, 0)


# --------------------------------------------------------------------- UVs
def charts():
    """UV 1 charts for the big faces: name -> (x, y, scale px/m), y down."""
    if SIZE == "40":
        s = 2040 / L
        row = H * s + 6
        big = 1.42 * s
        top = 3 * row + 4
        return {"L": (4, 2, s), "R": (4, 2 + row, s), "T": (4, 2 + 2 * row, s), "D": (4, top, big),
                "F": (4 + W * big + 8, top, big)}, (int(4 + 2 * (W * big + 8)), int(top), 2044, 2044)
    s = 248.0
    row = H * s + 8
    x = L * s + 12
    e = (2042 - x) / W
    return {"L": (4, 4, s), "R": (4, 4 + row, s), "T": (4, 4 + 2 * row, s), "D": (x, 4, e),
            "F": (x, 4 + H * e + 8, e)}, (int(x), int(4 + 2 * (H * e + 8)), 2044, 2044)


CHART, FREE = charts()


def facing(n):
    ax = max(range(3), key=lambda i: abs(n[i]))
    return {(0, 1): "D", (0, 0): "F", (1, 0): "L", (1, 1): "R", (2, 1): "T"}.get((ax, int(n[ax] > 0)))


def flat(name, p):
    """Metres right and down from the top left corner, seen from outside."""
    return {"L": (p.x + HX, HZ - p.z), "R": (HX - p.x, HZ - p.z), "T": (p.x + HX, HY - p.y),
            "D": (p.y + HY, HZ - p.z), "F": (HY - p.y, HZ - p.z)}[name]


def lay_body(ob, lettered):
    """Planar UV 1 and UV 2. Returns faces that no chart sees square on."""
    me = ob.data
    uv = me.uv_layers.new(name="UVMap")
    ink = me.uv_layers.new(name="Lettering")
    skip = []
    for f in me.polygons:
        name = facing(f.normal)
        if name is None or max(abs(c) for c in f.normal) < 0.55:
            name = name or "T"
        side_on = {"L": abs(f.normal.y), "R": abs(f.normal.y), "T": abs(f.normal.z), "D": abs(f.normal.x), "F": abs(f.normal.x)}[name]
        if facing(f.normal) is None or side_on < 0.4:
            skip.append(f.index)
        for li in f.loop_indices:
            p = me.vertices[me.loops[li].vertex_index].co
            a, b = flat(name, p)
            x, y, s = CHART[name]
            uv.data[li].uv = ((x + a * s) / PX, 1 - (y + b * s) / PX)
            if lettered and name in "LRDF":
                r = DECAL[SIZE] if name in "LR" else DECAL["door" if name == "D" else "front"]
                wide = L if name in "LR" else W
                q = (r[0] + a / wide * r[2], r[1] + b / H * r[3])
            else:
                q = BLANK
            ink.data[li].uv = (q[0] / SHEET[0], 1 - q[1] / SHEET[1])
    return skip


def split_edge_on(ob, faces, group):
    """Rail tops and post insides would smear in a flat chart."""
    if not faces:
        return
    part = k.copy(ob, name="edge_on")
    chosen = set(faces)
    for o, drop_chosen in ((ob, True), (part, False)):
        bm = bmesh.new()
        bm.from_mesh(o.data)
        bm.faces.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if (f.index in chosen) == drop_chosen], context="FACES")
        bm.to_mesh(o.data)
        bm.free()
    while part.data.uv_layers:
        part.data.uv_layers.remove(part.data.uv_layers[0])
    group.append(part)


def build():
    for ob in list(body):
        split_edge_on(ob, lay_body(ob, ob.name.startswith(("panel", "leaf"))), details)
    small = k.join(details, "details")
    # Big hidden faces don't deserve texture: shrink the floor's share.
    k.unwrap(small, 0.006, 66)
    me = small.data
    uv = me.uv_layers[0]
    big = [f for f in me.polygons if f.area > 1.5]
    for f in big:
        for li in f.loop_indices:
            uv.data[li].uv = (0.0, 0.0)
    bpy.ops.object.select_all(action="DESELECT")
    small.select_set(True)
    bpy.context.view_layer.objects.active = small
    for f in me.polygons:
        f.select = f.area <= 1.5
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_mode(type="FACE")
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.average_islands_scale()
    bpy.ops.uv.pack_islands(margin=0.004, rotate=True)
    bpy.ops.object.mode_set(mode="OBJECT")
    uv = me.uv_layers[0]
    x0, y0, x1, y1 = FREE
    co = np.array([d.uv[:] for d in uv.data])
    keep = np.ones(len(co), bool)
    for f in me.polygons:
        if f.area > 1.5:
            keep[list(f.loop_indices)] = False
    lo, hi = co[keep].min(0), co[keep].max(0)
    span = min((x1 - x0) / (hi[0] - lo[0]), (y1 - y0 - 16) / (hi[1] - lo[1]))
    co = (co - lo) * span + (x0, 0)
    co[:, 1] = PX - (y0 + 16) - co[:, 1]
    print("DETAIL px/m scale", round(span))
    for f in me.polygons:
        if f.area > 1.5:
            for i, li in enumerate(f.loop_indices):
                co[li] = (x0 + 4 + 8 * (i in (1, 2)), PX - y0 - 2 - 8 * (i in (2, 3)))
    # The flip above mirrors the islands, so turn them back.
    ys = co[keep][:, 1]
    co[keep, 1] = ys.min() + ys.max() - ys
    for d, c in zip(uv.data, co / PX):
        d.uv = c
    ink = me.uv_layers.new(name="Lettering")
    ink.data.foreach_set("uv", [BLANK[0] / SHEET[0], 1 - BLANK[1] / SHEET[1]] * len(ink.data))
    return k.join(body + [small], STEM)


def level_of(ob, level):
    n = k.copy(ob, name="%s_l%d" % (STEM, level))
    last = [a.value for a in n.data.attributes["last_level"].data]
    bm = bmesh.new()
    bm.from_mesh(n.data)
    bm.faces.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if last[f.index] < level], context="FACES")
    bm.to_mesh(n.data)
    bm.free()
    return n


def far_box():
    """Last level: a box that keeps the side ribs, which catch the sun."""
    parts = []
    for s in (-1, 1):
        y = lambda a, b, d, s=s: (a, s * (HY - 0.01 - d), b)
        parts.append(panel(-HX, HX, -HZ, HZ, 0.278, 0.036, y))
    parts.append(k.grid([[(x, y, HZ - 0.02) for x in (-HX, HX)] for y in (-HY + 0.01, HY - 0.01)], PAINT, "panel"))
    for x, e in ((HX - 0.05, 1), (-HX + 0.03, -1)):
        parts.append(k.grid([[(x, y, z) for y in (-HY + 0.01, HY - 0.01)] for z in (-HZ, HZ)], PAINT, "panel"))
    for p in parts:
        # A lone sheet has no inside; point every face outward.
        me = p.data
        flip = [f for f in me.polygons if f.normal.dot(f.center) < 0]
        if len(flip) > len(me.polygons) / 2:
            me.flip_normals()
        me.update()
        lay_body(p, True)
    return k.join(parts, STEM + "_l2")


# Thin sheets: recalculated normals can point into the box.
for ob in body:
    if ob.name.startswith(("panel", "leaf")):
        f = max(ob.data.polygons, key=lambda q: q.area)
        if f.normal.dot(f.center) < 0:
            ob.data.flip_normals()
            ob.data.update()

ob = build()
near = [level_of(ob, 0), level_of(ob, 1), far_box()]
print("LODS", STEM, [k.triangles(n) for n in near])

if sys.argv[2] == "--draft":
    for n in near[1:]:
        n.hide_render = True
    eye = (HX + 3.0, -4.2, 0.9) if len(sys.argv) < 5 else eval(sys.argv[4])
    look = (HX - 1.6, 0, -0.1) if len(sys.argv) < 6 else eval(sys.argv[5])
    show = near[int(os.environ.get("LEVEL", 0))]
    show.hide_render = False
    show.location.z = HZ
    k.preview([show], sys.argv[3], Vector(eye) + Vector((0, 0, HZ)), Vector(look) + Vector((0, 0, HZ)), samples=6)
    sys.exit()

# -------------------------------------------------------------------- bake
from PIL import Image  # noqa: E402
OUT = sys.argv[2]
os.makedirs(OUT, exist_ok=True)
for n, suffix in zip(near, ("", "_lod1", "_lod2")):
    n.data.attributes.remove(n.data.attributes["last_level"]) if "last_level" in n.data.attributes else None
    k.export_glb(n, os.path.join(OUT, STEM + suffix + ".glb"))
if len(sys.argv) > 3 and sys.argv[3] == "--mesh-only":
    sys.exit()

import time  # noqa: E402
scene = bpy.context.scene
for n in near:
    n.hide_render = True
ob.hide_render = False
bpy.ops.object.select_all(action="DESELECT")
ob.select_set(True)
bpy.context.view_layer.objects.active = ob
ob.data.uv_layers.active = ob.data.uv_layers["UVMap"]
MATS = [PAINT, GALV, SEAL, PLATE, DARK]


def emit(pick):
    for m in MATS:
        t = m.node_tree
        out = next(x for x in t.nodes if x.type == "OUTPUT_MATERIAL")
        if pick == "NORMAL":
            t.links.new(t.nodes["surface"].outputs[0], out.inputs[0])
            continue
        em = t.nodes.new("ShaderNodeEmission")
        if pick == "ao":
            src = t.nodes.new("ShaderNodeAmbientOcclusion")
            src.samples, src.inputs["Distance"].default_value = 24, 0.35
            t.links.new(src.outputs["AO"], em.inputs[0])
        elif pick == "base":
            s = t.nodes["surface"].inputs[0]
            t.links.new(s.links[0].from_socket, em.inputs[0])
        else:
            t.links.new(t.nodes[pick].outputs[0], em.inputs[0])
        t.links.new(em.outputs[0], out.inputs[0])


def run(pick, spp, px=PX):
    start = time.time()
    img = k._image(pick, px, pick == "base")
    emit(pick)
    for m in MATS:
        node = m.node_tree.nodes.new("ShaderNodeTexImage")
        node.image, node.name = img, "bake_target"
        m.node_tree.nodes.active = node
    scene.cycles.samples = spp
    bpy.ops.object.bake(type="NORMAL" if pick == "NORMAL" else "EMIT", margin=6, use_clear=True)
    for m in MATS:
        m.node_tree.nodes.remove(m.node_tree.nodes["bake_target"])
    a = k._pixels(img)
    print("BAKED", STEM, pick, round(time.time() - start, 1), "s", flush=True)
    return a


def save(a, name, **kw):
    a = (np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8)
    Image.fromarray(a, "RGBA" if a.shape[2] == 4 else "RGB").save(os.path.join(OUT, STEM + name), **kw)


packed = run("packed", 1)                      # roughness, metal, paintable
save(np.dstack([run("base", 2)[..., :3], packed[..., 2:3]]), "_base.webp", quality=88, method=4, exact=True)
save(run("fields", 3)[..., :3], "_fields.webp", quality=90, method=4)
ao = run("ao", 2, PX // 2)
ao = np.asarray(Image.fromarray((np.clip(ao[..., 0], 0, 1) * 255).astype(np.uint8)).resize((PX, PX), Image.BILINEAR), dtype=np.float32) / 255
save(np.dstack([ao[..., None], packed[..., :2]]), "_orm.webp", quality=90, method=4)
save(run("NORMAL", 2)[..., :3], "_normal.png")
