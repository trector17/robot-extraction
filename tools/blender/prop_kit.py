"""Shared Blender helpers for the game's hand-modelled props.

Run with Blender as a Python module (`pip install bpy`, Python 3.13), no
window needed. A prop script builds meshes with the helpers below, gives each
one a procedural material, then calls `bake()` and `export_lods()`:

    <out>/<stem>.glb, <stem>_lod1.glb, <stem>_lod2.glb   geometry and UVs only
    <out>/<stem>_albedo.webp   colour; alpha = paint mask (what a tint recolours)
    <out>/<stem>_orm.webp      occlusion, roughness, metal
    <out>/<stem>_normal.png    tangent normals, rounded edges baked in

All three levels share one UV layout, so they share one set of textures.
Units are metres, Z up here (Y up in the game), front is +X.

Wear follows the shape: chips sit on real edges (bevel normal), dirt collects
in real corners (ambient occlusion), run-off streaks go down. No blotches laid
over a flat colour.
"""
import math
import os
import sys
import time

import bpy  # must load before bmesh
import bmesh
import bmesh
import numpy as np
from mathutils import Matrix, Vector


# ------------------------------------------------------------------- scene
def reset(threads=4):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    s.render.engine = "CYCLES"
    s.cycles.device = "CPU"
    s.render.threads_mode = "FIXED"
    s.render.threads = threads
    s.view_settings.view_transform = "Standard"
    world = bpy.data.worlds.new("w")
    s.world = world
    return s


def link(name, mesh, mat=None, loc=(0, 0, 0), rot=(0, 0, 0)):
    ob = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(ob)
    ob.location = loc
    ob.rotation_euler = rot
    if mat:
        mesh.materials.append(mat)
    return ob


def _from_bmesh(name, bm, mat, loc, rot, smooth=35):
    me = bpy.data.meshes.new(name)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()
    ob = link(name, me, mat, loc, rot)
    shade(ob, smooth)
    return ob


def shade(ob, angle=35):
    """Smooth shading with sharp edges past `angle` degrees."""
    me = ob.data
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
    me.set_sharp_from_angle(angle=math.radians(angle))
    return ob


# ------------------------------------------------------------------ shapes
def box(size, loc=(0, 0, 0), mat=None, bevel=0.01, seg=2, rot=(0, 0, 0), name="box"):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=size, verts=bm.verts)
    if bevel:
        bevel = min(bevel, min(size) * 0.45)
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, segments=seg, affect="EDGES", profile=0.6)
    return _from_bmesh(name, bm, mat, loc, rot)


def lathe(profile, seg=32, mat=None, loc=(0, 0, 0), rot=(0, 0, 0), name="lathe", smooth=35):
    """Revolve [(radius, z), ...] round Z. Radius 0 ends close with a fan."""
    bm = bmesh.new()
    rings = []
    for r, z in profile:
        if r <= 1e-6:
            rings.append([bm.verts.new((0, 0, z))])
        else:
            rings.append([bm.verts.new((r * math.cos(math.tau * i / seg), r * math.sin(math.tau * i / seg), z))
                          for i in range(seg)])
    for a, b in zip(rings, rings[1:]):
        for i in range(seg):
            j = (i + 1) % seg
            if len(a) == 1 and len(b) == 1:
                continue
            if len(a) == 1:
                bm.faces.new((a[0], b[j], b[i]))
            elif len(b) == 1:
                bm.faces.new((a[i], a[j], b[0]))
            else:
                bm.faces.new((a[i], a[j], b[j], b[i]))
    return _from_bmesh(name, bm, mat, loc, rot, smooth)


def cyl(r, h, loc=(0, 0, 0), mat=None, seg=24, bevel=0.0, rot=(0, 0, 0), name="cyl"):
    b = min(bevel, r * 0.4, h * 0.4)
    p = [(0, -h / 2), (r - b, -h / 2)]
    if b:
        p += [(r, -h / 2 + b), (r, h / 2 - b)]
    else:
        p += [(r, h / 2)]
    if b:
        p += [(r - b, h / 2)]
    p += [(0, h / 2)]
    return lathe(p, seg, mat, loc, rot, name)


def rod(a, b, r, mat=None, seg=8, name="rod"):
    a, b = Vector(a), Vector(b)
    d = b - a
    ob = cyl(r, d.length, (a + b) / 2, mat, seg, name=name)
    ob.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
    return ob


