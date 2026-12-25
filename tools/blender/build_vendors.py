"""The hub's shopkeepers, one function each, dressed on the pilot body.

    python3 tools/blender/build_vendors.py gearhead art/hub/vendors
    python3 tools/blender/build_vendors.py --draft gearhead picture.png [head]

Needs `pip install bpy` (Python 3.13). See docs/hub-vendors.md.
"""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import prop_kit as k
import vendor_kit as v
import bpy
from mathutils import Matrix, Vector, noise

UP, DOWN = (0, 0, 1), (0, 0, -1)


# ------------------------------------------------------------- shared cuts
def shirt(b, mat, sleeve=0.945, hem=0.94, neck=1.478, loose=0.010, arm_loose=0.010, fold=0.006, seed=1, thick=0.004, name="shirt", sub=1, tuck=True, keep=lambda c, a: True):
    def off(c, a):
        if a > 0.5:
            return arm_loose * (0.7 + 0.5 * math.exp(-((c.z - 1.22) / 0.1) ** 2))
        low = min(1, max(0, (c.z - 0.99) / 0.05)) if tuck else 1.0
        return loose * (1.0 if c.z < 1.36 else 0.75) * (0.4 + 0.6 * low)
    return v.grow(b, keep, off, fold, mat, thick, seed,
                  [((0, 0, hem), DOWN, False), ((0, 0, sleeve), DOWN, True), ((0, 0.0, neck), (0, -0.30, 0.95), False)], sub, name)


def rolled(b, on, mat, z, height=0.052, off=0.013, seed=1):
    """Sleeve rolled up: two soft turns of cloth."""
    return v.arm_band(b, v.tree_of([on, b.suit]), z, height, off, mat, v.ROLL, 0.0035, seed)


def cuffs(b, on, mat, z, height=0.044, off=0.006, wave=0.0012, name="cuff"):
    return v.arm_band(b, v.tree_of([on, b.suit]), z, height, off, mat, v.CUFF, wave, 2, name=name)


def trousers(b, mat, loose=0.014, fold=0.007, top=1.025, hem=0.115, seed=4, taper=0.0):
    def off(c, a):
        knee = math.exp(-((c.z - 0.49) / 0.08) ** 2)
        low = max(0, (0.40 - c.z) / 0.3)
        return loose + 0.004 * knee + (0.014 - taper) * low
    ob = v.grow(b, lambda c, a: a < 0.5, off, fold, mat, 0.004, seed,
                [((0, 0, top), UP, False), ((0, 0, hem), DOWN, False)], 1, "trousers")
    return ob


def boots(b, leather, sole, lace, width):
    dye = {"Pilot_Saddle leather": leather, "Pilot_Waxed cotton": lace, "Pilot_Reflective tape": lace, "Pilot_Webbing": sole}
    return v.piece(b, "stage1/boots_laced.glb", width, dye)


def collar(b, z, height, off, flare, mat, gap=0.32, droop=0.0, thick=0.004, points=0.016, front_drop=0.018):
    """A turned-down shirt collar: stand, then the fall with two points."""
    tree = b.tree
    def ring(t, zz, o):
        c = Vector((0, 0.012, zz))
        d = Vector((math.sin(t), -math.cos(t), 0))
        h = tree.ray_cast(c + d * 0.3, -d)[0]
        r = min((h - c).length if h else 0.07, 0.092)
        return c + d * (r + o)
    n = 40
    prof = [(0.0, 0.0), (0.55, 0.15), (1.0, 0.35), (0.96, 0.75), (0.5, 1.05), (0.05 - droop, 1.4)]
    rows = []
    for h, o in prof:
        row = []
        for i in range(n + 1):
            t = gap + (math.tau - 2 * gap) * i / n
            f = min(i, n - i) / n
            tip = max(0, 1 - f / 0.10) if o > 1 else 0
            zz = z + h * height - front_drop * (0.5 + 0.5 * math.cos(t)) - tip * points
            row.append(ring(t, zz, off + o * flare))
        rows.append(row)
    ob = k.grid(rows, mat, "collar", smooth=50)
    k.modifier(ob, "SUBSURF", levels=1)
    k.modifier(ob, "SOLIDIFY", thickness=thick, offset=0)
    return ob


def placket(sh, z0, z1, off, mat, btn, count, width=0.032, side=0.0):
    t = lambda z: sh.x_to_t(side, z) if side else 0.0
    out = [sh.sheet(lambda q: (t(z0) - width / 0.26, t(z0) + width / 0.26), z0, z1, off, mat, 4, 24, 0.0025, name="placket")]
    for i in range(count):
        z = z0 + (z1 - z0) * (i + 0.5) / count
        out.append(v.button(sh.frame(t(z), z, off + 0.0025), 0.0055, btn))
    return out


def worn(b, *obs):
    """Weights for things that lie on the torso."""
    for o in obs:
        v.fit_weights(o, b, True)
        b.parts.append(o)
    return obs


def held(b, bone, *obs):
    for o in obs:
        v.rigid(o, bone, b)
        b.parts.append(o)


def crop_hair(b, line, mat, seed, count, length, width, lift, thick=0.006, part=None, droop=0.0, gap=0.010):
    """Short hair: a cap on the scalp with clumped locks combed over it."""
    b.parts.append(v.rigid(v.scalp(b, line, thick, mat, seed), "Head", b))
    rng = random.Random(seed)
    roots = []
    for c in v.scatter(b, lambda c: min(line(c), (c.z - 1.602) / 0.01), count, seed, gap):
        way = part(c) if part else Vector((0, 0.4, -0.6))
        way = Vector(way).normalized() + Vector((rng.uniform(-0.25, 0.25), rng.uniform(-0.25, 0.25), rng.uniform(-0.2, 0.2)))
        s = rng.uniform(0.75, 1.25) * (0.55 + 0.45 * min(1, line(c) * 1.2))
        s *= min(1.0, max(0.35, (c.z - 1.565) / 0.08))
        roots.append((c, way, length * s, width * rng.uniform(0.8, 1.2), lift * rng.uniform(0.7, 1.3), droop))
    ob = v.lock_hair(b, roots, mat, seed)
    b.parts.append(v.rigid(ob, "Head", b))
    return ob


def hairline(front=1.752, side=1.700, back=1.590, edge=0.022, recede=0.0):
    """inside(co) for a short back-and-sides, 0 at the line, 1 further in."""
    def f(c):
        x, y, z = c
        f_ = min(1, max(0, (-y - 0.005) / 0.09))
        bk = min(1, max(0, (y - 0.005) / 0.05))
        nape = back - 0.010 + 0.034 * min(1.5, abs(x) / 0.052) ** 3
        line = side + (front - side) * f_ ** 0.6 + (nape - side) * bk
        line += recede * f_ * math.exp(-((abs(x) - 0.045) / 0.022) ** 2)
        line -= 0.036 * math.exp(-((y + 0.016) / 0.013) ** 2)   # sideburn
        return (z - line) / edge
    return f


def beard_line(top=1.627, cheek=0.030, low=1.545, edge=0.010, moustache=True, chin_only=False):
    def f(c):
        x, y, z = c
        if y > 0.006 or z > 1.70 or z < low:
            return -1
        ax = abs(x)
        side = min(1, max(0, (ax - 0.026) / 0.045))
        line = 1.600 + (0.045 + cheek) * side ** 1.4
        v_ = (line - z) / edge
        v_ = min(v_, (0.004 - y) / 0.012, (z - low) / 0.012)
        lips = 1 - ((x / 0.027) ** 2 + ((z - 1.606) / 0.0095) ** 2)
        v_ = min(v_, -lips * 3) if lips > -0.4 else v_
        if chin_only:
            v_ = min(v_, (0.032 - ax) / 0.01, (-0.075 - y) / 0.012, (z - 1.553) / 0.006)
        return v_
    return f


def full_beard(b, mat, seed, length=0.058, moustache=True):
    line = beard_line(cheek=0.022, low=1.545, edge=0.012)
    jaw = lambda c: min(line(c), (c.z - 1.545 - 0.060 * min(1, max(0, (c.y + 0.075) / 0.07))) / 0.012)
    b.parts.append(v.rigid(v.scalp(b, jaw, 0.009, mat, seed), "Head", b))
    rng = random.Random(seed)
    roots = []
    for c in v.scatter(b, lambda c: min(jaw(c) - 0.35, (c.z - 1.560) / 0.01 if c.y > -0.095 else 1), 190, seed, 0.0062):
        chin = max(0, 1 - abs(c.x) / 0.055) * max(0, min(1, (1.605 - c.z) / 0.02))
        way = Vector((c.x * 2.2 * (1 - chin), -0.12 - 0.25 * chin, -1.0)) + Vector((rng.uniform(-.18, .18), 0, 0))
        roots.append((c, way, length * (0.55 + 0.55 * chin) * rng.uniform(0.8, 1.15), 0.0125 + 0.003 * chin, 0.010 + 0.010 * chin, 0.14))
    if moustache:
        roots += tache_roots(b, 0.038, 0.0100, 0.009)
    b.parts.append(v.rigid(v.lock_hair(b, roots, mat, seed), "Head", b))


def tache_roots(b, length, width, lift, droop=0.10, rise=0.0, n=7, z=1.6225):
    roots = []
    for s in (-1, 1):
        for i in range(n):
            hit = b.tree.ray_cast(Vector((s * (0.002 + i * 0.0036), -0.4, z - i * 0.0011)), Vector((0, 1, 0)))[0]
            roots.append((hit, (s * 1.0, -0.15, -0.45 - i * 0.05 + rise), length, width, lift, droop))
    return roots


