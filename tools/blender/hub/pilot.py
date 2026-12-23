"""Unhelmeted Foundry pilot. Run on a shift technician source blend, see PILOT.md."""

import argparse
import sys
from math import cos, degrees, pi, sin, sqrt
from pathlib import Path

import bpy
import numpy as np

sys.path.insert(0, str(Path(__file__).parent))
import pilot_face as face
from grid_mechanic import (
    COAT,
    TWILL,
    HIDE,
    SHELL,
    RUBBER,
    IRON,
    STEEL,
    BRASS,
    WEB,
    HI_VIS,
    GLASS,
    LAMP,
    LEVELS,
    reuse_suit,
)
from grid_motion import Skeleton, FPS, SIDES, span, ramp
from grid_mesh import Mesh, I, V, X, Y, Z, turn, rgb

SCALE = V((0.925, 0.913, 0.976))
COLORS = (
    "d96421",
    "333a46",
    "292831",
    "392f30",
    "13191e",
    "3b4952",
    "afbdba",
    "b48251",
    "282328",
    "ed923b",
    "133a49",
    "57def3",
    "efc483",
)
FACE_MATS = (
    ("Complexion", "cc8b64", 0.62),
    ("Brows", "351c14", 0.88),
    ("Hair", "382218", 0.61),
    ("Chestnut", "503025", 0.53),
    ("Sclera", "d4c9b9", 0.4),
    ("Iris", "537769", 0.27),
    ("Pupil", "0b0a0a", 0.27),
    ("Glint", "fff6dc", 0.12),
    ("Crease", "683229", 0.74),
)


def image_map(mat, p):
    img = bpy.data.images.new(mat.name + "_albedo", width=p.shape[1], height=p.shape[0], alpha=False)
    img.pixels.foreach_set(np.clip(p, 0, 1).astype(np.float32).ravel())
    img.update()
    img.pack()
    nodes = mat.node_tree.nodes
    tex = next((n for n in nodes if n.type == "TEX_IMAGE"), None)
    if not tex:
        tex = nodes.new("ShaderNodeTexImage")
        tex.location = (-470, 230)
        mat.node_tree.links.new(tex.outputs["Color"], nodes["Principled BSDF"].inputs["Base Color"])
    tex.image = img


def suit_dye(materials):
    for i, (mat, color) in enumerate(zip(materials, COLORS)):
        new = np.array(rgb(color), np.float32)
        mat.diffuse_color = (*new, 1)
        mat.name = mat.name.replace("ST_", "Pilot_")
        tree = mat.node_tree
        inputs = tree.nodes["Principled BSDF"].inputs
        inputs["Base Color"].default_value = mat.diffuse_color
        if i == LAMP:
            inputs["Emission Color"].default_value = mat.diffuse_color
            inputs["Emission Strength"].default_value = 1.5
        tex = next((n for n in tree.nodes if n.type == "TEX_IMAGE"), None)
        if tex:
            w, h = tex.image.size
            p = np.empty((h, w, 4), np.float32)
            tex.image.pixels.foreach_get(p.ravel())
            light = p[:, :, :3] @ np.array([0.21, 0.72, 0.07])
            p[:, :, :3] = (light / np.median(light))[:, :, None] * (new ** (1 / 2.2))
            image_map(mat, p)
    for name, code, rough in FACE_MATS:
        mat = bpy.data.materials.new("Pilot_" + name)
        mat.use_nodes = True
        mat.diffuse_color = (*rgb(code), 1)
        shader = mat.node_tree.nodes["Principled BSDF"].inputs
        shader["Base Color"].default_value = mat.diffuse_color
        shader["Roughness"].default_value = rough
        if name == "Glint":
            shader["Emission Color"].default_value = mat.diffuse_color
            shader["Emission Strength"].default_value = 0.85
        materials.append(mat)
    image_map(materials[face.SKIN], face.complexion())
    image_map(materials[face.IRIS], face.iris_image())
    image_map(materials[face.LOCK], face.chestnut())