def tube(points, r, mat=None, seg=8, name="tube", smooth_path=True):
    """A bent pipe, hose or cable through the points."""
    cu = bpy.data.curves.new(name, "CURVE")
    cu.dimensions = "3D"
    cu.bevel_depth = r
    cu.bevel_resolution = max(1, seg // 4)
    cu.resolution_u = 4
    sp = cu.splines.new("NURBS" if smooth_path else "POLY")
    sp.points.add(len(points) - 1)
    for p, q in zip(sp.points, points):
        p.co = (*q, 1)
    if smooth_path:
        sp.use_endpoint_u = True
        sp.order_u = min(4, len(points))
    ob = bpy.data.objects.new(name, cu)
    bpy.context.collection.objects.link(ob)
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    bpy.data.objects.remove(ob)
    return shade(link(name, me, mat))


def grid(rows, mat=None, name="grid", close_u=False, close_v=False, smooth=40):
    """Skin a grid of points: rows[v][u] = (x, y, z). The way to make a
    curved panel, a car body or a cloth fold."""
    bm = bmesh.new()
    vs = [[bm.verts.new(p) for p in row] for row in rows]
    nv, nu = len(vs), len(vs[0])
    for v in range(nv if close_v else nv - 1):
        for u in range(nu if close_u else nu - 1):
            q = (vs[v][u], vs[v][(u + 1) % nu], vs[(v + 1) % nv][(u + 1) % nu], vs[(v + 1) % nv][u])
            try:
                bm.faces.new(q)
            except ValueError:
                pass
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    return _from_bmesh(name, bm, mat, (0, 0, 0), (0, 0, 0), smooth)


def extrude_outline(points, depth, mat=None, bevel=0.005, axis="Y", loc=(0, 0, 0), name="plate"):
    """A flat outline [(a, b)] in the plane across `axis`, centred depth."""
    bm = bmesh.new()
    def at(p, d):
        return {"X": (d, p[0], p[1]), "Y": (p[0], d, p[1]), "Z": (p[0], p[1], d)}[axis]
    lo = [bm.verts.new(at(p, -depth / 2)) for p in points]
    hi = [bm.verts.new(at(p, depth / 2)) for p in points]
    bm.faces.new(lo)
    bm.faces.new(list(reversed(hi)))
    n = len(points)
    for i in range(n):
        bm.faces.new((lo[i], hi[i], hi[(i + 1) % n], lo[(i + 1) % n]))
    if bevel:
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, segments=2, affect="EDGES", clamp_overlap=True)
    return _from_bmesh(name, bm, mat, loc, (0, 0, 0))


def modifier(ob, kind, **kw):
    """Add and apply one modifier."""
    m = ob.modifiers.new("m", kind)
    for k, v in kw.items():
        setattr(m, k, v)
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    old = ob.data
    ob.modifiers.clear()
    ob.data = me
    bpy.data.meshes.remove(old)
    return ob


def cut(ob, cutter, op="DIFFERENCE"):
    modifier(ob, "BOOLEAN", object=cutter, operation=op, solver="EXACT")
    bpy.data.objects.remove(cutter)
    return ob


def copy(ob, matrix=None, name=None):
    n = ob.copy()
    n.data = ob.data.copy()
    bpy.context.collection.objects.link(n)
    if matrix is not None:
        n.matrix_world = matrix @ ob.matrix_world
    if name:
        n.name = name
    return n


def mirror_y(ob):
    n = copy(ob)
    bake_transform(n)
    n.data.transform(Matrix.Scale(-1, 4, (0, 1, 0)))
    n.data.flip_normals()
    return n


def bake_transform(ob):
    bpy.context.view_layer.update()
    ob.data.transform(ob.matrix_world)
    ob.matrix_world = Matrix.Identity(4)
    return ob


def dent(ob, centre, radius, depth, direction=(0, 0, -1)):
    """Push a soft hollow into the panel (needs enough vertices)."""
    c, d = Vector(centre), Vector(direction).normalized()
    for v in ob.data.vertices:
        k = max(0.0, 1 - ((v.co - c).length / radius) ** 2)
        v.co += d * depth * k * k
    ob.data.update()
    return ob


def noise_displace(ob, amount, scale, seed=0):
    from mathutils import noise
    for v in ob.data.vertices:
        v.co += noise.noise_vector(v.co * scale + Vector((seed * 7.1, 0, 0))) * amount
    ob.data.update()
    return ob


def join(objects, name):
    for o in objects:
        bake_transform(o)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    if len(objects) > 1:
        bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active
    ob.name = name
    ob.data.name = name
    return ob


