"""200 litre steel drum: rolled hoops, chimed rims, two bungs. 0.90 m wide in
game units (robots are big), 1.25 m tall, origin at the centre, axis up."""
import math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import prop_kit as k

k.reset()
R, H = 0.43, 1.25
hz = H / 2
paint = k.painted("drum", (0.62, 0.62, 0.62), rust=0.5, wear=0.6, rough=0.45, dust=0.65)
bare = k.steel("bung", (0.36, 0.35, 0.33), rust=0.4)


def hoop(z, w=0.035, out=0.024):
    return [(R, z - w), (R + out * 0.55, z - w * 0.55), (R + out, z), (R + out * 0.55, z + w * 0.55), (R, z + w)]


side = [(0, -hz + 0.035), (R - 0.045, -hz + 0.035), (R - 0.03, -hz + 0.028), (R - 0.022, -hz + 0.004),
        (R - 0.008, -hz), (R + 0.012, -hz + 0.004), (R + 0.014, -hz + 0.022), (R, -hz + 0.034)]
for z in (-0.205, 0.205):
    side += hoop(z)
for z in (-0.47, -0.43, 0.43, 0.47):
    side += hoop(z, 0.012, 0.007)
order = side[:8] + sorted(side[8:], key=lambda p: p[1])
side = order + [(R, hz - 0.034), (R + 0.014, hz - 0.022), (R + 0.012, hz - 0.004), (R - 0.008, hz), (R - 0.022, hz - 0.004),
        (R - 0.03, hz - 0.028), (R - 0.045, hz - 0.035), (0.30, hz - 0.035), (0.28, hz - 0.028), (0, hz - 0.028)]
drum = k.lathe(side, 36, paint, name="drum")
# One shallow knock in the wall, the way a dropped drum carries it.
k.dent(drum, (R * math.cos(2.2), R * math.sin(2.2), -0.02), 0.26, 0.028, (-math.cos(2.2), -math.sin(2.2), 0))
parts = [drum]
for r, a, rad in ((0.27, 0.4, 0.052), (0.27, 0.4 + math.pi, 0.034)):
    x, y = r * math.cos(a), r * math.sin(a)
    parts.append(k.lathe([(0, 0.0), (rad * 1.5, 0), (rad * 1.45, 0.012), (rad, 0.014), (rad, 0.026), (rad * 0.8, 0.030),
                          (rad * 0.7, 0.018), (0, 0.018)], 14, bare, (x, y, hz - 0.030)))
    parts.append(k.box((rad * 1.5, rad * 0.35, 0.014), (x, y, hz - 0.008), bare, 0.003, 1, (0, 0, a + 0.7)))
ob = k.join(parts, "drum")
k.build(ob, "drum", 1024, (2.1, -1.7, 1.75), (0, 0, 0.6), (0.32, 0.42, 0.62), (1.0, 0.36, 0.12), hz)
