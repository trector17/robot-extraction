"""Small indexed geometry builder shared by the electrical-service studies."""

from collections import defaultdict
from itertools import product
from math import cos, pi, radians, sin

import bpy
import numpy as np
from mathutils import Euler, Matrix, Vector

V = Vector
X, Y, Z = [V(p) for p in ((1, 0, 0), (0, 1, 0), (0, 0, 1))]
I = Matrix.Identity(3)


def turn(x=0, y=0, z=0):
    return Euler(tuple(map(radians, (x, y, z)))).to_matrix()


def rgb(value):
    return tuple((int(value[i : i + 2], 16) / 255) ** 2.2 for i in (0, 2, 4))


def dye(name, rough, metal):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    tree = mat.node_tree
    bs = tree.nodes["Principled BSDF"]
    bs.inputs["Roughness"].default_value = rough
    bs.inputs["Metallic"].default_value = metal
    node = tree.nodes.new("ShaderNodeVertexColor")
    node.layer_name = "Dye"
    tree.links.new(node.outputs["Color"], bs.inputs["Base Color"])
    return mat


class Mesh:
    def __init__(self, lod):
        self.lod = lod
        self.joint = None
        self.vertices, self.groups, self.faces, self.ids, self.smooth, self.uv = [], [], [], [], [], []

    def v(self, p, group=None):
        self.vertices.append(V(p))
        self.groups.append(group or self.joint)
        return len(self.vertices) - 1

    def face(self, row, material, soft=False, uv=None):
        self.faces.append(row)
        self.ids.append(material)
        self.smooth.append(soft)
        if self.lod:
            return
        if uv is None:
            a, b, c = [self.vertices[i] for i in row[:3]]
            n = (b - a).cross(c - a)
            biggest = max(range(3), key=lambda i: abs(n[i]))
            axes = ((1, 2), (0, 2), (0, 1))[biggest]
            uv = [(self.vertices[i][axes[0]] * 2, self.vertices[i][axes[1]] * 2) for i in row]
        self.uv.extend(uv)

    def box(self, center, size, material, bevel=0.002, basis=I):
        """Cube with six panels, twelve chamfers and corner triangles."""
        center, half = V(center), V(size) * 0.5
        b = 0 if self.lod else min(bevel, min(half) * 0.75)
        points = {}
        for sign in product((-1, 1), repeat=3):
            for axis in range(3 if b else 1):
                p = V(tuple(sign[i] * (half[i] - (b if axis != i else 0)) for i in range(3)))
                points[sign, axis] = self.v(center + basis @ p)
            if b:
                corner = [points[sign, i] for i in range(3)]
                self.face(corner if sign[0] * sign[1] * sign[2] > 0 else corner[::-1], material)
        for axis in range(3):
            a, d = (axis + 1) % 3, (axis + 2) % 3
            for side in (-1, 1):
                ring = []
                for s, t in [(-1, -1), (1, -1), (1, 1), (-1, 1)]:
                    key = [side] * 3
                    key[a], key[d] = s, t
                    ring.append(points[tuple(key), axis if b else 0])
                self.face(ring if side > 0 else ring[::-1], material)
            if not b:
                continue
            for s, t in product((-1, 1), repeat=2):
                key = [0] * 3
                key[a], key[d] = s, t
                ring = []
                for side in (-1, 1):
                    key[axis] = side
                    ring.extend(points[tuple(key), k] for k in ([a, d] if side < 0 else [d, a]))
                self.face(ring if s * t > 0 else ring[::-1], material)

    def shell(self, rings, mat, soft=True, group=None, caps=True):
        count = len(rings[0])
        rows = [[self.v(p, group(i) if group else None) for p in row] for i, row in enumerate(rings)]
        if caps:
            self.face(rows[0][::-1], mat)
            self.face(rows[-1], mat)
        for r, (a, b) in enumerate(zip(rows, rows[1:])):
            for i in range(count):
                j = (i + 1) % count
                self.face([a[i], a[j], b[j], b[i]], mat, soft)

    def loft(self, levels, mat, n=20, power=1):
        rings = []
        n = (n, min(12, n), min(8, n))[self.lod]
        for z, cx, cy, rx, ry in levels:
            ring = []
            for i in range(n):
                t = i * 2 * pi / n
                u, v = cos(t), sin(t)
                ring.append(
                    (
                        cx + rx * u * max(1e-8, abs(u)) ** (power - 1),
                        cy + ry * v * max(1e-8, abs(v)) ** (power - 1),
                        z,
                    )
                )
            rings.append(ring)
        self.shell(rings, mat)

    def tube(self, path, radius, mat, n=10, scale=(1, 1), ref=X, group=None):
        path = list(map(V, path))
        rings = []
        n = (n, min(n, 7), min(n, 5))[self.lod]
        for i, p in enumerate(path):
            tangent = (path[min(len(path) - 1, i + 1)] - path[max(i - 1, 0)]).normalized()
            if tangent.cross(ref).length < 1e-5:
                ref = Y if abs(tangent.y) < 0.9 else Z
            side = tangent.cross(ref).normalized()
            ref = side.cross(tangent).normalized()
            r = radius[i] if isinstance(radius, (list, tuple)) else radius
            rings.append(
                [
                    p + r * (ref * (scale[0] * cos(2 * pi * k / n)) + side * (scale[1] * sin(2 * pi * k / n)))
                    for k in range(n)
                ]
            )
        self.shell(rings, mat, group=group)

    def disk(self, point, axis, radius, length, mat, n=16):
        d = V(axis).normalized() * length * 0.5
        self.tube([V(point) - d, V(point) + d], radius, mat, n)

    def finish(self, name, collection, materials, *, rig=None, slots=None, palette=None):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(self.vertices, [], self.faces)
        mesh.update()
        if mesh.validate():
            raise ValueError(f"{name}: geometry needed repairs")
        for material in materials:
            mesh.materials.append(material)
        if self.lod:
            attribute = mesh.color_attributes.new(name="Dye", type="BYTE_COLOR", domain="CORNER")
            colors = [palette[m] for m, f in zip(self.ids, self.faces) for _ in f]
            attribute.data.foreach_set("color", np.array(colors, np.float32).ravel())
        else:
            mesh.uv_layers.new(name="UVMap").data.foreach_set("uv", np.asarray(self.uv, np.float32).ravel())
        indices = [slots[i] for i in self.ids] if slots is not None else self.ids
        mesh.polygons.foreach_set("material_index", np.array(indices, np.int32))
        mesh.polygons.foreach_set("use_smooth", np.array(self.smooth, bool))
        obj = bpy.data.objects.new(name, mesh)
        collection.objects.link(obj)
        if rig:
            groups = {b.name: obj.vertex_groups.new(name=b.name) for b in rig.data.bones}
            bins = defaultdict(list)
            for i, group in enumerate(self.groups):
                for bone, value in (group if isinstance(group, dict) else {group: 1.0}).items():
                    bins[bone, value].append(i)
            for (bone, value), ids in bins.items():
                groups[bone].add(ids, value, "REPLACE")
            obj.parent = rig
            obj.modifiers.new("Deform", "ARMATURE").object = rig
        print(name, sum(len(f) - 2 for f in self.faces), "triangles", len(set(indices)), "surfaces")
        return obj