def jacket(m, src, colors):
    # Reflect a relaxed glove across the centreline. Both hands have
    # fingerless, reinforced gloves and are free of the technician's tools.
    reuse_suit(m, src, colors)
    start = 0
    mirror = {}
    for index, row in enumerate(m.faces.copy()):
        if m.groups[row[0]].get("Hand.L"):
            other = []
            for i in row:
                if i not in mirror:
                    p = m.vertices[i]
                    mirror[i] = m.v((-p.x, p.y, p.z), "Hand.R")
                other.append(mirror[i])
            if m.ids[index] == HIDE and sum(m.vertices[i].z for i in row) / len(row) < 0.818:
                m.ids[index] = face.SKIN
                if not m.lod:
                    m.uv[start : start + len(row)] = face.skin_patch(m, row, 0.62, 0.63)
            uv = m.uv[start : start + len(row)]
            m.face(other[::-1], m.ids[index], m.smooth[index], uv[::-1])
        start += len(row)
    for p in m.vertices:
        if abs(p.x) < 0.19 and p.z > 1.54:
            p.z = 1.54 + (p.z - 1.54) * 0.11
        p.x *= SCALE.x
        p.y *= SCALE.y
        p.z *= SCALE.z
    # Tapered neck blends the shoulder and head rotations.
    m.joint = "Chest"
    first = len(m.faces)
    start = len(m.uv)
    m.tube(
        [(0, 0, 1.447), (0, 0, 1.502), (0, -0.006, 1.532), (0, -0.009, 1.569), (0, -0.006, 1.617)],
        [0.099, 0.071, 0.059, 0.059, 0.067],
        face.SKIN,
        24,
        (1, 1.11),
        group=lambda i: ["Chest", "Chest", {"Chest": 0.67, "Head": 0.33}, {"Chest": 0.21, "Head": 0.79}, "Head"][
            i
        ],
    )
    if not m.lod:
        m.uv[start:] = [uv for row in m.faces[first:] for uv in face.skin_patch(m, row, 0.61, 0.64)]
    # Stand collar. The front dips toward the release tab.
    rings = []
    n = (32, 16, 10)[m.lod]
    for z, rx, ry in [(1.467, 0.131, 0.107), (1.48, 0.136, 0.114), (1.531, 0.111, 0.103), (1.535, 0.104, 0.094)]:
        row = []
        for i in range(n):
            a = 2 * pi * i / n
            row.append((rx * cos(a), ry * sin(a), z - 0.036 * max(0, -sin(a)) ** 4))
        rings.append(row)
    m.shell(rings, TWILL, caps=False)
    m.tube(rings[-1] + [rings[-1][0]], 0.004, HI_VIS, 7, ref=Z)
    m.box((0, -0.114, 1.454), (0.049, 0.033, 0.061), IRON, 0.005, turn(-15))
    m.box((0, -0.135, 1.438), (0.035, 0.012, 0.046), SHELL, 0.004)
    # Pilot harness, shoulder webbing, centre battery and blue back ID.
    m.box((0, 0.122, 1.267), (0.204, 0.076, 0.274), RUBBER, 0.016)
    m.box((0, 0.167, 1.284), (0.183, 0.052, 0.216), IRON, 0.014)
    m.box((0, 0.192, 1.307), (0.159, 0.018, 0.11), WEB, 0.005)
    m.box((0, 0.205, 1.327), (0.109, 0.01, 0.013), LAMP, 0.002)
    if not m.lod:
        # A flight pin on the battery lid reads from the follow camera.
        m.box((0, 0.204, 1.291), (0.024, 0.007, 0.024), BRASS, 0.001, turn(y=45))
        m.box((0, 0.209, 1.291), (0.014, 0.005, 0.014), STEEL, 0.001, turn(y=45))
        for side, _ in SIDES:
            for i in range(2):
                m.box(
                    (side * (0.037 - i * 0.005), 0.204, 1.296 - i * 0.012),
                    (0.039 - i * 0.009, 0.005, 0.007),
                    BRASS,
                    0.001,
                    turn(y=-side * 14),
                )
    for s, suffix in SIDES:
        m.joint = "Chest"
        strip = [
            (s * 0.136, 0.078, 1.467),
            (s * 0.135, 0.122, 1.419),
            (s * 0.121, 0.142, 1.345),
            (s * 0.096, 0.126, 1.268),
            (s * 0.118, 0.111, 1.163),
            (s * 0.132, 0.089, 1.031),
        ]
        m.tube(strip, 0.027, WEB, 10, (0.89, 0.39), X, group=lambda i: "Chest" if i < 3 else "Spine")
        m.joint = "Hips"
        m.box((s * 0.164, 0.035, 0.966), (0.086, 0.134, 0.131), HIDE, 0.013, turn(z=s * 11))
        m.box((s * 0.191, 0.027, 1.006), (0.057, 0.137, 0.044), SHELL, 0.007, turn(z=s * 11))
        m.joint = "UpperArm" + suffix
        m.box((s * 0.298, -0.013, 1.336), (0.018, 0.115, 0.105), SHELL, 0.006, turn(y=-s * 15))
        for j in range(3):
            m.box(
                (s * (0.305 + 0.004 * j), -0.017, 1.353 - j * 0.018),
                (0.011, 0.078 - j * 0.014, 0.009),
                HI_VIS,
                0.0015,
                turn(y=-s * 15),
            )
        if not m.lod:
            m.joint = "Chest"
            for y in [1.239, 1.362]:
                m.disk((s * 0.071, 0.203, y), Y, 0.005, 0.007, STEEL, 8)
            m.joint = "Hips"
            m.box((s * 0.218, 0.024, 0.965), (0.014, 0.052, 0.037), IRON, 0.004)
    m.joint = "Chest"
    if not m.lod:
        for h in (1.219, 1.237, 1.255):
            m.box((0, 0.198, h), (0.093, 0.01, 0.008), RUBBER, 0.002)
    # Strain relief from the left earcup to the link pack.
    cord = [
        (0.088, 0.01, 1.62),
        (0.104, 0.026, 1.563),
        (0.11, 0.085, 1.504),
        (0.088, 0.119, 1.454),
        (0.069, 0.156, 1.384),
    ]
    m.tube(
        face.smooth_path(cord),
        0.0046,
        RUBBER,
        9,
        group=lambda i: "Head" if i == 0 else ({"Head": 1 - i / 4, "Chest": i / 4} if i < 4 else "Chest"),
    )


