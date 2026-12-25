"""Car wrecks: `car_sedan` and `car_hatch`. Pressed body with real openings,
stripped cabin, engine bay, lamps, bumpers and trim. No wheels: the game puts
the separate `wheel` model on the hubs, so single wheels can be missing.

Origin on the ground at the car's centre, front is +X. Wheel centres x +-1.35,
y +-0.78, radius 0.34. Underside at 0.22 with corners at x +-2.10, y +-0.82."""
import math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
import prop_kit as k
from mathutils import Matrix, Vector

STEM = sys.argv.pop(1)
HATCH = STEM == "car_hatch"
k.reset()
paint = k.painted("paint", (0.60, 0.60, 0.60), rust=0.66, wear=0.75, rough=0.5, dust=0.6, chalk=0.5)
rusty = k.rusted_through("rusty", 0.5)
black = k.plastic("black", (0.03, 0.03, 0.032), 0.75, 0.7)
under = k.rusted_through("under", 0.15)
chrome = k.steel("chrome", (0.46, 0.45, 0.43), 0.3, 0.55)
iron = k.steel("iron", (0.16, 0.155, 0.15), 0.55, 0.5)
vinyl = k.cloth("vinyl", (0.115, 0.085, 0.062), dirt=0.7, tintable=False)
foam = k.plastic("foam", (0.42, 0.32, 0.17), 0.95, 0.6)
lens = k.glass("lens", (0.40, 0.42, 0.40), 0.9)
red = k.plastic("red", (0.28, 0.018, 0.012), 0.25, 0.6)
amber = k.plastic("amber", (0.42, 0.13, 0.015), 0.25, 0.6)
pane = k.glass("pane", (0.055, 0.075, 0.075), 0.9)
crazed = k.plastic("crazed", (0.40, 0.45, 0.44), 0.45, 0.6)
parts = []


def add(ob):
    parts.append(ob)
    return ob


def both(ob):
    parts.extend((ob, k.mirror_y(ob)))
    return ob


def smooth_curve(xs, table):
    """Cubic through the station table (first column x)."""
    t = np.array(table, float)
    out = []
    for c in range(1, t.shape[1]):
        m = np.gradient(t[:, c], t[:, 0])
        i = np.clip(np.searchsorted(t[:, 0], xs) - 1, 0, len(t) - 2)
        h = t[i + 1, 0] - t[i, 0]
        u = (xs - t[i, 0]) / h
        out.append((2*u**3 - 3*u**2 + 1) * t[i, c] + (u**3 - 2*u**2 + u) * h * m[i] + (-2*u**3 + 3*u**2) * t[i + 1, c] + (u**3 - u**2) * h * m[i + 1])
    return np.array(out).T


# ------------------------------------------------------------- lower body
#            x      half width, underside, shoulder height, crown
if HATCH:
    STATIONS = [(-2.02, 0.70, 0.36, 0.90, 0.02), (-1.97, 0.775, 0.27, 0.955, 0.02), (-1.75, 0.808, 0.23, 0.97, 0.02), (-1.35, 0.82, 0.22, 0.965, 0.02),
                (-0.5, 0.825, 0.22, 0.95, 0.02), (0.5, 0.825, 0.22, 0.94, 0.02), (1.05, 0.82, 0.22, 0.925, 0.035), (1.45, 0.812, 0.22, 0.88, 0.045),
                (1.82, 0.79, 0.24, 0.80, 0.045), (2.00, 0.74, 0.30, 0.71, 0.03), (2.07, 0.65, 0.38, 0.62, 0.01)]
else:
    STATIONS = [(-2.12, 0.66, 0.42, 0.80, 0.01), (-2.07, 0.745, 0.32, 0.865, 0.02), (-1.85, 0.80, 0.24, 0.905, 0.03), (-1.35, 0.822, 0.22, 0.925, 0.03),
                (-0.6, 0.83, 0.22, 0.925, 0.02), (0.5, 0.83, 0.22, 0.92, 0.02), (1.0, 0.822, 0.22, 0.91, 0.035), (1.45, 0.812, 0.22, 0.88, 0.045),
                (1.85, 0.785, 0.24, 0.82, 0.045), (2.06, 0.73, 0.31, 0.74, 0.03), (2.12, 0.64, 0.40, 0.65, 0.01)]
