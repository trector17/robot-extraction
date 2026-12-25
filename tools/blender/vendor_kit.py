"""Dressmaking on the pilot body for the hub's shopkeepers.

Everything is fitted to the undersuit of art/hub/pilot_pieces_v2/stage1/base
and takes its skin weights from it, so a finished vendor moves on the pilot's
own 26 joints. Built on prop_kit.py (shapes, procedural materials).

The body faces -Y here, Z up, metres. Character's left is +X.
    top()/legs()   cloth grown from the body surface (sleeves, trousers, vest)
    Shell          the torso as radius(angle, height): belts, aprons, skirts
    strap()        a band laid over whatever is already worn
    lock_hair()    sculpted locks that follow the scalp or jaw
"""
import math
import os
import random
import sys
import time

import prop_kit as k
import bpy
import bmesh
import numpy as np
from mathutils import Matrix, Vector, noise
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PIECES = os.path.join(ROOT, "art/hub/pilot_pieces_v2")
SUIT = "Pilot_Nitrile rubber"
SRC_UV = "UVMap"


# -------------------------------------------------------------------- body
class Body:
    """The bare pilot at one body width, split into skin parts and suit."""

    def __init__(self, width=0.0, head=None, skin=(0.62, 0.36, 0.22), brows=(0.05, 0.03, 0.02), iris=None, forearms=False, wrinkle=0.0, shaved=False):
        self.rig, me_ob = import_piece("stage1/base.glb", width)
        # The hub's lamps bleach pale skin: deepen it the more, the paler it is.
        skin = tuple(c * (1 - 0.32 * max(skin)) for c in skin)
        self.parts = []
        self.skin_color = skin
        self.names = [g.name for g in me_ob.vertex_groups]
        me = me_ob.data
        if head:
            for v in me.vertices:
                v.co = head(v.co.copy())
        self.suit = split_off(me_ob, {i for i, m in enumerate(me.materials) if m.name.startswith(SUIT)}, "suit")
        smooth_wrists(self.suit)
        me = me_ob.data
        for i, m in enumerate(me.materials):
            n = m.name.split(".")[0]
            if n == "Pilot_Complexion":
                me.materials[i] = complexion(skin, wrinkle, shaved=shaved)
            elif n in ("Pilot_Brows", "Pilot_Hair"):
                me.materials[i] = flat("brow", brows, 0.8)
            elif n == "Pilot_Crease":
                me.materials[i] = flat("crease", tuple(c * f for c, f in zip(skin, (0.33, 0.17, 0.17))), 0.7)
            elif n == "Pilot_Iris" and iris:
                me.materials[i] = flat("iris", iris, 0.12)
            else:
                me.materials[i] = pilot_material(m)
        self.head = me_ob
        self.parts.append(me_ob)
        self.tree = tree_of([self.suit, self.head])
        self.kd = self._weights([self.suit, self.head])
        self.kd_torso = self._weights([self.suit], lambda w: arm_share(w, self.names) < 0.35)
        self.torso = copy_part(self.suit, lambda c, w: arm_share(w, self.names) < 0.5, "torso_only")
        if forearms:
            bare = grow(self, lambda c, a: a > 0.5 and c.z < 1.30, lambda c, a: -0.004 * min(1, max(0, (0.97 - c.z) / 0.06)), 0.0, complexion(skin, plain=True), thick=0, name="forearms")
            self.parts.append(bare)

    def _weights(self, obs, keep=None):
        rows = []
        for ob in obs:
            for v in ob.data.vertices:
                w = {self.names[g.group]: g.weight for g in v.groups if g.weight > 0.001}
                if keep is None or keep(w):
                    rows.append((v.co.copy(), w))
        kd = KDTree(len(rows))
        for i, (c, _) in enumerate(rows):
            kd.insert(c, i)
        kd.balance()
        return kd, rows

    def add(self, *obs):
        self.parts.extend(obs)
        return obs[0]

    def ears(self, scale=1.0, drop=0.0):
        """The base has none: the pilot always wears a headset."""
        out = []
        m = complexion(self.skin_color, plain=True)
        for s in (-1, 1):
            z = 1.664 - drop
            hit = self.tree.ray_cast(Vector((s * 0.4, -0.004, z)), Vector((-s, 0, 0)))[0]
            rim = []
            for i in range(15):
                a = math.radians(-65 + 272 * i / 14)
                t = i / 14
                r = 0.029 - 0.011 * t
                rim.append((0.004 + 0.012 * math.sin(math.pi * min(1, t * 1.15)), -0.003 + r * 0.70 * -math.cos(a + 0.35), r * 1.13 * math.sin(a + 0.35)))
            helix = k.tube(rim, 0.0040, m, 8, "helix")
            rows = []
            for j in range(6):
                f = j / 5
                rows.append([(0.0015 + 0.011 * f ** 2 - 0.004 * math.sin(f * 3.1), 0.0205 * f * math.cos(b) + 0.001, -0.001 + 0.031 * f * math.sin(b) - (0.004 if math.sin(b) < 0 else 0) * f)
                             for b in [math.tau * i / 16 for i in range(16)]])
            bowl = k.grid(rows, m, "ear", close_u=True)
            k.modifier(bowl, "SOLIDIFY", thickness=0.005, offset=0)
            lobe = k.lathe([(0, -0.009), (0.005, -0.006), (0.0068, 0), (0.005, 0.006), (0, 0.009)], 10, m, (0.004, -0.007, -0.031))
            tragus = k.lathe([(0, -0.007), (0.004, -0.004), (0.0045, 0), (0.003, 0.005), (0, 0.007)], 8, m, (0.004, -0.018, -0.004))
            ob = k.join([bowl, helix, lobe, tragus], "ear")
            ob.data.transform(Matrix.Scale(scale, 4))
            ob.data.transform(Matrix.Rotation(math.radians(-16), 4, "Z"))
            if s < 0:
                ob.data.transform(Matrix.Scale(-1, 4, (1, 0, 0)))
                ob.data.flip_normals()
            ob.data.transform(Matrix.Translation((hit.x - s * 0.002, 0.004, z)))
            k.shade(ob, 80)
            rigid(ob, "Head", self)
            self.parts.append(ob)
            out.append(ob)
        return out


def head_at(body, t, z, off=0.0, centre=-0.012):
    """Point on the head at an angle (0 front) and height, `off` outside it."""
    c = Vector((0, centre, z))
    d = Vector((math.sin(t), -math.cos(t), 0))
    return body.tree.ray_cast(c + d * 0.4, -d)[0] + d * off


def arm_share(w, names=None):
    return sum(v for n, v in w.items() if n[:4] in ("Uppe", "Fore", "Hand") and "Lid" not in n)