# ----------------------------------------------------------- the shopkeepers
def gearhead():
    """Gearhead, buys and sells parts. Big, bald, grey beard, scorched
    leather bib apron over a rolled-up work shirt, loupe goggles on the brow,
    tool roll on the hip."""
    b = v.Body(0.9, v.head_shape(jaw=1.10, chin=0.004, nose=1.28, nose_len=0.004, cheeks=0.004, brow=0.004, skull=1.03),
               (0.56, 0.31, 0.19), (0.20, 0.18, 0.16), forearms=True, wrinkle=1.0)
    b.ears(1.12)
    plaid = v.fabric("shirt", (0.165, 0.052, 0.038), stripes=((0.045, 0.030, 0.030), 0.017, 0.013, 0), dirt=0.45, stain=0.25)
    tee = v.fabric("tee", (0.30, 0.28, 0.25), wear=0.1)
    denim = v.fabric("denim", (0.040, 0.050, 0.070), twill=True, wear=0.55, stain=0.5)
    hide = v.leather("apron", (0.155, 0.072, 0.032), 0.75)
    dark = v.leather("straps", (0.045, 0.024, 0.014), 0.5)
    thread = v.flat("thread", (0.46, 0.34, 0.18), 0.8)
    brass = v.metal("brass", v.BRASS, 0.3)
    steel = v.metal("steel")
    grey = v.hair_material("beard", (0.235, 0.215, 0.195), 1.7)
    b.add(v.grow(b, lambda c, a: a < 0.4 and c.z > 1.36, 0.003, 0.0, tee, 0.003, 1, [((0, 0, 1.488), UP, False)], 1, "tee"))
    top = b.add(shirt(b, plaid, 1.165, neck=1.462, loose=0.013, arm_loose=0.016, fold=0.008))
    rolled(b, top, plaid, 1.140)
    cuffs(b, b.suit, dark, 0.895, 0.070, 0.006, 0.0)
    pants = b.add(trousers(b, denim, 0.016))
    boots(b, v.leather("boot", (0.075, 0.040, 0.022), 0.7), v.flat("sole", (0.02, 0.018, 0.017), 0.85), dark, 0.9)
    worn(b, collar(b, 1.480, 0.034, 0.012, 0.016, plaid, 0.42, points=0.024))
    sh = v.Shell([v.copy_part(top, lambda c, w: v.arm_share(w) < 0.5, "t"), pants])

    # Bib apron: narrow bib, wide skirt, bound edge, stitched pocket.
    def cut_(q):
        z = 1.385 + (0.52 - 1.385) * q
        if z > 1.10:
            f = (1.385 - z) / 0.285
            w = 0.50 + 1.05 * max(0, f - 0.25) ** 1.7 / 0.61
        else:
            w = 1.55 - 0.10 * (1.10 - z) / 0.58
        return (-w, w)
    droop = lambda a, c: 0.006 * math.sin(a * 17 + 1) * max(0, c - 0.55) + 0.004 * noise.noise(Vector((a * 3, c * 5, 2)))
    apron = sh.sheet(cut_, 1.385, 0.52, 0.010, hide, 30, 44, 0.0045, droop, "apron")
    tree = v.tree_of([top, pants, apron])
    parts = [apron]
    for s in (-1, 1):
        edge = [(sh.at(cut_(q / 30)[1] * s - 0.028 * s, 1.385 - 0.865 * q / 30, 0.0165 + droop(1.0 if s > 0 else 0.0, q / 30)), Shell_dir(cut_(q / 30)[1] * s)) for q in range(31)]
        parts.append(v.stitch(edge, thread, 0.014, 0.008))
    hemline = [(sh.at(-1.40 + 2.80 * i / 30, 0.535, 0.0165 + droop(i / 30, 0.98)), Shell_dir(-1.40 + 2.80 * i / 30)) for i in range(31)]
    parts.append(v.stitch(hemline, thread, 0.014, 0.008))
    # Chest pocket with a rule and two pencils, lap pocket.
    pk = sh.sheet(lambda q: (-0.30, 0.30), 1.275, 1.175, 0.0145, hide, 10, 8, 0.004, name="pocket")
    parts += [pk, sh.sheet(lambda q: (-0.31, 0.31), 1.279, 1.262, 0.018, dark, 10, 2, 0.003, name="binding")]
    for x, col, h in ((-0.18, (0.50, 0.33, 0.05), 0.062), (-0.10, (0.36, 0.05, 0.03), 0.050)):
        m = sh.frame(x, 1.270, 0.016)
        p = k.lathe([(0, -0.04), (0.0036, -0.04), (0.0036, h - 0.012), (0.0008, h), (0, h)], 6, v.flat("pencil", col, 0.5))
        p.data.transform(m)
        parts.append(p)
    rule = k.box((0.020, 0.0016, 0.085), (0, 0, 0.012), steel, 0.0005, 1)
    rule.data.transform(sh.frame(0.12, 1.270, 0.0165))
    parts.append(rule)
    for s in (-1, 1):
        parts.append(sh.sheet(lambda q, s=s: tuple(sorted((s * 0.10, s * 0.72))), 0.885, 0.700, 0.0145, hide, 12, 10, 0.004, lambda a, c: 0.007 * math.sin(a * math.pi) * (1 - c), "lap"))
        parts.append(sh.sheet(lambda q, s=s: tuple(sorted((s * 0.09, s * 0.73))), 0.890, 0.868, 0.024, dark, 12, 2, 0.003, name="binding"))
        for z in (0.872, 0.712):
            for t in (0.13, 0.69):
                parts.append(v.button(sh.frame(s * t, z, 0.0285 if z > 0.8 else 0.019), 0.0042, brass))
    # Cross-back straps through brass rings on the bib.
    neck = 1.452
    for s in (-1, 1):
        path = [sh.at(s * 0.43, 1.365, 0.02), (s * 0.100, -0.10, 1.45), (s * 0.112, 0.01, 1.52), (s * 0.085, 0.13, 1.43), (0.0, 0.17, 1.26), sh.at(math.pi + s * 0.45, 1.07, 0.02)]
        parts.append(v.strap(tree, path, 0.030, dark, 0.0045, 0.008, 44))
        ring = k.lathe([(0.0135, -0.0025), (0.017, 0), (0.0135, 0.0025), (0.0105, 0), (0.0135, -0.0025)], 16, brass, rot=(math.pi / 2, 0, 0))
        k.bake_transform(ring)
        ring.data.transform(sh.frame(s * 0.43, 1.372, 0.021))
        parts.append(ring)
    # Waist belt with the tool roll.
    parts.append(sh.belt(1.055, 0.036, 0.017, dark, 0.005))
    parts.append(v.buckle(sh.frame(0.0, 1.055, 0.024), 0.046, 0.046, brass, 0.006))
    m = sh.frame(-1.38, 1.0, 0.022)
    roll = [k.box((0.150, 0.016, 0.170), (0, 0.010, -0.035), hide, 0.007, 3)]
    rng = random.Random(3)
    for i in range(5):
        x = -0.056 + i * 0.028
        roll.append(k.box((0.024, 0.012, 0.115), (x, 0.022, -0.055), dark, 0.005, 2))
        if i in (0, 3):
            roll += [k.cyl(0.0075, 0.062, (x, 0.022, 0.050), v.flat("grip", (0.35, 0.03, 0.02) if i else (0.36, 0.22, 0.03), 0.4), 8, 0.003), k.cyl(0.0032, 0.05, (x, 0.022, 0.01), steel, 6)]
        else:
            roll += [k.box((0.012, 0.005, 0.075), (x, 0.022, 0.030), steel, 0.0015, 1), k.lathe([(0.0055, -0.003), (0.012, -0.003), (0.012, 0.003), (0.0055, 0.003), (0.0055, -0.003)], 10, steel, (x, 0.022, 0.070), (math.pi / 2, 0, 0))]
    roll = k.join(roll, "toolroll")
    roll.data.transform(m)
    parts.append(roll)
    worn(b, *parts)

    # Beard, moustache and the ring of hair a bald man keeps.
    full_beard(b, grey, 5)
    back = hairline(1.95, 1.690, 1.603, 0.03)
    ring_ = lambda c: min(back(c), (1.722 - c.z) / 0.02, (c.y + 0.026) / 0.012)
    crop_hair(b, ring_, grey, 6, 95, 0.034, 0.012, 0.0045, 0.004, lambda c: (c.x * -2, 0.4, -1), gap=0.007)

    # Loupe goggles pushed up on the forehead.
    head_at = lambda t, z, o: v.head_at(b, t, z, o)
    rows = []
    for h, o in ((-0.012, 0.0015), (-0.011, 0.005), (0.011, 0.005), (0.012, 0.0015)):
        rows.append([head_at(math.tau * i / 40, 1.752 + h - 0.016 * (0.5 - 0.5 * math.cos(math.tau * i / 40)), o) for i in range(40)])
    band = k.grid(rows, dark, "band", close_u=True)
    lens = v.flat("lens", (0.015, 0.045, 0.04), 0.06)
    gog = [band]
    for s in (-1, 1):
        cup = [k.lathe([(0.0225, 0), (0.026, 0.004), (0.026, 0.017), (0.0235, 0.020), (0.0235, 0.026), (0.0205, 0.028), (0.0185, 0.027)], 22, brass),
               k.lathe([(0.0195, 0.0265), (0.010, 0.0275), (0, 0.028)], 22, lens)]
        if s > 0:
            cup += [k.lathe([(0.0195, 0.026), (0.022, 0.030), (0.0155, 0.047), (0.0125, 0.047), (0.012, 0.043)], 20, v.metal("gunmetal", (0.10, 0.10, 0.105))), k.lathe([(0.0125, 0.044), (0, 0.0455)], 20, lens)]
        cup = k.join(cup, "cup")
        p = head_at(s * 0.40, 1.754, 0.001)
        d = Vector((s * 0.22, -1, 0.42)).normalized()
        cup.data.transform(Matrix.Translation(p) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4())
        gog.append(cup)
    p = [head_at(t, 1.753, 0.018) for t in (-0.12, 0, 0.12)]
    gog.append(k.tube(p, 0.003, steel, 8))
    held(b, "Head", *gog)
    return b


