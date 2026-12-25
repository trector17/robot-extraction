"""The Vault Works vault, made to open.

    build_vault.py split                      cut art/rustfield/vault_lock*.glb
        into vault_frame (with a real doorway) and vault_door (pivot on the
        hinge). Same surfaces and UVs: the game gives both the materials of
        the original model.
    build_vault.py room  OUT [picture.png]    the strongroom behind the door
    build_vault.py bolts OUT [picture.png]    back of the door, bolts, hinge

Model space of vault_lock: metres, +Y up, +Z front. In Blender that is Z up
and -Y front, so front(z) below turns one into the other."""
import math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import prop_kit as k
import bpy, bmesh
from mathutils import Matrix, Vector

WHAT = sys.argv.pop(1)
HERE = os.path.dirname(os.path.abspath(__file__))
ART = os.path.join(HERE, "../../art/rustfield")
MIDDLE = 1.985         # height of the door's centre
HOLE = 1.50            # radius of the doorway
HINGE = (1.62, 0.42)   # x, front


def front(z):
    return -z


def split():
    for suffix in ("", "_lod1", "_lod2"):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        bpy.ops.import_scene.gltf(filepath=os.path.join(ART, "vault_lock%s.glb" % suffix))
        src = [o for o in bpy.data.objects if o.type == "MESH"][0]
        bpy.context.view_layer.objects.active = src
        src.select_set(True)
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
        # glTF splits vertices along seams. Weld to find whole pieces only.
        bm = bmesh.new()
        bm.from_mesh(src.data)
        bm.faces.ensure_lookup_table()
        key = {}
        parent = list(range(len(bm.faces)))
        def root(i):
            while parent[i] != i:
                parent[i] = parent[parent[i]]
                i = parent[i]
            return i
        for f in bm.faces:
            for v in f.verts:
                c = tuple(round(a, 4) for a in v.co)
                if c in key:
                    parent[root(f.index)] = root(key[c])
                else:
                    key[c] = f.index
        pieces = {}
        for f in bm.faces:
            pieces.setdefault(root(f.index), []).append(f.index)
        role = {}
        for faces in pieces.values():
            pts = [v.co for i in faces for v in bm.faces[i].verts]
            reach = max(math.hypot(p.x, p.z - MIDDLE) for p in pts)
            near = min(front(p.y) for p in pts)
            far = max(front(p.y) for p in pts)
            what = "door" if reach < 1.62 and near > 0.34 else "gone" if far < -0.52 else "frame"
            for i in faces:
                role[i] = what
        bm.free()
        for name in ("door", "frame"):
            ob = src.copy()
            ob.data = src.data.copy()
            ob.name = ob.data.name = "vault_" + name
            bpy.context.collection.objects.link(ob)
            b = bmesh.new()
            b.from_mesh(ob.data)
            b.faces.ensure_lookup_table()
            bmesh.ops.delete(b, geom=[f for f in b.faces if role[f.index] != name], context="FACES")
            if name == "frame":
                cut_hole(b)
            else:
                bmesh.ops.translate(b, verts=b.verts, vec=(-HINGE[0], -front(HINGE[1]), 0))
            b.to_mesh(ob.data)
            b.free()
            bpy.ops.object.select_all(action="DESELECT")
            ob.select_set(True)
            for m in ob.data.materials:   # names only, the game has the textures
                m.node_tree.nodes.clear()
            out = os.path.join(ART, "vault_%s%s.glb" % (name, suffix))
            bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", use_selection=True, export_yup=True,
                                      export_animations=False, export_normals=True, export_tangents=False)
            print("PART", os.path.basename(out), len(ob.data.polygons), [m.name for m in ob.data.materials])


def cut_hole(b):
    """Trim everything inside the doorway cylinder, plane by plane, keeping UVs
    and normals of what is left. The strongroom model lines the cut."""
    n = 48
    ring = [(math.cos(math.tau * i / n), math.sin(math.tau * i / n)) for i in range(n)]
    for c, s in ring:
        near = [f for f in b.faces if any(math.hypot(v.co.x, v.co.z - MIDDLE) < HOLE + 0.02 for v in f.verts)
                or spans(f)]
        geom = set(near)
        for f in near:
            geom.update(f.edges); geom.update(f.verts)
        co = Vector((c * HOLE, 0, MIDDLE + s * HOLE))
        # Only split faces that reach past the chord near this direction.
        bmesh.ops.bisect_plane(b, geom=list(geom), dist=1e-5, plane_co=co, plane_no=Vector((c, 0, s)))
    inside = HOLE * math.cos(math.pi / n) - 0.0005
    dead = [f for f in b.faces if math.hypot(f.calc_center_median().x, f.calc_center_median().z - MIDDLE) < inside
            and all((v.co.x * c + (v.co.z - MIDDLE) * s) < HOLE + 0.001 for v in f.verts for c, s in ring)]
    bmesh.ops.delete(b, geom=dead, context="FACES")