def import_piece(path, width=0.0):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(PIECES, path))
    new = [o for o in bpy.data.objects if o not in before]
    rig = next(o for o in new if o.type == "ARMATURE")
    ob = next(o for o in new if o.type == "MESH" and o.parent == rig)
    for o in new:
        if o not in (rig, ob):
            bpy.data.objects.remove(o)
    rig.data.pose_position = "REST"
    if rig.animation_data:
        rig.animation_data_clear()
    if ob.data.shape_keys:
        keys = ob.data.shape_keys.key_blocks
        n = len(ob.data.vertices)
        co = np.empty(n * 3)
        keys["Basis"].data.foreach_get("co", co)
        if width:
            to = np.empty(n * 3)
            keys["Body_Broad" if width > 0 else "Body_Slim"].data.foreach_get("co", to)
            co = co + (to - co) * abs(width)
        ob.shape_key_clear()
        ob.data.vertices.foreach_set("co", co)
    ob.modifiers.clear()
    mw = ob.matrix_world.copy()
    ob.parent = None
    ob.matrix_world = mw
    k.bake_transform(ob)
    if ob.data.has_custom_normals:
        bpy.context.view_layer.objects.active = ob
        ob.data.normals_split_custom_set([(0, 0, 0)] * len(ob.data.loops))
    ob.data.uv_layers[0].name = SRC_UV
    return rig, ob


def piece(body, path, width=0.0, recolor=None, keep=None):
    """A ready pilot piece (boots, trousers) with its materials re-dyed:
    recolor = {"Pilot_Twill": material, ...}. `keep` filters material names."""
    rig, ob = import_piece(path, width)
    bpy.data.objects.remove(rig)
    me = ob.data
    names = [m.name.split(".")[0] for m in me.materials]
    if keep:
        bad = {i for i, n in enumerate(names) if not keep(n)}
        if bad:
            bpy.data.objects.remove(split_off(ob, bad, "unused"))
            names = [m.name.split(".")[0] for m in me.materials]
    for i, n in enumerate(names):
        me.materials[i] = (recolor or {}).get(n) or pilot_material(me.materials[i])
    body.parts.append(ob)
    return ob


def split_off(ob, mats, name):
    other = k.copy(ob, name=name)
    for o, want in ((ob, False), (other, True)):
        bm = bmesh.new()
        bm.from_mesh(o.data)
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if (f.material_index in mats) != want], context="FACES")
        bm.to_mesh(o.data)
        bm.free()
    return other


def copy_part(ob, keep, name):
    other = k.copy(ob, name=name)
    names = [g.name for g in ob.vertex_groups]
    ok = [keep(v.co, {names[g.group]: g.weight for g in v.groups}) for v in ob.data.vertices]
    bm = bmesh.new()
    bm.from_mesh(other.data)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if not all(ok[v.index] for v in f.verts)], context="FACES")
    bm.to_mesh(other.data)
    bm.free()
    other.hide_render = True
    return other


def smooth_wrists(suit):
    """The suit's wrist band and collar are ridges; clothes lie flatter."""
    bm = bmesh.new()
    bm.from_mesh(suit.data)
    vs = [v for v in bm.verts if (abs(v.co.x) > 0.24 and v.co.z < 0.96)]
    for _ in range(10):
        bmesh.ops.smooth_vert(bm, verts=vs, factor=0.5, use_axis_x=True, use_axis_y=True, use_axis_z=False)
    bm.to_mesh(suit.data)
    bm.free()


def tree_of(obs):
    vs, fs = [], []
    for o in obs:
        n = len(vs)
        vs += [v.co.copy() for v in o.data.vertices]
        fs += [[n + i for i in p.vertices] for p in o.data.polygons]
    return BVHTree.FromPolygons(vs, fs)


# ----------------------------------------------------------------- weights
def set_weights(ob, rows, body):
    ob.vertex_groups.clear()
    groups = {n: ob.vertex_groups.new(name=n) for n in body.names}
    for i, w in enumerate(rows):
        top = sorted(w.items(), key=lambda x: -x[1])[:4]
        s = sum(x for _, x in top)
        for n, x in top:
            groups[n].add([i], x / s, "REPLACE")


def rigid(ob, bone, body):
    k.bake_transform(ob)
    set_weights(ob, [{bone: 1.0}] * len(ob.data.vertices), body)
    return ob


def fit_weights(ob, body, torso=True, rest=None):
    """Weights of the nearest body point. Below the hips, cloth that hangs
    free (apron, coat skirt) follows the hips only."""
    k.bake_transform(ob)
    kd, rows = body.kd_torso if torso else body.kd
    out = []
    for v in ob.data.vertices:
        mix = {}
        for co, i, d in kd.find_n(v.co, 4):
            for n, w in rows[i][1].items():
                mix[n] = mix.get(n, 0) + w / (d + 0.004)
        s = sum(mix.values())
        mix = {n: w / s for n, w in mix.items()}
        if torso:
            hang = min(1, max(0, (0.96 - v.co.z) / 0.06))
            if hang > 0:
                mix = {n: w * (1 - hang) for n, w in mix.items()}
                mix["Hips"] = mix.get("Hips", 0) + hang
        out.append(mix)
    set_weights(ob, out, body)
    return ob


# --------------------------------------------------------------- materials
def flat(name, color, rough=0.6, metal=0.0):
    n = k.Nodes(name)
    return n.finish(color, rough, metal, 0.0, None)


def _uv_image(n, img):
    uv = n.add("UVMap", uv_map=SRC_UV)
    t = n.add("TexImage", {"Vector": uv.outputs[0]})
    t.image = img
    return t.outputs[0]


def pilot_material(old):
    """The pilot's own material, in the form the bake understands."""
    p = next(x for x in old.node_tree.nodes if x.type == "BSDF_PRINCIPLED")
    n = k.Nodes(old.name + "_bake")
    link = p.inputs[0].links
    color = _uv_image(n, link[0].from_node.image) if link and link[0].from_node.type == "TEX_IMAGE" else tuple(p.inputs[0].default_value[:3])
    return n.finish(color, p.inputs["Roughness"].default_value, p.inputs["Metallic"].default_value, 0.0, None)


_skin_image = {}


def complexion(tone, wrinkle=0.0, plain=False, shaved=False):
    """The pilot's painted skin with its average divided out, times `tone`."""
    n = k.Nodes("complexion")
    if plain:
        a = n.noise(14, 5, 0.6)
        base = n.mix(n.ramp(a, 0.35, 0.68), tuple(c * 0.90 for c in tone), tuple(min(1, c * 1.04) for c in tone))
        red = (tone[0], tone[1] * 0.78, tone[2] * 0.72)
        base = n.mix(n.math("MULTIPLY", n.cavity(0.03), 0.6), base, tuple(c * 0.6 for c in red))
    else:
        img = next(i for i in bpy.data.images if "Complexion" in i.name)
        t = _uv_image(n, img)
        ratio = n.add("Mix", data_type="RGBA", blend_type="DIVIDE")
        for i, v in ((0, 1.0), (6, t), (7, (0.624, 0.292, 0.150, 1))):
            n.sock(ratio, i, v)
        mul = n.add("Mix", data_type="RGBA", blend_type="MULTIPLY")
        for i, v in ((0, 1.0), (6, ratio.outputs[2]), (7, (*tone, 1))):
            n.sock(mul, i, v)
        base = mul.outputs[2]
        if shaved:   # paint out the pilot's stubble
            sep = n.add("SeparateXYZ", {0: n.coord})
            level = n.math("MULTIPLY_ADD", n.ramp(sep.outputs[1], -0.105, -0.060), -0.050, sep.outputs[2])
            jaw = n.math("MULTIPLY", n.ramp(level, 1.592, 1.580), 0.80)
            base = n.mix(jaw, base, tuple(c * 0.98 for c in tone))
    pores = n.noise(420, 3, 0.6)
    h = pores
    if wrinkle:
        lines = n.noise(16, 3, 0.45, stretch=(0.5, 0.5, 9.0), offset=3)
        z = n.add("SeparateXYZ", {0: n.coord}).outputs[2]
        brow = n.math("MULTIPLY", n.ramp(z, 1.70, 1.715), n.ramp(z, 1.76, 1.73))
        deep = n.math("MULTIPLY", n.ramp(lines, 0.50, 0.60), n.math("MULTIPLY", brow, wrinkle))
        base = n.mix(n.math("MULTIPLY", deep, 0.35), base, tuple(c * f for c, f in zip(tone, (0.62, 0.5, 0.45))))
        h = n.math("SUBTRACT", n.math("MULTIPLY", pores, 0.25), n.math("MULTIPLY", deep, 0.8))
    return n.finish(base, n.mixf(n.noise(9, 4), 0.46, 0.60), 0.0, 0.0, h, 0.0003, bevel=0.0005)


