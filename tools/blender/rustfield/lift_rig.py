"""Build two independent, synchronised review rigs from the RF-17 and P-044 sources."""
import argparse
from collections import defaultdict
from math import cos, pi, sin, tan
from pathlib import Path
import sys

import bmesh
import bpy
from mathutils import Vector as V


X, Y, Z = V((1, 0, 0)), V((0, 1, 0)), V((0, 0, 1))
LEVELS = ("ASSET", "LOD1", "LOD2")
FPS = 40
DURATION = 10
TRAVEL = 1.14
TAKEUP = .026
RADIUS = .132
PITCH = pi * RADIUS / 8
TOP = 2.305
# The authored chassis has a fore/aft correction to centre the contact patch.
SHIFT = .677676
AXLE = V((0, SHIFT - 1.32, TOP))


def stroke(t, start, end, ramp):
    """Integral of a half-cosine velocity ramp, steady travel and a mirrored stop."""
    x, duration = t - start, end - start
    if x <= 0:
        return 0
    if x >= duration:
        return 1
    speed = 1 / (duration - ramp)
    u = min(x, duration - x)
    if u < ramp:
        d = speed * (u - ramp * sin(pi * u / ramp) / pi) * .5
        return d if x < duration * .5 else 1 - d
    return speed * (x - ramp * .5)


def motion(t):
    gap = TAKEUP * (stroke(t, .4, .9, .22) - stroke(t, 9.05, 9.55, .22))
    load = TRAVEL * (stroke(t, .9, 4, .58) - stroke(t, 5.45, 9.05, .74))
    return gap + load, load


def path(i, ram):
    """Material point i on the chain, from fixed end over pulley to carriage."""
    arc = i * PITCH - ram
    angle = min(pi, max(0, arc / RADIUS))
    fall = min(arc, 0) - max(0, arc - pi * RADIUS)
    return AXLE + Y * (RADIUS * cos(angle)) + Z * (ram + RADIUS * sin(angle) + fall), angle


def joint(i):
    # Straight legs outside the swept crown share frame and carriage bones.
    return "Truck" if i <= 0 else "Carriage" if i >= 20 else f"Pitch_{i:02}"


def bones(pallet):
    rest = {"Truck": V((0, 0, 0))}
    if pallet:
        rest["Load"] = V((0, 0, .2))
    else:
        rest.update(Carriage=V((0, -.925, .814)), Rams=AXLE - Z, Sheaves=AXLE)
        for i in range(1, 20):
            rest[joint(i)] = path(i, 0)[0]
    return rest


def pose(t, pallet):
    carriage, load = motion(t)
    if pallet:
        return {"Load": (Z * load, 0)}
    ram = carriage * .5
    tracks = {"Carriage": (Z * carriage, 0), "Rams": (Z * ram, 0),
              "Sheaves": (Z * ram, -ram / RADIUS)}
    for i in range(1, 20):
        p, a = path(i, ram)
        q, b = path(i, 0)
        tracks[joint(i)] = (p - q, a - b)
    return tracks