def tuck_sleeves(m, rig):
    # The sleeve crown follows both chest and arm. Leave room inside the
    # rigid shoulder pad as the arm swings, tapering to the unchanged cuff.
    cloth = {i for face, material in zip(m.faces, m.ids) if material == COAT for i in face}
    for _, suffix in SIDES:
        bone = rig.data.bones["UpperArm" + suffix]
        pivot = bone.head_local
        axis = bone.tail_local - pivot
        for i in cloth:
            if bone.name not in m.groups[i]:
                continue
            p = m.vertices[i]
            t = (p - pivot).dot(axis) / axis.length_squared
            if t < 0:
                m.vertices[i] = p.lerp(pivot, 0.15 if t < -0.18 else 0.1 if t < -0.10 else 0.05)


def prepare(rig):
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
    for b in bones:
        b.head *= SCALE
        b.tail *= SCALE
    bones["Head"].head = (0, -0.003, 1.566)
    bones["Head"].tail = (0, -0.019, 1.795)
    for s, suffix in SIDES:
        for name, pivot in (
            ("Gaze", (face.EYE_X, face.EYE_D, 0)),
            ("UpperLid", (face.EYE_X, face.EYE_D, 0)),
            ("LowerLid", (face.EYE_X, face.EYE_D, 0)),
            ("Brow", (5, 80, 18)),
            ("Smile", (4, 87, -68)),
        ):
            b = bones.new(name + suffix)
            b.head = face.pos(s * pivot[0], pivot[1], pivot[2])
            b.tail = b.head + Y * 0.019
            b.parent = bones["Head"]
    bpy.ops.object.mode_set(mode="OBJECT")
    for b in rig.pose.bones:
        b.matrix_basis.identity()
    rig.select_set(False)


