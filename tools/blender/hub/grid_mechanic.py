"""Build the live-line mechanic from a clean read-only shift technician mannequin."""

import argparse
from collections import defaultdict
from math import cos, sin
from pathlib import Path
import sys

import bpy
import numpy as np

sys.path.insert(0, str(Path(__file__).parent))
from grid_mesh import Mesh, V, X, Y, Z, rgb, turn
from grid_motion import END, FPS, HOLSTER, KIT, METER, bake

COAT, TWILL, HIDE, SHELL, RUBBER, IRON, STEEL, BRASS, WEB, HI_VIS, GLASS, LAMP, THREAD = range(13)
COLORS = (
    "d78c23",
    "1c4349",
    "6c4132",
    "e8e4cf",
    "101a1d",
    "273741",
    "b7c4c1",
    "d69546",
    "283333",
    "efb638",
    "114456",
    "73efd4",
    "f8e6b7",
)
FINGERS = METER + V((-0.041, -0.021, -0.025))
THUMB = METER + V((-0.009, 0.044, 0.006))
LEVELS = ("ASSET", "LOD1", "LOD2")


def palette(materials):
    # Retain the original fabric weave and weathering, with a new dye palette.
    for mat, color in zip(materials, COLORS):
        new = np.array(rgb(color), np.float32)
        mat.name = mat.name.replace("ST_", "Grid_")
        mat.diffuse_color = (*new, 1)
        nodes = mat.node_tree.nodes
        bs = nodes.get("Principled BSDF")
        bs.inputs["Base Color"].default_value = mat.diffuse_color
        if mat == materials[LAMP]:
            bs.inputs["Emission Color"].default_value = mat.diffuse_color
            bs.inputs["Emission Strength"].default_value = 1.65
        for node in nodes:
            if node.type != "TEX_IMAGE":
                continue
            old_img = node.image
            w, h = old_img.size
            data = np.empty((w * h, 4), np.float32)
            old_img.pixels.foreach_get(data.ravel())
            # Packed byte images expose sRGB pixels, unlike the linear socket.
            wear = data[:, :3] @ np.array([0.21, 0.72, 0.07])
            wear /= np.median(wear)
            data[:, :3] = np.clip(wear[:, None] * new ** (1 / 2.2), 0.001, 1.0)
            img = bpy.data.images.new(mat.name + "_weathered", width=w, height=h, alpha=False)
            img.pixels.foreach_set(data.ravel())
            img.pack()
            node.image = img


def reuse_suit(dst, obj, original):
    """Re-cut the base coveralls. Keep whole sewn panels including their UVs,
    discard the old PPE and tools, mirror the relaxed sleeve for walking."""
    mesh = obj.data
    groups = [{obj.vertex_groups[g.group].name: g.weight for g in v.groups} for v in mesh.vertices]
    points = [v.co.copy() for v in mesh.vertices]
    regions = list(range(len(points)))

    def root(i):
        while i != regions[i]:
            regions[i] = regions[regions[i]]
            i = regions[i]
        return i

    for edge in mesh.edges:
        a, b = edge.vertices
        regions[root(a)] = root(b)
    islands = defaultdict(list)
    for i in range(len(points)):
        islands[root(i)].append(i)
    keep = {}
    shoulder = set()
    for part, indices in islands.items():
        names = {name for i in indices for name in groups[i]}
        x, y, z = sum((points[i] for i in indices), V()) / len(indices)
        if "Head" in names or names.intersection({"Hand.R", "Forearm.R", "UpperArm.R"}):
            continue
        if names == {"Chest"} and (y > 0.123 or (0.119 < x < 0.18 and y > -0.071 and z > 1.47)):
            continue
        if names == {"Hips"} and abs(x) > 0.08:
            continue
        if z > 1.421:
            shoulder.add(part)
        keep[part] = bool(names.intersection({"UpperArm.L", "Forearm.L"})) and "Hand.L" not in names
    mapping = {}
    dyes = mesh.color_attributes.get("Dye")
    lookup = {}
    for poly in mesh.polygons:
        key = root(poly.vertices[0])
        if key not in keep:
            continue
        if dyes:
            dye = tuple(dyes.data[poly.loop_start].color[:3])
            if dye not in lookup:
                lookup[dye] = int(np.argmin(((original - dye) ** 2).sum(axis=1)))
            material = lookup[dye]
        else:
            material = poly.material_index
        # Distinct white rain yoke and matching insulated cuffs.
        if material == TWILL and key in shoulder:
            material = SHELL
        for flip in range(1 + int(keep[key])):
            face = []
            for index in poly.vertices:
                if (index, flip) not in mapping:
                    p, g = points[index].copy(), groups[index]
                    if flip:
                        p.x *= -1
                        g = {name.replace(".L", ".R"): w for name, w in g.items()}
                    mapping[index, flip] = dst.v(p, g)
                face.append(mapping[index, flip])
            uv = [] if dyes else [mesh.uv_layers.active.data[i].uv[:] for i in poly.loop_indices]
            dst.face(face[::-1] if flip else face, material, poly.use_smooth, uv[::-1] if flip else uv)