def spans(f):
    """Does a large face cover part of the doorway without a corner in it?"""
    xs = [v.co.x for v in f.verts]
    zs = [v.co.z - MIDDLE for v in f.verts]
    x = min(max(0, min(xs)), max(xs)); z = min(max(0, min(zs)), max(zs))
    return math.hypot(x, z) < HOLE


def at(x, y, z):
    """Model space (x, up, front) to Blender."""
    return (x, front(z), y)


def room():
    k.reset()
    dark = k.painted("dark", (0.075, 0.085, 0.085), rust=0.42, wear=0.6, rough=0.55, dust=0.5, tintable=False)
    green = k.painted("green", (0.13, 0.17, 0.15), rust=0.36, wear=0.75, rough=0.45, dust=0.4, tintable=False)
    brass = k.steel("brass", (0.50, 0.33, 0.11), 0.38, 0.12)
    steel = k.steel("steel", (0.36, 0.36, 0.35), 0.36, 0.25)
    gold = k.steel("gold", (0.80, 0.50, 0.13), 0.27, 0.0)
    paper = k.cloth("paper", (0.24, 0.33, 0.22), dirt=0.3, tintable=False)
    band = k.cloth("band", (0.55, 0.47, 0.33), dirt=0.3, tintable=False)
    lamp = k.plastic("lamp", (0.95, 0.80, 0.52), 0.4, 0.05)
    card = k.cardboard("card")
    P = []
    def b(x, y, z, size, mat, bevel=0.01, seg=1, rot=(0, 0, 0)):
        o = k.box((size[0], size[2], size[1]), at(x, y, z), mat, bevel, seg, rot)
        P.append(o)
        return o
    B, F, X, TOP = -2.60, -0.60, 1.93, 3.98
    mid, deep = (B + F) / 2, F - B
    # Shell. The doorway lining is one thick ring through the whole wall.
    b(0, 0.235, mid + 0.03, (2 * X, 0.05, deep + 0.1), dark)
    b(0, TOP + 0.03, mid, (2 * X, 0.06, deep), dark)
    b(0, 2.1, B - 0.02, (2 * X, 3.76, 0.05), dark)
    for s in (-1, 1):
        b(s * (X + 0.02), 2.1, mid, (0.05, 3.76, deep), dark)
    ring = k.lathe([(1.50, -0.98), (1.66, -0.98), (1.66, -0.52), (1.56, -0.50), (1.56, 0.36), (1.47, 0.36), (1.44, 0.30), (1.44, 0.02), (1.40, -0.02), (1.40, -0.40), (1.44, -0.44), (1.44, -0.94), (1.50, -0.98)], 56, steel)
    ring.rotation_euler, ring.location = (math.pi / 2, 0, 0), (0, 0, MIDDLE)
    k.bake_transform(ring); P.append(ring)
    for i in range(12):   # sockets the bolts slide into
        a = math.tau * (i + 0.5) / 12
        c = k.cyl(0.075, 0.03, (1.436 * math.cos(a), front(0.16), MIDDLE + 1.436 * math.sin(a)), dark, 14, 0.008, (0, math.pi / 2 - a, 0))
        P.append(c)
    b(0, 0.55, -0.28, (1.5, 0.05, 0.62), steel, 0.008)   # tread over the lip
    for i in range(6):
        b(0, 0.582, -0.53 + i * 0.1, (1.4, 0.014, 0.022), dark, 0.004)
    b(0, 0.40, -0.70, (1.4, 0.26, 0.22), dark, 0.01)
    # Floor plates with raised studs.
    for i in range(4):
        for j in range(2):
            b(-1.43 + i * 0.953, 0.268, -1.07 - j * 0.98, (0.935, 0.018, 0.962), steel, 0.006)
    # Deposit boxes: both side walls, a few sprung open.
    rows, cols = 9, 5
    h, w = 3.35 / rows, 1.80 / cols
    for s in (-1, 1):
        b(s * (X - 0.10), 2.02, -1.62, (0.20, 3.45, 1.88), dark, 0.012)
        for r in range(rows):
            for c in range(cols):
                y, z = 0.38 + h * (r + 0.5), -0.72 - w * (c + 0.5)
                x = s * (X - 0.215)
                n = (r * 7 + c * 3 + (s > 0) * 5) % 23
                if n in (4, 11, 17):   # forced: door hanging out, empty box
                    b(x + s * 0.004, y, z, (0.03, h - 0.05, w - 0.05), k_black(), 0.003)
                    b(x - s * 0.15, y, z + w * 0.44, (0.30, h - 0.035, 0.018), green, 0.005)
                    continue
                b(x, y, z, (0.036, h - 0.028, w - 0.028), green, 0.007)
                b(x - s * 0.022, y + h * 0.22, z, (0.010, 0.05, 0.13), brass, 0.003)
                P.append(k.cyl(0.021, 0.018, at(x - s * 0.026, y - h * 0.12, z - 0.05), brass, 12, 0.004, (0, math.pi / 2, 0)))
                P.append(k.cyl(0.021, 0.018, at(x - s * 0.026, y - h * 0.12, z + 0.05), brass, 12, 0.004, (0, math.pi / 2, 0)))
    # Back wall: racks of bullion, cash and cases.
    for x in (-1.62, -0.54, 0.54, 1.62):
        b(x, 2.0, -2.25, (0.05, 3.45, 0.055), steel, 0.006); b(x, 2.0, -2.54, (0.05, 3.45, 0.055), steel, 0.006)
    for y in (0.62, 1.32, 2.02, 2.72):
        b(0, y, -2.39, (3.34, 0.045, 0.40), steel, 0.008)
    def bars(x, y, n, layers):
        for l in range(layers):
            for i in range(n - l):
                g = k.box((0.085, 0.24, 0.055), at(x + (i - (n - l - 1) / 2) * 0.10, y + 0.052 + l * 0.058, -2.37), gold, 0.012, 2, (0, 0, ((i * 5 + l * 3) % 5 - 2) * 0.03))
                P.append(g)
    def cash(x, y, z, high, turn=0.0):
        for i in range(high):
            r = turn + ((i * 7) % 5 - 2) * 0.05
            P.append(k.box((0.17, 0.085, 0.030), at(x, y + 0.04 + i * 0.032, z), paper, 0.004, 1, (0, 0, r)))
            P.append(k.box((0.034, 0.088, 0.0315), at(x, y + 0.04 + i * 0.032, z), band, 0.003, 1, (0, 0, r)))
    bars(0.0, 1.34, 7, 4); bars(-1.08, 1.34, 6, 2); bars(1.10, 2.04, 6, 3); bars(-1.12, 0.64, 7, 3)
    for i in range(4):
        cash(-1.38 + i * 0.21, 2.04, -2.33, 3 + (i * 3) % 5, 0.05 * i); cash(0.72 + i * 0.20, 0.64, -2.32, 6 - i, -0.04 * i)
        cash(-0.32 + i * 0.2, 2.74, -2.34, 2 + i, 0.1)
    b(1.10, 1.50, -2.37, (0.62, 0.30, 0.30), green, 0.03, 2); b(1.10, 1.50, -2.215, (0.12, 0.05, 0.02), brass, 0.005)
    b(0.0, 2.17, -2.37, (0.66, 0.24, 0.30), dark, 0.03, 2); b(0.0, 2.17, -2.215, (0.10, 0.05, 0.02), brass, 0.005)
    b(-1.08, 2.90, -2.38, (0.48, 0.30, 0.30), card, 0.01); b(1.12, 2.88, -2.38, (0.70, 0.26, 0.30), green, 0.03, 2)
    b(0.0, 0.80, -2.38, (0.80, 0.30, 0.32), green, 0.03, 2)
    for s in (-1, 1):
        b(s * 0.22, 0.80, -2.215, (0.06, 0.09, 0.02), brass, 0.005)
    # Caged lamp and conduit.
    b(0, TOP - 0.05, -1.45, (0.30, 0.07, 0.95), dark, 0.02, 2)
    b(0, TOP - 0.10, -1.45, (0.20, 0.06, 0.83), lamp, 0.02, 2)
    for i in range(5):
        b(0, TOP - 0.145, -1.83 + i * 0.19, (0.26, 0.014, 0.014), steel, 0.003)
    ob = k.join(P, "vault_room")
    k.build(ob, "vault_room", 2048, at(0.5, 1.9, 2.6), at(0, 1.5, -1.6), ratios=(1.0, 0.40, 0.12), normal_size=1024, ao_distance=0.35)