def fabric(name, color, weave=0.0011, wear=0.35, dirt=0.3, rough=0.88, twill=False, stripes=None, stain=0.0, stain_color=(0.09, 0.06, 0.04)):
    """Woven cloth: a real thread pattern in the relief, paler where folds
    rub, darker down in the folds. stripes = (colour, spacing, width, axis)."""
    n = k.Nodes(name)
    base = n.mix(n.math("MULTIPLY", n.ramp(n.noise(7, 6, 0.6), 0.36, 0.66), 0.22), color, tuple(c * 0.72 for c in color))
    if stripes:
        sc, gap, w, axis = stripes
        c = n.add("SeparateXYZ", {0: n.coord}).outputs[axis]
        f = n.add("Math", {0: c, 1: gap}, operation="PINGPONG").outputs[0]
        base = n.mix(n.ramp(f, w * 0.5 + 0.0004, w * 0.5 - 0.0004), base, sc)
    mel = n.noise(300, 2, 0.6)
    base = n.mix(n.math("MULTIPLY", n.ramp(mel, 0.35, 0.65), 0.16), base, tuple(min(1, c * 1.35 + 0.02) for c in color))
    base = n.mix(n.math("MULTIPLY", n.edges(0.006, 0.01, 0.12), wear), base, tuple(min(1, c * 1.45 + 0.05) for c in color))
    base = n.mix(n.math("MULTIPLY", n.cavity(0.035), dirt), base, tuple(c * 0.32 for c in color))
    if stain:
        s = n.math("MULTIPLY", n.ramp(n.noise(11, 7, 0.62, offset=11), 0.55, 0.66), stain)
        base = n.mix(s, base, stain_color)
    m = n.add("Mapping", {"Vector": n.coord, "Rotation": (0, 0.8 if twill else 0.0, 0)})
    a = n.add("TexWave", {"Vector": m.outputs[0], "Scale": 1 / (weave * 6.28) * 1.0}, bands_direction="Z").outputs[1]
    b = n.add("TexWave", {"Vector": m.outputs[0], "Scale": 1 / (weave * 6.28) * 1.0}, bands_direction="X").outputs[1]
    h = a if twill else n.math("MAXIMUM", a, b)
    return n.finish(base, rough, 0.0, 0.0, n.math("ADD", n.math("MULTIPLY", h, 0.5), n.math("MULTIPLY", mel, 0.6)), 0.0004, bevel=0.002)


def knit(name, color, rib=0.006, axis=0):
    n = k.Nodes(name)
    u = n.add("TexWave", {"Vector": n.coord, "Scale": 1 / (rib * 3.14)}, bands_direction="XYZ"[axis]).outputs[1]
    v = n.add("TexWave", {"Vector": n.coord, "Scale": 1 / (rib * 2.2), "Distortion": 1.5}, bands_direction="Z").outputs[1]
    h = n.math("ADD", n.math("MULTIPLY", u, 0.8), n.math("MULTIPLY", v, 0.35))
    base = n.mix(n.ramp(h, 0.1, 0.8), tuple(c * 0.45 for c in color), color)
    base = n.mix(n.math("MULTIPLY", n.noise(260, 2), 0.18), base, tuple(min(1, c * 1.5 + 0.03) for c in color))
    return n.finish(base, 0.95, 0.0, 0.0, h, 0.0016, bevel=0.002)


def leather(name, color, wear=0.6, rough=0.5, grain=230):
    """Hide: pebbled grain, darker oiled hollows, pale rubbed edges."""
    n = k.Nodes(name)
    broad = n.noise(6, 7, 0.62)
    cells = n.add("TexVoronoi", {"Vector": n.coord, "Scale": grain}, feature="DISTANCE_TO_EDGE").outputs[0]
    pebble = n.ramp(cells, 0.0, 0.22)
    base = n.mix(n.math("MULTIPLY", n.ramp(broad, 0.34, 0.66), 0.55), color, tuple(c * 0.50 for c in color))
    rub = n.math("MULTIPLY", n.ramp(n.noise(21, 7, 0.7, offset=4), 0.50, 0.70), 0.5)
    pale = tuple(min(1, c * 1.7 + 0.03) for c in color)
    base = n.mix(n.math("MULTIPLY", rub, wear), base, pale)
    base = n.mix(n.math("MULTIPLY", n.edges(0.008, 0.008, 0.08), wear), base, tuple(min(1, c * 2.2 + 0.06) for c in color))
    base = n.mix(n.math("MULTIPLY", n.cavity(0.03), 0.6), base, tuple(c * 0.25 for c in color))
    crease = n.noise(34, 4, 0.5, stretch=(1, 1, 3), offset=8)
    h = n.math("ADD", n.math("MULTIPLY", pebble, 0.5), n.math("MULTIPLY", n.ramp(crease, 0.42, 0.52), 0.5))
    return n.finish(base, n.mixf(rub, rough, rough + 0.22), 0.0, 0.0, h, 0.0006, bevel=0.0015)


def hair_material(name, color, tip=1.5):
    n = k.Nodes(name)
    strands = n.noise(60, 5, 0.6, stretch=(3.2, 3.2, 0.35))
    base = n.mix(n.ramp(strands, 0.34, 0.66), tuple(c * 0.55 for c in color), tuple(min(1, c * tip + 0.004) for c in color))
    base = n.mix(n.math("MULTIPLY", n.cavity(0.02), 0.75), base, tuple(c * 0.22 for c in color))
    return n.finish(base, 0.52, 0.0, 0.0, strands, 0.0007, bevel=0.0008)


def plastic_case():
    return flat("case", (0.030, 0.034, 0.038), 0.55)


def screen(name, color):
    """A lit display: rows of text and a bar on a dark glass."""
    n = k.Nodes(name)
    return n.finish(color, 0.15, 0.0, 0.0, None)


BRASS = (0.52, 0.33, 0.11)


def metal(name, color=(0.42, 0.42, 0.43), rough=0.32):
    n = k.Nodes(name)
    base = n.mix(n.ramp(n.noise(30, 5), 0.35, 0.7), tuple(c * 0.72 for c in color), color)
    base = n.mix(n.math("MULTIPLY", n.cavity(0.01), 0.7), base, tuple(c * 0.15 for c in color))
    return n.finish(base, n.mixf(n.noise(60, 4), rough - 0.08, rough + 0.14), 1.0, 0.0, None, bevel=0.0008)