xs = np.concatenate([np.linspace(STATIONS[0][0], STATIONS[1][0], 4)[:-1], np.linspace(STATIONS[1][0], STATIONS[-2][0], 40), np.linspace(STATIONS[-2][0], STATIONS[-1][0], 4)[1:]])
rows = []
for x, (w, zb, zt, cr) in zip(xs, smooth_curve(xs, STATIONS)):
    mid = zb + (zt - zb) * 0.52
    half = [(0, zb), (w * 0.55, zb), (w - 0.09, zb + 0.005), (w - 0.035, zb + 0.045), (w - 0.012, zb + 0.12), (w - 0.002, (zb + mid) / 2 + 0.03),
            (w, mid), (w + 0.006, mid + 0.035), (w - 0.004, mid + 0.07), (w - 0.012, zt - 0.10), (w - 0.03, zt - 0.045), (w - 0.06, zt - 0.012),
            (w - 0.11, zt + 0.004), (w * 0.62, zt + cr * 0.75), (w * 0.3, zt + cr), (0, zt + cr * 1.05)]
    ring = [(x, y, z) for y, z in half] + [(x, -y, z) for y, z in reversed(half[1:-1])]
    rows.append(ring)
import bmesh, bpy
bm = bmesh.new()
vs = [[bm.verts.new(p) for p in r] for r in rows]
n = len(vs[0])
for a, b in zip(vs, vs[1:]):
    for i in range(n):
        bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
bm.faces.new(vs[0]); bm.faces.new(list(reversed(vs[-1])))
body = k._from_bmesh("body", bm, paint, (0, 0, 0), (0, 0, 0))

CAB = (-1.62, 0.86) if HATCH else (-1.02, 0.86)
BAY = (1.02, 1.93)
k.cut(body, k.box((CAB[1] - CAB[0], 1.40, 1.4), ((CAB[0] + CAB[1]) / 2, 0, 0.36 + 0.7), bevel=0.05))
k.cut(body, k.box((BAY[1] - BAY[0], 1.26, 1.0), ((BAY[0] + BAY[1]) / 2, 0, 0.34 + 0.5), bevel=0.05))
for x in (-1.35, 1.35):
    for s in (-1, 1):
        k.cut(body, k.cyl(0.405, 0.42, (x, s * 0.70, 0.36), seg=40, rot=(math.pi / 2, 0, 0)))
        k.cut(body, k.box((0.80, 0.42, 0.34), (x, s * 0.70, 0.18), bevel=0))
# Door gaps, boot and fuel flap gaps: real 9 mm grooves.
DOORS = (0.80, -0.22, -0.98) if not HATCH else (0.80, -0.42)
for s in (-1, 1):
    for x in DOORS:
        k.cut(body, k.box((0.010, 0.06, 0.60), (x, s * 0.83, 0.66), bevel=0))
    k.cut(body, k.box((DOORS[0] - DOORS[-1], 0.06, 0.010), ((DOORS[0] + DOORS[-1]) / 2, s * 0.83, 0.365), bevel=0))
    k.cut(body, k.box((0.010, 0.10, 0.3), (0.985, s * 0.80, 0.86), bevel=0))
if not HATCH:
    k.cut(body, k.box((0.010, 1.34, 0.06), (-1.12, 0, 0.955), bevel=0))
    for s in (-1, 1):
        k.cut(body, k.box((0.95, 0.010, 0.06), (-1.60, s * 0.665, 0.935), bevel=0))
body.data.materials.clear(); body.data.materials.append(paint)
# Knocks: a pushed-in rear door, a crumpled corner.
k.modifier(body, "TRIANGULATE")
k.dent(body, (-0.62, 0.84, 0.62), 0.42, 0.050, (0, -1, 0.1))
k.dent(body, (2.05, -0.62, 0.62), 0.50, 0.11, (-1, 0.5, 0.05))
k.dent(body, (-1.9, -0.8, 0.72), 0.30, 0.045, (0.4, 1, 0))
k.shade(body, 32)
add(body)