# --------------------------------------------------------------- materials
class Nodes:
    """Terse node wiring: n.add(type, inputs..., **props) returns the node."""

    def __init__(self, name):
        self.mat = bpy.data.materials.new(name)
        self.mat.use_nodes = True
        self.t = self.mat.node_tree
        self.t.nodes.clear()
        self.out = self.t.nodes.new("ShaderNodeOutputMaterial")
        self.geo = self.t.nodes.new("ShaderNodeNewGeometry")
        self.coord = self.t.nodes.new("ShaderNodeTexCoord").outputs["Object"]
        self.shared = {}   # ray-traced masks are the slow part: one node each

    def sock(self, node, key, value):
        s = node.inputs[key]
        if isinstance(value, bpy.types.NodeSocket):
            self.t.links.new(value, s)
        elif isinstance(value, (tuple, list)) and len(value) == 3 and s.type == "RGBA":
            s.default_value = (*value, 1)
        else:
            s.default_value = value

    def add(self, kind, inputs=None, **props):
        node = self.t.nodes.new("ShaderNode" + kind)
        for k, v in props.items():
            setattr(node, k, v)
        for k, v in (inputs or {}).items():
            self.sock(node, k, v)
        return node

    def math(self, op, a, b=0.0, c=0.0):
        n = self.add("Math", {0: a, 1: b, 2: c}, operation=op)
        n.use_clamp = op in ("MULTIPLY", "SUBTRACT")
        return n.outputs[0]

    def noise(self, scale, detail=6, rough=0.55, stretch=(1, 1, 1), distort=0.0, offset=0.0):
        m = self.add("Mapping", {"Vector": self.coord, "Scale": stretch, "Location": (offset, offset * 0.7, 0)})
        return self.add("TexNoise", {"Vector": m.outputs[0], "Scale": scale, "Detail": detail,
                                     "Roughness": rough, "Distortion": distort}).outputs[0]

    def ramp(self, x, lo, hi, a=0.0, b=1.0):
        return self.add("MapRange", {0: x, 1: lo, 2: hi, 3: a, 4: b}, interpolation_type="SMOOTHSTEP").outputs[0]

    def mix(self, fac, a, b):
        n = self.add("Mix", data_type="RGBA")
        self.sock(n, 0, fac)
        for i, v in ((6, a), (7, b)):
            self.sock(n, i, v)
        return n.outputs[2]

    def mixf(self, fac, a, b):
        return self.add("MapRange", {0: fac, 1: 0.0, 2: 1.0, 3: a, 4: b}).outputs[0]

    def edges(self, radius=0.012, lo=0.012, hi=0.09):
        """1 on exposed convex edges, 0 on flats and in hollows."""
        key = ("edges", radius, lo, hi)
        if key not in self.shared:
            self.shared[key] = self._edges(radius, lo, hi)
        return self.shared[key]

    def _edges(self, radius, lo, hi):
        b = self.add("Bevel", {"Radius": radius}, samples=8).outputs[0]
        d = self.add("VectorMath", {0: b, 1: self.geo.outputs["Normal"]}, operation="DOT_PRODUCT").outputs["Value"]
        e = self.math("SUBTRACT", 1.0, d)
        hollow = self.add("AmbientOcclusion", {"Distance": radius * 3}, samples=8).outputs["AO"]
        return self.math("MULTIPLY", self.ramp(e, lo, hi), self.ramp(hollow, 0.55, 0.85))

    def cavity(self, dist=0.12):
        """1 in corners and under parts, 0 in the open."""
        if dist not in self.shared:
            ao = self.add("AmbientOcclusion", {"Distance": dist}, samples=12).outputs["AO"]
            self.shared[dist] = self.ramp(ao, 0.95, 0.35)
        return self.shared[dist]

    def finish(self, color, rough, metal, mask=0.0, height=None, bump=0.002, bevel=0.006):
        """Principled surface; the paint mask travels to bake() by name."""
        normal = self.add("Bevel", {"Radius": bevel}, samples=8).outputs[0]
        if height is not None:
            normal = self.add("Bump", {"Height": height, "Strength": 1.0, "Distance": bump, "Normal": normal}).outputs[0]
        p = self.add("BsdfPrincipled", {"Normal": normal})
        for k, v in (("Base Color", color), ("Roughness", rough), ("Metallic", metal)):
            self.sock(p, k, v)
        p.name = "surface"
        # Roughness, metal and mask share one bake pass as red, green, blue.
        self.add("CombineColor", {0: rough, 1: metal, 2: mask}).name = "packed"
        self.t.links.new(p.outputs[0], self.out.inputs[0])
        return self.mat


RUST_DARK = (0.055, 0.022, 0.010)
RUST_MID = (0.170, 0.062, 0.020)
RUST_HOT = (0.330, 0.130, 0.038)