def helmet(m):
    """Arc hood, broad smoked face shield and a hinged insulated brow."""
    m.joint = "Head"
    m.loft(
        [
            (1.542, 0, -0.008, 0.088, 0.101),
            (1.595, 0, -0.009, 0.108, 0.121),
            (1.703, 0, -0.02, 0.114, 0.136),
            (1.794, 0, -0.011, 0.112, 0.133),
            (1.818, 0, -0.008, 0.098, 0.105),
        ],
        TWILL,
        28,
        0.83,
    )

    # Wrap from temple to temple. Thick gasket around the shield, no cut-out
    # or alpha layer that would disappear in the distance.
    def lens(z, radius, u, depth=1):
        a = u * 1.36
        return V((sin(a) * radius, -0.047 - cos(a) * radius * depth, z + 0.021 * u * u * (1.74 - z) / 0.15))

    steps = (24, 12, 8)[m.lod]
    profile = [
        (1.567, 0.094, 1.17),
        (1.591, 0.119, 1.151),
        (1.636, 0.128, 1.126),
        (1.717, 0.131, 1.131),
        (1.767, 0.127, 1.102),
    ]
    rings = []
    for z, r, d in profile:
        row = [lens(z, r, 2 * i / steps - 1, d) for i in range(steps + 1)]
        rings.append(row)
    m.shell(rings, GLASS)
    for k in (0, -1):
        m.tube(rings[k], 0.012, RUBBER, 10, ref=Z)
    if not m.lod:
        m.tube([p - Y * 0.003 for p in rings[1]], 0.002, STEEL, 6, ref=Z)
        # Embedded anti-fog heater tracks and small side activity indicators.
        for sign in (-1, 1):
            for n in range(3):
                m.tube(
                    [lens(1.71 - 0.009 * n, 0.133, sign * (0.57 + 0.055 * i), 1.14) for i in range(4 - n)],
                    0.0015,
                    LAMP if n == 0 else STEEL,
                    5,
                    ref=Z,
                )
    for s in (-1, 1):
        m.tube([row[0 if s < 0 else -1] for row in rings], 0.01, IRON)
        p = V((s * 0.124, -0.007, 1.692))
        m.disk(p, X, 0.076, 0.044, RUBBER, 24)
        m.disk(p + s * X * 0.022, X, 0.063, 0.027, COAT, 20)
        m.disk(p + s * X * 0.037, X, 0.046, 0.015, TWILL, 16)
        if m.lod < 2:
            m.disk(p + s * X * 0.046, X, 0.031, 0.009, STEEL, 12)
            m.disk(p + s * X * 0.052, X, 0.022, 0.008, IRON, 12)
            m.box(p + s * X * 0.058, (0.005, 0.023, 0.004), LAMP)
            m.tube(
                [
                    p + V((s * 0.04, -0.019, 0.01)),
                    p + V((s * 0.041, -0.053, 0.064)),
                    p + V((s * 0.015, -0.059, 0.093)),
                ],
                0.012,
                SHELL,
                10,
                (1, 1.5),
            )
            m.tube(
                [
                    p + V((s * 0.015, 0.043, -0.05)),
                    p + V((s * 0.026, 0.07, -0.023)),
                    p + V((s * 0.017, 0.048, 0.059)),
                ],
                0.007,
                RUBBER,
            )
    # High-crown hardhat, projecting visor peak and broad rain channel.
    m.loft(
        [(1.75, 0, -0.029, 0.146, 0.174), (1.766, 0, -0.039, 0.153, 0.182), (1.782, 0, -0.016, 0.148, 0.156)],
        SHELL,
        30,
        0.79,
    )
    m.loft(
        [
            (1.779, 0, -0.013, 0.139, 0.15),
            (1.819, 0, -0.006, 0.134, 0.15),
            (1.862, 0, -0.004, 0.113, 0.122),
            (1.889, 0, 0.001, 0.064, 0.082),
            (1.892, 0, 0, 0.049, 0.052),
        ],
        SHELL,
        32,
        0.92,
    )
    m.loft([(1.784, 0, -0.013, 0.142, 0.152), (1.81, 0, -0.01, 0.139, 0.152)], TWILL, 28, 0.87)
    for s in (-1, 1):
        if m.lod == 0:
            m.tube(
                [
                    (s * 0.064, -0.127, 1.818),
                    (s * 0.066, -0.081, 1.864),
                    (s * 0.058, -0.025, 1.888),
                    (s * 0.049, 0.04, 1.89),
                    (s * 0.047, 0.102, 1.859),
                    (s * 0.042, 0.126, 1.827),
                ],
                0.009,
                SHELL,
                8,
            )
            for i in range(4):
                m.box(
                    (s * (0.128 - 0.002 * i), -0.056 + 0.029 * i, 1.831),
                    (0.009, 0.016, 0.01),
                    IRON,
                    0.002,
                    turn(0, s * -25),
                )
    m.box((0, -0.165, 1.798), (0.132, 0.044, 0.042), IRON, 0.009)
    m.box((0, -0.189, 1.798), (0.103, 0.008, 0.018), LAMP, 0.002)
    if m.lod == 0:
        for i in range(-4, 5):
            m.box((0.011 * i, -0.194, 1.798), (0.003, 0.002, 0.018), GLASS, 0)
        for i in (-1, 1):
            m.disk((i * 0.058, -0.189, 1.798), Y, 0.005, 0.006, BRASS, 8)