# -------------------------------------------------------------- greenhouse
#        height, rear x, front x, half width, corner squareness
if HATCH:
    LEVELS = [(0.90, -1.90, 1.00, 0.765), (1.00, -1.86, 0.87, 0.745), (1.18, -1.74, 0.62, 0.700), (1.33, -1.62, 0.36, 0.655), (1.395, -1.52, 0.20, 0.61), (1.425, -1.36, 0.02, 0.52)]
else:
    LEVELS = [(0.88, -1.40, 1.02, 0.765), (0.98, -1.27, 0.88, 0.745), (1.16, -1.04, 0.62, 0.695), (1.31, -0.84, 0.38, 0.645), (1.375, -0.72, 0.23, 0.60), (1.405, -0.54, 0.05, 0.50)]


def greenhouse(inset, top_drop):
    loops = []
    for z, x0, x1, w in LEVELS:
        cx, hx, w = (x0 + x1) / 2, (x1 - x0) / 2 - inset * 1.25, w - inset
        ring = []
        for i in range(56):
            a = math.tau * i / 56
            c, s = math.cos(a), math.sin(a)
            e = 2 / 7.0
            ring.append((cx + hx * math.copysign(abs(c) ** e, c), w * math.copysign(abs(s) ** e, s), z - (top_drop if z > 1.3 else 0)))
        loops.append(ring)
    bm = bmesh.new()
    vs = [[bm.verts.new(p) for p in r] for r in loops]
    for a, b in zip(vs, vs[1:]):
        for i in range(56):
            bm.faces.new((a[i], a[(i + 1) % 56], b[(i + 1) % 56], b[i]))
    bm.faces.new(list(reversed(vs[0]))); 
    # A gently crowned roof instead of one flat cap.
    mid = bm.verts.new((sum(p[0] for p in loops[-1]) / 56, 0, LEVELS[-1][0] + 0.022 - top_drop))
    for i in range(56):
        bm.faces.new((vs[-1][i], vs[-1][(i + 1) % 56], mid))
    return k._from_bmesh("roof", bm, paint, (0, 0, 0), (0, 0, 0), 40)


top = greenhouse(0.0, 0.0)
k.cut(top, greenhouse(0.045, 0.035))
k.cut(top, k.box((4, 3, 0.4), (0, 0, 0.72), bevel=0))
# Side windows as sloped outlines cut straight through both sides.
if HATCH:
    WINDOWS = [[(0.72, 0.985), (-0.37, 0.985), (-0.37, 1.325), (0.27, 1.325)], [(-0.47, 0.985), (-1.50, 1.005), (-1.38, 1.325), (-0.47, 1.325)]]
else:
    WINDOWS = [[(0.72, 0.965), (-0.17, 0.965), (-0.17, 1.305), (0.27, 1.305)], [(-0.27, 0.965), (-0.99, 0.975), (-0.72, 1.305), (-0.27, 1.305)]]
for outline in WINDOWS:
    k.cut(top, k.extrude_outline(outline, 3.0, bevel=0.028))


def screen(z0, z1, w0, w1, x, depth):
    return k.extrude_outline([(-w0, z0), (w0, z0), (w1, z1), (-w1, z1)], depth, bevel=0.03, axis="X", loc=(x, 0, 0))


k.cut(top, screen(0.975, 1.315, 0.665, 0.565, 1.02, 1.32))
k.cut(top, screen(1.00, 1.30, 0.64, 0.56, -1.95 if HATCH else -1.40, 0.72 if HATCH else 1.10))
top.data.materials.clear(); top.data.materials.append(paint)
k.modifier(top, "TRIANGULATE")
k.modifier(top, "SUBSURF", levels=1, render_levels=1, subdivision_type="SIMPLE")
k.dent(top, (-0.35, 0.18, 1.42), 0.48, 0.055)
k.shade(top, 32)
add(top)


def face(points, mat, thick=0.008):
    """A flat or folded pane through 4 corners (rows of 2)."""
    p = [Vector(q) for q in points]
    g = k.grid([[p[0].lerp(p[1], u / 6) .lerp(p[2].lerp(p[3], u / 6), v / 4) for u in range(7)] for v in range(5)], mat)
    k.modifier(g, "SOLIDIFY", thickness=thick, offset=0)
    return g