def Shell_dir(t):
    return Vector((math.sin(t), -math.cos(t), 0))


def vee(z, x, top):
    """Two cuts that open a V from (0, z) up to (+-x, top) on the chest."""
    return [((0, 0, z), (-s * (top - z), 0, x), lambda c, a, s=s: a < 0.5 and c.y < 0.0 and c.z > z - 0.02 and s * c.x > 0) for s in (-1, 1)]


def tally():
    """Tally, weighs scrap. Slight, dark hair in a high bun, knee-length
    mustard shop coat over a jumper, chunky scarf, tablet on the arm."""
    b = v.Body(-0.5, v.head_shape(jaw=0.84, chin=-0.005, nose=0.72, nose_len=-0.003, cheeks=0.004, brow=-0.004, lips=1.35, skull=0.99),
               (0.33, 0.165, 0.095), (0.022, 0.014, 0.010), (0.10, 0.05, 0.02), shaved=True)
    b.ears(0.88)
    wool = v.fabric("coat", (0.36, 0.205, 0.042), twill=True, wear=0.4, dirt=0.35)
    lining = v.fabric("lining", (0.055, 0.075, 0.085))
    jumper = v.knit("jumper", (0.060, 0.085, 0.095), 0.005)
    scarf_ = v.knit("scarf", (0.30, 0.055, 0.045), 0.008)
    pants_ = v.fabric("pants", (0.045, 0.043, 0.050), twill=True)
    horn = v.flat("horn", (0.055, 0.028, 0.014), 0.35)
    hair = v.hair_material("hair", (0.016, 0.011, 0.009), 2.6)
    dark = v.leather("dark", (0.05, 0.026, 0.015))
    pants = b.add(trousers(b, pants_, 0.010, 0.005, taper=0.008))
    boots(b, v.leather("boot", (0.035, 0.022, 0.017), 0.5), v.flat("sole", (0.02, 0.018, 0.017), 0.85), dark, -0.5)
    tee = b.add(v.grow(b, lambda c, a: a < 0.45 and (c.z > 1.42 or (c.y < -0.03 and abs(c.x) < 0.10)), 0.005, 0.003, jumper, 0.003, 2, [((0, 0, 0.93), DOWN, False), ((0, 0, 1.495), UP, False)], 1, "tee"))
    coat = b.add(v.grow(b, lambda c, a: True, lambda c, a: 0.007 + 0.012 * min(1, max(0, (1.36 - c.z) / 0.25)) if a > 0.5 else 0.011, 0.007, wool, 0.005, 9,
                        [((0, 0, 1.005), DOWN, False), ((0, 0, 0.905), DOWN, True), ((0, 0, 1.478), (0, -0.3, 0.95), False)] + vee(0.96, 0.052, 1.46), 1, "coat"))
    rolled(b, coat, lining, 0.893, 0.050, 0.010, 3)
    sh = v.Shell([v.copy_part(coat, lambda c, w: v.arm_share(w) < 0.5, "t"), pants])
    t0 = sh.x_to_t(0.020, 0.98)
    flare = lambda a, c: 0.045 * c ** 1.2 + 0.013 * c * math.sin(a * 40) + 0.006 * c * noise.noise(Vector((a * 6, c * 2, 1)))
    skirt = sh.sheet(lambda q: (t0 + 0.10 * q, math.tau - t0 - 0.10 * q), 1.035, 0.500, 0.007, wool, 72, 26, 0.005, flare, "skirt")
    parts = [skirt, sh.belt(1.035, 0.044, 0.010, wool, 0.005, name="half belt", t0=t0, t1=math.tau - t0)]
    tree = v.tree_of([coat, tee])
    # Lapels, buttons, patch pockets.
    for s in (-1, 1):
        path = [(s * 0.030, -0.2, 1.04), (s * 0.046, -0.2, 1.18), (s * 0.066, -0.2, 1.33), (s * 0.082, -0.10, 1.445), (s * 0.072, 0.02, 1.52), (s * 0.03, 0.10, 1.50)]
        parts.append(v.strap(tree, path, 0.044, wool, 0.006, 0.005, 26, "lapel", lambda f: 0.45 + 0.75 * math.sin(min(1, f * 1.5) * math.pi / 2)))
        parts.append(sh.sheet(lambda q, s=s: tuple(sorted((s * 0.55, s * 1.12))), 0.900, 0.735, 0.018 + 0.010, wool, 12, 10, 0.005, lambda a, c: 0.045 * (0.25 + 0.31 * c) ** 1.2 + 0.006 * math.sin(a * math.pi) * (1 - c), "pocket"))
        parts.append(sh.sheet(lambda q, s=s: tuple(sorted((s * 0.54, s * 1.13))), 0.906, 0.872, 0.036, wool, 12, 3, 0.005, lambda a, c: 0.045 * 0.25 ** 1.2, "pocket flap"))
    for i in range(4):
        z = 1.33 - i * 0.082
        parts.append(v.button(sh.frame(-sh.x_to_t(0.062 - i * 0.008, z), z, 0.009), 0.0095, horn))
    # Scarf: two soft turns and one hanging end.
    for turn, (z, r, th) in enumerate(((1.478, 0.092, 0.028), (1.507, 0.083, 0.024))):
        pts = []
        for i in range(27):
            t = math.tau * i / 24 + turn * 0.8
            pts.append((r * 1.02 * math.sin(t), 0.004 - r * 1.05 * math.cos(t), z + 0.010 * math.sin(t + turn * 2) - 0.016 * math.cos(t)))
        roll = k.tube(pts, th, scarf_, 12, "scarf")
        for q in roll.data.vertices:
            q.co += noise.noise_vector(q.co * 26) * 0.007
        parts.append(roll)
    tail = v.strap(tree, [(0.050, -0.2, 1.475), (0.066, -0.2, 1.40), (0.062, -0.2, 1.31), (0.074, -0.2, 1.215)], 0.075, scarf_, 0.014, 0.016, 18, "scarf end", lambda f: 0.8 + 0.25 * f, 0.002)
    parts.append(tail)
    for i in range(9):
        parts.append(k.rod((0.043 + i * 0.0078, -0.150, 1.216), (0.041 + i * 0.0082, -0.152, 1.180), 0.0026, scarf_, 5))
    worn(b, *parts)
    # Hair combed up into the bun.
    bun = Vector((0, 0.055, 1.800))
    line = hairline(1.750, 1.690, 1.612, 0.018)
    crop_hair(b, line, hair, 4, 150, 0.080, 0.0125, 0.0035, 0.007, lambda c: (bun - c).normalized() * 3, gap=0.0085)
    for s in (-1, 1):   # two strands that got away
        p = v.head_at(b, s * 1.02, 1.742, 0.002)
        b.add(v.rigid(v.lock_hair(b, [(p, (s * 0.05, 0.10, -1), 0.085, 0.006, 0.006, 0.35), (p + Vector((0, 0.006, 0)), (s * 0.1, 0.05, -1), 0.060, 0.005, 0.007, 0.35)], hair, 5), "Head", b))
    ball = k.lathe([(0, -0.030)] + [(0.041 * math.sin(math.pi * i / 10), -0.034 * math.cos(math.pi * i / 10)) for i in range(1, 10)] + [(0, 0.034)], 18, hair)
    coils = [ball]
    for j in range(7):
        a = math.tau * j / 7
        coils.append(k.tube([Vector((math.cos(a + q * 0.42) * 0.043 * math.sin(math.pi * (0.12 + q / 6 * 0.78)), math.sin(a + q * 0.42) * 0.043 * math.sin(math.pi * (0.12 + q / 6 * 0.78)), -0.036 * math.cos(math.pi * (0.12 + q / 6 * 0.78)))) for q in range(7)], 0.0075, hair, 6))
    ob = k.join(coils, "bun")
    ob.data.transform(Matrix.Translation(bun + Vector((0, 0.012, 0.018))) @ Matrix.Rotation(-0.5, 4, "X"))
    tie = k.lathe([(0.030, -0.006), (0.036, 0), (0.030, 0.006), (0.024, 0), (0.030, -0.006)], 18, scarf_, bun + Vector((0, 0.002, -0.006)), (-0.5, 0, 0))
    pin = k.rod(bun + Vector((-0.065, 0.02, 0.045)), bun + Vector((0.060, 0.015, 0.000)), 0.0028, v.metal("pin", v.BRASS), 8)
    rings = []
    for s in (-1, 1):
        p = v.head_at(b, s * 1.62, 1.622, 0.006)
        rings.append(k.lathe([(0.0085, -0.0012), (0.0097, 0), (0.0085, 0.0012), (0.0073, 0), (0.0085, -0.0012)], 14, v.metal("ring", v.BRASS), p, (0, math.pi / 2, 0)))
    held(b, "Head", ob, tie, pin, *rings)
    held(b, "Hand.L", tablet(b))
    return b


def in_hand(b, ob, down=0.792, back=-0.048):
    """Lay a slab made flat (face up, top at -Y) against the left palm, its
    front edge between palm and thumb."""
    palm = min(q.co.x for q in b.head.data.vertices if q.co.x > 0.2 and abs(q.co.z - 0.855) < 0.012)
    m = Matrix(((0, 0, -1), (-1, 0, 0), (0, 1, 0))).to_4x4()
    m = Matrix.Translation((palm - 0.007, back, down)) @ Matrix.Rotation(math.radians(-14), 4, "X") @ m
    k.bake_transform(ob)
    ob.data.transform(m)
    return ob


def armholes(x, lean=0.12, low=1.24):
    """Two cuts that open a sleeveless garment at the shoulders."""
    return [((s * x, 0, 1.36), (s, 0, -lean), lambda c, a, s=s: c.z > low and s * c.x > 0.05) for s in (-1, 1)]