def glove(m):
    m.joint = "Hand.R"
    wrist = V((-0.352, -0.055, 0.912))
    m.tube(
        [
            wrist + Y * 0.022,
            wrist,
            METER + V((-0.042, 0.051, -0.023)),
            METER + V((-0.047, 0.009, -0.024)),
            FINGERS,
        ],
        [0.03, 0.039, 0.038, 0.039, 0.034],
        HIDE,
        16,
        (0.69, 1.27),
    )
    if not m.lod:
        m.box(METER + V((-0.071, 0.017, -0.024)), (0.011, 0.059, 0.063), WEB, 0.004)
        for i in range(3):
            m.box(METER + V((-0.077, 0.016, -0.043 + i * 0.018)), (0.005, 0.033, 0.007), HI_VIS, 0.001)
    m.joint = "Fingers.R"
    if m.lod:
        m.tube(
            [FINGERS, FINGERS + V((0.016, -0.019, 0)), FINGERS + V((0.064, -0.019, 0))],
            0.025,
            HIDE,
            7,
            (1.63, 0.62),
            Z,
        )
    else:
        for i, length in enumerate([0.058, 0.069, 0.076, 0.073]):
            p = FINGERS + Z * (i - 1.5) * 0.021
            m.tube(
                [
                    p,
                    p + V((0.008, -0.012, 0)),
                    p + V((0.025, -0.019, 0)),
                    p + V((length - 0.008, -0.019, 0)),
                    p + V((length, -0.014, 0)),
                    p + V((length + 0.003, -0.008, 0)),
                ],
                [0.013, 0.013, 0.012, 0.011, 0.009, 0.006],
                HIDE,
                8,
            )
    m.joint = "Thumb.R"
    m.tube(
        [THUMB - X * 0.023, THUMB, THUMB + X * 0.036, THUMB + V((0.051, -0.027, 0.007))],
        [0.021, 0.018, 0.015, 0.012],
        HIDE,
        10,
    )