# Windscreen: crazed white, sagging in, with a fist-sized hole. Rear screen:
# one jagged half left. A side window wound halfway up.
ws = face([(0.905, -0.66, 0.975), (0.905, 0.66, 0.975), (0.375, -0.57, 1.315), (0.375, 0.57, 1.315)], crazed)
k.modifier(ws, "SUBSURF", levels=2, render_levels=2, subdivision_type="SIMPLE")
k.dent(ws, (0.62, 0.22, 1.16), 0.34, 0.075, (-0.6, 0, -0.8))
k.cut(ws, k.extrude_outline([(0.10, 1.10), (0.21, 1.06), (0.31, 1.13), (0.36, 1.20), (0.25, 1.23), (0.20, 1.29), (0.13, 1.21), (0.05, 1.19)], 2, axis="X", bevel=0, loc=(0.6, 0, 0)))
ws.data.materials.clear(); ws.data.materials.append(crazed)
add(ws)
rx = (-1.815, -1.675) if HATCH else (-1.245, -0.865)
rear = [(rx[0], -0.63, 1.0), (rx[0], 0.63, 1.0), (rx[1], -0.55, 1.30), (rx[1], 0.55, 1.30)]
rw = face(rear, pane)
k.cut(rw, k.extrude_outline([(-0.05, 0.9), (0.8, 0.9), (0.8, 1.4), (0.22, 1.4), (0.12, 1.24), (0.20, 1.17), (0.02, 1.09)], 3, axis="X", bevel=0, loc=(-1.4, 0, 0)))
rw.data.materials.clear(); rw.data.materials.append(pane)
add(rw)
fz = 1.14
add(face([(0.70, 0.728, 0.96), (-0.17, 0.728, 0.96), (0.47, 0.69, fz), (-0.17, 0.69, fz)], pane))
bz = 1.305
add(face([(WINDOWS[1][0][0], -0.728, 0.96), (WINDOWS[1][1][0], -0.728, 0.97), (WINDOWS[1][3][0], -0.645, bz), (WINDOWS[1][2][0], -0.645, bz)], pane))

# ------------------------------------------------- arches, sills, underside
for x in (-1.35, 1.35):
    for s in (-1, 1):
        lip = [(x + 0.415 * math.cos(a), s * 0.822, 0.36 + 0.415 * math.sin(a)) for a in np.linspace(-0.28, math.pi + 0.28, 22)]
        add(k.tube(lip, 0.014, paint, 8, smooth_path=False))
        add(k.cyl(0.055, 0.30, (x, s * 0.53, 0.34), iron, 14, 0.01, (math.pi / 2, 0, 0)))
        add(k.cyl(0.145, 0.03, (x, s * 0.645, 0.34), under, 24, 0.006, (math.pi / 2, 0, 0)))
        add(k.cyl(0.052, 0.34, (x - 0.02, s * 0.50, 0.55), iron, 12, 0.01, (s * 0.12, 0, 0)))
    add(k.rod((x, -0.6, 0.33), (x, 0.6, 0.33), 0.032, under, 10))
add(k.tube([(1.2, 0.15, 0.24), (0.6, 0.16, 0.21), (-0.8, 0.2, 0.21), (-1.2, 0.42, 0.27), (-1.75, 0.42, 0.25), (-2.12, 0.42, 0.245)], 0.026, under, 10))
add(k.cyl(0.085, 0.46, (-0.35, 0.18, 0.235), under, 16, 0.02, (0, math.pi / 2, 0)))
for s in (-1, 1):
    add(k.box((1.80, 0.05, 0.075), (0, s * 0.795, 0.255), rusty, 0.018))
    add(k.box((1.86, 0.018, 0.036), (0.0, s * 0.836, 0.60), black, 0.007))

