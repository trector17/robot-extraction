"""Check actual skinned geometry at 24 Hz and the matching test-loop fixture."""

import argparse
from math import degrees
from pathlib import Path
import sys

import bpy
import numpy as np

sys.path.insert(0, str(Path(__file__).parent))
from grid_motion import END, FPS, HOLSTER, METER, PERIOD, PROBE, STEP, TEST_LOOP, V

LEVELS = ("ASSET", "LOD1", "LOD2")
TAKES = {"Grid_Rounds": END, "Line_Walk": PERIOD, "Off_Duty": 144}


def inventory(collection, budget):
    layer = bpy.data.collections[collection]
    layer.hide_viewport = False
    meshes = [o for o in layer.objects if o.type == "MESH"]
    assert len(meshes) == 1
    model = meshes[0]
    mesh = model.data
    assert not mesh.validate()
    assert len(mesh.materials) == budget[0]
    assert 0 < sum(len(f.vertices) - 2 for f in mesh.polygons) <= budget[1]
    if collection == "ASSET":
        assert mesh.uv_layers.active and all(
            n.image and n.image.packed_file
            for mat in mesh.materials
            for n in mat.node_tree.nodes
            if n.type == "TEX_IMAGE"
        )
    else:
        assert len(mesh.color_attributes["Dye"].data) == len(mesh.loops)
    return model


def check_rig(model, level):
    rig = model.parent
    assert rig.type == "ARMATURE" and model.modifiers["Deform"].object == rig
    assert len(rig.data.bones) == 20 and all(
        abs(1 - sum(g.weight for g in v.groups)) < 0.00001 for v in model.data.vertices
    )
    anim = rig.animation_data
    takes = [anim.action] + [strip.action for track in anim.nla_tracks for strip in track.strips]
    assert len(takes) == 3 and {act.name for act in takes} == set(TAKES)
    n = len(model.data.vertices)
    positions = np.empty((n, 3), np.float32)
    groups = {
        name: np.array(
            [any(g.group == model.vertex_groups[name].index for g in v.groups) for v in model.data.vertices]
        )
        for name in ("Meter", "Boot.R", "Boot.L")
    }
    bones = rig.pose.bones
    rest_inverse = {b.name: b.matrix_local.inverted() for b in rig.data.bones}

    def target(name, p):
        return bones[name].matrix @ rest_inverse[name] @ p

    for clip in takes:
        anim.action = clip
        end = TAKES[clip.name]
        assert tuple(clip.frame_range) == (0, end)
        rounds = clip.name == "Grid_Rounds"
        ankles, floors, bends, shoulders, hips, pouches = [], [], [], [], [], []
        for frame in range(end + 1):
            bpy.context.scene.frame_set(frame)
            posed = model.evaluated_get(bpy.context.evaluated_depsgraph_get())
            posed.data.vertices.foreach_get("co", positions.ravel())
            if not frame:
                initial = positions.copy()
            assert np.isfinite(positions).all()
            feet = [positions[groups["Boot." + side], 2].min() for side in "RL"]
            assert -0.002 < np.min(positions[:, 2]) and min(feet) < 0.003, (frame, level, feet)
            floors.append(feet)

            def joint(name):
                return bones[name].head.copy()

            ankles.append([joint("Boot." + side) for side in "RL"])
            shoulders.append(joint("UpperArm.R").y - joint("UpperArm.L").y)
            hips.append(joint("Thigh.R").y - joint("Thigh.L").y)
            pouches.append(bones["FuseKit"].rotation_quaternion.angle)
            for side in "RL":
                knee = joint("Shin." + side)
                bends.append(degrees((knee - joint("Thigh." + side)).angle(joint("Boot." + side) - knee)))
            actual = target("Meter", METER)
            if not rounds or frame <= 66 or frame >= 152:
                assert (actual - target("Hips", HOLSTER)).length < 1e-4
            if rounds and 62 <= frame <= 154:
                assert (actual - target("Hand.R", METER)).length < 1e-4
            if not rounds:
                assert (actual - target("Hand.R", METER)).length > 0.13
                assert bones["Fingers.R"].rotation_quaternion.angle > 0.8
            if rounds and 98 <= frame <= 130:
                assert (target("Meter", PROBE) - TEST_LOOP).length < 1e-4
            if rounds:
                # The test wire occupies a cylinder through the fork. No meter
                # vertex may enter the wire on the approach or withdrawal.
                delta = positions[groups["Meter"]] - TEST_LOOP
                inside = (np.abs(delta[:, 1]) < 0.10) & (np.linalg.norm(delta[:, (0, 2)], axis=1) < 0.014)
                assert not inside.any(), (frame, "wire contact")
        if not rounds:
            assert np.max(np.abs(initial - positions)) < 1e-4, (level, clip.name, "loop seam")
        feet = np.array(ankles)
        if clip.name == "Line_Walk":
            feet[:, :, 1] -= np.arange(end + 1)[:, None] * (STEP / 13)
        if clip.name != "Off_Duty":
            assert 3 < min(bends) < 28 and 40 < max(bends) < 105, (min(bends), max(bends))
            assert max(pouches) - min(pouches) > 0.09
            assert shoulders[0] > 0 > hips[0] and shoulders[13] < 0 < hips[13]
            assert floors[8][1] > 0.04 and floors[21][0] > 0.04
            for idx, start, stop in [(0, 3, 12), (1, 16, 25)]:
                assert np.max(np.abs(feet[start:stop, idx] - feet[start, idx])) < 1e-4
        if rounds:
            assert np.max(np.abs(feet[70:154] - feet[70])) < 1e-4, "inspection foot slip"
            assert feet[0, 0, 1] - feet[-1, 0, 1] > 4
        print(LEVELS[level], clip.name, "validated", end + 1, "frames")
    anim.action = takes[0]
    return rig.data


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--post", required=True, type=Path)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1 :])
    assert bpy.context.scene.render.fps == FPS
    budgets = [(13, 30000), (3, 6500), (2, 3000)]
    rigs = [check_rig(inventory(name, budget), index) for index, (name, budget) in enumerate(zip(LEVELS, budgets))]
    assert len(set(rigs)) == 3
    bpy.ops.wm.open_mainfile(filepath=str(args.post.resolve()), load_ui=False, use_scripts=False)
    for name, budget in zip(LEVELS, [(12, 16000), (3, 4000), (2, 1800)]):
        post = inventory(name, budget)
        assert not post.modifiers and not post.animation_data and not post.parent
        points = np.array([v.co for v in post.data.vertices])
        assert abs(points[:, 2].min()) < 1e-5 and 2 < points[:, 2].max() < 2.12
        # Both ends of the straight insulated segment. Its centre must agree
        # with the authored contact in the walking take.
        local = TEST_LOOP - V((-1.22, -0.055, 0))
        for sign in (-1, 1):
            p = points - (local + V((0, sign * 0.104, 0)))
            assert (
                np.count_nonzero(
                    (np.abs(p[:, 1]) < 0.004) & (np.abs(np.linalg.norm(p[:, (0, 2)], axis=1) - 0.014) < 0.001)
                )
                >= 5
            )
        print(name, "post contact, scale and materials checked")


if __name__ == "__main__":
    main()