def breathe(skel, t, look):
    length = 192 if look else 144
    phase = 2 * pi * t / length
    breath = sin(2 * phase - 0.36) + 0.13 * sin(phase)
    sway = sin(phase)
    # Eye saccades lead the head, then settle back as the head catches up.
    attention = span(t, 24, 47, 73, 99) - 0.71 * span(t, 99, 122, 148, 175) if look else 0.15 * sin(phase)
    glance = (
        span(t, 19, 23, 30, 46) - 0.8 * span(t, 89, 94, 102, 119) + 0.58 * span(t, 146, 150, 154, 167)
        if look
        else 0.16 * sin(phase)
    )
    blink = sum(span(t, i - 2, i, i + 1, i + 4) for i in ((21, 92, 149) if look else (41, 116)))
    nod = span(t, 109, 120, 124, 143) if look else 0.14 * breath
    skel.p["Hips"] = skel.rest["Hips"] + V((0.015 * sway, -0.003, -0.012 + 0.003 * breath))
    skel.d["Hips"] = turn(y=-1.46 * sway, z=2.05 * sway)
    for s, suffix in SIDES:
        ankle = skel.rest["Boot" + suffix]
        skel.reach("Thigh" + suffix, "Shin" + suffix, "Boot" + suffix, ankle, V((0.12 * s, -1, 0)), I)
    skel.rotate("Spine", turn(1 - 1.21 * breath, sway, 4.1 * attention))
    skel.rotate("Chest", turn(2.3 - 1.48 * breath, 1.5 * sway, 7.6 * attention))
    head = turn(1.4 + 5.1 * nod - 3 * attention, 2.3 * sway - 2 * attention, 25 * attention)
    skel.rotate("Head", head)
    for s, suffix in SIDES:
        skel.rotate(
            "UpperArm" + suffix,
            turn(-1 + s * 4 * attention + 1.75 * breath, s * (-1.8 + 0.6 * breath), 5 * attention),
        )
        skel.rotate("Forearm" + suffix, turn(-4 + s * 3 * attention + 1.56 * breath, -s * 2, 4 * attention))
        skel.rotate("Hand" + suffix, turn(-5 + s * 4 * attention + 1.2 * breath, s * 1.5, 3 * attention))
        skel.rotate("Gaze" + suffix, head @ turn(x=1.7 * nod - 1.3 * attention, z=7 * glance))
        skel.rotate("UpperLid" + suffix, head @ turn(x=degrees(face.UPPER) * blink))
        skel.rotate("LowerLid" + suffix, head @ turn(x=degrees(face.LOWER) * blink))
        skel.rotate("Brow" + suffix, head @ turn(y=-s * (2.1 * attention + 1.6 * s * nod - blink * 1.3)))
        skel.rotate("Smile" + suffix, head @ turn(y=-s * (1.9 * attention + 2.1 * nod)))
    skel.key(t)


STRIDE = 1.16
CLIPS = {"Preflight": 192, "At_Rest": 144, "Pilot_Walk": 24}


def walking_foot(t, side):
    """A step begins at heel strike and ends in swing, ready for the next
    heel strike. Compensate for forward travel at STRIDE metres per second.
    """
    u = (t / FPS + (0.5 if side > 0 else 0)) % 1
    rise = max(0.0, (u - 0.608) / 0.392)
    pitch = -10 * (1 - ramp(u, 0, 0.1)) + 26 * ramp(u, 0.48, 0.608)
    pitch += 13 * ramp(rise, 0, 0.25) - 39 * ramp(rise, 0.25, 0.79) - 10 * ramp(rise, 0.71, 1)
    arc = sin(pi * rise) ** 2
    ankle = V(
        (side * (0.077 + 0.026 * arc), STRIDE * (u - 0.25 - ramp(rise, 0, 1)), 0.129 * SCALE.z + 0.059 * arc)
    )
    # Roll about the heel on landing and toe on takeoff. Pull the contact
    # point back through the foot's rest yaw before applying the tilt.
    pivot = V((0, -0.1938 if pitch > 0 else 0.096, -0.129))
    original = turn(z=12 * side)
    planted = original @ pivot * SCALE
    motion = turn(z=6 * side) @ turn(x=pitch) @ original.transposed()
    flat = turn(z=-6 * side)
    ankle += (flat @ planted) - (motion @ planted)
    return ankle, motion