# ------------------------------------------------------------------- cabin
back = CAB[0]
add(k.box((1.90 if not HATCH else 2.45, 1.38, 0.03), ((back + CAB[1]) / 2, 0, 0.375), under, 0.01))
add(k.box((0.28, 1.36, 0.20), (0.80, 0, 0.86), black, 0.05, 3))
add(k.box((0.20, 0.42, 0.075), (0.71, 0.36, 0.95), black, 0.03, 3))
add(k.box((0.02, 0.32, 0.05), (0.605, 0.36, 0.945), pane, 0.004))
add(k.rod((0.72, 0.36, 0.86), (0.47, 0.36, 0.955), 0.024, black, 12))
wheel = k.tube([(0.185 * math.cos(a), 0.185 * math.sin(a), 0) for a in np.linspace(0, math.tau, 25)], 0.014, black, 8, smooth_path=False)
wheel.location, wheel.rotation_euler = (0.455, 0.36, 0.96), (0, -1.12, 0)
add(wheel)
for a in (0.5, 2.6, 4.71):
    sp = k.rod((0, 0, 0), (0.18 * math.cos(a), 0.18 * math.sin(a), 0), 0.010, black, 6)
    k.bake_transform(sp); sp.location, sp.rotation_euler = (0.455, 0.36, 0.96), (0, -1.12, 0)
    add(sp)
for s, lean in ((1, -0.28), (-1, -0.62)):
    add(k.box((0.50, 0.50, 0.15), (0.14, s * 0.36, 0.53), vinyl, 0.05, 3, (0, -0.10, 0)))
    add(k.box((0.13, 0.48, 0.56), (-0.17 + (lean + 0.28) * 0.35, s * 0.36, 0.83 + (lean + 0.28) * 0.12), vinyl, 0.05, 3, (0, lean, 0)))
    add(k.box((0.07, 0.24, 0.15), (-0.29 + (lean + 0.28) * 0.75, s * 0.36, 1.155 + (lean + 0.28) * 0.35), vinyl, 0.03, 3, (0, lean, 0)))
    add(k.box((0.44, 0.40, 0.05), (0.14, s * 0.36, 0.42), iron, 0.01))
add(k.box((0.03, 0.17, 0.13), (-0.090, 0.42, 0.78), foam, 0.012, 2, (0.4, -0.28, 0)))
bx = -0.70 if not HATCH else -0.90
add(k.box((0.46, 1.24, 0.17), (bx, 0, 0.51), vinyl, 0.05, 3))
add(k.box((0.14, 1.22, 0.50), (bx - 0.25, 0, 0.77), vinyl, 0.05, 3, (0, -0.30, 0)))
add(k.rod((0.20, 0.03, 0.42), (0.15, 0.03, 0.66), 0.011, iron, 8)); add(k.cyl(0.022, 0.04, (0.148, 0.03, 0.68), black, 10, 0.012))

# -------------------------------------------------------------- engine bay
add(k.box((0.52, 0.40, 0.34), (1.44, 0.0, 0.56), iron, 0.02))
add(k.box((0.48, 0.20, 0.085), (1.44, 0.02, 0.765), rusty, 0.02, 3))
for i in range(4):
    add(k.cyl(0.015, 0.05, (1.27 + i * 0.115, 0.02, 0.82), black, 8, 0.003))
    add(k.tube([(1.27 + i * 0.115, 0.02, 0.84), (1.27 + i * 0.115, 0.12, 0.86), (1.30 + i * 0.03, 0.25, 0.76)], 0.006, black, 5))
add(k.cyl(0.145, 0.075, (1.36, -0.27, 0.80), black, 24, 0.015))
add(k.box((0.05, 0.92, 0.36), (1.85, 0, 0.55), iron, 0.01))
for i in range(5):
    add(k.box((0.012, 0.86, 0.012), (1.822, 0, 0.42 + i * 0.065), chrome, 0.003, 1))
add(k.cyl(0.075, 0.06, (1.72, 0.02, 0.58), iron, 18, 0.01, (0, math.pi / 2, 0)))
for a in range(4):
    add(k.box((0.012, 0.035, 0.24), (1.78, 0.02, 0.58), black, 0.004, 1, (a * math.pi / 4, 0, 0)))
add(k.box((0.22, 0.16, 0.17), (1.18, 0.45, 0.66), black, 0.012))
add(k.tube([(1.60, 0.16, 0.74), (1.72, 0.26, 0.78), (1.83, 0.30, 0.71)], 0.028, black, 10))
if HATCH:
    pass   # the bonnet is gone