def _rust_color(n):
    a = n.noise(9, 9, 0.68)
    b = n.noise(46, 5, 0.6, offset=3)
    c = n.mix(n.ramp(a, 0.35, 0.6), RUST_DARK, RUST_MID)
    return n.mix(n.math("MULTIPLY", n.ramp(b, 0.5, 0.72), 0.75), c, RUST_HOT)


def painted(name, color, rust=0.35, wear=0.5, rough=0.42, dust=0.35, primer=(0.16, 0.15, 0.14), chalk=0.25, tintable=True):
    """Paint on sheet steel. `rust` 0..1 how far corrosion has crept out from
    the edges and seams, `wear` how chipped the edges are, `dust` how much
    dirt sits in corners, `chalk` sun-bleaching on top faces."""
    n = Nodes(name)
    fine, broad = n.noise(60, 5, 0.65), n.noise(2.6, 7, 0.62)
    edge = n.edges()
    ragged = n.math("ADD", n.math("MULTIPLY", n.ramp(fine, 0.35, 0.65), 0.4), n.math("MULTIPLY", n.ramp(n.noise(9, 6, 0.6, offset=8), 0.38, 0.64), 0.35))
    chip = n.ramp(n.math("MULTIPLY_ADD", edge, 0.6, ragged), 1.12 - 0.5 * wear, 1.17 - 0.5 * wear)
    cav = n.cavity()
    # Corrosion creeps out of corners and chipped edges, broken up by noise.
    streaks = n.ramp(n.noise(7, 4, 0.5, stretch=(1, 1, 0.07), offset=9), 0.52, 0.7)
    creep = n.math("ADD", n.math("MULTIPLY", cav, 0.5), n.math("MULTIPLY", n.edges(0.05, 0.01, 0.12), 0.34))
    creep = n.math("ADD", creep, n.math("MULTIPLY", streaks, 0.16))
    patchy = n.math("ADD", n.math("MULTIPLY", n.ramp(n.noise(3.1, 8, 0.66, offset=5), 0.4, 0.66), 0.34),
                    n.math("MULTIPLY", n.ramp(n.noise(17, 7, 0.7, offset=6), 0.36, 0.64), 0.30))
    r = n.math("ADD", creep, patchy)
    at = 1.02 - 0.72 * rust
    rusted = n.ramp(r, at, at + 0.05) if rust > 0 else 0.0
    halo = n.ramp(r, at - 0.16, at + 0.04) if rust > 0 else 0.0
    up = n.add("SeparateXYZ", {0: n.geo.outputs["Normal"]}).outputs[2]
    base = n.mix(n.math("MULTIPLY", n.ramp(broad, 0.38, 0.66), 0.16), color, tuple(c * 0.62 for c in color))
    pale = tuple(min(1, c * 0.72 + 0.16) for c in color)
    base = n.mix(n.math("MULTIPLY", n.ramp(up, 0.3, 0.95), n.math("MULTIPLY", n.ramp(broad, 0.3, 0.7), chalk)), base, pale)
    base = n.mix(n.math("MULTIPLY", halo, 0.55), base, tuple(c * 0.35 + r_ * 0.65 for c, r_ in zip(color, RUST_MID)))
    base = n.mix(chip, base, primer)
    rust_c = _rust_color(n)
    base = n.mix(rusted, base, rust_c)
    grit = n.math("MULTIPLY", n.math("ADD", n.math("MULTIPLY", cav, 0.8), n.math("MULTIPLY", n.ramp(up, 0.5, 1), 0.25)), dust)
    grit = n.math("MULTIPLY", grit, n.ramp(n.noise(5, 7, 0.6, offset=2), 0.25, 0.7))
    base = n.mix(grit, base, (0.135, 0.105, 0.075))
    ro = n.mixf(rusted, n.mixf(chip, n.mixf(n.ramp(broad, 0.3, 0.7), rough - 0.07, rough + 0.12), 0.5), 0.93)
    ro = n.mixf(grit, ro, 0.95)
    metal = n.math("MULTIPLY", chip, n.math("SUBTRACT", 1.0, rusted))
    paint = n.math("MULTIPLY", n.math("SUBTRACT", 1.0, chip), n.math("SUBTRACT", 1.0, rusted)) if tintable else 0.0
    h = n.math("ADD", n.math("MULTIPLY", n.math("SUBTRACT", 1.0, chip), 0.45), n.math("MULTIPLY", rusted, n.noise(80, 6, 0.7)))
    return n.finish(base, ro, n.math("MULTIPLY", metal, 0.85), paint, h, 0.0016)