def tablet(b):
    case = v.plastic_case()
    glow = v.screen("screen", (0.10, 0.42, 0.40))
    slab = [k.box((0.150, 0.215, 0.013), (0, 0, 0), case, 0.006, 3), k.box((0.128, 0.185, 0.002), (0, 0.004, 0.0066), glow, 0.0005, 1)]
    for x in (-1, 1):
        for y in (-1, 1):
            slab.append(k.box((0.028, 0.028, 0.017), (x * 0.063, y * 0.095, 0), v.flat("bumper", (0.30, 0.11, 0.02), 0.6), 0.006, 2))
    return in_hand(b, k.join(slab, "tablet"))


def bobbin():
    """Bobbin, the tailor. Thin, silver hair swept back, waxed moustache,
    round wire glasses, pinstripe waistcoat, bow tie, tape measure, and a pin
    cushion on the wrist."""
    b = v.Body(-1.0, v.head_shape(jaw=0.90, chin=0.007, nose=1.10, nose_len=0.004, cheeks=-0.004, length=1.03),
               (0.66, 0.40, 0.27), (0.24, 0.23, 0.22), (0.05, 0.13, 0.20), wrinkle=0.7)
    b.ears(1.0)
    linen = v.fabric("linen", (0.62, 0.59, 0.53), 0.0009, 0.1, 0.45)
    vest_ = v.fabric("vest", (0.085, 0.035, 0.085), 0.0010, 0.25, stripes=((0.30, 0.16, 0.28), 0.0075, 0.0011, 0))
    satin = v.fabric("satin", (0.045, 0.022, 0.048), 0.0008, 0.1, rough=0.42)
    pin_ = v.fabric("trousers", (0.055, 0.052, 0.060), 0.0010, 0.25, stripes=((0.16, 0.15, 0.17), 0.009, 0.0010, 0))
    silk = v.fabric("silk", (0.42, 0.10, 0.14), 0.0008, 0.15, rough=0.4, stripes=((0.60, 0.45, 0.30), 0.010, 0.0022, 2))
    brass = v.metal("brass", v.BRASS)
    pearl = v.flat("pearl", (0.60, 0.57, 0.52), 0.25)
    silver = v.hair_material("hair", (0.40, 0.385, 0.37), 1.5)
    shoe = v.leather("shoe", (0.030, 0.014, 0.010), 0.25, 0.3)
    top = b.add(shirt(b, linen, 0.900, neck=1.482, loose=0.005, arm_loose=0.015, fold=0.006, seed=6, keep=lambda c, a: a > 0.3 or c.z > 1.36 or (abs(c.x) > 0.098 and c.z > 1.16) or (c.y < -0.05 and c.z > 1.17 and abs(c.x) < 0.09)))
    cuffs(b, b.suit, linen, 0.893, 0.050, 0.013)
    pants = b.add(trousers(b, pin_, 0.016, 0.006, taper=0.006))
    boots(b, shoe, v.flat("sole", (0.02, 0.016, 0.014), 0.7), shoe, -1.0)
    neck = collar(b, 1.484, 0.034, 0.005, 0.011, linen, 0.16, points=0.020)
    worn(b, neck)
    vest = b.add(v.grow(b, lambda c, a: a < (0.5 if c.z < 1.24 else 2), lambda c, a: 0.013 + 0.012 * min(1, max(0, (1.06 - c.z) / 0.06)), 0.003, vest_, 0.004, 3,
                        [((0, 0, 0.955), DOWN, False), ((0, 0.0, 1.466), (0, -0.25, 0.97), False)] + vee(1.215, 0.070, 1.45) + armholes(0.146), 1, "vest"))
    sh = v.Shell([v.copy_part(top, lambda c, w: v.arm_share(w) < 0.5, "t"), vest, pants])
    tree = v.tree_of([top, vest, neck])
    parts = []
    # Two points at the front hem, buttons, welt pockets, watch chain.
    for s in (-1, 1):
        parts.append(sh.sheet(lambda q, s=s: tuple(sorted((s * 0.01, s * (0.62 - 0.52 * q)))), 0.985, 0.905, 0.006, vest_, 10, 8, 0.004, name="point"))
        parts.append(sh.sheet(lambda q, s=s: tuple(sorted((s * 0.34, s * 0.82))), 1.090, 1.074, 0.006, satin, 10, 2, 0.004, name="welt"))
        path = [(s * 0.004, -0.2, 1.205), (s * 0.034, -0.2, 1.315), (s * 0.066, -0.12, 1.435), (s * 0.078, -0.03, 1.49)]
        parts.append(v.strap(tree, path, 0.034, satin, 0.004, 0.003, 22, "lapel", lambda f: 0.35 + 0.8 * math.sin(min(1, f * 1.7) * math.pi / 2)))
    for i in range(5):
        parts.append(v.button(sh.frame(0.02, 1.190 - i * 0.046, 0.004), 0.0068, brass))
    chain = [sh.at(0.03 + 0.55 * i / 12, 1.098 - 0.028 * math.sin(math.pi * i / 12), 0.012) for i in range(13)]
    for i, (p, q) in enumerate(zip(chain, chain[1:])):
        parts.append(k.rod(p, q, 0.0022, brass, 5))
    # Bow tie.
    bow = [k.box((0.017, 0.014, 0.017), (0, 0, 0), silk, 0.005, 2)]
    for s in (-1, 1):
        rows = []
        for i in range(9):
            f = i / 8
            h = 0.007 + 0.015 * math.sin(min(1, f * 1.15) * math.pi / 2)
            y = 0.006 * math.cos(f * 2.4)
            rows.append([(s * (0.006 + 0.042 * f), y + 0.006 * math.cos(a), h * math.sin(a) + 0.0015 * math.sin(a * 4 + f * 5) * f) for a in [math.tau * j / 14 for j in range(14)]])
        wing = k.grid(rows, silk, "wing", close_u=True, smooth=60)
        import bmesh
        bm = bmesh.new()
        bm.from_mesh(wing.data)
        bmesh.ops.holes_fill(bm, edges=[e for e in bm.edges if e.is_boundary], sides=0)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(wing.data)
        bow.append(wing)
    bow = k.join(bow, "bowtie")
    bow.data.transform(Matrix.Translation((0, -0.094, 1.468)) @ Matrix.Rotation(0.25, 4, "X"))
    parts.append(bow)
    # Tape measure over the shoulders, printed every centimetre.
    tape = v.fabric("tape", (0.62, 0.43, 0.06), 0.0009, 0.05, 0.1, stripes=((0.05, 0.03, 0.02), 0.0058, 0.0016, 2))
    path = [sh.at(-0.62, 1.03, 0.02), (-0.105, -0.2, 1.19), (-0.100, -0.2, 1.34), (-0.102, -0.10, 1.45), (-0.100, 0.02, 1.50), (-0.066, 0.10, 1.482), (0.0, 0.16, 1.468), (0.066, 0.10, 1.482), (0.100, 0.02, 1.50), (0.102, -0.10, 1.45), (0.100, -0.2, 1.34), (0.098, -0.2, 1.22), sh.at(0.55, 1.13, 0.02)]
    parts.append(v.strap(tree, path, 0.017, tape, 0.0012, 0.0085, 90, "tape"))
    parts.append(k.box((0.019, 0.004, 0.010), sh.at(-0.62, 1.027, 0.012), brass, 0.001))
    worn(b, *parts)
    # Sleeve garters, and the pin cushion on the left wrist.
    cuffs(b, top, satin, 1.205, 0.018, 0.0035, 0.0)
    cushion = [k.lathe([(0, 0), (0.021, 0), (0.0235, 0.005), (0.021, 0.013), (0.012, 0.019), (0, 0.0205)], 20, v.fabric("cushion", (0.36, 0.030, 0.036), 0.0010, 0.15, rough=0.6)),
               k.lathe([(0.020, -0.004), (0.026, -0.003), (0.026, 0.003), (0.020, 0.004)], 20, brass)]
    rng = random.Random(4)
    for i in range(11):
        a, r = rng.uniform(0, 6.28), rng.uniform(0.002, 0.016)
        p = Vector((r * math.cos(a), r * math.sin(a), 0.014))
        q = p + Vector((p.x * 0.8, p.y * 0.8, 0.017 + rng.uniform(0, 0.006)))
        cushion += [k.rod(p, q, 0.0005, pearl, 4), k.lathe([(0, -0.0021), (0.0021, 0), (0, 0.0021)], 7, v.flat("bead", rng.choice([(0.6, 0.5, 0.05), (0.05, 0.2, 0.5), (0.6, 0.6, 0.6), (0.05, 0.35, 0.12)]), 0.2), q)]
    cushion = k.join(cushion, "cushion")
    arm_tree = v.tree_of([b.parts[1 + 2]])
    d = Vector((0.86, 0.10, 0.12)).normalized()
    hit, n_, _, _ = arm_tree.ray_cast(Vector((0.324, -0.035, 0.955)) + d * 0.2, -d)
    cushion.data.transform(Matrix.Translation(hit or Vector((0.36, -0.03, 0.955))) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4())
    held(b, "Forearm.L", cushion)
    # Swept silver hair, waxed moustache.
    line = hairline(1.757, 1.690, 1.598, 0.02, recede=0.016)
    crop_hair(b, line, silver, 12, 175, 0.075, 0.0125, 0.010, 0.010, lambda c: (c.x * 3 + (0.35 if c.y < -0.03 else 0), 1.0, 0.35 if c.y < -0.06 else -0.35), gap=0.0085)
    for s in (-1, 1):
        face = lambda x, z, o: b.tree.ray_cast(Vector((s * x, -0.4, z)), Vector((0, 1, 0)))[0] + Vector((0, -o, 0))
        for w, dz in ((0.0052, 0.0), (0.0040, -0.0045)):
            pts = [face(0.002, 1.617 + dz, 0.002), face(0.013, 1.6165 + dz, 0.004), face(0.026, 1.609 + dz, 0.005), face(0.038, 1.607 + dz, 0.007), face(0.046, 1.614 + dz * 0.5, 0.010), face(0.048, 1.625, 0.013), face(0.043, 1.630, 0.014)]
            b.add(v.rigid(v.whisker(b, pts, w, silver), "Head", b))
    glasses(b, v.metal("wire", (0.50, 0.42, 0.26)))
    return b


