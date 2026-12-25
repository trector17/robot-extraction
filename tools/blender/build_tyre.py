"""Car tyres. `tyre` is a bare worn tyre; `wheel` is the same tyre on a rusty
steel rim (what the car wrecks stand on). Outer radius 0.34 m, 0.22 m wide,
origin at the centre, axle along Z (up). The game scales `tyre` up for the
bigger loose ones."""
import math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import prop_kit as k
from mathutils import Matrix

WHICH = sys.argv.pop(1)
k.reset()
R, W, BEAD = 0.34, 0.22, 0.205
h = W / 2
rub = k.rubber("rubber", (0.026, 0.026, 0.028), dust=0.75)

# Outer skin: bead, bulging sidewall with two moulded ribs, square shoulder,
# slightly crowned tread; then the hollow inside.
side = [(BEAD, 0.074), (BEAD + 0.004, 0.090), (BEAD + 0.014, 0.096), (BEAD + 0.020, 0.0935), (0.245, 0.1045), (0.249, 0.1085),
        (0.255, 0.1085), (0.259, 0.1055), (0.283, 0.1075), (0.287, 0.1105), (0.293, 0.1105), (0.297, 0.106), (0.312, 0.101),
        (0.322, 0.094), (R - 0.010, 0.084)]
tread = [(R - 0.0085, 0.060), (R - 0.008, 0.03), (R - 0.0075, 0.0)]
outer = side + tread
outer = outer + [(r, -z) for r, z in reversed(outer[:-1])]
inner = [(BEAD + 0.004, -0.066), (0.232, -0.082), (0.285, -0.088), (0.312, -0.072), (0.318, 0.0)]
inner = inner + [(r, -z) for r, z in reversed(inner[:-1])]
loop = outer + inner
body = k.lathe(loop + [loop[0]], 48, rub, name="body", smooth=32)
parts = [body]


def on_tread(ob, a, z):
    """Lay a block, modelled at the origin with X around, Y across, Z out."""
    m = Matrix.Rotation(a, 4, "Z") @ Matrix.Translation((R - (0.009 if abs(z) > 0.05 else 0.006), 0, z * 0.95)) @ Matrix(((0, 0, 1, 0), (1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
    ob.matrix_world = m
    return ob


N = 44
for i in range(N):
    a = math.tau * i / N
    step = math.tau * R / N
    for row, (z, w, skew, size) in enumerate(((-0.078, 0.036, -0.25, 0.74), (-0.033, 0.036, 0.35, 0.72), (0.033, 0.036, -0.35, 0.72), (0.078, 0.036, 0.25, 0.74))):
        b = k.box((step * size, w, 0.013), mat=rub, bevel=0.002, seg=1, rot=(0, 0, skew))
        k.bake_transform(b)
        parts.append(on_tread(b, a + (row % 2) * 0.5 * math.tau / N, z))
parts.append(k.lathe([(R - 0.007, -0.008), (R + 0.0005, -0.006), (R + 0.0005, 0.006), (R - 0.007, 0.008)], 48, rub))
# Moulded sidewall lettering, as raised bars, on both faces.
for s in (-1, 1):
    for group in range(4):
        for j in range(7):
            if j == 3:
                continue
            a = math.tau * group / 4 + 0.35 + j * 0.075
            b = k.box((0.016 if j % 2 else 0.010, 0.013, 0.004), (0, 0, 0), rub, 0.001, 1)
            b.matrix_world = Matrix.Rotation(a, 4, "Z") @ Matrix.Translation((0.271, 0, s * 0.1065)) @ Matrix.Rotation(math.pi / 2, 4, "Z")
            parts.append(b)

if WHICH == "wheel":
    rim = k.painted("rim", (0.30, 0.29, 0.27), rust=0.85, wear=0.8, dust=0.6, tintable=False)
    dark = k.rusted_through("drum", 0.3)
    dish = [(BEAD + 0.012, 0.094), (BEAD + 0.002, 0.099), (BEAD - 0.008, 0.094), (BEAD - 0.013, 0.070), (0.178, 0.060), (0.172, 0.036), (0.160, 0.030),
            (0.125, 0.046), (0.095, 0.052), (0.070, 0.040), (0.050, 0.040), (0.046, 0.058), (0.030, 0.062), (0, 0.062)]
    face = k.lathe(dish, 40, rim, name="face", smooth=30)
    for i in range(8):   # vent slots in the dish
        a = math.tau * i / 8
        c = k.box((0.030, 0.046, 0.2), (0.135 * math.cos(a), 0.135 * math.sin(a), 0.04), bevel=0.010, rot=(0, 0, a))
        k.cut(face, c)
    face.data.materials.clear(); face.data.materials.append(rim)
    k.shade(face, 30)
    parts.append(face)
    for i in range(5):
        a = math.tau * i / 5 + 0.3
        parts.append(k.cyl(0.0095, 0.018, (0.059 * math.cos(a), 0.059 * math.sin(a), 0.047), dark, 6, 0.002))
    parts.append(k.lathe([(BEAD - 0.012, 0.075), (BEAD - 0.016, -0.075), (BEAD + 0.010, -0.093), (BEAD + 0.002, -0.098), (BEAD - 0.022, -0.08), (BEAD - 0.030, 0.03)], 32, rim))
    parts.append(k.cyl(0.150, 0.10, (0, 0, -0.035), dark, 28, 0.01))
ob = k.join(parts, WHICH)
print("PIECES", len(parts))
k.build(ob, WHICH, 1024, (0.85, -0.75, 0.75), (0, 0, 0.1), ratios=(0.28, 0.13, 0.025) if WHICH == "tyre" else (0.27, 0.12, 0.022), lift=h)