def steel(name, color=(0.33, 0.33, 0.34), rough=0.42, rust=0.25, grain=0.0):
    """Bare or galvanised steel with rust in the corners."""
    n = Nodes(name)
    a = n.noise(3.5, 7, 0.6)
    scratch = n.noise(20, 5, 0.6, stretch=(1, 1, 24) if grain else (1, 6, 1))
    base = n.mix(n.ramp(a, 0.35, 0.68), tuple(c * 0.7 for c in color), color)
    base = n.mix(n.math("MULTIPLY", n.edges(), 0.6), base, tuple(min(1, c * 1.5 + 0.06) for c in color))
    r = n.math("ADD", n.math("MULTIPLY", n.cavity(), 0.55), n.math("MULTIPLY", n.ramp(n.noise(8, 8, 0.7, offset=5), 0.36, 0.66), 0.55))
    rusted = n.ramp(r, 0.98 - 0.72 * rust, 1.06 - 0.72 * rust) if rust > 0 else 0.0
    base = n.mix(rusted, base, _rust_color(n))
    ro = n.mixf(rusted, n.mixf(scratch, rough - 0.12, rough + 0.18), 0.92)
    return n.finish(base, ro, n.mixf(rusted, 0.9, 0.1), 0.0, n.math("ADD", scratch, rusted), 0.0009)


def rusted_through(name, bright=0.5):
    """Steel that is rust all over: scale, pits, run-off."""
    n = Nodes(name)
    big = n.noise(4.5, 9, 0.66, distort=0.4)
    fine = n.noise(70, 5, 0.65, offset=4)
    streak = n.noise(8, 4, 0.5, stretch=(1, 1, 0.08), offset=9)
    c = _rust_color(n)
    c = n.mix(n.math("MULTIPLY", n.ramp(big, 0.52, 0.7), bright), c, RUST_HOT)
    c = n.mix(n.math("MULTIPLY", n.ramp(streak, 0.55, 0.75), 0.6), c, RUST_DARK)
    c = n.mix(n.math("MULTIPLY", n.edges(), 0.5), c, (0.21, 0.17, 0.15))
    c = n.mix(n.math("MULTIPLY", n.cavity(), 0.6), c, (0.045, 0.028, 0.02))
    return n.finish(c, n.mixf(fine, 0.8, 0.97), 0.12, 0.0, n.math("ADD", big, n.math("MULTIPLY", fine, 0.6)), 0.003)


def rubber(name, color=(0.022, 0.022, 0.024), dust=0.5, dirt=(0.16, 0.125, 0.09)):
    n = Nodes(name)
    base = n.mix(n.ramp(n.noise(4, 6), 0.35, 0.7), color, tuple(c * 1.9 + 0.006 for c in color))
    base = n.mix(n.math("MULTIPLY", n.edges(0.008), 0.5), base, tuple(c * 2.4 + 0.02 for c in color))
    d = n.math("MULTIPLY", n.math("ADD", n.math("MULTIPLY", n.cavity(0.03), 0.9), 0.12), n.ramp(n.noise(6, 8, 0.65, offset=2), 0.3, 0.68))
    base = n.mix(n.math("MULTIPLY", d, dust), base, dirt)
    fine = n.noise(120, 3, 0.6)
    return n.finish(base, n.mixf(d, 0.72, 0.96), 0.0, 0.0, fine, 0.0006, bevel=0.003)


def plastic(name, color, rough=0.5, dust=0.4):
    n = Nodes(name)
    base = n.mix(n.ramp(n.noise(5, 6), 0.35, 0.7), tuple(c * 0.8 for c in color), color)
    base = n.mix(n.math("MULTIPLY", n.edges(), 0.4), base, tuple(min(1, c * 1.4 + 0.03) for c in color))
    d = n.math("MULTIPLY", n.cavity(), dust)
    base = n.mix(d, base, (0.12, 0.095, 0.07))
    return n.finish(base, n.mixf(d, rough, 0.95), 0.0, 0.0, n.noise(150, 3), 0.0003)


def glass(name, color=(0.028, 0.040, 0.042), dirt=0.4):
    """Opaque dark safety glass with a dirt line (no transparency cost)."""
    n = Nodes(name)
    d = n.math("MULTIPLY", n.math("ADD", n.math("MULTIPLY", n.cavity(0.1), 0.8), 0.15), n.ramp(n.noise(4, 8, 0.65), 0.35, 0.7))
    d = n.math("MULTIPLY", d, dirt)
    return n.finish(n.mix(d, color, (0.17, 0.14, 0.105)), n.mixf(d, 0.07, 0.8), 0.0, 0.0, None)