def glasses(b, mat, r=0.0205, z=1.671):
    obs = []
    y = min(v.head_at(b, 0, z + 0.004).y - 0.002, -0.128)
    for s in (-1, 1):
        x = s * 0.0325
        obs.append(k.lathe([(r - 0.0009, 0), (r, -0.0013), (r + 0.0012, 0), (r, 0.0013), (r - 0.0009, 0)], 30, mat, (x, y - 0.004, z), (math.pi / 2, 0, s * -0.10)))
        ear = Vector((s * 0.084, -0.002, z + 0.012))
        hinge = Vector((x + s * r, y - 0.002, z + 0.004))
        obs.append(k.tube([hinge, hinge.lerp(ear, 0.3) + Vector((s * 0.012, 0, 0)), ear + Vector((s * 0.003, -0.02, 0)), ear, ear + Vector((-s * 0.002, 0.012, -0.012))], 0.0011, mat, 6))
    obs.append(k.tube([(-0.0325 + r, y - 0.004, z + 0.004), (0, y - 0.008, z + 0.009), (0.0325 - r, y - 0.004, z + 0.004)], 0.0012, mat, 6))
    held(b, "Head", k.join(obs, "glasses"))


def kenji():
    """Kenji, the ramen cook. Indigo wrap jacket with a pale collar band, half
    apron, twisted headband, short goatee."""
    b = v.Body(0.35, v.head_shape(jaw=1.05, chin=0.0, nose=0.92, nose_len=-0.004, cheeks=0.005, length=0.985),
               (0.60, 0.36, 0.215), (0.014, 0.011, 0.010), (0.045, 0.022, 0.012), forearms=True)
    b.ears(1.0)
    indigo = v.fabric("indigo", (0.030, 0.045, 0.105), 0.0013, 0.4, 0.4)
    pale = v.fabric("band", (0.55, 0.52, 0.45), 0.0012, 0.15, 0.4)
    red = v.fabric("red", (0.36, 0.032, 0.028), 0.0012, 0.25)
    canvas = v.fabric("canvas", (0.44, 0.39, 0.31), 0.0014, 0.2, 0.5, stain=0.55, stain_color=(0.19, 0.085, 0.030))
    tee = v.fabric("tee", (0.055, 0.055, 0.060), wear=0.1)
    pants_ = v.fabric("pants", (0.050, 0.050, 0.055), 0.0010, 0.25, stripes=((0.13, 0.13, 0.13), 0.011, 0.0022, 0))
    dark = v.leather("boot", (0.03, 0.022, 0.018), 0.4)
    black = v.hair_material("hair", (0.016, 0.013, 0.013), 2.6)
    tee_ = b.add(v.grow(b, lambda c, a: a < 0.4 and c.z > 1.18, 0.004, 0.0, tee, 0.003, 1, [((0, 0, 1.480), UP, False)], 1, "tee"))
    pants = b.add(trousers(b, pants_, 0.020, 0.008))
    boots(b, dark, v.flat("sole", (0.02, 0.018, 0.017), 0.85), dark, 0.35)
    def wide(c, a):
        return 0.017 + 0.030 * min(1, max(0, (1.33 - c.z) / 0.24)) if a > 0.5 else 0.014
    jacket = b.add(v.grow(b, lambda c, a: True, wide, 0.009, indigo, 0.005, 13,
                          [((0, 0, 0.90), DOWN, False), ((0, 0, 1.166), DOWN, True), ((0, 0, 1.470), (0, -0.3, 0.95), False)] + vee(1.215, 0.080, 1.46), 1, "coat"))
    cuffs(b, jacket, pale, 1.146, 0.036, 0.005, 0.002)
    cuffs(b, b.suit, pale, 0.895, 0.055, 0.005, 0.0015)
    sh = v.Shell([v.copy_part(jacket, lambda c, w: v.arm_share(w) < 0.5, "t"), pants])
    tree = v.tree_of([jacket, tee_])
    parts = []
    # The band runs round the neck and crosses left over right.
    for s, lift in ((-1, 0.003), (1, 0.0085)):
        path = [(0.0, 0.16, 1.474), (s * 0.066, 0.10, 1.486), (s * 0.094, 0.01, 1.505), (s * 0.090, -0.09, 1.462), (s * 0.070, -0.2, 1.385), (s * 0.018, -0.2, 1.235), (-s * 0.045, -0.2, 1.110), (-s * 0.062, -0.2, 1.03)]
        parts.append(v.strap(tree, path, 0.046, pale, 0.0055, lift + 0.006, 40, "band"))
    # Jacket skirt, sash, apron with its cord and a hand towel.
    flare = lambda a, c: 0.010 * c + 0.004 * math.sin(a * 44) * c
    parts.append(sh.sheet(lambda q: (0.05, math.tau - 0.05), 1.02, 0.845, 0.006, indigo, 60, 10, 0.005, flare, "skirt"))
    drape = lambda a, c: 0.012 * c + 0.007 * c * math.sin(a * 19 + 0.6) + 0.003 * noise.noise(Vector((a * 5, c * 4, 7)))
    parts.append(sh.sheet(lambda q: (-1.30 + 0.05 * q, 1.30 - 0.05 * q), 1.045, 0.470, 0.022, canvas, 34, 30, 0.004, drape, "apron"))
    parts.append(sh.belt(1.040, 0.046, 0.021, red, 0.007))
    parts.append(sh.sheet(lambda q: (-0.25, 0.42), 0.955, 0.800, 0.029, canvas, 14, 10, 0.004, lambda a, c: 0.006 * math.sin(a * math.pi) * (1 - c) + 0.004, "pocket"))
    knot = [k.lathe([(0, -0.013), (0.013, -0.009), (0.017, 0), (0.013, 0.009), (0, 0.013)], 12, red)]
    for s, ln in ((-1, 0.13), (1, 0.16)):
        rows = [[(s * (0.004 + 0.018 * f) + dx * 0.012, -0.008 - 0.008 * math.sin(f * 3), -ln * f) for dx in (-1, 1)] for f in [i / 8 for i in range(9)]]
        e = k.grid(rows, red, "end")
        k.modifier(e, "SOLIDIFY", thickness=0.004, offset=0)
        knot.append(e)
    knot = k.join(knot, "knot")
    knot.data.transform(Matrix.Translation(sh.at(-0.42, 1.038, 0.036)) @ Matrix.Rotation(-0.42, 4, "Z"))
    parts.append(knot)
    towel = sh.sheet(lambda q: (0.80, 1.16), 1.046, 0.800, 0.033, v.fabric("towel", (0.50, 0.50, 0.48), 0.0022, 0.1, 0.4, stripes=((0.08, 0.16, 0.32), 0.075, 0.012, 2)), 10, 16, 0.009, lambda a, c: 0.006 * math.sin(a * 9 + c * 2) + 0.012 * c, "towel")
    parts.append(towel)
    # A ladle mark on the back, sewn on.
    ringm = k.lathe([(0.052, 0), (0.064, 0), (0.064, 0.0025), (0.052, 0.0025), (0.052, 0)], 32, pale)
    bowl = k.lathe([(0, 0), (0.030, 0), (0.030, 0.0025), (0, 0.0025)], 24, red)
    for ob in (ringm, bowl):
        ob.data.transform(Matrix.Rotation(-math.pi / 2, 4, "X"))
        for q in ob.data.vertices:
            p = sh.at(math.pi - q.co.x / 0.13, 1.325 + q.co.z, 0.004 + q.co.y)
            q.co = p
        parts.append(ob)
    worn(b, *parts)
    # Hair, goatee, headband.
    line = hairline(1.750, 1.692, 1.600, 0.02)
    crop_hair(b, line, black, 21, 190, 0.036, 0.0125, 0.013, 0.009, lambda c: (c.x * 5, 0.25 if c.y > -0.05 else -0.5, 0.9 if c.z > 1.76 else -0.5), gap=0.0085)
    chin = lambda c: beard_line(chin_only=True, low=1.545)(c) if c.z < 1.598 else -1
    b.add(v.rigid(v.scalp(b, chin, 0.005, black, 3), "Head", b))
    rng = random.Random(3)
    b.add(v.rigid(v.lock_hair(b, [(c, (c.x * 3, -0.2, -1), 0.026 * rng.uniform(.8, 1.2), 0.0095, 0.007, 0.1) for c in v.scatter(b, chin, 34, 3, 0.0062)] + tache_roots(b, 0.026, 0.0065, 0.004, 0.05, 0, 5), black, 3), "Head", b))
    twist = []
    for q in range(2):
        pts = []
        for i in range(61):
            t = math.tau * i / 60
            p = v.head_at(b, t, 1.742 - 0.020 * (0.5 - 0.5 * math.cos(t)), 0.0135)
            ph = t * 9 + q * math.pi
            d = Vector((math.sin(t), -math.cos(t), 0))
            pts.append(p + d * 0.0055 * math.cos(ph) + Vector((0, 0, 0.0065 * math.sin(ph))))
        twist.append(k.tube(pts, 0.0082, pale if q else red, 8, "twist"))
    p = v.head_at(b, 0.62, 1.742, 0.018)
    twist.append(k.lathe([(0, -0.013), (0.012, -0.009), (0.0155, 0), (0.012, 0.009), (0, 0.013)], 10, pale, p))
    for a in (0.5, 1.1):
        twist.append(k.rod(p, p + Vector((0.034 * math.sin(0.62 + a), -0.030 * math.cos(0.62 + a) - 0.004, 0.026 - 0.016 * a)), 0.0065, pale, 7))
    held(b, "Head", *twist)
    return b