BLACK = None


def k_black():
    global BLACK
    if BLACK is None:
        BLACK = k.plastic("black", (0.012, 0.012, 0.013), 0.9, 0.2)
    return BLACK


def bolts():
    """Everything the old model never showed: origin on the hinge, like vault_door."""
    k.reset()
    dark = k.painted("dark", (0.075, 0.085, 0.085), rust=0.4, wear=0.7, rough=0.5, dust=0.4, tintable=False)
    steel = k.steel("steel", (0.42, 0.42, 0.41), 0.30, 0.14)
    brass = k.steel("brass", (0.50, 0.33, 0.11), 0.36, 0.1)
    red = k.painted("red", (0.30, 0.05, 0.03), rust=0.35, wear=0.7, rough=0.5, dust=0.4, tintable=False)
    P = []
    plug = k.lathe([(0, -0.10), (1.10, -0.10), (1.14, -0.07), (1.14, 0.0), (1.33, 0.0), (1.37, 0.03), (1.37, 0.26), (1.43, 0.30), (1.43, 0.44), (1.52, 0.46), (1.52, 0.50), (0, 0.50)], 56, dark)
    plug.rotation_euler = (math.pi / 2, 0, 0)
    k.bake_transform(plug)
    P.append(plug)
    for i in range(12):
        a = math.tau * (i + 0.5) / 12
        c, s = math.cos(a), math.sin(a)
        rot = (0, math.pi / 2 - a, 0)
        P.append(k.cyl(0.062, 0.30, (1.25 * c, front(0.13), 1.25 * s), steel, 18, 0.012, rot))
        P.append(k.box((0.17, 0.12, 0.15), (1.02 * c, front(-0.14), 1.02 * s), brass, 0.012, 1, (0, -a, 0)))
        P.append(k.rod((0.95 * c, front(-0.15), 0.95 * s), (0.40 * math.cos(a + 0.5), front(-0.15), 0.40 * math.sin(a + 0.5)), 0.026, steel, 10))
    P.append(k.cyl(0.46, 0.07, (0, front(-0.15), 0), dark, 40, 0.015, (math.pi / 2, 0, 0)))
    gear = [(r * math.cos(a), r * math.sin(a)) for i in range(28) for a, r in ((math.tau * (i - 0.22) / 28, 0.31), (math.tau * (i - 0.12) / 28, 0.36), (math.tau * (i + 0.12) / 28, 0.36), (math.tau * (i + 0.22) / 28, 0.31))]
    g = k.extrude_outline(gear, 0.06, brass, 0.004)
    g.location = (0, front(-0.21), 0); k.bake_transform(g); P.append(g)
    P.append(k.cyl(0.11, 0.12, (0, front(-0.24), 0), steel, 24, 0.02, (math.pi / 2, 0, 0)))
    for x, z in ((-0.55, 0.62), (0.58, 0.60)):   # lock cases
        P.append(k.box((0.34, 0.12, 0.26), (x, front(-0.16), z), red, 0.02, 2))
        P.append(k.cyl(0.05, 0.05, (x, front(-0.235), z), brass, 16, 0.01, (math.pi / 2, 0, 0)))
    for o in P:   # so far about the door's centre
        o.location += Vector((-HINGE[0], -front(HINGE[1]), MIDDLE))
        k.bake_transform(o)
    # Hinge: three knuckles on a pin and two straps onto the door.
    P.append(k.cyl(0.075, 2.3, (0.03, front(0.02), MIDDLE), steel, 20, 0.015))
    for y in (MIDDLE - 0.95, MIDDLE, MIDDLE + 0.95):
        P.append(k.cyl(0.125, 0.30, (0.03, front(0.02), y), dark, 24, 0.02))
    for y in (MIDDLE - 0.70, MIDDLE + 0.70):
        P.append(k.box((0.66, 0.09, 0.22), (-0.30, front(0.03), y), dark, 0.02, 2))
        for dx in (-0.52, -0.34, -0.16):
            P.append(k.cyl(0.028, 0.03, (dx, front(0.085), y), steel, 6, 0.004, (math.pi / 2, 0, 0)))
    ob = k.join(P, "vault_bolts")
    k.build(ob, "vault_bolts", 1024, (-1.62 + 1.8, front(-4.4), 2.7), (-1.62, 0, 1.985), ratios=(1.0, 0.35, 0.10))


{"split": split, "room": room, "bolts": bolts}[WHAT]()