def glow(name, color):
    n = Nodes(name)
    return n.finish(color, 0.3, 0.0, 0.0, None)


def cloth(name, color, weave=420, fade=0.3, dirt=0.35, tintable=True):
    n = Nodes(name)
    base = n.mix(n.math("MULTIPLY", n.ramp(n.noise(5, 6), 0.35, 0.7), 0.5), color, tuple(c * 0.6 for c in color))
    base = n.mix(n.math("MULTIPLY", n.edges(0.01), fade), base, tuple(min(1, c * 1.3 + 0.05) for c in color))
    d = n.math("MULTIPLY", n.cavity(0.05), dirt)
    base = n.mix(d, base, tuple(c * 0.25 for c in color))
    w = n.add("TexWave", {"Vector": n.coord, "Scale": weave / 6.28}).outputs[1]
    return n.finish(base, 0.88, 0.0, 1.0 if tintable else 0.0, n.math("ADD", w, n.noise(160, 3)), 0.0005)


def cardboard(name, color=(0.40, 0.255, 0.135)):
    """Kraft board: faint flutes, soft fibre, scuffed pale edges, damp foot."""
    n = Nodes(name)
    fibre = n.noise(90, 4, 0.7, stretch=(1, 1, 0.18))
    flute = n.add("TexWave", {"Vector": n.coord, "Scale": 26, "Distortion": 0.4}, bands_direction="X").outputs[1]
    base = n.mix(n.math("MULTIPLY", n.ramp(fibre, 0.3, 0.75), 0.35), color, tuple(c * 0.72 for c in color))
    base = n.mix(n.math("MULTIPLY", flute, 0.06), base, tuple(c * 0.6 for c in color))
    base = n.mix(n.math("MULTIPLY", n.edges(0.01), 0.6), base, (0.58, 0.43, 0.27))
    z = n.add("SeparateXYZ", {0: n.coord}).outputs[2]
    damp = n.ramp(n.math("ADD", z, n.math("MULTIPLY", n.math("SUBTRACT", n.noise(6, 6), 0.5), 0.22)), 0.10, 0.04)
    base = n.mix(n.math("MULTIPLY", damp, 0.6), base, (0.15, 0.09, 0.05))
    base = n.mix(n.math("MULTIPLY", n.cavity(0.05), 0.4), base, (0.13, 0.08, 0.045))
    return n.finish(base, 0.92, 0.0, 0.0, n.math("ADD", n.math("MULTIPLY", flute, 0.4), fibre), 0.0007, bevel=0.004)


def wood(name, color=(0.30, 0.185, 0.095), axis=0, dirt=0.5):
    """Sawn timber with the grain along the given object axis (0 X, 1 Y, 2 Z)."""
    n = Nodes(name)
    st = [9.0, 9.0, 9.0]
    st[axis] = 0.55
    grain = n.noise(5, 9, 0.62, stretch=st, distort=0.6)
    fine = n.noise(26, 5, 0.6, stretch=st, offset=4)
    base = n.mix(n.ramp(grain, 0.36, 0.64), tuple(c * 0.52 for c in color), color)
    base = n.mix(n.math("MULTIPLY", n.ramp(fine, 0.55, 0.75), 0.45), base, tuple(c * 0.34 for c in color))
    base = n.mix(n.math("MULTIPLY", n.edges(0.01), 0.5), base, tuple(min(1, c * 1.4 + 0.05) for c in color))
    base = n.mix(n.math("MULTIPLY", n.cavity(0.06), dirt), base, (0.05, 0.035, 0.025))
    return n.finish(base, 0.82, 0.0, 0.0, n.math("ADD", grain, fine), 0.0016)


# -------------------------------------------------------------- UV and bake
def unwrap(ob, margin=0.004, angle=60):
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    while ob.data.uv_layers:
        ob.data.uv_layers.remove(ob.data.uv_layers[0])
    ob.data.uv_layers.new(name="UVMap")
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(angle), island_margin=margin, area_weight=0.0, scale_to_bounds=False)
    bpy.ops.uv.average_islands_scale()
    bpy.ops.uv.pack_islands(margin=margin, rotate=True)
    bpy.ops.object.mode_set(mode="OBJECT")


def _image(name, size, color):
    img = bpy.data.images.new(name, size, size, alpha=False, float_buffer=not color)
    if not color:
        img.colorspace_settings.name = "Non-Color"
    return img


def _pixels(img):
    a = np.empty(len(img.pixels), dtype=np.float32)
    img.pixels.foreach_get(a)
    return np.flipud(a.reshape(img.size[1], img.size[0], 4))