def modifier(ob, kind, **kw):
    """prop_kit.modifier, but keeps skin weights and UVs."""
    m = ob.modifiers.new("m", kind)
    for key, val in kw.items():
        setattr(m, key, val)
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg)
    old = ob.data
    ob.modifiers.clear()
    ob.data = me
    bpy.data.meshes.remove(old)
    return ob


def slim(ob, tris):
    """Cut a part down before the bake, so its detail lands in the normals."""
    n = k.triangles(ob)
    if n > tris:
        modifier(ob, "DECIMATE", ratio=tris / n, use_collapse_triangulate=True)
        k.shade(ob, 60)
    return ob


# ------------------------------------------------------------ cloth on body
def folds(c, a, seed, amount, arm):
    """Creases: they ring a sleeve, and drape down a body."""
    s = Vector((seed * 3.7, seed * 1.3, 0))
    if arm:
        q = Vector((c.x * 5, c.y * 7, c.z * 34)) + s
        f = 1 - abs(noise.noise(q)) * 2.4
        elbow = math.exp(-((c.z - 1.13) / 0.085) ** 2)
        return amount * (0.45 + 1.1 * elbow) * max(-0.4, f)
    q = Vector((c.x * 11, c.y * 11, c.z * 8.0 + abs(c.x) * 9)) + s
    f = 1 - abs(noise.noise(q)) * 2.6
    waist = math.exp(-((c.z - 1.06) / 0.10) ** 2)
    return amount * (0.45 + 0.8 * waist) * max(-0.4, f)


def grow(body, keep, offset, fold, mat, thick=0.004, seed=1, cuts=(), sub=1, name="cloth", ease=None, relax=3, rim_mat=None):
    """Cloth copied off the undersuit. keep(co, arm_share) picks the area;
    cuts = [(point, normal, which)] trims clean hems (keeps the side the
    normal points away from; which: True arms, False body, or a test of
    (face centre, arm share)); offset may be a function of the point."""
    src = k.copy(body.suit, name=name)
    me = src.data
    me.materials.clear()
    me.materials.append(mat)
    bm = bmesh.new()
    bm.from_mesh(me)
    dl = bm.verts.layers.deform.verify()
    names = body.names
    is_arm = [i for i, n in enumerate(names) if n[:4] in ("Uppe", "Fore", "Hand") and "Lid" not in n]

    def arm(v):
        return sum(v[dl].get(i, 0) for i in is_arm)
    def picked(f, which):
        a = sum(arm(v) for v in f.verts) / len(f.verts)
        if which is None:
            return True
        return which(f.calc_center_median(), a) if callable(which) else (a > 0.5) == which
    for p, nrm, which in cuts:
        fs = [f for f in bm.faces if picked(f, which)]
        geom = set(fs)
        for f in fs:
            geom.update(f.edges)
            geom.update(f.verts)
        r = bmesh.ops.bisect_plane(bm, geom=list(geom), plane_co=p, plane_no=nrm, dist=1e-5)
        dead = [f for f in bm.faces if picked(f, which) and (f.calc_center_median() - Vector(p)).dot(Vector(nrm)) > 0]
        bmesh.ops.delete(bm, geom=dead, context="FACES")
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if not keep(f.calc_center_median(), sum(arm(v) for v in f.verts) / len(f.verts))], context="FACES")
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=2e-5)
    for _ in range(sub):
        bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=1, use_grid_fill=True, smooth=0.0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    edge = {v for e in bm.edges if e.is_boundary for v in e.verts}
    inner = [v for v in bm.verts if v not in edge]
    for _ in range(relax):
        bmesh.ops.smooth_vert(bm, verts=inner, factor=0.5, use_axis_x=True, use_axis_y=True, use_axis_z=True)
    bm.normal_update()
    move = {}
    for v in bm.verts:
        a = arm(v)
        d = offset(v.co, a) if callable(offset) else offset
        move[v] = v.co + v.normal * (d + folds(v.co, a, seed, fold, a > 0.5))
    for v, c in move.items():
        v.co = c
    if ease:
        for v in bm.verts:
            v.co = ease(v.co.copy(), arm(v))
    bm.normal_update()
    bm.to_mesh(me)
    bm.free()
    if thick:
        if rim_mat:
            me.materials.append(rim_mat)
        modifier(src, "SOLIDIFY", thickness=thick, offset=-1, use_rim=True, use_rim_only=False,
                   material_offset_rim=1 if rim_mat else 0)
    k.shade(src, 60)
    return src


