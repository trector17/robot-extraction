"""The Vault Works vault, made to open.

    build_vault.py split                      cut art/rustfield/vault_lock*.glb
        into vault_frame (with a real doorway) and vault_door (pivot on the
        hinge). Same surfaces and UVs: the game gives both the materials of
        the original model.
    build_vault.py ring  OUT [picture.png]    lining of the doorway
    build_vault.py bank | rack_a | rack_b OUT [picture.png]
        deposit boxes and shelves of the strongroom, placed by vault_room.gd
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


def paints():
    m = {}
    m["dark"] = k.painted("dark", (0.075, 0.085, 0.085), rust=0.42, wear=0.6, rough=0.55, dust=0.5, tintable=False)
    m["green"] = k.painted("green", (0.13, 0.17, 0.15), rust=0.36, wear=0.75, rough=0.45, dust=0.4, tintable=False)
    m["brass"] = k.steel("brass", (0.50, 0.33, 0.11), 0.38, 0.12)
    m["steel"] = k.steel("steel", (0.36, 0.36, 0.35), 0.36, 0.25)
    m["gold"] = k.steel("gold", (0.80, 0.50, 0.13), 0.27, 0.0)
    m["paper"] = k.cloth("paper", (0.24, 0.33, 0.22), dirt=0.3, tintable=False)
    m["band"] = k.cloth("band", (0.55, 0.47, 0.33), dirt=0.3, tintable=False)
    m["card"] = k.cardboard("card")
    return m


def ring():
    """Lining of the doorway, in the space of vault_lock (scaled with the door)."""
    k.reset()
    m = paints()
    o = k.lathe([(1.50, -1.02), (1.68, -1.02), (1.68, -0.52), (1.56, -0.50), (1.56, 0.36), (1.47, 0.36), (1.44, 0.30), (1.44, 0.02), (1.40, -0.02), (1.40, -0.40), (1.44, -0.44), (1.44, -0.98), (1.50, -1.02)], 72, m["steel"])
    o.rotation_euler, o.location = (math.pi / 2, 0, 0), (0, 0, MIDDLE)
    k.bake_transform(o)
    P = [o]
    for i in range(12):   # sockets the bolts slide into
        a = math.tau * (i + 0.5) / 12
        P.append(k.cyl(0.075, 0.03, (1.436 * math.cos(a), front(0.16), MIDDLE + 1.436 * math.sin(a)), m["dark"], 14, 0.008, (0, math.pi / 2 - a, 0)))
    for i in range(36):   # studs around the inner flange
        a = math.tau * i / 36
        P.append(k.cyl(0.022, 0.03, (1.60 * math.cos(a), front(-1.03), MIDDLE + 1.60 * math.sin(a)), m["dark"], 6, 0.004, (math.pi / 2, 0, 0)))
    ob = k.join(P, "vault_ring")
    k.build(ob, "vault_ring", 1024, at(0.8, 2.6, 3.2), at(0, 1.985, 0), ratios=(1.0, 0.45, 0.16), ao_distance=0.35)


def bank():
    """One bay of deposit boxes: 1.9 m wide, back on z 0, floor at y 0, facing +Z."""
    k.reset()
    m = paints()
    P = []
    def b(x, y, z, size, mat, bevel=0.01, seg=1, rot=(0, 0, 0)):
        P.append(k.box((size[0], size[2], size[1]), at(x, y, z), mat, bevel, seg, rot))
    rows, cols, face = 9, 5, 0.30
    h, w = 3.35 / rows, 1.80 / cols
    b(0, 1.83, face / 2, (1.90, 3.66, face), m["dark"], 0.014)
    b(0, 0.06, face / 2 + 0.03, (1.90, 0.12, face + 0.06), m["steel"], 0.012)
    b(0, 3.62, face / 2 + 0.025, (1.90, 0.10, face + 0.05), m["steel"], 0.012)
    for r in range(rows):
        for c in range(cols):
            x, y = -0.90 + w * (c + 0.5), 0.16 + h * (r + 0.5)
            n = (r * 7 + c * 3) % 23
            if n in (4, 17):   # forced: door hanging out, empty box
                b(x, y, face + 0.004, (w - 0.05, h - 0.05, 0.02), k_black(), 0.003)
                b(x + w * 0.44, y, face + 0.15, (0.018, h - 0.035, 0.30), m["green"], 0.005)
                continue
            b(x, y, face + 0.010, (w - 0.028, h - 0.028, 0.036), m["green"], 0.007)
            b(x, y + h * 0.22, face + 0.032, (0.13, 0.05, 0.010), m["brass"], 0.003)
            for s in (-1, 1):
                P.append(k.cyl(0.021, 0.018, at(x + s * 0.05, y - h * 0.12, face + 0.036), m["brass"], 12, 0.004, (math.pi / 2, 0, 0)))
    ob = k.join(P, "vault_bank")
    k.build(ob, "vault_bank", 1024, at(1.2, 2.2, 3.6), at(0, 1.8, 0), ratios=(1.0, 0.40, 0.10), ao_distance=0.3)


def rack(which):
    """A 2 m shelf. Back on z 0, floor at y 0, facing +Z. a: bullion, b: cash and cases."""
    k.reset()
    m = paints()
    P = []
    def b(x, y, z, size, mat, bevel=0.01, seg=1, rot=(0, 0, 0)):
        P.append(k.box((size[0], size[2], size[1]), at(x, y, z), mat, bevel, seg, rot))
    for x in (-0.97, 0.97):
        for z in (0.05, 0.49):
            b(x, 1.80, z, (0.05, 3.60, 0.055), m["steel"], 0.006)
        for i in range(3):
            b(x, 0.62 + i * 1.1, 0.27, (0.02, 0.05, 0.60), m["steel"], 0.004, 1, (0.9 * (1 if i % 2 else -1), 0, 0))
    b(0, 1.8, 0.02, (1.92, 3.5, 0.02), m["dark"], 0.004)
    shelves = (0.30, 1.05, 1.80, 2.55)
    for y in shelves:
        b(0, y - 0.025, 0.27, (1.94, 0.045, 0.50), m["steel"], 0.008)
        b(0, y - 0.03, 0.52, (1.94, 0.09, 0.018), m["steel"], 0.004)
    def bars(x, y, n, layers, z=0.29):
        for l in range(layers):
            for i in range(n - l):
                P.append(k.box((0.095, 0.27, 0.062), at(x + (i - (n - l - 1) / 2) * 0.112, y + 0.032 + l * 0.064, z), m["gold"], 0.013, 2, (0, 0, ((i * 5 + l * 3) % 5 - 2) * 0.03)))
    def cash(x, y, high, turn=0.0, z=0.30):
        for i in range(high):
            r = turn + ((i * 7) % 5 - 2) * 0.05
            P.append(k.box((0.19, 0.095, 0.034), at(x, y + 0.018 + i * 0.036, z), m["paper"], 0.004, 1, (0, 0, r)))
            P.append(k.box((0.038, 0.098, 0.0355), at(x, y + 0.018 + i * 0.036, z), m["band"], 0.003, 1, (0, 0, r)))
    def case(x, y, w, h, mat):
        b(x, y + h / 2, 0.28, (w, h, 0.34), mat, 0.03, 2)
        for s in (-1, 1):
            b(x + s * w * 0.28, y + h * 0.52, 0.455, (0.06, 0.09, 0.02), m["brass"], 0.005)
        b(x, y + h * 0.70, 0.46, (0.16, 0.025, 0.03), m["dark"], 0.006)
    if which == "a":
        bars(-0.42, 0.30, 8, 5); bars(0.50, 0.30, 7, 3)
        bars(0.0, 1.05, 7, 6); bars(-0.72, 1.05, 3, 1); case(0.68, 1.05, 0.42, 0.28, m["green"])
        bars(-0.48, 1.80, 6, 3); cash(0.25, 1.80, 7); cash(0.47, 1.80, 5, 0.1); cash(0.70, 1.80, 8, -0.05)
        case(-0.45, 2.55, 0.72, 0.30, m["dark"]); case(0.45, 2.55, 0.60, 0.36, m["green"])
    else:
        case(-0.42, 0.30, 0.90, 0.42, m["green"]); case(0.52, 0.30, 0.66, 0.34, m["dark"])
        for i in range(7):
            cash(-0.76 + i * 0.235, 1.05, 3 + (i * 5) % 7, 0.04 * (i % 3 - 1))
        for i in range(3):
            cash(-0.72 + i * 0.235, 1.05, 4 + i, 0.02, 0.16)
        case(-0.50, 1.80, 0.60, 0.30, m["dark"]); bars(0.42, 1.80, 6, 2)
        b(-0.52, 2.55 + 0.17, 0.28, (0.54, 0.34, 0.36), m["card"], 0.01)
        for i in range(4):
            cash(0.08 + i * 0.23, 2.55, 2 + i, 0.1)
    ob = k.join(P, "vault_rack_" + which)
    k.build(ob, "vault_rack_" + which, 1024, at(0.9, 2.3, 3.6), at(0, 1.75, 0), ratios=(1.0, 0.40, 0.12), ao_distance=0.3)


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


{"split": split, "bolts": bolts, "ring": ring, "bank": bank,
 "rack_a": lambda: rack("a"), "rack_b": lambda: rack("b")}[WHAT]()