def sarge():
    """Sarge, the quartermaster. Heavy build, beret with a brass badge, thick
    moustache, load vest with pouches and a radio, clipboard."""
    b = v.Body(1.0, v.head_shape(jaw=1.13, chin=0.003, nose=1.22, cheeks=0.003, brow=0.004, lips=1.35, skull=1.02),
               (0.185, 0.088, 0.050), (0.016, 0.012, 0.010), (0.045, 0.022, 0.012), wrinkle=0.6)
    b.ears(1.05)
    olive = v.fabric("fatigues", (0.105, 0.115, 0.052), 0.0011, 0.4, 0.4, twill=True)
    web = v.fabric("webbing", (0.150, 0.125, 0.068), 0.0020, 0.35, 0.4)
    vest_ = v.fabric("vest", (0.085, 0.078, 0.045), 0.0018, 0.4, 0.4)
    wool = v.fabric("beret", (0.150, 0.022, 0.022), 0.0008, 0.05, 0.3, rough=0.95)
    hide = v.leather("hide", (0.040, 0.024, 0.016), 0.5)
    brass = v.metal("brass", v.BRASS)
    steel = v.metal("steel", (0.30, 0.30, 0.31))
    black = v.flat("black", (0.018, 0.018, 0.019), 0.55)
    hair = v.hair_material("hair", (0.050, 0.046, 0.043), 2.2)
    top = b.add(shirt(b, olive, 0.900, neck=1.488, loose=0.011, arm_loose=0.013, fold=0.009, seed=17))
    cuffs(b, b.suit, olive, 0.892, 0.052, 0.015)
    b.add(v.grow(b, lambda c, a: a < 0.4 and c.z > 1.36, 0.003, 0.0, v.fabric("tee", (0.10, 0.09, 0.07)), 0.003, 1, [((0, 0, 1.488), UP, False)], 1, "tee"))
    pants = b.add(trousers(b, olive, 0.024, 0.012, seed=8))
    boots(b, hide, v.flat("sole", (0.02, 0.018, 0.017), 0.85), black, 1.0)
    worn(b, collar(b, 1.482, 0.036, 0.011, 0.016, olive, 0.30, points=0.020))
    shell = v.Shell([v.copy_part(top, lambda c, w: v.arm_share(w) < 0.5, "t"), pants])
    def cut(top_w, low_w):
        def f(q):
            w = low_w if q > 0.62 else top_w + (low_w - top_w) * (0.5 - 0.5 * math.cos(math.pi * q / 0.62)) ** 1.5
            return w
        return f
    bulge = lambda a, c: 0.006 * math.sin(math.pi * a) ** 0.5
    fr, bk = cut(0.62, 1.40), cut(0.66, 1.40)
    vest = k.join([shell.sheet(lambda q: (-fr(q), fr(q)), 1.395, 1.070, 0.008, vest_, 44, 34, 0.013, bulge, "vest"),
                   shell.sheet(lambda q: (math.pi - bk(q), math.pi + bk(q)), 1.425, 1.070, 0.008, vest_, 44, 34, 0.013, bulge, "vest"),
                   shell.belt(1.125, 0.085, 0.006, web, 0.008)], "vest")
    b.add(v.fit_weights(vest, b, True))
    skin_tree = v.tree_of([top])
    for s in (-1, 1):
        b.add(v.fit_weights(v.strap(skin_tree, [(s * 0.080, -0.2, 1.335), (s * 0.092, -0.12, 1.43), (s * 0.098, 0.0, 1.52), (s * 0.090, 0.12, 1.46), (s * 0.080, 0.2, 1.36)], 0.046, web, 0.008, 0.007, 28, "strap"), b, True))
    sh = v.Shell([v.copy_part(top, lambda c, w: v.arm_share(w) < 0.5, "t"), vest, pants])
    tree = v.tree_of([top, vest])
    parts = []
    for i, z in enumerate((1.115, 1.165, 1.215, 1.265, 1.315)):
        w = 0.95 if i < 4 else 0.62
        parts.append(sh.belt(z, 0.021, 0.002, web, 0.003, t0=-w, t1=w, seg=20))
        parts.append(sh.belt(z, 0.021, 0.002, web, 0.003, t0=math.pi - 0.75, t1=math.pi + 0.75, seg=16))
    parts.append(k.box((0.010, 0.012, 0.27), sh.at(0, 1.215, 0.007), black, 0.002, 1))
    for z in (1.140, 1.240, 1.315):
        parts.append(v.buckle(sh.frame(0, z, 0.012), 0.040, 0.026, black, 0.007))
    for t, z, size, m_ in ((-0.80, 1.150, (0.075, 0.040, 0.112), web), (-0.36, 1.150, (0.070, 0.036, 0.112), web), (0.36, 1.150, (0.070, 0.036, 0.112), web), (0.80, 1.155, (0.085, 0.048, 0.100), vest_)):
        parts.append(v.pouch(sh.frame(t, z, 0.004), size, m_, web, brass))
    # Radio on the left shoulder, name tape and ribbon bar on the right.
    f = sh.frame(0.50, 1.310, 0.004)
    radio = k.join([k.box((0.052, 0.030, 0.090), (0, 0.015, 0), black, 0.006, 2), k.box((0.036, 0.004, 0.022), (0, 0.031, 0.022), v.screen("lcd", (0.10, 0.22, 0.06)), 0.001, 1)]
                   + [k.box((0.036, 0.003, 0.0022), (0, 0.031, -0.004 - i * 0.006), steel, 0, 1) for i in range(5)]
                   + [k.cyl(0.0045, 0.110, (0.017, 0.012, 0.095), black, 8, 0.001), k.cyl(0.007, 0.014, (-0.012, 0.014, 0.050), steel, 10, 0.002)], "radio")
    radio.data.transform(f)
    parts.append(radio)
    parts.append(k.tube([f @ Vector((0.0, 0.03, -0.03)), sh.at(0.62, 1.255, 0.030), sh.at(0.92, 1.300, 0.022), (0.135, -0.07, 1.425)], 0.0032, black, 6))
    tape = k.box((0.080, 0.004, 0.022), (0, 0.002, 0), v.fabric("tape", (0.30, 0.27, 0.17), 0.0010, 0.1), 0.001, 1)
    tape.data.transform(sh.frame(-0.45, 1.352, 0.002))
    parts.append(tape)
    for i, c in enumerate(((0.35, 0.04, 0.03), (0.05, 0.12, 0.32), (0.42, 0.30, 0.05))):
        r = k.box((0.0215, 0.003, 0.010), ((i - 1) * 0.0225, 0.003, 0.020), v.fabric("ribbon", c, 0.0008, 0.05), 0.0006, 1)
        r.data.transform(sh.frame(-0.45, 1.352, 0.002) @ Matrix.Translation((((i - 1) * 0.0225), 0.003, 0.020)))
        r.location = (0, 0, 0)
        parts.append(r)
    parts.append(sh.belt(1.020, 0.050, 0.010, web, 0.006))
    parts.append(v.buckle(sh.frame(0, 1.020, 0.017), 0.056, 0.050, brass, 0.007))
    parts.append(v.pouch(sh.frame(-1.15, 0.985, 0.016), (0.095, 0.045, 0.115), hide, hide, brass))
    parts.append(v.pouch(sh.frame(1.20, 0.985, 0.016), (0.080, 0.040, 0.090), web, web, brass))
    worn(b, *parts)
    # Epaulettes sit on the arms' side of the shoulder.
    # Beret pulled to the right, badge over the left eye.
    line = hairline(1.746, 1.690, 1.604, 0.02)
    b.add(v.rigid(v.scalp(b, lambda c: min(line(c), (1.744 - c.z) / 0.008), 0.0032, hair, 4, 0.0012), "Head", b))
    prof = [(0.0, 0.074), (0.045, 0.071), (0.082, 0.056), (0.103, 0.030), (0.100, 0.006), (0.090, -0.004), (0.0865, -0.010)]
    cap = k.lathe(list(reversed(prof)), 40, wool, name="beret", smooth=80)
    for q in cap.data.vertices:
        t = math.atan2(q.co.x, -q.co.y)
        if q.co.z < -0.002:
            q.co = v.head_at(b, t, 1.752 - 0.014 * (0.5 - 0.5 * math.cos(t)) + (q.co.z + 0.010) * 1.2, 0.0055)
        else:
            f_ = min(1, max(0, q.co.z / 0.05))
            q.co = Vector((q.co.x * 0.94 - 0.030 * math.sin(f_ * 2.2), q.co.y * 1.17 - 0.014, q.co.z * 0.95 + 1.752 - 0.34 * min(0, q.co.x + 0.02) * -1 * f_ * 0 + 0.30 * q.co.x * f_))
            if q.co.x < -0.055:
                q.co.z -= (-0.055 - q.co.x) * 0.95
            q.co += noise.noise_vector(q.co * 24) * 0.0045
    rows = []
    for h, o in ((-0.008, 0.002), (-0.008, 0.0065), (0.008, 0.0068), (0.008, 0.002)):
        rows.append([v.head_at(b, math.tau * i / 44, 1.749 + h - 0.014 * (0.5 - 0.5 * math.cos(math.tau * i / 44)), o) for i in range(44)])
    band = k.grid(rows, hide, "beret band", close_u=True)
    bd = v.head_at(b, 0.42, 1.772, 0.012)
    badge = k.join([k.lathe([(0, 0), (0.0145, 0), (0.0155, 0.002), (0.012, 0.0045), (0.006, 0.0045), (0, 0.006)], 8, brass), k.box((0.004, 0.026, 0.004), (0, 0, 0.004), brass, 0.001)], "badge")
    badge.data.transform(Matrix.Translation(bd) @ Vector((math.sin(0.42), -math.cos(0.42), 0.12)).to_track_quat("Z", "Y").to_matrix().to_4x4())
    held(b, "Head", cap, band, badge)
    b.add(v.rigid(v.lock_hair(b, tache_roots(b, 0.036, 0.0125, 0.012, 0.16, 0.0, 8), hair, 3), "Head", b))
    # Clipboard in the left hand.
    ply = k.wood("ply", (0.26, 0.15, 0.07), 1, 0.3)
    paper = v.flat("paper", (0.62, 0.59, 0.50), 0.9)
    ink = v.flat("ink", (0.05, 0.05, 0.07), 0.9)
    clip = [k.box((0.165, 0.230, 0.005), (0, 0, 0), ply, 0.002), k.box((0.148, 0.200, 0.003), (0, 0.008, 0.004), paper, 0.0005, 1),
            k.box((0.070, 0.022, 0.010), (0, -0.102, 0.007), steel, 0.003), k.cyl(0.004, 0.060, (0, -0.110, 0.013), steel, 8, 0.001, (0, math.pi / 2, 0))]
    rng = random.Random(1)
    for i in range(9):
        w = rng.uniform(0.05, 0.11)
        clip.append(k.box((w, 0.0024, 0.0008), (-0.060 + w / 2, -0.070 + i * 0.018, 0.0058), ink, 0, 1))
    held(b, "Hand.L", in_hand(b, k.join(clip, "clipboard")))
    return b