class Shell:
    """Smoothed torso and legs as radius(angle, height), from what is worn.
    Angle 0 is the front, positive towards the character's left."""
    NT, Z0, Z1 = 96, 0.30, 1.50
    NZ = 121

    def __init__(self, obs, soften=2.0):
        tree = tree_of(obs)
        self.r = np.zeros((self.NZ, self.NT))
        for i in range(self.NZ):
            z = self.Z0 + (self.Z1 - self.Z0) * i / (self.NZ - 1)
            c = Vector((0, self.axis(z), z))
            for j in range(self.NT):
                d = self.dir(math.tau * j / self.NT)
                h = tree.ray_cast(c + d * 0.6, -d, 0.6)
                self.r[i, j] = (h[0] - c).length if h[0] else 0.0
        r = self.r
        # A hanging cloth spans the hollow between the legs.
        for i in range(self.NZ - 1, -1, -1):
            pts = []
            for j in range(self.NT):
                t = math.tau * j / self.NT
                pts.append((r[i, j] * math.sin(t), -r[i, j] * math.cos(t)))
            r[i] = np.maximum(r[i], self._hull(pts, self.Z0 + (self.Z1 - self.Z0) * i / (self.NZ - 1) < 0.92))
        g = np.exp(-0.5 * (np.arange(-6, 7) / soften) ** 2)
        g /= g.sum()
        wrap = np.concatenate([r[:, -6:], r, r[:, :6]], 1)
        r = np.apply_along_axis(lambda x: np.convolve(x, g, "valid"), 1, wrap)
        pad = np.pad(r, ((6, 6), (0, 0)), "edge")
        self.soft = np.apply_along_axis(lambda x: np.convolve(x, g, "valid"), 0, pad)
        self.r = np.maximum(self.soft, self.r)

    def _hull(self, pts, wide):
        """Radius of the outline with its hollows spanned."""
        pairs = [(a, b) for a in range(1, 30, 2) for b in range(1, 30, 2)] if wide else [(a, a) for a in range(1, 14)]
        out = np.zeros(self.NT)
        P = np.array(pts)
        for j in range(self.NT):
            t = math.tau * j / self.NT
            best = 0
            d = np.array([math.sin(t), -math.cos(t)])
            for a, b in pairs:
                p, q = P[(j - a) % self.NT], P[(j + b) % self.NT]
                e = q - p
                den = d[0] * e[1] - d[1] * e[0]
                if abs(den) > 1e-9:
                    best = max(best, (p[0] * e[1] - p[1] * e[0]) / den)
            out[j] = best
        return out * 0.985

    @staticmethod
    def axis(z):
        return -0.02

    @staticmethod
    def dir(t):
        return Vector((math.sin(t), -math.cos(t), 0))

    def radius(self, t, z):
        u = (t / math.tau) % 1.0 * self.NT
        v = min(max((z - self.Z0) / (self.Z1 - self.Z0), 0), 0.9999) * (self.NZ - 1)
        i, j = int(v), int(u)
        fv, fu = v - i, u - j
        a, b = j % self.NT, (j + 1) % self.NT
        return float((self.r[i, a] * (1 - fu) + self.r[i, b] * fu) * (1 - fv) + (self.r[i + 1, a] * (1 - fu) + self.r[i + 1, b] * fu) * fv)

    def at(self, t, z, off=0.0):
        d = self.dir(t)
        return Vector((0, self.axis(z), z)) + d * (self.radius(t, z) + off)

    def x_to_t(self, x, z):
        """Angle on the front where the surface is at sideways distance x."""
        lo, hi = 0.0, math.pi / 2
        for _ in range(24):
            m = (lo + hi) / 2
            if self.at(m, z).x < abs(x):
                lo = m
            else:
                hi = m
        return math.copysign(lo, x)

    def frame(self, t, z, off=0.0):
        """Matrix whose Y looks out of the body and Z up along it."""
        p = self.at(t, z, off)
        out = (self.at(t + 0.06, z) - self.at(t - 0.06, z)).cross(self.at(t, z + 0.03) - self.at(t, z - 0.03))
        if out.dot(self.dir(t)) < 0:
            out = -out
        out.normalize()
        up = (Vector((0, 0, 1)) - out * out.z).normalized()
        side = out.cross(up)
        m = Matrix((side, out, up)).transposed().to_4x4()
        m.translation = p
        return m

    def sheet(self, outline, z_top, z_bottom, off, mat, nu=28, nv=40, thick=0.004, wave=None, name="sheet", shade=70):
        """A panel on the body. outline(v) -> (t_left, t_right) for v 0 top..1
        bottom; off(u, v) or a number stands it off the clothes below."""
        rows = []
        for j in range(nv + 1):
            v = j / nv
            z = z_top + (z_bottom - z_top) * v
            a, b = outline(v)
            row = []
            for i in range(nu + 1):
                u = i / nu
                o = off(u, v) if callable(off) else off
                if wave:
                    o += wave(u, v)
                row.append(self.at(a + (b - a) * u, z, o))
            rows.append(row)
        ob = k.grid(rows, mat, name)
        if thick:
            k.modifier(ob, "SOLIDIFY", thickness=thick, offset=1 if self._inward(ob) else -1)
        return k.shade(ob, shade)

    def _inward(self, ob):
        p = max(ob.data.polygons, key=lambda q: q.area)
        return p.normal.dot(Vector((p.center.x, p.center.y, 0)) - Vector((0, self.axis(0), 0))) < 0

    def belt(self, z, height, off, mat, thick=0.005, tilt=0.0, t0=-math.pi, t1=math.pi, name="belt", seg=72):
        rows = []
        prof = [(-0.5, 0), (-0.5, 0.7), (-0.42, 1), (0.42, 1), (0.5, 0.7), (0.5, 0)]
        full = t1 - t0 > 6.28
        for h, o in prof:
            row = []
            for i in range(seg if full else seg + 1):
                t = t0 + (t1 - t0) * i / seg
                zz = z + h * height + tilt * math.cos(t)
                row.append(self.at(t, zz, off + thick * o))
            rows.append(row)
        return k.grid(rows, mat, name, close_u=full, smooth=30)


def lay(obs_tree, points, off, steps=26):
    """Smooth path through rough points, pulled onto the worn surface."""
    pts = [Vector(p) for p in points]
    out = []
    n = len(pts) - 1
    for i in range(steps + 1):
        f = i / steps * n
        j = min(int(f), n - 1)
        t = f - j
        p0, p1, p2, p3 = pts[max(j - 1, 0)], pts[j], pts[j + 1], pts[min(j + 2, n)]
        out.append(0.5 * ((2 * p1) + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (3 * p1 - p0 - 3 * p2 + p3) * t ** 3))
    res = []
    for p in out:
        # Look from outside the body, or the inner side of a cloth is nearer.
        c = Vector((0, 0.01, min(p.z, 1.40)))
        d = (p - c).normalized()
        co, nrm, _, _ = obs_tree.ray_cast(c + d * 0.5, -d)
        if co is None:
            co, nrm, _, _ = obs_tree.find_nearest(p)
        if nrm.dot(d) < 0:
            nrm = -nrm
        res.append((co + nrm * off, nrm))
    for _ in range(3):
        c = [r[0] for r in res]
        res = [res[0]] + [((c[i - 1] + c[i] * 2 + c[i + 1]) / 4, (res[i - 1][1] + res[i][1] + res[i + 1][1]).normalized()) for i in range(1, len(c) - 1)] + [res[-1]]
    # Rounding a corner can sink the path into the cloth: lift it out again.
    for _ in range(2):
        for i, (p, nrm) in enumerate(res):
            for d in (nrm, (nrm + Vector((0, 0, 1.2))).normalized()):
                hit = obs_tree.ray_cast(p + d * 0.06, -d, 0.12)[0]
                if hit and (p - hit).dot(d) < off:
                    p = hit + d * off
            res[i] = (p, nrm)
    return res


def strap(tree, points, width, mat, thick=0.004, off=0.003, steps=26, name="strap", taper=None, wavy=0.0):
    """A band following the clothes: braces, bag straps, scarf ends, tape."""
    path = lay(tree, points, off, steps)
    rows = []
    for i, (p, nrm) in enumerate(path):
        a = path[max(i - 1, 0)][0]
        b = path[min(i + 1, len(path) - 1)][0]
        side = (b - a).cross(nrm).normalized()
        w = width * (taper(i / (len(path) - 1)) if taper else 1.0) / 2
        lift = nrm * (wavy * math.sin(i * 1.7))
        rows.append([p + lift + side * -w, p + lift + side * -w * 0.9 + nrm * thick, p + lift + side * w * 0.9 + nrm * thick, p + lift + side * w])
    ob = k.grid(rows, mat, name, smooth=35)
    cap = bmesh.new()
    cap.from_mesh(ob.data)
    bmesh.ops.holes_fill(cap, edges=[e for e in cap.edges if e.is_boundary], sides=0)
    bmesh.ops.recalc_face_normals(cap, faces=cap.faces)
    cap.to_mesh(ob.data)
    cap.free()
    return ob


def stitch(path, mat, gap=0.011, length=0.006, r=0.0009, name="stitch"):
    """A run of saddle stitches along points [(co, normal)]."""
    obs = []
    acc = 0.0
    for (a, na), (b, _) in zip(path, path[1:]):
        d = b - a
        L = d.length
        while acc < L:
            p = a + d * (acc / L)
            obs.append(k.box((length, r * 2.2, r * 1.6), (0, 0, 0), mat, 0, 1))
            m = Matrix((d.normalized(), na.cross(d).normalized(), na)).transposed().to_4x4()
            m.translation = p
            obs[-1].matrix_world = m
            acc += gap
        acc -= L
    return k.join(obs, name)