else:
    # Bonnet sprung open on its hinges.
    hx = np.linspace(0, 0.98, 9)
    hood = k.grid([[(x, w * (0.665 - 0.03 * x), 0.035 * (1 - (w * 1.0) ** 2) - 0.045 * x * x + 0.008 * (abs(w) > 0.35 and abs(w) < 0.65)) for w in np.linspace(-1, 1, 17)] for x in hx], paint)
    k.modifier(hood, "SOLIDIFY", thickness=0.022, offset=-1)
    k.dent(hood, (0.75, -0.3, 0.0), 0.36, 0.05, (0, 0, 1))
    k.shade(hood, 35)
    hood.location, hood.rotation_euler = (1.0, 0, 0.935), (0, -0.42, 0)
    add(hood)
    add(k.rod((1.80, 0.55, 0.72), (1.70, 0.50, 1.215), 0.008, iron, 6))

# -------------------------------------------------------------- front, rear
fx = STATIONS[-1][0]
bx0 = STATIONS[0][0]


def bumper(x, sign, z, mat, sag=0.0):
    path = [(x - sign * 0.30, -0.835, z), (x - sign * 0.10, -0.825, z), (x + sign * 0.03, -0.70, z), (x + sign * 0.065, -0.35, z), (x + sign * 0.075, 0, z),
            (x + sign * 0.065, 0.35, z), (x + sign * 0.03, 0.70, z), (x - sign * 0.10, 0.825, z), (x - sign * 0.30, 0.835, z)]
    sec = [(-0.02, -0.062), (0.018, -0.056), (0.030, -0.030), (0.026, 0), (0.030, 0.030), (0.018, 0.056), (-0.02, 0.062)]
    rows = []
    for i, p in enumerate(path):
        a, b = Vector(path[max(0, i - 1)]), Vector(path[min(len(path) - 1, i + 1)])
        t = (b - a).normalized()
        nrm = Vector((t.y, -t.x, 0)) * sign
        rows.append([Vector(p) + nrm * u + Vector((0, 0, v - sag * p[1])) for u, v in sec])
    g = k.grid(rows, mat)
    k.modifier(g, "SOLIDIFY", thickness=0.006, offset=-1)
    k.modifier(g, "SUBSURF", levels=1, render_levels=1)
    return k.shade(g, 45)


add(bumper(fx, 1, 0.41, chrome, 0.05))
add(bumper(bx0, -1, 0.45, chrome if not HATCH else black))
for s in (-1, 1):
    for x, sg, z in ((fx, 1, 0.41), (bx0, -1, 0.45)):
        add(k.box((0.12, 0.05, 0.05), (x, s * 0.42, z), iron, 0.006))
# Grille and lamp pods, seated in dark recesses.
gx = fx - 0.018
add(k.box((0.05, 0.92, 0.135), (gx + 0.008, 0, 0.565), black, 0.012))
for i in range(6):
    if i != 2:   # one slat snapped off
        add(k.box((0.022, 0.86, 0.009), (gx + 0.038, 0, 0.513 + i * 0.021), chrome, 0.003, 1))