def meter(m):
    m.joint = "Meter"
    m.box(METER, (0.068, 0.057, 0.19), RUBBER, 0.013)
    m.box(METER - Y * 0.023, (0.063, 0.015, 0.159), COAT, 0.006)
    m.box(METER + Z * 0.083, (0.112, 0.063, 0.086), HI_VIS, 0.012)
    m.box(METER + Z * 0.114, (0.121, 0.064, 0.032), RUBBER, 0.009)
    for s in (-1, 1):
        # Open current fork. The insulated wire remains clear through a 58 mm throat.
        m.box(METER + V((s * 0.044, 0, 0.168)), (0.029, 0.05, 0.114), COAT, 0.008)
        m.box(METER + V((s * 0.044, 0, 0.214)), (0.026, 0.046, 0.023), SHELL, 0.005)
        if m.lod < 2:
            m.box(METER + V((s * 0.037, -0.026, 0.179)), (0.016, 0.005, 0.005), SHELL)
    # Meter screen and selector on the user side. Status strip on the back.
    m.box(METER + V((0, 0.033, 0.072)), (0.088, 0.009, 0.047), GLASS, 0.002)
    m.box(METER + V((0, -0.033, 0.075)), (0.063, 0.006, 0.018), RUBBER)
    m.box(METER + V((0, -0.037, 0.075)), (0.046, 0.004, 0.008), LAMP)
    if m.lod:
        return
    m.disk(METER + V((0, 0.032, 0.016)), Y, 0.018, 0.014, IRON)
    m.box(METER + V((0, 0.04, 0.016)), (0.004, 0.004, 0.027), THREAD, 0.001, turn(y=33))
    for i in range(6):
        m.box(METER + V((-0.035 + 0.012 * i, 0.039, 0.074)), (0.008, 0.002, 0.011 + 0.003 * i), LAMP, 0)
    for s in (-1, 1):
        m.disk(METER + V((s * 0.043, -0.032, 0.107)), Y, 0.004, 0.004, STEEL, 8)
    m.box(METER - Z * 0.09, (0.074, 0.06, 0.025), IRON, 0.005)


def service_kit(m):
    m.joint = "Hips"
    rot = turn(z=-24)
    m.box(HOLSTER + rot @ V((0, 0.032, -0.041)), (0.113, 0.03, 0.145), WEB, 0.007, rot)
    m.box(HOLSTER + rot @ V((0, 0, -0.077)), (0.086, 0.075, 0.046), HIDE, 0.008, rot)
    m.box(HOLSTER + rot @ V((0, -0.04, -0.076)), (0.07, 0.009, 0.016), STEEL, 0.002, rot)
    m.box(KIT, (0.088, 0.093, 0.064), HIDE, 0.008, turn(z=21))
    m.joint = "FuseKit"
    m.box(KIT + V((0.01, -0.022, -0.093)), (0.127, 0.078, 0.169), TWILL, 0.01, turn(z=21))
    m.box(KIT + V((0.019, -0.046, -0.056)), (0.136, 0.052, 0.067), WEB, 0.011, turn(z=21))
    m.box(KIT + V((0.022, -0.076, -0.07)), (0.055, 0.016, 0.031), HI_VIS, 0.003, turn(z=21))
    if m.lod < 2:
        for j in (-1, 0, 1):
            p = KIT + V((j * 0.035, -0.021 + j * 0.012, -0.014))
            m.disk(p, Z, 0.013, 0.067, SHELL, 10)
            m.disk(p + Z * 0.029, Z, 0.014, 0.012, BRASS, 10)
    m.joint = "Chest"
    # Capacitor tester pack. A split rail frame replaces the breathing tank.
    m.box((0, 0.132, 1.311), (0.29, 0.117, 0.355), TWILL, 0.024)
    m.box((0, 0.195, 1.334), (0.232, 0.045, 0.244), SHELL, 0.014)
    m.box((0, 0.221, 1.323), (0.204, 0.018, 0.145), IRON, 0.007)
    for side in (-1, 1):
        m.tube(
            [
                (side * 0.119, 0.19, 1.142),
                (side * 0.142, 0.221, 1.182),
                (side * 0.142, 0.221, 1.446),
                (side * 0.116, 0.182, 1.49),
            ],
            0.014,
            COAT,
        )
    if not m.lod:
        for i in range(6):
            m.box((0, 0.235, 1.274 + i * 0.02), (0.17, 0.013, 0.009), STEEL, 0.002)
        # Separate front voltage hazard tab, with enamel lightning flash.
        m.box((-0.087, -0.167, 1.346), (0.074, 0.012, 0.084), RUBBER, 0.005, turn(z=-11))
        for a, b in [
            ((-0.078, 1.377), (-0.101, 1.342)),
            ((-0.101, 1.342), (-0.074, 1.35)),
            ((-0.074, 1.35), (-0.095, 1.315)),
        ]:
            m.tube([(a[0], -0.179, a[1]), (b[0], -0.179, b[1])], 0.004, HI_VIS, 6)