def bow_tie(mat, z=1.468, y=-0.094, size=1.0):
    bow = [k.box((0.017, 0.014, 0.017), (0, 0, 0), mat, 0.005, 2)]
    for s in (-1, 1):
        rows = []
        for i in range(9):
            f = i / 8
            h = 0.007 + 0.015 * math.sin(min(1, f * 1.15) * math.pi / 2)
            dy = 0.006 * math.cos(f * 2.4)
            rows.append([(s * (0.006 + 0.042 * f), dy + 0.006 * math.cos(a), h * math.sin(a)) for a in [math.tau * j / 14 for j in range(14)]])
        rows.append([Vector(rows[-1][0]).lerp(Vector(rows[-1][7]), 0.5)] * 14)
        bow.append(k.grid(rows, mat, "wing", close_u=True, smooth=60))
    bow = k.join(bow, "bowtie")
    bow.data.transform(Matrix.Translation((0, y, z)) @ Matrix.Rotation(0.25, 4, "X") @ Matrix.Scale(size, 4))
    return bow


def hatch():
    """Hatch, who cracks crates at the mech bay counter. Knit beanie, copper
    plait, quilted vest over a thermal top, ear defenders round the neck."""
    b = v.Body(0.0, v.head_shape(jaw=0.93, chin=-0.004, nose=0.80, nose_len=-0.002, cheeks=0.006, brow=-0.004, lips=1.3),
               (0.72, 0.42, 0.29), (0.19, 0.075, 0.025), (0.06, 0.16, 0.09), shaved=True)
    b.ears(0.9)
    quilt = v.fabric("quilt", (0.42, 0.145, 0.022), 0.0008, 0.35, 0.45, rough=0.62)
    lining = v.fabric("lining", (0.035, 0.040, 0.050))
    waffle = v.knit("waffle", (0.33, 0.31, 0.27), 0.004)
    wool = v.knit("wool", (0.040, 0.105, 0.115), 0.007)
    duck = v.fabric("duck", (0.115, 0.105, 0.085), 0.0012, 0.5, 0.5, twill=True, stain=0.3)
    copper = v.hair_material("hair", (0.235, 0.078, 0.022), 2.0)
    dark = v.leather("dark", (0.04, 0.026, 0.018))
    steel = v.metal("steel", (0.35, 0.35, 0.36))
    yellow = v.flat("shell", (0.55, 0.36, 0.02), 0.35)
    black = v.flat("black", (0.018, 0.018, 0.019), 0.6)
    top = b.add(shirt(b, waffle, 0.900, neck=1.485, loose=0.004, arm_loose=0.007, fold=0.006, seed=5, keep=lambda c, a: a > 0.3 or c.z > 1.38 or c.z < 1.06 or (abs(c.x) > 0.115 and c.z > 1.16) or (c.y < -0.05 and abs(c.x) < 0.09)))
    pants = b.add(trousers(b, duck, 0.020, 0.009, seed=3))
    boots(b, dark, v.flat("sole", (0.02, 0.018, 0.017), 0.85), dark, 0.0)
    cuffs(b, b.suit, waffle, 0.895, 0.060, 0.009, 0.0008)
    # Quilted rolls: the cloth swells between the stitched lines.
    roll = lambda c, a: 0.012 + 0.017 * abs(math.sin(math.pi * (c.z - 1.02) / 0.066)) ** 0.6
    vest = b.add(v.grow(b, lambda c, a: a < (0.5 if c.z < 1.24 else 2), roll, 0.003, quilt, 0.006, 3,
                        [((0, 0, 1.000), DOWN, False), ((0, 0.0, 1.462), (0, -0.25, 0.97), False)] + armholes(0.168), 2, "vest"))
    sh = v.Shell([v.copy_part(top, lambda c, w: v.arm_share(w) < 0.5, "t"), vest, pants])
    tree = v.tree_of([top, vest])
    parts = [v.strap(tree, [(0, -0.2, 1.010), (0, -0.2, 1.15), (0, -0.2, 1.30), (0, -0.2, 1.425)], 0.020, black, 0.004, 0.001, 24, "zip"),
             k.box((0.007, 0.004, 0.022), sh.at(0, 1.385, 0.012), steel, 0.001, 1), sh.belt(1.004, 0.030, 0.002, wool, 0.010)]
    for s in (-1, 1):
        parts.append(sh.sheet(lambda q, s=s: tuple(sorted((s * (0.42 + 0.10 * q), s * (0.47 + 0.10 * q)))), 1.17, 1.06, 0.004, black, 3, 8, 0.003, name="pocket zip"))
    # Stand collar, then the ear defenders resting on it.
    stand = []
    for h, o in ((0.0, 0.010), (0.0, 0.030), (0.020, 0.040), (0.038, 0.031), (0.040, 0.027), (0.058, 0.036), (0.074, 0.026), (0.078, 0.016), (0.060, 0.010), (0.02, 0.006)):
        row = []
        for i in range(41):
            t = 0.16 + (math.tau - 0.32) * i / 40
            row.append(Vector((0, 0.010, 1.462 + h - 0.022 * (0.5 + 0.5 * math.cos(t)))) + Vector((math.sin(t) * (0.062 + o), -math.cos(t) * (0.064 + o), 0)))
        stand.append(row)
    parts.append(k.grid(stand, quilt, "stand", smooth=60))
    worn(b, *parts)
    muffs = [k.tube([(0.112 * math.cos(a) * 0.95, 0.020 + 0.115 * math.sin(a), 1.520 - 0.012 * math.sin(a)) for a in [math.pi * (i / 12) for i in range(13)]], 0.0055, black, 8)]
    for s in (-1, 1):
        cup = k.join([k.lathe([(0, 0.030), (0.022, 0.029), (0.030, 0.020), (0.031, 0.004), (0, 0.004)], 20, yellow), k.lathe([(0.030, 0.004), (0.033, 0.0), (0.030, -0.010), (0.018, -0.012), (0, -0.010)], 20, black)], "cup")
        d = Vector((s * 0.80, -0.55, 0.05)).normalized()
        cup.data.transform(Matrix.Translation((s * 0.098, -0.040, 1.500)) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4() @ Matrix.Scale(1.2, 4, (0, 1, 0)))
        muffs.append(cup)
    worn(b, *muffs)
    # Hair, plait over the left shoulder, beanie.
    line = hairline(1.750, 1.690, 1.600, 0.02)
    under = lambda c: min(line(c), (1.752 - c.z) / 0.01)
    b.add(v.rigid(v.scalp(b, under, 0.007, copper, 4), "Head", b))
    side = Vector((0.075, 0.075, 1.600))
    roots = [(c, (side - c).normalized() * 2, 0.07, 0.012, 0.005, 0.0) for c in v.scatter(b, lambda c: min(under(c), (c.z - 1.60) / 0.01), 70, 3, 0.0085)]
    b.add(v.rigid(v.lock_hair(b, roots, copper, 3), "Head", b))
    path = [Vector(p) for p in ((0.062, 0.070, 1.612), (0.098, 0.045, 1.565), (0.118, -0.030, 1.525), (0.112, -0.105, 1.470), (0.100, -0.150, 1.400), (0.094, -0.168, 1.320), (0.092, -0.172, 1.250))]
    plait = []
    n = 13
    for i in range(n):
        f = i / (n - 1) * (len(path) - 1)
        j = min(int(f), len(path) - 2)
        p = path[j].lerp(path[j + 1], f - j)
        d = (path[j + 1] - path[j]).normalized()
        across = d.cross(Vector((0, -1, 0.3))).normalized()
        w = 0.0165 * (1 - 0.45 * i / n)
        for s in (-1, 1):
            knob = k.lathe([(0, -0.026), (w * 0.6, -0.018), (w * 0.85, 0), (w * 0.55, 0.017), (0, 0.024)], 9, copper)
            knob.data.transform(Matrix.Translation(p + across * s * w * 0.42) @ (d + across * s * -0.75).to_track_quat("Z", "Y").to_matrix().to_4x4())
            plait.append(knob)
    end = path[-1]
    plait.append(k.lathe([(0.0095, -0.007), (0.0115, 0), (0.0095, 0.007)], 12, wool, end + Vector((0, 0, -0.008))))
    plait.append(k.lathe([(0, 0.0), (0.008, -0.004), (0.011, -0.022), (0.006, -0.042), (0, -0.052)], 10, copper, end + Vector((0, 0, -0.010))))
    worn(b, k.join(plait, "plait"))
    prof = [(1.012, 1.735, 0.012), (1.03, 1.738, 0.016), (1.03, 1.752, 0.018), (1.03, 1.772, 0.017), (1.0, 1.779, 0.012), (1.0, 1.782, 0.010)]
    rows = []
    for _, z, o in prof:
        rows.append([v.head_at(b, math.tau * i / 48, z - 0.024 * (0.5 - 0.5 * math.cos(math.tau * i / 48)), o + 0.0012 * math.cos(i * math.pi)) for i in range(48)])
    top_c = Vector((0, 0.012, 1.838))
    ring = rows[-1]
    for f in (0.2, 0.45, 0.68, 0.86, 0.97, 1.0):
        row = []
        for i, p in enumerate(ring):
            q = p.lerp(Vector((top_c.x, top_c.y, p.z)), 1 - math.cos(f * math.pi / 2))
            q.z = p.z + (top_c.z - p.z) * math.sin(f * math.pi / 2)
            row.append(q + noise.noise_vector(q * 22) * 0.004 * (1 - f))
        rows.append(row)
    held(b, "Head", k.grid(rows, wool, "beanie", close_u=True, smooth=70))
    return b