add(k.box((0.03, 0.08, 0.05), (gx + 0.045, 0, 0.565), chrome, 0.012))
for s in (-1, 1):
    y = s * 0.565
    add(k.box((0.09, 0.225, 0.155), (gx - 0.012, y, 0.567), chrome, 0.02, 3, (0, 0, -s * 0.10)))
    add(k.box((0.09, 0.195, 0.125), (gx - 0.003, y, 0.567), black, 0.018, 3, (0, 0, -s * 0.10)))
    if s > 0:
        add(k.lathe([(0, 0.022), (0.03, 0.020), (0.052, 0.010), (0.058, 0), (0.05, -0.03), (0, -0.03)], 24, lens, (gx + 0.044, y, 0.567), (0, math.pi / 2, 0)))
    else:   # smashed: bare bowl and a loose bulb
        add(k.lathe([(0.058, 0.0), (0.050, -0.02), (0.02, -0.045), (0, -0.045)], 20, chrome, (gx + 0.046, y, 0.567), (0, math.pi / 2, 0)))
        add(k.cyl(0.010, 0.035, (gx + 0.03, y, 0.567), lens, 8, 0.004, (0, math.pi / 2, 0)))
    add(k.box((0.03, 0.09, 0.035), (fx - 0.045, s * 0.69, 0.555), amber, 0.008, 2, (0, 0, -s * 0.9)))
    tz = 0.70 if not HATCH else 0.76
    add(k.box((0.05, 0.25, 0.115) if not HATCH else (0.05, 0.115, 0.27), (bx0 + 0.022, s * (0.585 if not HATCH else 0.655), tz), black, 0.012, 2, (0, 0, s * 0.14)))
    if HATCH:
        for dz, m in ((0.075, red), (-0.008, amber), (-0.09, red)):
            add(k.box((0.04, 0.095, 0.075), (bx0 + 0.004, s * 0.655, tz + dz), m, 0.010, 2, (0, 0, s * 0.14)))
    elif s > 0:
        for dy, m in ((-0.075, red), (0.005, red), (0.085, amber)):
            add(k.box((0.04, 0.074, 0.095), (bx0 + 0.004, s * 0.585 + dy, tz), m, 0.010, 2, (0, 0, s * 0.14)))
    else:
        add(k.box((0.03, 0.074, 0.095), (bx0 + 0.006, -0.51, tz), red, 0.010, 2, (0, 0, -0.14)))
    # Handles, mirrors, window drip rail.
    for x in ([DOORS[1] + 0.12, DOORS[2] + 0.12] if not HATCH else [DOORS[1] + 0.13]):
        add(k.box((0.15, 0.030, 0.026), (x, s * 0.842, 0.795), chrome, 0.009, 2))
        add(k.box((0.17, 0.014, 0.052), (x, s * 0.824, 0.79), black, 0.006, 2))
    if s > 0:
        add(k.rod((0.70, 0.76, 0.945), (0.72, 0.86, 0.985), 0.016, black, 8))
        add(k.box((0.075, 0.165, 0.105), (0.715, 0.93, 1.01), black, 0.03, 3, (0, 0, 0.15)))
        add(k.box((0.010, 0.140, 0.085), (0.677, 0.925, 1.01), chrome, 0.004, 1, (0, 0, 0.15)))
    else:
        add(k.tube([(0.70, -0.76, 0.945), (0.71, -0.84, 0.94), (0.70, -0.86, 0.86)], 0.007, black, 6))
    # On the rounded corner of each level, so the rail lies on the panel.
    def edge(level, end):
        z, x0, x1, w = level
        return ((x0 + x1) / 2 + end * (x1 - x0) / 2 * 0.93, s * (w * 0.877 + 0.003), z + 0.004)
    rail = [edge(l, 1) for l in LEVELS[1:5]] + [edge(l, -1) for l in reversed(LEVELS[1:5])]
    add(k.tube(rail, 0.0085, paint, 6, smooth_path=False))
add(k.box((0.012, 0.44, 0.105), (bx0 - 0.004, 0.0, 0.66 if not HATCH else 0.62), chrome, 0.004, 1, (0.06, 0, 0)))
add(k.box((0.03, 0.30, 0.03), (bx0 - 0.004, 0, 0.75 if not HATCH else 0.82), black, 0.008))
for y, a in ((0.30, 0.35), (-0.22, 0.55)):
    add(k.rod((0.93, y, 0.962), (0.93 - 0.30 * math.cos(a), y - 0.44 * math.sin(a) - 0.2, 1.17), 0.006, black, 6))
add(k.cyl(0.062, 0.010, (-1.62, 0.812, 0.74), rusty, 18, 0.004, (math.pi / 2, 0, 0)))
add(k.tube([(0.88, -0.60, 0.94), (0.80, -0.62, 1.28), (0.66, -0.66, 1.62)], 0.0035, chrome, 5))
ob = k.join(parts, STEM)
print("PIECES", len(parts), [round(v, 3) for v in (*np.min([v.co for v in ob.data.vertices], 0), *np.max([v.co for v in ob.data.vertices], 0))])
eye = tuple(float(v) for v in os.environ.get("EYE", "4.2,-3.6,2.1").split(","))
k.build(ob, STEM, 2048, eye, (0, 0, 0.62), tint=(0.42, 0.50, 0.52), ratios=(1.0, 0.22, 0.05), normal_size=1024)
