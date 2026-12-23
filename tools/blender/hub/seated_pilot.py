"""A seated-only derivative of the pilot with a separate rest pose and take."""

import argparse
from math import degrees, pi, sin
from pathlib import Path
import sys

import bpy
import numpy as np

sys.path.insert(0, str(Path(__file__).parent))
from grid_mesh import V, Z, turn
from grid_motion import Skeleton, SIDES, span
from pilot_face import UPPER, LOWER
import pod_cycle as cycle

# In the standing pilot's rest pose, before the seated bind is baked.
INDEX = V((0.354 * 0.925, -0.121 * 0.913, 0.829 * 0.976))


def add_trigger(rig, obj, lod):
    rig.animation_data_clear()
    bpy.context.view_layer.objects.active = rig
    rig.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bones = rig.data.edit_bones
    b = bones.new("Index.L")
    b.head = INDEX
    b.tail = INDEX - Z * 0.072
    b.parent = bones["Hand.L"]
    bpy.ops.object.mode_set(mode="OBJECT")
    for b in rig.pose.bones:
        b.matrix_basis.identity()
    rig.select_set(False)
    # The near model has separate fingers. Find the connected island of the
    # index digit so the thumb and the wrist seams never receive its weights.
    palm = obj.vertex_groups["Hand.L"]
    trigger = obj.vertex_groups.new(name="Index.L")
    candidates = {v.index for v in obj.data.vertices if any(g.group == palm.index for g in v.groups)}
    if lod:
        # The far glove groups fingers under a common leather cap.
        part = {i for i in candidates if obj.data.vertices[i].co.z < 0.81}
    else:
        verts = obj.data.vertices
        adjacent = {i: set() for i in candidates}
        for edge in obj.data.edges:
            a, b = edge.vertices
            if a in candidates and b in candidates:
                adjacent[a].add(b)
                adjacent[b].add(a)
        fingers = []
        while candidates:
            root = candidates.pop()
            queue = [root]
            island = {root}
            while queue:
                for index in adjacent[queue.pop()]:
                    if index in candidates:
                        island.add(index)
                        queue.append(index)
                        candidates.remove(index)
            if len(island) == 48 and min(verts[i].co.z for i in island) < 0.749:
                fingers.append(island)
        assert len(fingers) == 4, [min(verts[i].co.z for i in group) for group in fingers]
        part = min(fingers, key=lambda group: sum(verts[i].co.y for i in group))
    for i in part:
        p = obj.data.vertices[i].co
        w = min(1, max(0, (INDEX.z - p.z) / 0.023))
        if w:
            palm.add([i], 1 - w, "REPLACE")
            trigger.add([i], w, "REPLACE")


def sitting(s, t):
    phase = t * 2 * pi / cycle.LAST
    breath = sin(phase * 3 - 0.4)
    settle = span(t, 37, 71, 178, 220)
    glance = span(t, 3, 24, 34, 53) + 0.52 * span(t, 189, 206, 212, 234)
    ahead = span(t, 56, 67, 81, 94)
    nod = span(t, 85, 91, 95, 106)
    side = sin(phase) * 0.2
    close = sum(span(t, f - 2, f, f + 1, f + 5) for f in (16, 70, 183, 222))
    close += span(t, 84, 89, 172, 177)
    # The pelvis never slides. Both heels and both palms keep their marks
    # while the spine settles into the padded shoulder wings.
    s.p["Hips"] = cycle.HIP
    s.d["Hips"] = turn(-14)
    for sign, suffix in SIDES:
        s.reach(
            "Thigh" + suffix,
            "Shin" + suffix,
            "Boot" + suffix,
            cycle.ankle(sign),
            V((sign * 0.17, -0.08, 1)),
            cycle.footrest(sign) @ turn(z=-12 * sign),
        )
    s.rotate("Spine", turn(-12 - 6 * settle + 1.6 * glance - 0.46 * breath, side, 1.7 * glance))
    s.rotate("Chest", turn(-12 - 6 * settle + 2.7 * glance - 0.68 * breath, side, 3.1 * glance))
    head = turn(
        -2 - 11.6 * settle + 21 * glance - 4 * ahead + 2.4 * nod - 0.5 * breath,
        1.7 * glance + side,
        17 * glance - 2.1 * settle,
    )
    s.rotate("Head", head)
    for sign, suffix in SIDES:
        s.reach(
            "UpperArm" + suffix,
            "Forearm" + suffix,
            "Hand" + suffix,
            cycle.wrist(sign),
            V((sign * 0.56, 0.90, -0.46)),
            cycle.hand(sign),
        )
        gaze = span(t, 1, 6, 20, 50) + 0.76 * span(t, 182, 188, 208, 229)
        s.rotate("Gaze" + suffix, head @ turn(7 * glance + 3 * gaze - 3 * ahead, z=8 * gaze))
        for joint, angle in [("UpperLid", UPPER), ("LowerLid", LOWER)]:
            s.rotate(joint + suffix, head @ turn(degrees(angle) * close))
        s.rotate("Brow" + suffix, head @ turn(y=sign * (0.9 * close - 2.1 * glance)))
        s.rotate("Smile" + suffix, head @ turn(y=-sign * (2.7 * span(t, 203, 216, 220, 237) - 0.5 * settle)))
    lift = span(t, 13, 24, 27, 34) + span(t, 136, 147, 148, 153)
    # Left forefinger lifts slightly, presses the physical plunger,
    # then rests lightly on top while linked.
    s.rotate("Index.L", cycle.hand(1) @ turn(y=7.8 * cycle.pressure(t) - 8.8 * lift))