def buckle(m, w, h, mat, bar=0.004):
    """Rectangular frame buckle with a tongue; m from Shell.frame()."""
    obs = []
    for sx in (-1, 1):
        obs.append(k.box((bar, bar, h), (sx * w / 2, 0, 0), mat, bar * 0.4))
        obs.append(k.box((w + bar, bar, bar), (0, 0, sx * h / 2), mat, bar * 0.4))
    obs.append(k.box((w * 0.55, bar * 0.8, bar * 0.8), (w * 0.2, bar * 0.6, 0), mat, bar * 0.3))
    ob = k.join(obs, "buckle")
    ob.data.transform(m)
    return ob


def pouch(m, size, mat, trim=None, snap=None, flap=0.42):
    """A box-pleated pouch with a flap and a snap or strap."""
    w, d, h = size
    obs = [k.box((w, d, h), (0, d / 2, 0), mat, min(w, d, h) * 0.16, 3)]
    obs.append(k.box((w * 1.04, d * 1.07, h * flap), (0, d / 2, h * (0.51 - flap / 2)), trim or mat, min(w, d) * 0.12, 2))
    if snap:
        obs.append(k.lathe([(0, 0.003), (0.0045, 0.0025), (0.006, 0), (0, 0)], 10, snap, (0, d * 1.04, h * (0.56 - flap)), (-math.pi / 2, 0, 0)))
    ob = k.join(obs, "pouch")
    ob.data.transform(m)
    return ob


def button(m, r, mat, flat_=0.35):
    ob = k.lathe([(0, r * flat_ * 0.6), (r * 0.55, r * flat_ * 0.6), (r * 0.72, r * flat_), (r, r * flat_ * 0.7), (r, 0), (0, 0)], 12, mat, (0, 0, 0), (-math.pi / 2, 0, 0))
    k.bake_transform(ob)
    ob.data.transform(m)
    return ob


# -------------------------------------------------------------------- hair
def scalp(body, inside, thick, mat, seed=0, rough=0.002, name="cap"):
    """The part of the head where inside(co) > 0, grown into a hair cap that
    thins out to nothing at the hairline."""
    ob = k.copy(body.head, name=name)
    me = ob.data
    bm = bmesh.new()
    bm.from_mesh(me)
    skin = {i for i, m in enumerate(me.materials) if m.name.startswith("complexion")}
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index not in skin or max(inside(v.co) for v in f.verts) <= -0.6], context="FACES")
    rim = {e for f in bm.faces if min(inside(v.co) for v in f.verts) < 0.6 for e in f.edges}
    bmesh.ops.subdivide_edges(bm, edges=list(rim), cuts=2, use_grid_fill=True)
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if max(inside(v.co) for v in f.verts) <= 0], context="FACES")
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=2e-5)
    bm.normal_update()
    new = {}
    for v in bm.verts:
        g = min(1.0, max(0.0, inside(v.co)))
        g = g * g * (3 - 2 * g)
        new[v] = v.co + v.normal * ((thick + rough * noise.noise(v.co * 90 + Vector((seed, 0, 0)))) * g - 0.0008 * (1 - g))
    for v, c in new.items():
        v.co = c
    for f in bm.faces:
        f.material_index = 0
    bm.to_mesh(me)
    bm.free()
    me.materials.clear()
    me.materials.append(mat)
    k.shade(ob, 80)
    return ob


def whisker(body, points, width, mat, name="whisker"):
    """One waxed twist of moustache through points, tapering to its tip."""
    path = [Vector(p) for p in points]
    fine = []
    n = len(path) - 1
    for i in range(17):
        f = i / 16 * n
        j = min(int(f), n - 1)
        t = f - j
        p0, p1, p2, p3 = path[max(j - 1, 0)], path[j], path[j + 1], path[min(j + 2, n)]
        fine.append(0.5 * ((2 * p1) + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (3 * p1 - p0 - 3 * p2 + p3) * t ** 3))
    rows = []
    for i, p in enumerate(fine):
        t = i / 16
        d = (fine[min(i + 1, 16)] - fine[max(i - 1, 0)]).normalized()
        side = d.cross(Vector((0, -1, 0))).normalized()
        out = side.cross(d)
        w = width * (0.55 + 0.75 * math.sin(min(1, t * 2.2 + 0.1) * math.pi / 2)) * max(0.06, (1 - t) ** 0.75)
        rows.append([p + (side * math.cos(a) + out * math.sin(a) * 0.7) * w * (1 + 0.10 * math.sin(a * 5 + t * 5)) for a in [math.tau * q / 12 for q in range(12)]])
    return k.grid(rows, mat, name, close_u=True, smooth=80)


def arm_band(body, tree, z, height, off, mat, prof=((0, 0), (0, 1), (1, 1), (1, 0)), wave=0.0, seed=0, seg=28, name="cuff", share=None):
    """A band round each arm on top of `tree`: cuffs, rolled sleeves, garters.
    prof = [(share of the height from the bottom, share of off)]."""
    out = []
    names = body.names
    arm = {i for i, n in enumerate(names) if n[:4] in ("Uppe", "Fore") and "Lid" not in n}
    for s in (-1, 1):
        co = [v.co for v in body.suit.data.vertices if s * v.co.x > 0.05 and sum(g.weight for g in v.groups if g.group in arm) > 0.6]
        def mid(h):
            near = [c for c in co if abs(c.z - h) < 0.02]
            return Vector((sum(c.x for c in near) / len(near), sum(c.y for c in near) / len(near), h))
        c0, c1 = mid(z), mid(z + max(height, 0.06))
        up = (c1 - c0).normalized()
        u = up.cross(Vector((0, 1, 0))).normalized()
        w = up.cross(u)
        base = np.zeros(seg)
        for h in np.linspace(-0.004, height + 0.004, 5):
            row = []
            for i in range(seg):
                a = math.tau * i / seg
                d = u * math.cos(a) + w * math.sin(a)
                c = c0 + up * h
                hit = tree.ray_cast(c + d * 0.14, -d, 0.14)[0]
                row.append((hit - c).length if hit else 0.0)
            base = np.maximum(base, row)
        base = sum(np.roll(base, q) * f for q, f in ((-2, .1), (-1, .2), (0, .4), (1, .2), (2, .1)))
        rows = []
        for q, (h, o) in enumerate(prof):
            row = []
            for i in range(seg):
                a = math.tau * i / seg
                d = u * math.cos(a) + w * math.sin(a)
                n_ = noise.noise(Vector((d.x * 2.2 + seed, d.y * 2.2, d.z * 2 + s * 3 + h * 1.5))) * wave
                row.append(c0 + up * (h * height + n_ * 0.8) + d * (base[i] - 0.001 + o * off + (n_ if o > 0.3 else 0)))
            rows.append(row)
        ob = k.grid(rows, mat, name, close_u=True, smooth=50)
        fit_weights(ob, body, False)
        body.parts.append(ob)
        out.append(ob)
    return out


ROLL = ((0.10, 0.1), (0.0, 0.45), (0.06, 0.85), (0.22, 1.0), (0.46, 0.86), (0.52, 0.62), (0.58, 0.80), (0.80, 0.76), (0.97, 0.55), (1.0, 0.05))
CUFF = ((0.04, 0.0), (0.0, 0.5), (0.05, 0.95), (0.90, 1.0), (1.0, 0.6), (0.98, 0.0))