def walk(skel, t):
    phase = 2 * pi * t / FPS
    sway = -sin(phase - 0.12)
    yaw = 6.2 * cos(phase)
    lower = cos(phase - 0.33) ** 2
    center = skel.rest["Hips"] + V((0.012 + 0.024 * sway, 0, -0.006 - 0.04 * lower))
    hip = turn(y=-2.8 * sway, z=yaw)
    feet = {s: walking_foot(t, s) for s, _ in SIDES}
    for s, suffix in SIDES:
        thigh, shin, boot = [name + suffix for name in ("Thigh", "Shin", "Boot")]
        reach = skel.length(thigh, shin) + skel.length(shin, boot) - 0.003
        offset = hip @ (skel.rest[thigh] - skel.rest["Hips"])
        ankle = feet[s][0]
        xy = (center + offset - ankle).xy
        center.z = min(center.z, ankle.z + sqrt(reach**2 - xy.length_squared) - offset.z)
    skel.p["Hips"] = center
    skel.d["Hips"] = hip
    for s, suffix in SIDES:
        p, roll = feet[s]
        skel.reach("Thigh" + suffix, "Shin" + suffix, "Boot" + suffix, p, V((s * 0.115, -1, 0)), roll)
    # Shoulders lead, with a slight delay down each arm. The pelvis and
    # torso counter-rotate, keeping the gaze near the horizon.
    skel.rotate("Spine", turn(3.3, sway, -0.28 * yaw))
    skel.rotate("Chest", turn(5.2 - 0.84 * lower, 1.52 * sway, -yaw))
    head = turn(1.8 + 1.26 * cos(phase * 2 - 0.92), 0.87 * sway, -0.28 * yaw)
    skel.rotate("Head", head)
    for s, suffix in SIDES:
        skel.rotate("UpperArm" + suffix, turn(1 - s * 17 * cos(phase - 0.05), s * 2, -0.42 * yaw))
        skel.rotate("Forearm" + suffix, turn(-3 - s * 19 * cos(phase - 0.28), s * 1.4, -0.27 * yaw))
        skel.rotate("Hand" + suffix, turn(-4 - s * 20 * cos(phase - 0.48), s * 1.8, 0.12 * yaw))
        for name in ("UpperLid", "LowerLid", "Gaze", "Brow", "Smile"):
            skel.rotate(name + suffix, head)
    skel.key(t)


def actions(rig):
    clips = []
    for name, n in CLIPS.items():
        clip = bpy.data.actions.new(name)
        clip.use_fake_user = True
        rig.animation_data_create().action = clip
        skel = Skeleton(rig)
        for t in range(n + 1):
            if name == "Pilot_Walk":
                walk(skel, t)
            else:
                breathe(skel, t, name == "Preflight")
        for curve in clip.fcurves:
            for key in curve.keyframe_points:
                key.interpolation = "LINEAR"
        clips.append(clip)
    return clips


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1 :])
    if not bpy.data.filepath or args.output.resolve() == Path(bpy.data.filepath).resolve():
        parser.error("Supply a shift technician .blend and a different output filename.")
    scene = bpy.context.scene
    scene.frame_start, scene.frame_end, scene.render.fps = 0, 192, FPS
    sources = []
    for name in LEVELS:
        c = bpy.data.collections[name]
        c.hide_viewport = False
        src = {o.type: o for o in c.objects}
        sources.append((c, src["ARMATURE"], src["MESH"]))
    materials = list(sources[0][2].data.materials)
    old = np.array([mat.diffuse_color[:3] for mat in materials])
    suit_dye(materials)
    palette = [mat.diffuse_color[:] for mat in materials]
    bpy.context.view_layer.update()
    bpy.ops.object.select_all(action="DESELECT")
    clips = []
    for lod, (collection, rig, src) in enumerate(sources):
        suffix = f"_LOD{lod}" if lod else ""
        rig.name = rig.data.name = "Pilot" + suffix
        prepare(rig)
        m = Mesh(lod)
        jacket(m, src, old)
        tuck_sleeves(m, rig)
        face.head(m)
        for side, ending in SIDES:
            face.eye(m, side, ending)
        face.crop(m)
        face.headset(m)
        slots = [
            1 if i in (LAMP, face.SPARK) else 2 if lod == 1 and i in (IRON, STEEL, GLASS, BRASS, face.IRIS) else 0
            for i in range(len(materials))
        ]
        m.finish(
            "Pilot_Jacket" + suffix,
            collection,
            list(src.data.materials) if lod else materials,
            rig=rig,
            slots=slots if lod else None,
            palette=palette,
        )
        bpy.data.objects.remove(src, do_unlink=True)
        if not lod:
            clips = actions(rig)
        animation = rig.animation_data_create()
        animation.action = clips[0]
        for clip in clips[1:]:
            track = animation.nla_tracks.new()
            track.name = clip.name
            track.strips.new(clip.name, 0, clip)
            track.mute = True
        collection.hide_render = collection.hide_viewport = bool(lod)
    for clip in list(bpy.data.actions):
        if clip not in clips:
            bpy.data.actions.remove(clip)
    bpy.data.orphans_purge(do_recursive=True)
    scene.frame_set(0)
    bpy.context.view_layer.update()
    args.output.parent.mkdir(exist_ok=True, parents=True)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(args.output.resolve()), compress=True)


if __name__ == "__main__":
    main()