def prepare_rig(rig):
    rig.animation_data_clear()
    bpy.context.view_layer.objects.active = rig
    rig.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bones = rig.data.edit_bones
    for base in ("UpperArm", "Forearm", "Hand"):
        right, left = bones[base + ".R"], bones[base + ".L"]
        right.head, right.tail = left.head, left.tail
        right.head.x *= -1
        right.tail.x *= -1
    for name, parent, origin, length in (
        ("Meter", "Hips", METER, 0.18),
        ("FuseKit", "Hips", KIT, -0.16),
        ("Fingers.R", "Hand.R", FINGERS, 0.04),
        ("Thumb.R", "Hand.R", THUMB, 0.025),
    ):
        b = bones.new(name)
        b.head = origin
        b.tail = origin + Z * length
        b.parent = bones[parent]
    bpy.ops.object.mode_set(mode="OBJECT")
    for bone in rig.pose.bones:
        bone.matrix_basis.identity()
    rig.select_set(False)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1 :])
    if not bpy.data.filepath or args.output.resolve() == Path(bpy.data.filepath).resolve():
        parser.error("Open the original shift_tech.blend and provide a different output filename.")
    scene = bpy.context.scene
    scene.frame_start, scene.frame_end, scene.render.fps = 0, END, FPS
    sources = []
    for name in LEVELS:
        c = bpy.data.collections[name]
        c.hide_viewport = False
        src = {o.type: o for o in c.objects}
        sources.append((c, src["ARMATURE"], src["MESH"]))
    mats = list(sources[0][2].data.materials)
    original = np.array([mat.diffuse_color[:3] for mat in mats])
    palette(mats)
    colors = [mat.diffuse_color[:] for mat in mats]
    bpy.context.view_layer.update()
    bpy.ops.object.select_all(action="DESELECT")
    actions = []
    for level, (collection, rig, model) in enumerate(sources):
        suffix = f"_LOD{level}" if level else ""
        rig.name = rig.data.name = "GridMechanic" + suffix
        prepare_rig(rig)
        target = Mesh(level)
        reuse_suit(target, model, original)
        helmet(target)
        glove(target)
        meter(target)
        service_kit(target)
        slots = [
            1 if m == LAMP else int(level == 1 and m in (STEEL, IRON, BRASS, GLASS)) * 2 for m in range(len(mats))
        ]
        target.finish(
            "GridPPE" + suffix,
            collection,
            list(model.data.materials),
            rig=rig,
            slots=slots if level else None,
            palette=colors,
        )
        bpy.data.objects.remove(model, do_unlink=True)
        if not level:
            actions = bake(rig)
        animation = rig.animation_data_create()
        animation.action = actions[0]
        for take in actions[1:]:
            track = animation.nla_tracks.new()
            track.name = take.name
            track.strips.new(take.name, 0, take)
            track.mute = True
        collection.hide_viewport = collection.hide_render = bool(level)
    for action in list(bpy.data.actions):
        if action not in actions:
            bpy.data.actions.remove(action)
    bpy.data.orphans_purge(do_recursive=True)
    scene.frame_set(110)
    bpy.context.view_layer.update()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(args.output.resolve()), compress=True)


if __name__ == "__main__":
    main()