LOCKS = 20   # locks share this many painted strips, so hair needs little picture


def lock_hair(body, roots, mat, seed=1, rings=6, sides=5, name="locks"):
    """roots = [(co, direction, length, width, lift, droop)]: tapered locks
    that start on the skin and march along it."""
    rng = random.Random(seed)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("Bake")
    cell = bm.faces.layers.int.new("lock")
    for co, way, length, width, lift, droop in roots:
        kind = rng.randrange(LOCKS)
        p = Vector(co)
        d = Vector(way).normalized()
        step = length / rings
        path = []
        s, nrm, _, _ = body.tree.find_nearest(p)
        for i in range(rings + 1):
            t = i / rings
            hit, n_, _, _ = body.tree.find_nearest(p)
            if (p - hit).length < 0.09:
                nrm = n_
            above = lift * math.sin(min(1.0, t * 1.25 + 0.12) * math.pi * 0.62)
            base = hit if (p - hit).dot(n_) < above or droop <= 0 else None
            path.append(((base + nrm * above) if base is not None else p.copy(), nrm.copy()))
            d = (d - nrm * d.dot(nrm) + Vector((0, 0, -droop))).normalized()
            p = path[-1][0] + d * step
        if way[2] < 0 and path[-1][0].z > path[0][0].z + length * 0.3:
            continue   # turned back on itself at a crease
        prev = None
        for i, (c, nr) in enumerate(path):
            t = i / rings
            a, b = path[max(i - 1, 0)][0], path[min(i + 1, rings)][0]
            fwd = (b - a).normalized()
            side = fwd.cross(nr).normalized()
            up = side.cross(fwd)
            w = width * (0.35 + 0.65 * math.sin(min(1, t * 1.5 + 0.18) * math.pi / 2)) * (1 - max(0, t - 0.45) / 0.55 * 0.93)
            ring = []
            for q in range(sides):
                an = math.tau * q / sides
                ring.append(bm.verts.new(c + side * math.cos(an) * w * 0.5 + up * math.sin(an) * w * 0.27))
            if prev:
                for q in range(sides):
                    f = bm.faces.new((prev[q], prev[(q + 1) % sides], ring[(q + 1) % sides], ring[q]))
                    f[cell] = kind + 1
                    for lp, (a_, b_) in zip(f.loops, ((q, i - 1), (q + 1, i - 1), (q + 1, i), (q, i))):
                        lp[uv].uv = (kind * 0.05 + 0.030 * a_ / sides, 0.065 * b_ / rings)
            prev = ring
        f = bm.faces.new(prev)
        f[cell] = kind + 1
        for lp in f.loops:
            lp[uv].uv = (kind * 0.05 + 0.015, 0.065)
    ob = k._from_bmesh(name, bm, mat, (0, 0, 0), (0, 0, 0), 75)
    return ob


def scatter(body, inside, count, seed=1, gap=0.010):
    """Evenly spread points on the skin where inside(co) > 0."""
    rng = random.Random(seed)
    faces = []
    me = body.head.data
    for p in me.polygons:
        if me.materials[p.material_index].name.startswith("complexion") and inside(p.center) > 0.05:
            faces.append(p)
    if not faces:
        return []
    areas = [p.area for p in faces]
    out = []
    for _ in range(count * 30):
        p = rng.choices(faces, areas)[0]
        vs = [me.vertices[i].co for i in p.vertices[:3]]
        a, b = rng.random(), rng.random()
        if a + b > 1:
            a, b = 1 - a, 1 - b
        c = vs[0] + (vs[1] - vs[0]) * a + (vs[2] - vs[0]) * b
        if all((c - o).length > gap for o in out):
            out.append(c)
            if len(out) >= count:
                break
    return out


def head_shape(jaw=1.0, chin=0.0, nose=1.0, nose_len=0.0, cheeks=0.0, length=1.0, skull=1.0, brow=0.0, lips=1.0):
    """Reshape the face. Eyes stay where the gaze bones expect them."""
    def g(d, s):
        return math.exp(-(d / s) ** 2)

    def f(c):
        if c.z < 1.50 or abs(c.x) > 0.14:
            return c
        w = min(1, max(0, (c.z - 1.52) / 0.03))
        x, y, z = c
        low = min(1, max(0, (1.655 - z) / 0.05)) * w
        x *= 1 + (jaw - 1) * low
        front = min(1, max(0, (-y - 0.02) / 0.06))
        z -= chin * low * front
        y -= chin * 0.35 * g(z - 1.565, 0.03) * front
        n = g(x, 0.017) * g(z - 1.640, 0.026) * min(1, max(0, (-y - 0.108) / 0.012))
        y -= (nose - 1) * 0.020 * n
        x *= 1 + (nose - 1) * 0.8 * n
        z -= nose_len * n
        ch = g(abs(x) - 0.046, 0.022) * g(z - 1.628, 0.026) * front
        x += math.copysign(cheeks * ch, x)
        y -= cheeks * 0.6 * ch
        y -= brow * g(z - 1.700, 0.012) * g(abs(x) - 0.03, 0.03) * front
        lp = g(z - 1.606, 0.010) * g(x, 0.026) * front
        y -= (lips - 1) * 0.006 * lp
        z += (lips - 1) * (z - 1.606) * 0.6 * lp
        up = min(1, max(0, (z - 1.70) / 0.05))
        x *= 1 + (skull - 1) * up
        z = 1.674 + (z - 1.674) * (1 + (length - 1) * w)
        return Vector((x, y, z))
    return f


# --------------------------------------------------------------- bake, save
HEAVY = 1.0


def assemble(body, name):
    obs = [o for o in body.parts]
    for o in obs:
        for g in body.names:
            if g not in o.vertex_groups:
                o.vertex_groups.new(name=g)
        me = o.data
        if SRC_UV not in me.uv_layers:
            me.uv_layers.new(name=SRC_UV, do_init=False)
        if "Bake" not in me.uv_layers:
            me.uv_layers.new(name="Bake", do_init=False)
        if "lock" not in me.attributes:
            me.attributes.new("lock", "INT", "FACE")
        if o is body.head:
            # The painted skin keeps its own seams: one piece for the face.
            uv = np.empty(len(me.loops) * 2, dtype=np.float32)
            me.uv_layers[SRC_UV].uv.foreach_get("vector", uv)
            me.uv_layers["Bake"].uv.foreach_set("vector", uv)
            me.attributes["lock"].data.foreach_set("value", [-1] * len(me.polygons))
        o.hide_render = False
    ob = k.join(obs, name)
    return ob


