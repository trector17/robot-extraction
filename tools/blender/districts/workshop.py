"""Metre-scale fabrication tools. Y is depth and the operator faces +Y."""

from collections import defaultdict
from math import cos, sin, tau

import bmesh
import bpy
from mathutils import Matrix, Vector

V = Vector
X, Y, Z = V((1, 0, 0)), V((0, 1, 0)), V((0, 0, 1))
FRONT = -Y
ZERO = V((0, 0, 0))
I = Matrix.Identity(3)


def rx(a):
    return Matrix.Rotation(a, 3, "X")


def ry(a):
    return Matrix.Rotation(a, 3, "Y")


def rz(a):
    return Matrix.Rotation(a, 3, "Z")


def smooth(t):
    u = min(1, max(0, t))
    return u * u * (3 - 2 * u)


def dial_axis(angle):
    return V((sin(angle), 0, cos(angle)))


def xyz(v):
    return tuple(round(float(x), 6) for x in v)


class Workshop:
    """Keep source subassemblies together. Export each detail level as one mesh."""

    def __init__(self, lod, sheets):
        self.lod = lod
        self.near = lod == 0
        self.mid = lod < 2
        self.far = lod == 2
        self.materials, self.coats, self.graphic = sheets
        self._geometry = defaultdict(lambda: [[], [], []])
        self._marks = defaultdict(list)
        self.motion = {}
        self.group("Chassis")

    def group(self, name, joint="Body"):
        self.section = (name, joint)

    def joint(self, name, centre, motion, parent="Body"):
        """Motion returns translation (metres) and XYZ Euler angles (radians)."""
        if name in self.motion or name == "Body":
            raise ValueError(f"Duplicate joint {name}")
        if parent != "Body" and parent not in self.motion:
            raise ValueError(f"Missing parent joint {parent}")
        self.motion[name] = (V(centre), motion, parent)
        self.group(name, name)

    def n(self, count, minimum=6):
        return max(minimum, round(count * (1, 0.52, 0.28)[self.lod]))

    def _add(self, coat, coords, loops, edge=0):
        if coat not in self.coats:
            raise KeyError(coat)
        if self.lod == 2 or self.lod == 1 and edge < 0.041:
            edge = 0
        verts, polys, colors = self._geometry[self.section, edge]
        start = len(verts)
        verts.extend(coords)
        polys.extend([tuple(start + j for j in p) for p in loops])
        colors.extend([coat] * len(loops))

    def box(self, coat, p, s, edge=0, rot=I):
        """A closed block, optionally with softened, machined edges."""
        assert min(s) > 0 and edge >= 0
        p = V(p)
        half = V(s) * 0.5
        verts = [
            p + rot @ V((x * half.x, y * half.y, z * half.z))
            for z in (-1, 1)
            for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))
        ]
        self._add(coat, verts, self._extrusion(4), min(edge, min(s) * 0.42))

    @staticmethod
    def _extrusion(n):
        faces = [tuple(reversed(range(n))), tuple(range(n, 2 * n))]
        faces.extend((i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n))
        return faces

    def beam(self, coat, a, b, width, depth=None, edge=0):
        start, end = V(a), V(b)
        axis = end - start
        self.box(
            coat,
            (start + end) * 0.5,
            (width, depth or width, axis.length),
            edge,
            axis.to_track_quat("Z", "Y").to_matrix(),
        )

    def prism(self, coat, border, low, high, axis=1, edge=0):
        """Extrude a planar outline along X, Y or Z."""
        assert high > low and len(border) >= 3
        verts = [((d, u, v), (u, d, v), (u, v, d))[axis] for d in (low, high) for (u, v) in border]
        self._add(coat, verts, self._extrusion(len(border)), edge)

    def taper(self, coat, p, bottom, top, height, edge=0):
        p = V(p)
        verts = [
            p + V((x * w * 0.5, y * d * 0.5, z * height * 0.5))
            for z, (w, d) in ((-1, bottom), (1, top))
            for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))
        ]
        self._add(coat, verts, self._extrusion(4), edge)

    def mill(self, coat, p, axis, profile, count=24, hollow=False, phase=0):
        """Lathe, with axial distances and radial dimensions in metres."""
        centre, axis = V(p), V(axis).normalized()
        assert axis.length_squared > 0.99 and min(r for _, r in profile) > 0
        u = axis.cross(Y if abs(axis.y) < 0.94 else Z).normalized()
        v = axis.cross(u)
        n = self.n(count)
        rim = [u * cos(i * tau / n + phase) + v * sin(i * tau / n + phase) for i in range(n)]
        verts = [centre + axis * along + radius * q for along, radius in profile for q in rim]
        faces = []
        for step in range(len(profile) - (0 if hollow else 1)):
            a = step * n
            b = ((step + 1) % len(profile)) * n
            faces.extend((a + i, a + (i + 1) % n, b + (i + 1) % n, b + i) for i in range(n))
        if not hollow:
            faces.extend((tuple(range(n - 1, -1, -1)), tuple(range(len(verts) - n, len(verts)))))
        self._add(coat, verts, faces)

    def disc(self, coat, p, axis, r, length, count=20, rim=0):
        h = length * 0.5
        shape = [(-h, r), (h, r)]
        if rim and self.near:
            d = min(h * 0.8, r * 0.75, rim)
            shape = [(-h, r - d), (-h + d, r), (h - d, r), (h, r - d)]
        self.mill(coat, p, axis, shape, count)

    def rod(self, coat, a, b, r, count=12):
        a, b = V(a), V(b)
        self.disc(coat, (a + b) * 0.5, b - a, r, (b - a).length, count)

    def ring(self, coat, p, axis, r, wire, count=32, sides=8):
        n = max(4, round(sides * (1, 0.6, 0.4)[self.lod]))
        self.mill(
            coat,
            p,
            axis,
            [(wire * sin(i * tau / n), r + wire * cos(i * tau / n)) for i in range(n)],
            count,
            True,
        )

    def sleeve(self, coat, p, axis, ro, ri, length, count=24):
        h = length * 0.5
        self.mill(coat, p, axis, [(-h, ro), (h, ro), (h, ri), (-h, ri)], count, True)

    def hose(self, coat, points, r, count=10, steps=5, straight=False):
        """A swept circular profile with a continuous frame through bends."""
        source = list(map(V, points))
        k = [source[0], *source, source[-1]]
        along = []
        segments = 1 if straight else (steps, max(2, steps // 2), 1)[self.lod]
        for a, b, c, d in zip(k, k[1:], k[2:], k[3:]):
            for s in range(segments):
                t = s / segments
                along.append(
                    b
                    + 0.5
                    * (
                        (c - a) * t
                        + (2 * a - 5 * b + 4 * c - d) * (t * t)
                        + (3 * b - a - 3 * c + d) * (t * t * t)
                    )
                )
        along.append(k[-1])
        n = self.n(count, 5)
        verts = []
        faces = []
        u = (along[1] - along[0]).orthogonal().normalized()
        for j, p in enumerate(along):
            normal = (along[min(len(along) - 1, j + 1)] - along[max(0, j - 1)]).normalized()
            u = u - normal * u.dot(normal)
            if u.length < 0.01:
                u = normal.orthogonal()
            u.normalize()
            v = normal.cross(u)
            for i in range(n):
                verts.append(p + r * (u * cos(i * tau / n) + v * sin(i * tau / n)))
                if j:
                    q = j * n + i
                    w = j * n + (i + 1) % n
                    faces.append((q - n, w - n, w, q))
        faces.extend((tuple(range(n - 1, -1, -1)), tuple(range(len(verts) - n, len(verts)))))
        self._add(coat, verts, faces)

    def mark(self, key, p, width, height, normal=FRONT, up=Z, round_face=0):
        """Place a single-sided printed or backlit face over solid geometry."""
        normal, up = V(normal).normalized(), V(up).normalized()
        assert abs(up.dot(normal)) < 0.00001 and min(width, height) > 0
        right = up.cross(normal)
        n = self.n(round_face, 8)
        plane = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
        if round_face:
            plane = [(cos(i * tau / n), sin(i * tau / n)) for i in range(n)]
        verts = [V(p) + right * (u * width * 0.5) + up * (v * height * 0.5) for u, v in plane]
        self._marks[self.section].append((key, plane, verts))

    def plate(self, key, p, width, height, normal=FRONT, up=Z, trim="iron"):
        """The reference position is on the mounting surface."""
        right = up.cross(normal)
        rot = Matrix([right, -normal, up]).transposed()
        t = min(0.03, height * 0.15)
        self.box(trim, V(p) + normal * t * 0.5, (width * 1.03, t, height * 1.1), min(0.008, t * 0.35), rot)
        self.mark(key, V(p) + normal * (t + 0.002), width, height, normal, up)

    def bulb(self, color, p, r, axis=FRONT):
        up = Y if abs(axis.z) > 0.9 else Z
        self.disc("black", p, axis, r * 1.27, r * 0.62, 16)
        self.mark("lamp_" + color, V(p) + axis * (r * 0.31 + 0.002), r * 2, r * 2, axis, up, 16)

    def screw(self, p, axis=FRONT, r=0.022, finish="alloy"):
        if self.near:
            self.disc(finish, V(p) + axis * r * 0.21, axis, r, r * 0.72, 6)

    def bolt_circle(self, p, axis, rad, n, r=0.022, finish="alloy"):
        if not self.near:
            return
        u = axis.cross(Y if abs(axis.y) < 0.94 else Z).normalized()
        v = axis.cross(u)
        for i in range(n):
            self.screw(V(p) + rad * (u * cos(i * tau / n) + v * sin(i * tau / n)), axis, r, finish)

    def wheel(self, p, axis, r, finish="red", spokes=5, wire=None):
        u = axis.cross(Y if abs(axis.y) < 0.94 else Z).normalized()
        v = axis.cross(u)
        self.ring(finish, p, axis, r, wire or r * 0.1, 32)
        self.disc(finish, p, axis, r * 0.25, r * 0.34, 16)
        if self.mid:
            for i in range(spokes):
                d = u * cos(i * tau / spokes) + v * sin(i * tau / spokes)
                self.rod(finish, p, V(p) + r * d, r * 0.08, 7)
            self.disc("alloy", V(p) + axis * r * 0.21, axis, r * 0.16, r * 0.09, 6)

    def dial(self, p, r, angle=0.75):
        p = V(p)
        self.disc("iron", p, FRONT, r, r * 0.52, 36, 0.012)
        self.mark("dial", p - Y * (r * 0.26 + 0.0015), 1.82 * r, 1.82 * r, round_face=36)
        if self.mid:
            centre = p - Y * (r * 0.26 + 0.005)
            self.beam(
                "red",
                centre - r * 0.16 * dial_axis(angle),
                centre + r * 0.72 * dial_axis(angle),
                0.055 * r,
                0.046 * r,
            )
            self.disc("steel", centre, FRONT, r * 0.095, r * 0.08, 12)
            self.ring("alloy", p - Y * r * 0.25, Y, r * 0.94, r * 0.052, 36, 6)

    def handle(self, p, w, h=0.09, r=0.02, vertical=False, finish="alloy"):
        u = Z if vertical else X
        a, b = V(p) - u * w * 0.5, V(p) + u * w * 0.5
        self.hose(
            finish,
            [a, a - Y * h * 0.8, a + u * w * 0.16 - Y * h, b - u * w * 0.16 - Y * h, b - Y * h * 0.8, b],
            r,
            8,
            3,
        )

    def _body(self, section, edge, block):
        verts, faces, keys = block
        mesh = bpy.data.meshes.new(section)
        mesh.from_pydata(verts, [], faces)
        styles = list(self.coats)
        for _ in styles:
            mesh.materials.append(self.materials[0])
        for face, key in zip(mesh.polygons, keys, strict=True):
            face.material_index = styles.index(key)
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        if edge:
            hard = [e for e in bm.edges if e.is_manifold and e.calc_face_angle(0) > 0.68]
            if hard:
                bmesh.ops.bevel(
                    bm,
                    geom=hard,
                    offset=edge,
                    segments=2 if self.near and edge >= 0.015 else 1,
                    affect="EDGES",
                    clamp_overlap=True,
                    material=-1,
                )
        for e in bm.edges:
            e.smooth = e.calc_face_angle(0) < 0.65
        bm.to_mesh(mesh)
        bm.free()
        uv = mesh.uv_layers.new(name="UVMap")
        for face in mesh.polygons:
            face.use_smooth = True
            key = styles[face.material_index]
            # +Z is up in the workshop. Keep silt off vertical and underside faces.
            wall, ledge = self.coats[key]
            x, y, w, h = ledge if face.normal.z > 0.61 else wall
            # Metered dominant-axis projection on every machined face.
            a = max(range(3), key=lambda j: abs(face.normal[j]))
            dims = ((1, 2), (0, 2), (0, 1))[a]
            pts = [mesh.vertices[j].co for j in face.vertices]
            mapped = []
            for i in dims:
                lo = min(p[i] for p in pts)
                hi = max(p[i] for p in pts)
                span = hi - lo
                scale = min(0.72, 1 / max(span, 0.001))
                offset = (lo * 0.72 + 0.193) % 1
                offset = min(offset, 1 - span * scale)
                mapped.append([(p[i] - lo) * scale + offset for p in pts])
            for idx, u, v in zip(face.loop_indices, *mapped):
                uv.data[idx].uv = (x + u * w, 1 - y - (1 - v) * h)
            face.material_index = 0
        mesh.materials.clear()
        mesh.materials.append(self.materials[0])
        return mesh

    def _signs(self, name, marks):
        verts, faces = [], []
        for _, _, points in marks:
            faces.append(list(range(len(verts), len(verts) + len(points))))
            verts.extend(points)
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(verts, [], faces)
        mesh.materials.append(self.materials[1])
        uv = mesh.uv_layers.new(name="UVMap")
        for face, (key, front, _) in zip(mesh.polygons, marks, strict=True):
            x, y, w, h = self.graphic[key]
            for idx, (u, v) in zip(face.loop_indices, front):
                uv.data[idx].uv = (x + (u + 1) * w * 0.5, 1 - y - (1 - v) * h * 0.5)
        return mesh

    def finish(self, collection, action):
        """Retain named subassemblies until the last join, then preserve selection groups."""
        pieces = []

        def attach(mesh, name, joint, weighted):
            part = bpy.data.objects.new(name, mesh)
            collection.objects.link(part)
            indices = list(range(len(mesh.vertices)))
            group = part.vertex_groups.new(name="Part_" + name)
            group.add(indices, 1.0, "REPLACE")
            if self.motion:
                assert joint in self.motion or joint == "Body", joint
                part.vertex_groups.new(name=joint).add(indices, 1.0, "REPLACE")
            if weighted:
                bpy.context.view_layer.objects.active = part
                normal = part.modifiers.new("Machined edges", "WEIGHTED_NORMAL")
                normal.keep_sharp = True
                bpy.ops.object.modifier_apply(modifier=normal.name)
            pieces.append(part)

        for ((name, joint), edge), block in self._geometry.items():
            attach(self._body(name, edge, block), name, joint, True)
        for (name, joint), marks in self._marks.items():
            attach(self._signs(name, marks), name, joint, False)
        bpy.ops.object.select_all(action="DESELECT")
        for piece in pieces:
            piece.select_set(True)
        bpy.context.view_layer.objects.active = pieces[0]
        if len(pieces) > 1:
            bpy.ops.object.join()
        obj = pieces[0]
        obj.name = collection.name + "_Workshop"
        obj.data.name = obj.name
        if self.motion:
            self._bind(collection, action, obj)
        bpy.context.view_layer.update()
        bpy.ops.object.select_all(action="DESELECT")
        return obj

    def _bind(self, collection, action, obj):
        bpy.ops.object.select_all(action="DESELECT")
        arm = bpy.data.armatures.new(collection.name + "_Rig")
        rig = bpy.data.objects.new(arm.name, arm)
        collection.objects.link(rig)
        bpy.context.view_layer.objects.active = rig
        rig.select_set(True)
        bpy.ops.object.mode_set(mode="EDIT")
        for name, (pos, _, parent) in {"Body": (ZERO, None, None), **self.motion}.items():
            bone = arm.edit_bones.new(name)
            bone.head, bone.tail = pos, pos + Y * 0.095
            if parent:
                bone.parent = arm.edit_bones[parent]
        bpy.ops.object.mode_set(mode="OBJECT")
        for bone in rig.pose.bones:
            bone.rotation_mode = "XYZ"
        rig.animation_data_create()
        rig.animation_data.action = action
        obj.parent = rig
        obj.modifiers.new("Mechanism", "ARMATURE").object = rig

    def action(self, clip, seconds):
        if not self.motion:
            assert not clip
            return None
        assert clip and seconds
        action = bpy.data.actions.new(clip)
        for name, (_, drive, _) in self.motion.items():
            samples = [drive(i / 24) for i in range(seconds * 24 + 1)]
            for i, component in enumerate(samples[0]):
                end = samples[-1][i]
                # A continuously spinning part may end whole turns from its start.
                for start, stop in zip(component, end, strict=True):
                    delta = stop - start
                    if i == 1:
                        delta -= tau * round(delta / tau)
                    if abs(delta) > 1e-5:
                        raise ValueError(f"{name} does not loop continuously")
            if any(len(s) != len(samples[0]) for s in samples):
                raise ValueError(f"{name} changed channels during animation")
            for j, attribute in enumerate(["location", "rotation_euler", "scale"]):
                if j >= len(samples[0]):
                    continue
                for axis in range(3):
                    values = [sample[j][axis] for sample in samples]
                    if max(values) - min(values) < 1e-7:
                        if abs(values[0] - (1.0 if j == 2 else 0.0)) > 1e-7:
                            raise ValueError(f"Model {name}'s constant pose in the rest mesh")
                        continue
                    curve = action.fcurves.new(
                        f'pose.bones["{name}"].{attribute}', index=axis, action_group=name
                    )
                    curve.keyframe_points.add(len(samples))
                    curve.keyframe_points.foreach_set("co", [k for i, v in enumerate(values) for k in (i, v)])
                    for point in curve.keyframe_points:
                        point.interpolation = "LINEAR"
                    curve.update()
        assert len(action.fcurves) > 0
        return action

    def hook(self, p, height, finish="yellow"):
        """Forged hook facing right. Height is measured from the swivel down."""
        p = V(p)
        outline = [
            (-0.119, 0),
            (0.11, 0),
            (0.105, -0.22),
            (0.011, -0.34),
            (-0.109, -0.468),
            (-0.14, -0.577),
            (-0.108, -0.694),
            (-0.02, -0.779),
            (0.116, -0.815),
            (0.24, -0.781),
            (0.342, -0.698),
            (0.411, -0.534),
            (0.492, -0.493),
            (0.521, -0.553),
            (0.501, -0.747),
            (0.423, -0.889),
            (0.309, -0.974),
            (0.13, -1),
            (-0.051, -0.968),
            (-0.21, -0.888),
            (-0.312, -0.754),
            (-0.352, -0.596),
            (-0.326, -0.448),
            (-0.235, -0.302),
            (-0.112, -0.171),
        ]
        self.prism(
            finish,
            [(p.x + u * height, p.z + z * height) for u, z in outline],
            p.y - height * 0.11,
            p.y + height * 0.11,
            edge=0.029 * height,
        )
        self.disc("iron", p - Z * height * 0.061, Z, height * 0.165, height * 0.18, 16, 0.013 * height)
        if self.mid:
            self.beam(
                "alloy",
                p + V((0.056, 0, -0.244)) * height,
                p + V((0.424, 0, -0.576)) * height,
                height * 0.061,
                height * 0.081,
                height * 0.009,
            )
            self.disc("steel", p + V((0.024, 0, -0.238)) * height, Y, height * 0.051, height * 0.25, 12)
            self.screw(p + V((0.024, -0.13, -0.238)) * height, r=0.023 * height, finish="bronze")