def pip():
    """Pip, the prize clerk at the arcade. Young, tousled fair hair, green
    dealer's visor, candy-striped shirt, black waistcoat, a roll of tickets."""
    b = v.Body(-0.4, v.head_shape(jaw=0.96, chin=-0.006, nose=0.78, nose_len=-0.004, cheeks=0.007, brow=-0.004, length=0.975, lips=1.1),
               (0.70, 0.45, 0.33), (0.20, 0.12, 0.05), (0.09, 0.055, 0.02), shaved=True)
    b.ears(1.08)
    candy = v.fabric("candy", (0.62, 0.58, 0.53), 0.0009, 0.1, 0.2, stripes=((0.46, 0.040, 0.060), 0.021, 0.0105, 0))
    vest_ = v.fabric("vest", (0.026, 0.026, 0.034), 0.0010, 0.25, 0.2)
    gold = v.fabric("trim", (0.50, 0.33, 0.06), 0.0009, 0.1, 0.1, rough=0.5)
    teal = v.fabric("teal", (0.015, 0.24, 0.22), 0.0008, 0.1, 0.1, rough=0.45)
    pants_ = v.fabric("pants", (0.050, 0.055, 0.085), twill=True)
    green = v.flat("visor", (0.012, 0.23, 0.085), 0.12)
    brass = v.metal("brass", v.BRASS)
    fair = v.hair_material("hair", (0.34, 0.215, 0.085), 1.7)
    shoe = v.leather("shoe", (0.10, 0.022, 0.022), 0.4)
    top = b.add(shirt(b, candy, 0.900, neck=1.482, loose=0.005, arm_loose=0.015, fold=0.007, seed=8, keep=lambda c, a: a > 0.3 or c.z > 1.36 or (abs(c.x) > 0.098 and c.z > 1.16) or (c.y < -0.05 and c.z > 1.17 and abs(c.x) < 0.09)))
    cuffs(b, b.suit, candy, 0.893, 0.048, 0.013)
    pants = b.add(trousers(b, pants_, 0.013, 0.005, taper=0.008))
    boots(b, shoe, v.flat("sole", (0.5, 0.48, 0.44), 0.7), v.flat("lace", (0.5, 0.48, 0.44), 0.8), -0.4)
    neck = collar(b, 1.484, 0.032, 0.005, 0.011, candy, 0.16, points=0.020)
    worn(b, neck)
    vest = b.add(v.grow(b, lambda c, a: a < (0.5 if c.z < 1.24 else 2), lambda c, a: 0.013 + 0.012 * min(1, max(0, (1.06 - c.z) / 0.06)), 0.003, vest_, 0.004, 3,
                        [((0, 0, 0.965), DOWN, False), ((0, 0.0, 1.466), (0, -0.25, 0.97), False)] + vee(1.180, 0.078, 1.45) + armholes(0.152), 1, "vest"))
    sh = v.Shell([v.copy_part(top, lambda c, w: v.arm_share(w) < 0.5, "t"), vest, pants])
    tree = v.tree_of([top, vest, neck])
    parts = [bow_tie(teal, size=1.15)]
    for s in (-1, 1):
        path = [(s * 0.003, -0.2, 0.985), (s * 0.004, -0.2, 1.170), (s * 0.040, -0.2, 1.300), (s * 0.074, -0.12, 1.435), (s * 0.084, -0.02, 1.49)]
        parts.append(v.strap(tree, path, 0.011, gold, 0.003, 0.003, 30, "trim"))
        parts.append(sh.sheet(lambda q, s=s: tuple(sorted((s * 0.36, s * 0.84))), 1.085, 1.070, 0.006, gold, 10, 2, 0.003, name="welt"))
    for i in range(4):
        parts.append(v.button(sh.frame(0.06, 1.150 - i * 0.045, 0.005), 0.0072, brass))
    # Star badge, and the ticket roll on the hip with its loose tail.
    star = k.extrude_outline([(math.sin(a) * r, math.cos(a) * r) for a, r in [(math.pi * i / 5, 0.022 if i % 2 == 0 else 0.0098) for i in range(10)]], 0.004, brass)
    k.bake_transform(star)
    size = star.data.vertices
    flat_axis = min(range(3), key=lambda ax: max(q.co[ax] for q in size) - min(q.co[ax] for q in size))
    if flat_axis == 2:
        star.data.transform(Matrix.Rotation(math.pi / 2, 4, "X"))
    star.data.transform(sh.frame(-0.52, 1.315, 0.004))
    parts.append(star)
    ticket = v.fabric("ticket", (0.62, 0.30, 0.055), 0.0008, 0.05, 0.1, stripes=((0.35, 0.10, 0.02), 0.030, 0.0025, 2))
    roll = k.join([k.lathe([(0.012, -0.013), (0.040, -0.013), (0.041, 0.0), (0.040, 0.013), (0.012, 0.013)], 28, ticket), k.lathe([(0, -0.016), (0.012, -0.016), (0.012, 0.016), (0, 0.016)], 14, brass)], "tickets")
    roll.data.transform(sh.frame(0.95, 0.985, 0.030) @ Matrix.Rotation(math.pi / 2, 4, "X"))
    parts.append(roll)
    parts.append(sh.sheet(lambda q: (0.90 + 0.10 * q, 1.06 + 0.10 * q), 0.975, 0.800, 0.020, ticket, 3, 16, 0.0015, lambda a, c: 0.012 * math.sin(c * 5), "tail"))
    worn(b, *parts)
    line = hairline(1.744, 1.690, 1.600, 0.02)
    crop_hair(b, line, fair, 31, 190, 0.062, 0.0150, 0.016, 0.010, lambda c: (c.x * 8 + 0.35, -0.55 if c.y < 0.0 else 0.45, 0.8 if c.z > 1.775 else -0.55), gap=0.0085, droop=0.05)
    # Visor: a band and a clear green brim.
    rows = []
    for h, o in ((-0.013, 0.011), (-0.013, 0.0165), (0.013, 0.0165), (0.013, 0.011)):
        rows.append([v.head_at(b, math.tau * i / 44, 1.744 + h - 0.016 * (0.5 - 0.5 * math.cos(math.tau * i / 44)), o) for i in range(44)])
    band = k.grid(rows, teal, "visor band", close_u=True)
    rows = []
    for f in (0, 0.2, 0.45, 0.7, 0.9, 1.0):
        row = []
        for i in range(29):
            t = -1.15 + 2.30 * i / 28
            p = v.head_at(b, t, 1.738, 0.015)
            reach = 0.074 * math.cos(t / 1.15 * math.pi / 2) ** 0.55
            d = Vector((math.sin(t) * 0.75, -math.cos(t), 0)).normalized()
            row.append(p + d * reach * f + Vector((0, 0, -0.022 * f * f - 0.018 * (abs(t) / 1.15) ** 2 * f)))
        rows.append(row)
    brim = k.grid(rows, green, "brim", smooth=70)
    k.modifier(brim, "SOLIDIFY", thickness=0.0028, offset=0)
    held(b, "Head", band, brim)
    return b


VENDORS = {"gearhead": gearhead, "tally": tally, "bobbin": bobbin, "kenji": kenji, "sarge": sarge, "hatch": hatch, "pip": pip}


def main():
    draft = sys.argv[1] == "--draft"
    name = sys.argv[2 if draft else 1]
    k.reset(4)
    b = VENDORS[name]()
    if not draft:
        v.finish(b, name, sys.argv[2])
        return
    from PIL import Image
    path = sys.argv[3]
    head = len(sys.argv) > 4
    v.trim_budget(b, {})
    print("TRIANGLES", sum(k.triangles(o) for o in b.parts), {o.name: k.triangles(o) for o in b.parts if k.triangles(o) > 900})
    views = [(-0.25, -1), (0.85, -0.75), (0.5, 0.95)] if not head else [(-0.12, -1), (0.9, -0.55), (-0.75, 0.75)]
    shots = []
    for i, (x, y) in enumerate(views):
        d = Vector((x, y, 0)).normalized()
        look = Vector((0, 0, 1.63 if head else 1.12))
        eye = look + d * (0.62 if head else 2.3) + Vector((0, 0, 0.06 if head else 0.25))
        p = "%s.%d.png" % (path, i)
        k.preview(b.parts, p, eye, look, (480, 560) if head else (480, 760), 6, 50, not head)
        shots.append(Image.open(p).convert("RGB"))
        os.remove(p)
    w = sum(s.width for s in shots)
    out = Image.new("RGB", (w, shots[0].height))
    x = 0
    for s in shots:
        out.paste(s, (x, 0))
        x += s.width
    out.save(path)


main()