def unwrap(ob, face_boost=2.0, legs=0.5):
    """One layout for the figure: the face gets more of the picture, the
    trousers behind the counter less. Hair locks lie on top of each other."""
    me = ob.data
    n = len(me.loops)
    me.uv_layers.active = me.uv_layers["Bake"]
    lock = np.empty(len(me.polygons), dtype=int)
    me.attributes["lock"].data.foreach_get("value", lock)
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.context.tool_settings.mesh_select_mode = (False, False, True)
    for p, k_ in zip(me.polygons, lock):
        p.select = bool(k_ == 0)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(72), island_margin=0.0)
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.average_islands_scale()
    bpy.ops.object.mode_set(mode="OBJECT")
    layer = me.uv_layers["Bake"]   # the old handle dies with edit mode
    uv = np.empty(n * 2, dtype=np.float32)
    layer.uv.foreach_get("vector", uv)
    uv = uv.reshape(-1, 2)
    vi = np.empty(n, dtype=int)
    me.loops.foreach_get("vertex_index", vi)
    parent = list(range(n))

    def find(a):
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a
    seen = {}
    of = np.empty(n, dtype=int)
    for p in me.polygons:
        ls = p.loop_indices
        for l in ls:
            of[l] = lock[p.index]
            parent[find(l)] = find(ls[0])
            key = (vi[l], round(float(uv[l, 0]), 5), round(float(uv[l, 1]), 5))
            if key in seen:
                parent[find(l)] = find(seen[key])
            else:
                seen[key] = l
    root = np.array([find(i) for i in range(n)])
    co = np.empty(len(me.vertices) * 3, dtype=np.float32)
    me.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)[vi]
    order = np.argsort(root, kind="stable")
    cuts = np.nonzero(np.diff(root[order]))[0] + 1
    spot = 0
    # Each piece to its own spot, so only locks count as lying on another.
    for ids in np.split(order, cuts):
        mid = co[ids].mean(0)
        s = 1.0
        if of[ids[0]] <= 0:
            if mid[2] > 1.53:
                s = face_boost if of[ids[0]] < 0 else 1.2
            elif mid[2] < 0.86 and abs(mid[0]) < 0.24:
                s = legs
            spot += 1
            to = np.array([4.0 + 3.0 * (spot % 64), 3.0 * (spot // 64)])
        else:
            to = np.array([-3.0 * of[ids[0]], 0.0])
        c = (uv[ids].min(0) + uv[ids].max(0)) / 2
        uv[ids] = to + (uv[ids] - c) * s
    layer.uv.foreach_set("vector", uv.ravel())
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.pack_islands(margin=0.0016, margin_method="FRACTION", rotate=True, merge_overlap=True, shape_method="CONCAVE")
    bpy.ops.object.mode_set(mode="OBJECT")
    print("PIECES", spot, flush=True)


def bake(ob, out, stem, size=2048):
    from PIL import Image
    os.makedirs(out, exist_ok=True)
    s = bpy.context.scene
    s.render.engine = "CYCLES"
    mats = [m for m in ob.data.materials if m]
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob

    def run(kind, px, color, spp, use):
        t0 = time.time()
        img = k._image(kind, px, color)
        for m in use:
            node = m.node_tree.nodes.new("ShaderNodeTexImage")
            node.image = img
            node.name = "bake_target"
            m.node_tree.nodes.active = node
        s.cycles.samples = spp
        bpy.ops.object.bake(type="NORMAL" if kind == "NORMAL" else "EMIT", margin=6, use_clear=True)
        for m in use:
            m.node_tree.nodes.remove(m.node_tree.nodes["bake_target"])
        a = k._pixels(img)
        bpy.data.images.remove(img)
        print("BAKED", stem, kind, round(time.time() - t0, 1), flush=True)
        return a
    undo = k._emit_from(mats, "Base Color")
    alb = run("albedo", size, True, 2, mats)[..., :3]
    k._restore(undo)
    undo = k._emit_from(mats, "packed")
    pack = run("packed", size // 2, False, 2, mats)
    k._restore(undo)
    plain = k.Nodes("occlusion")
    ao = plain.add("AmbientOcclusion", {"Distance": 0.16}, samples=24)
    em = plain.add("Emission", {0: ao.outputs["AO"]})
    plain.t.links.new(em.outputs[0], plain.out.inputs[0])
    slots = list(ob.data.materials)
    for i in range(len(slots)):
        ob.data.materials[i] = plain.mat
    occ = run("OCCLUSION", size // 2, False, 3, [plain.mat])
    for i, m in enumerate(slots):
        ob.data.materials[i] = m
    nrm = run("NORMAL", size, False, 2, mats)[..., :3]

    def save(a, path, **kw):
        Image.fromarray((np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8), "RGB").save(path, **kw)
    p = os.path.join(out, stem)
    save(alb, p + "_albedo.webp", quality=92, method=4)
    save(np.dstack([occ[..., :1], pack[..., :2]]), p + "_orm.webp", quality=90, method=4)
    save(nrm, p + "_normal.webp", quality=95, method=4)


BUDGET = {"shirt": 5200, "tee": 700, "trousers": 2400, "boots_laced": 1500, "forearms": 1100, "cuff": 700, "collar": 1300,
          "cap": 1500, "vest": 4200, "coat": 5200, "skirt": 2600, "apron": 1800, "stitch": 500, "wristband": 500, "ear": 420, "scarf": 1100}


def trim_budget(body, budget):
    """Parts to their triangle budgets; the hands and skull thinner than the
    face people look at."""
    for ob in body.parts:
        want = {**BUDGET, **budget}.get(ob.name.split(".")[0])
        if want:
            slim(ob, want)
    head = body.head
    fine = head.vertex_groups.new(name="thin")
    for v_ in head.data.vertices:
        face = v_.co.z > 1.56 and v_.co.y < -0.045
        fine.add([v_.index], 0.15 if face else 0.45 if v_.co.z < 1.2 else 0.7, "REPLACE")
    modifier(head, "DECIMATE", ratio=0.66, vertex_group="thin", vertex_group_factor=1.0, use_collapse_triangulate=True)
    head.vertex_groups.remove(head.vertex_groups["thin"])
    k.shade(head, 60)


def finish(body, stem, out, tris=(26000, 7500, 2000), budget=None):
    """Join, bake and write <stem>.glb and its two lower levels, skinned to the
    pilot's joints."""
    trim_budget(body, budget or {})
    ob = assemble(body, stem)
    print("TRIANGLES", stem, k.triangles(ob), flush=True)
    unwrap(ob)
    bake(ob, out, stem)
    me = ob.data
    me.uv_layers.remove(me.uv_layers[SRC_UV])
    me.attributes.remove(me.attributes["lock"])
    me.materials.clear()
    me.polygons.foreach_set("material_index", [0] * len(me.polygons))
    total = k.triangles(ob)
    rig = body.rig
    made = []
    for want, suffix in zip(tris, ("", "_lod1", "_lod2")):
        level = k.copy(ob, name=stem + suffix)
        if want < total:
            modifier(level, "DECIMATE", ratio=want / total, use_collapse_triangulate=True)
        k.shade(level, 65)
        bpy.ops.object.select_all(action="DESELECT")
        bpy.context.view_layer.objects.active = level
        level.select_set(True)
        bpy.ops.object.vertex_group_limit_total(limit=4)
        bpy.ops.object.vertex_group_normalize_all(lock_active=False)
        level.parent = rig
        level.modifiers.new("rig", "ARMATURE").object = rig
        rig.select_set(True)
        bpy.ops.export_scene.gltf(filepath=os.path.join(out, stem + suffix + ".glb"), export_format="GLB", use_selection=True,
                                  export_materials="NONE", export_animations=False, export_yup=True, export_skins=True, export_def_bones=False)
        made.append(k.triangles(level))
        bpy.data.objects.remove(level)
    print("LODS", stem, made, flush=True)
    return ob