def make_action(pallet):
    action = bpy.data.actions.new("Pallet_Lift")
    keys = defaultdict(list)
    for frame in range(FPS * DURATION + 1):
        for name, (location, angle) in pose(frame / FPS, pallet).items():
            for j in (1, 2):
                keys[name, "location", j].extend((frame, location[j]))
            keys[name, "rotation_euler", 0].extend((frame, angle))
    for (name, prop, j), values in keys.items():
        if not any(values[1::2]):
            continue
        curve = action.fcurves.new(f'pose.bones["{name}"].{prop}', index=j, action_group=name)
        curve.keyframe_points.add(len(values) // 2)
        curve.keyframe_points.foreach_set("co", values)
        for point in curve.keyframe_points:
            point.interpolation = "LINEAR"
        curve.update()
    return action


def bind(obj, bone, indices):
    group = obj.vertex_groups.get(bone) or obj.vertex_groups.new(name=bone)
    group.add(list(indices), 1, "REPLACE")


class Hardware:
    """One weighted mesh per level. Paired parts share a drive across the mast."""
    def __init__(self, level):
        self.level = level
        self.vertices = []
        self.groups = defaultdict(list)
        self.faces = []
        self.shaders = []

    def ring(self, name, points):
        indices = []
        for p in points:
            indices.append(len(self.vertices))
            self.vertices.append(p)
        self.groups[name].extend(indices)
        return indices

    def face(self, material, indices):
        self.shaders.append(material)
        self.faces.append(indices)

    def bridge(self, material, a, b, cap=False):
        for i in range(len(a)):
            self.face(material, (a[i-1], a[i], b[i], b[i-1]))
        if cap:
            self.face(material, a[::-1])
            self.face(material, b)

    def box(self, name, material, p, size, cut=0):
        x, y, z = (v * .5 for v in size)
        if cut and not self.level:
            outline = [(-x+cut, -y), (x-cut, -y), (x, -y+cut), (x, y-cut),
                       (x-cut, y), (-x+cut, y), (-x, y-cut), (-x, -y+cut)]
        else:
            outline = [(-x, -y), (x, -y), (x, y), (-x, y)]
        a, b = [self.ring(name, [V(p) + V((u, v, h)) for u, v in outline]) for h in (-z, z)]
        self.bridge(material, a, b, True)

    def cylinder(self, name, material, p, axis, length, radius, sides=16):
        n = max(6, round(sides * (1, .63, .36)[self.level]))
        u, v = (X, Y) if axis == Z else (Y, Z)
        if axis == Y:
            u, v = Z, X
        circle = [V(p) + radius * (u*cos(2*pi*j/n) + v*sin(2*pi*j/n)) for j in range(n)]
        a, b = [self.ring(name, [pt + axis * d for pt in circle]) for d in (-length/2, length/2)]
        self.bridge(material, a, b, True)

    def finish(self, asset):
        mesh = bpy.data.meshes.new(asset.name + "_Hardware")
        mesh.from_pydata(self.vertices, [], self.faces)
        slots = list(dict.fromkeys(self.shaders))
        for key in slots:
            mesh.materials.append(bpy.data.materials["RF17_" + key])
        for poly, key in zip(mesh.polygons, self.shaders):
            poly.material_index = slots.index(key)
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        for edge in bm.edges:
            edge.smooth = edge.calc_face_angle(0) < .72
        bm.to_mesh(mesh)
        bm.free()
        uv = mesh.uv_layers.new()
        for poly in mesh.polygons:
            poly.use_smooth = True
            axis = max(range(3), key=lambda j: abs(poly.normal[j]))
            for i in poly.loop_indices:
                pt = mesh.vertices[mesh.loops[i].vertex_index].co
                uv.data[i].uv = (pt[1 if axis == 0 else 0]*.65+.18, pt[1 if axis == 2 else 2]*.65+.03)
        obj = bpy.data.objects.new(mesh.name, mesh)
        asset.objects.link(obj)
        for bone, indices in self.groups.items():
            bind(obj, bone, indices)
        return obj


def bearing_pads(h):
    # Two hardened, tapered contact pads in each pocket. Align to the four
    # chrome wear strips on each blade and allow 0.15 mm export tolerance.
    for x in [-.409, .409]:
        for y in [-.206, .343]:
            a, b = [], []
            for sign in [-1, 1]:
                corner = []
                for j, k in [(-1, -1), (1, -1), (1, 1), (-1, 1)]:
                    v = y + k*.051
                    floor = .1255 + .001/cos(.021) + (v - 1.8 + 2.381 - SHIFT)*tan(.021)
                    height = floor + TAKEUP + .00015 if sign < 0 else .167
                    corner.append(V((x + .113*j, v, height)))
                (a if sign < 0 else b).extend(h.ring("Load", corner))
            h.bridge("Steel", a, b, True)


def reeving(h, side):
    # The chrome ram lifts both the chain sheave and the concentric hose guide.
    # Each rubber ring follows the same material coordinate as a chain pin.
    x, line = .214 * side, .091 * side
    prev = {}
    for i in range(-36, 37):
        p, a = path(i, 0)
        normal = Y*cos(a) + Z*sin(a)
        tangent = Z*cos(a) - Y*sin(a)
        name = joint(i)
        centre = p + X*x
        if i >= -28:
            count = (10, 6, 4)[h.level]
            rim = h.ring(name, [p + X*line + .017*(X*cos(2*pi*k/count) + normal*sin(2*pi*k/count))
                                for k in range(count)])
            if "hose" in prev:
                h.bridge("Hose", prev["hose"], rim)
            prev["hose"] = rim
        if h.level == 0:
            h.cylinder(name, "Steel", centre, X, .088, .011, 8)
            h.cylinder(name, "Oxide", centre, X, .042, .017, 10)
            for direction in [-1, 1]:
                # Alternating inner and outer link plates. Bind each rounded
                # end to its own pin so the pins stay seated through the bend.
                for j in [i-1, i]:
                    if j < -36 or j == 36:
                        continue
                    key = direction, j % 2
                    c = centre + X * direction * (.025 + .010*(j % 2))
                    sense = 1 if j == i else -1
                    half = h.ring(name, [c + X*w + normal*r - tangent*(d*sense)
                                        for w in (-.004, .004)
                                        for r, d in [(-.018, 0), (-.011, .013), (.011, .013), (.018, 0)]])
                    if j == i:
                        prev[key] = half
                    else:
                        last = prev[key]
                        h.bridge("Iron" if j % 2 else "Steel",
                                 last[:4] + half[3::-1], last[4:] + half[7:3:-1], True)
        elif h.level == 1 or i in (-36, 36) or -1 <= i <= 20:
            rim = h.ring(name, [centre + X*w + normal*d for w, d in
                               [(-.033, -.017), (.033, -.017), (.033, .017), (-.033, .017)]])
            if "chain" in prev:
                h.bridge("Iron" if i % 2 or h.level == 2 else "Steel", prev["chain"], rim)
            prev["chain"] = rim
    # Swaged ends feed fixed and moving manifold blocks.
    for i, name in [(-28, "Truck"), (36, "Carriage")]:
        p = path(i, 0)[0] + X*line
        h.cylinder(name, "Brass", p+Z*.019, Z, .104, .027, 8)
        h.cylinder(name, "Steel", p+Z*.086, Z, .036, .022, 10)
        h.box(name, "Iron", p + V((0, -.036, -.032)), (.082, .126, .085), .009)
    for i, name in [(-36, "Truck"), (36, "Carriage")]:
        p = path(i, 0)[0] + X*x
        h.box(name, "Iron", p - V((0, .048, .027)), (.102, .164, .086), .01)
        h.cylinder(name, "Brass", p + Z*.032, X, .105, .015, 8)


def tower(h):
    for side in (-1, 1):
        def block(name, mat, x, y, z, w, d, height, radius=.006):
            h.box(name, mat, (side*x, SHIFT + y, z), (w, d, height), radius)

        block("Truck", "Iron", .411, -1.344, 1.349, .115, .196, 2.364, .012)
        block("Truck", "Steel", .472, -1.349, 1.354, .012, .105, 2.277, .002)
        block("Rams", "Steel", .321, -1.398, 1.403, .064, .135, 2.33)
        block("Rams", "Iron", .331, -1.484, 1.409, .117, .060, 2.351)
        block("Rams", "Chrome", .331, -1.517, 1.39, .065, .006, 2.244, .002)
        for z in (.346, 1.08):
            h.cylinder("Truck", "Iron", (side*.387, SHIFT-1.344, z), X, .222, .089, 18)
            h.cylinder("Truck", "Steel", (side*.501, SHIFT-1.344, z), X, .018, .042, 6)
        for z in (1.49, 2.09):
            block("Truck", "Iron", .427, -1.458, z, .086, .032, .125)
            if not h.level:
                h.cylinder("Truck", "Steel", (side*.427, SHIFT-1.48, z), Y, .026, .017, 6)
        centre = AXLE + X*(.214*side)
        tube = centre - Z*TOP
        h.cylinder("Truck", "Iron", tube + Z*.938, Z, 1.265, .069, 24)
        for z in (.409, 1.46, 1.566):
            h.cylinder("Truck", "Steel", tube + Z*z, Z, .064, .076, 20)
        h.cylinder("Truck", "Hose", tube + Z*1.595, Z, .022, .055, 16)
        h.cylinder("Rams", "Chrome", tube + Z*1.511, Z, 1.316, .043, 22)
        h.cylinder("Rams", "Steel", tube + Z*2.159, Z, .082, .060, 18)
        # Inboard cheeks leave clearance for the travelling chain and hose.
        for s in (-1, 1):
            block("Rams", "Iron", .214+s*.054, -1.32, 2.211, .018, .106, .24)
        h.cylinder("Rams", "Steel", centre-X*(side*.043), X, .232, .035, 16)
        h.cylinder("Sheaves", "Steel", centre, X, .079, .113, 32)
        h.cylinder("Sheaves", "Iron", centre-side*.123*X, X, .045, .114, 30)
        for s in (-1, 1):
            h.cylinder("Sheaves", "Oxide", centre+X*(s*.038), X, .007, .093, 24)
            if h.level == 0:
                for j in range(6):
                    angle = pi*j/3
                    stud = centre + X*(s*.043) + .073*(Y*cos(angle)+Z*sin(angle))
                    h.cylinder("Sheaves", "Brass" if j == 0 else "Steel", stud, X, .009, .012, 6)
        if h.level < 2:
            h.box("Sheaves", "Ochre", centre + X*(side*.044) + Y*.087, (.008, .044, .014), .002)
        reeving(h, side)
    h.box("Truck", "Iron", (0, SHIFT-1.32, .308), (.868, .147, .135), .014)
    h.box("Rams", "Iron", (0, SHIFT-1.32, 2.53), (.686, .15, .088), .009)
    h.box("Rams", "Ochre", (0, SHIFT-1.465, 2.536), (.688, .139, .125), .009)


def build_level(asset, level, pallet, action):
    asset.hide_viewport = False
    asset.hide_render = False
    bpy.context.view_layer.update()
    bpy.ops.object.select_all(action="DESELECT")
    if not pallet:
        bpy.data.objects.remove(asset.objects[asset.name + "_Mast"], do_unlink=True)
    for obj in list(asset.objects):
        if obj.name.endswith("Identification plates") and not pallet:
            for p in obj.data.polygons:
                y = p.center.y - SHIFT
                name = "Carriage" if y < -1.65 else "Rams" if y < -1.53 else "Truck"
                bind(obj, name, p.vertices)
            continue
        name = "Load" if pallet else "Carriage" if obj.name.endswith("_Carriage") else "Truck"
        bind(obj, name, range(len(obj.data.vertices)))
    hardware = Hardware(level)
    (bearing_pads if pallet else tower)(hardware)
    mesh = hardware.finish(asset)
    for obj in asset.objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = mesh
    bpy.ops.object.join()
    mesh.name = asset.name + ("_P044" if pallet else "_RF17")
    mesh.data.name = mesh.name
    bpy.ops.object.select_all(action="DESELECT")
    data = bpy.data.armatures.new(asset.name + "_Drive")
    rig = bpy.data.objects.new(data.name, data)
    asset.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    rig.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    for name, centre in bones(pallet).items():
        bone = data.edit_bones.new(name)
        bone.head, bone.tail = centre, centre + .075*Y
        if name != "Truck":
            bone.parent = data.edit_bones["Truck"]
    bpy.ops.object.mode_set(mode="OBJECT")
    for bone in rig.pose.bones:
        bone.rotation_mode = "XYZ"
    rig.animation_data_create()
    rig.animation_data.action = action
    mesh.parent = rig
    mesh.modifiers.new("Drive", "ARMATURE").object = rig
    assert all(len(v.groups) == 1 and v.groups[0].weight == 1 for v in mesh.data.vertices)
    asset.hide_render = asset.hide_viewport = level != 0


def build(source, dest, pallet):
    if source.resolve() == dest.resolve():
        raise ValueError("Keep the static source separate from the rig")
    bpy.ops.wm.open_mainfile(filepath=str(source), load_ui=False)
    scene = bpy.context.scene
    scene.frame_start, scene.frame_end = 0, DURATION * FPS
    scene.render.fps, scene.render.fps_base = FPS, 1
    action = make_action(pallet)
    for level, name in enumerate(LEVELS):
        build_level(bpy.data.collections[name], level, pallet, action)
    scene.frame_set(0)
    for t, label in [(.4, "Take up"), (.9, "Contact"), (4, "Hold"), (5.45, "Lower"), (9.05, "Set down"), (9.55, "Clear")]:
        scene.timeline_markers.new(label, frame=round(t * FPS))
    bpy.data.orphans_purge(do_recursive=True)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(dest), compress=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args(sys.argv[sys.argv.index("--")+1:])
    args.out.mkdir(parents=True, exist_ok=True)
    for key in ("yard_lift", "salvage_pallet"):
        build(args.source / f"{key}.blend", args.out / f"{key}_rig.blend", key == "salvage_pallet")