def bind(rig, obj, rest, lod):
    """Make the first seated pose the actual mesh and bone rest. This keeps
    runtime bounds compact and makes a neutral reset safe during transitions."""
    # Apply the seated bind to rest vertices directly. This also works for
    # hidden LOD collections that the dependency graph does not evaluate.
    vertices = np.empty((len(obj.data.vertices), 3), np.float32)
    for i, v in enumerate(obj.data.vertices):
        result = V()
        for weight in v.groups:
            name = obj.vertex_groups[weight.group].name
            q = rest.p[name] + rest.d[name] @ (v.co - rest.rest[name])
            result += weight.weight * q
        vertices[i] = result
    if lod:
        # The distant glove has a common fingertip cap. Shape its last ring
        # around the same button used by the individual near fingers.
        trigger = obj.vertex_groups["Index.L"].index
        tip = [
            i
            for i, v in enumerate(obj.data.vertices)
            if vertices[i, 1] < -0.2 and any(g.group == trigger for g in v.groups)
        ]
        lowest = min(tip, key=lambda i: vertices[i, 2])
        vertices[tip] += np.asarray(cycle.KEY) - vertices[lowest]
    obj.data.vertices.foreach_set("co", vertices.ravel())
    obj.data.update()
    bpy.context.view_layer.objects.active = rig
    rig.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    for name, ori in rest.d.items():
        b = rig.data.edit_bones[name]
        length = b.length
        mat = (ori @ rest.bases[name]).to_4x4()
        mat.translation = rest.p[name]
        b.matrix = mat
        b.length = length
    bpy.ops.object.mode_set(mode="OBJECT")
    for b in rig.pose.bones:
        b.matrix_basis.identity()
    rig.select_set(False)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1 :])
    if not bpy.data.filepath or args.output.resolve() == Path(bpy.data.filepath).resolve():
        parser.error("Open the pilot source .blend and choose a separate output.")
    bpy.ops.object.select_all(action="DESELECT")
    action = bpy.data.actions.new(cycle.ACTION)
    for i, name in enumerate(cycle.LEVELS):
        layer = bpy.data.collections[name]
        layer.hide_viewport = False
        bpy.context.view_layer.update()
        objects = {o.type: o for o in layer.objects}
        rig = objects["ARMATURE"]
        obj = objects["MESH"]
        suffix = "" if not i else "_LOD" + str(i)
        rig.name = rig.data.name = "PodPilot" + suffix
        obj.name = obj.data.name = "Seated_Pilot" + suffix
        add_trigger(rig, obj, i)
        base = Skeleton(rig)
        sitting(base, 0)
        poses = Skeleton(rig)
        bind(rig, obj, base, i)
        cycle.animate(rig, action)
        if i == 0:
            rebased = Skeleton(rig)
            for t in range(cycle.LAST + 1):
                sitting(poses, t)
                rebased.p = poses.p
                rebased.d = {n: d @ base.d[n].transposed() for n, d in poses.d.items()}
                rebased.key(t)
        layer.hide_viewport = layer.hide_render = bool(i)
    for old in list(bpy.data.actions):
        if old != action:
            bpy.data.actions.remove(old)
    cycle.finish(action, args.output)


if __name__ == "__main__":
    main()