def _emit_from(mats, pick):
    """Point every material's output at an emission of colour or packed."""
    undo = []
    for m in mats:
        t = m.node_tree
        out = next(x for x in t.nodes if x.type == "OUTPUT_MATERIAL")
        surf = t.nodes["surface"]
        em = t.nodes.new("ShaderNodeEmission")
        if pick == "packed":
            t.links.new(t.nodes["packed"].outputs[0], em.inputs[0])
        elif surf.inputs[0].is_linked:
            t.links.new(surf.inputs[0].links[0].from_socket, em.inputs[0])
        else:
            em.inputs[0].default_value = surf.inputs[0].default_value
        t.links.new(em.outputs[0], out.inputs[0])
        undo.append((t, em, surf, out))
    return undo


def _restore(undo):
    for t, em, surf, out in undo:
        t.nodes.remove(em)
        t.links.new(surf.outputs[0], out.inputs[0])


def bake(ob, size, out_dir, stem, samples=4, normal_size=None, decals=None, ao_distance=0.5):
    """Bake the object's procedural materials into one texture set.
    `decals(albedo, orm)` may paint lettering into the arrays (float 0..1,
    top row first, sRGB colour) before they are saved."""
    from PIL import Image
    os.makedirs(out_dir, exist_ok=True)
    s = bpy.context.scene
    mats = [m for m in ob.data.materials if m]
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob

    def run(kind, px, color, spp):
        start = time.time()
        img = _image(kind, px, color)
        for m in mats:
            node = m.node_tree.nodes.new("ShaderNodeTexImage")
            node.image = img
            node.name = "bake_target"
            m.node_tree.nodes.active = node
        s.cycles.samples = spp
        bpy.ops.object.bake(type="NORMAL" if kind == "NORMAL" else "EMIT", margin=max(4, px // 128), use_clear=True)
        for m in mats:
            m.node_tree.nodes.remove(m.node_tree.nodes["bake_target"])
        px_data = _pixels(img)
        print("BAKED", stem, kind, round(time.time() - start, 1), "s", flush=True)
        bpy.data.images.remove(img)
        return px_data

    chan = {}
    for key in ("albedo", "packed"):
        undo = _emit_from(mats, key)
        chan[key] = run(key, size, key == "albedo", samples)
        _restore(undo)
    # Occlusion on a plain material: running the full materials for it is slow.
    # It is soft, so half size is enough.
    plain = Nodes("occlusion")
    ao = plain.add("AmbientOcclusion", {"Distance": ao_distance}, samples=24)
    em = plain.add("Emission", {0: ao.outputs["AO"]})
    plain.t.links.new(em.outputs[0], plain.out.inputs[0])
    worn, slots = mats, list(ob.data.materials)
    for i in range(len(slots)):
        ob.data.materials[i] = plain.mat
    mats = [plain.mat]
    half = run("OCCLUSION", size // 2, False, 3)
    chan["ao"] = np.repeat(np.repeat(half, 2, 0), 2, 1)
    mats = worn
    for i, m in enumerate(slots):
        ob.data.materials[i] = m
    albedo = np.dstack([chan["albedo"][..., :3], chan["packed"][..., 2:3]])
    orm = np.dstack([chan["ao"][..., :1], chan["packed"][..., :2]])
    if decals:
        albedo, orm = decals(albedo, orm)
    nrm = run("NORMAL", normal_size or size, False, 3)[..., :3]

    def save(a, path, **kw):
        a = (np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8)
        Image.fromarray(a, "RGBA" if a.shape[2] == 4 else "RGB").save(path, **kw)
    p = os.path.join(out_dir, stem)
    save(albedo, p + "_albedo.webp", quality=92, method=4, exact=True)
    save(orm, p + "_orm.webp", quality=90, method=4)
    save(nrm, p + "_normal.png")


# ------------------------------------------------------------------ export
def decimated(ob, ratio, name):
    n = copy(ob, name=name)
    if ratio < 1.0:
        modifier(n, "DECIMATE", ratio=ratio, use_collapse_triangulate=True)
    shade(n, 40)
    return n


def triangles(ob):
    return sum(len(p.vertices) - 2 for p in ob.data.polygons)


def export_glb(ob, path):
    """Geometry, normals and UVs only. The game adds the material."""
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    keep = list(ob.data.materials)
    index = [p.material_index for p in ob.data.polygons]
    ob.data.materials.clear()
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_apply=True,
                              export_materials="NONE", export_animations=False, export_tangents=False, export_yup=True)
    for m in keep:
        ob.data.materials.append(m)
    ob.data.polygons.foreach_set("material_index", index)


def export_lods(ob, out_dir, stem, ratios=(1.0, 0.3, 0.08)):
    os.makedirs(out_dir, exist_ok=True)
    made = []
    for ratio, suffix in zip(ratios, ("", "_lod1", "_lod2")):
        level = decimated(ob, ratio, stem + suffix)
        export_glb(level, os.path.join(out_dir, stem + suffix + ".glb"))
        made.append(triangles(level))
        bpy.data.objects.remove(level)
    print("LODS", stem, made)
    return made


def baked_material(out_dir, stem, tint=(1, 1, 1)):
    """The texture set as a Blender material, for previews of the real result."""
    m = bpy.data.materials.new(stem + "_baked")
    m.use_nodes = True
    t = m.node_tree
    p = next(x for x in t.nodes if x.type == "BSDF_PRINCIPLED")
    def tex(kind, ext, color):
        n = t.nodes.new("ShaderNodeTexImage")
        n.image = bpy.data.images.load(os.path.join(out_dir, "%s_%s.%s" % (stem, kind, ext)), check_existing=False)
        n.image.alpha_mode = "CHANNEL_PACKED"
        if not color:
            n.image.colorspace_settings.name = "Non-Color"
        return n
    a, o, nm = tex("albedo", "webp", True), tex("orm", "webp", False), tex("normal", "png", False)
    mx = t.nodes.new("ShaderNodeMix")
    mx.data_type, mx.blend_type = "RGBA", "MULTIPLY"
    mx.inputs[7].default_value = (*tint, 1)
    t.links.new(a.outputs[1], mx.inputs[0])
    t.links.new(a.outputs[0], mx.inputs[6])
    t.links.new(mx.outputs[2], p.inputs["Base Color"])
    sep = t.nodes.new("ShaderNodeSeparateColor")
    t.links.new(o.outputs[0], sep.inputs[0])
    t.links.new(sep.outputs[1], p.inputs["Roughness"])
    t.links.new(sep.outputs[2], p.inputs["Metallic"])
    nn = t.nodes.new("ShaderNodeNormalMap")
    t.links.new(nm.outputs[0], nn.inputs[1])
    t.links.new(nn.outputs[0], p.inputs["Normal"])
    return m


def preview(objects, path, eye, look, size=(960, 600), samples=24, lens=45, ground=True):
    """Daylight picture of the given objects only."""
    s = bpy.context.scene
    hidden = [o for o in s.objects if o not in objects]
    for o in hidden:
        o.hide_render = True
    extra = []
    if ground:
        g = box((60, 60, 0.02), (0, 0, -0.011), plastic("ground", (0.27, 0.22, 0.17), 0.95), bevel=0)
        extra.append(g)
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy, sun.data.angle, sun.data.color = 3.6, 0.03, (1, 0.93, 0.82)
    sun.rotation_euler = (0.85, 0.15, 0.7)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.lens = lens
    cam.location = eye
    cam.rotation_euler = (Vector(look) - Vector(eye)).to_track_quat("-Z", "Y").to_euler()
    for o in (sun, cam):
        bpy.context.collection.objects.link(o)
        extra.append(o)
    s.camera = cam
    s.world.use_nodes = True
    bg = s.world.node_tree.nodes.get("Background")
    bg.inputs[0].default_value, bg.inputs[1].default_value = (0.55, 0.66, 0.82, 1), 0.7
    s.render.resolution_x, s.render.resolution_y = size
    s.cycles.samples = samples
    s.cycles.use_denoising = True
    s.render.filepath = path
    bpy.ops.render.render(write_still=True)
    for o in extra:
        bpy.data.objects.remove(o)
    for o in hidden:
        o.hide_render = False


def build(ob, stem, size, preview_from, look=(0, 0, 0.5), tint=(1, 1, 1), ratios=(1.0, 0.3, 0.08), lift=0.0, uv_angle=60, **bake_kw):
    """Command line of every prop script:
        script.py OUT_DIR [picture.png]     bake, export, show the baked result
        script.py --draft picture.png       quick look at the shape and materials
    """
    draft = sys.argv[1] == "--draft"
    if draft:
        print("TRIANGLES", stem, triangles(ob))
    else:
        out = sys.argv[1]
        unwrap(ob, angle=uv_angle)
        bake(ob, size, out, stem, **bake_kw)
        export_lods(ob, out, stem, ratios)
        ob.data.materials.clear()
        ob.data.materials.append(baked_material(out, stem, tint))
    if len(sys.argv) > 2:
        ob.location.z = lift
        preview([ob], sys.argv[2], preview_from, look, samples=8 if draft else 16)
