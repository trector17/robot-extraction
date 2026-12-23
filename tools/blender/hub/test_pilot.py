"""Validate the actual skinned pilot meshes, planted stride and facial expression."""

from math import degrees
from pathlib import Path
import sys

import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, str(Path(__file__).parent))
from pilot_face import SKIN, pos
from test_grid import inventory

CLIPS = {"Preflight": 192, "At_Rest": 144, "Pilot_Walk": 24}


def check_skin_uv(mesh):
    # Require a valid texture footprint for every neck, face and finger triangle
    # so the renderer can apply anisotropic filtering.
    mesh.calc_loop_triangles()
    coords = np.empty((len(mesh.loops), 2), np.float32)
    mesh.uv_layers.active.data.foreach_get("uv", coords.ravel())
    indices = np.array([t.loops[:] for t in mesh.loop_triangles if t.material_index == SKIN])
    assert len(indices) > 0
    triangles = coords[indices]
    ab = triangles[:, 1] - triangles[:, 0]
    ac = triangles[:, 2] - triangles[:, 0]
    assert np.min(np.abs(ab[:, 0] * ac[:, 1] - ab[:, 1] * ac[:, 0])) > 1e-12, "degenerate skin UV"


def shoulder_checks(model, indices):
    # Locate the joined sleeve and the separate rigid pad by their skin
    # weights. This also works on the two levels that share one material.
    mesh = model.data
    neighbors = [[] for _ in mesh.vertices]
    for edge in mesh.edges:
        a, b = edge.vertices
        neighbors[a].append(b)
        neighbors[b].append(a)

    def island(seed):
        seen = {seed}
        pending = [seed]
        while pending:
            for i in neighbors[pending.pop()]:
                if i not in seen:
                    seen.add(i)
                    pending.append(i)
        return seen

    for side in "RL":
        name = "UpperArm." + side
        arm = model.parent.pose.bones[name]
        pivot = arm.bone.head_local
        axis = arm.bone.tail_local - pivot
        along = {i: (mesh.vertices[i].co - pivot).dot(axis) / axis.length_squared for i in indices(name)}
        seam = set(along).intersection(indices("Chest"))
        cloth = [i for i in island(min(seam)) if along.get(i, 1) < 0.08]
        cover = island(min(along.keys() - seam, key=along.get))
        assert not cover.intersection(cloth) and len(cloth) >= 12
        faces = [f.vertices[:] for f in mesh.polygons if f.vertices[0] in cover]
        pad = BVHTree.FromPolygons([v.co for v in mesh.vertices], faces)
        yield arm, cloth, pad


def clearance(arm, cloth, pad, points):
    # Express each animated sleeve crown in the pad's rest coordinates.
    to_rest = arm.bone.matrix_local @ arm.matrix.inverted()
    pivot = arm.bone.head_local
    nearest = float("inf")
    for i in cloth:
        ray = to_rest @ Vector(points[i]) - pivot
        _, _, _, distance = pad.ray_cast(pivot, ray.normalized())
        assert distance is not None
        nearest = min(nearest, distance - ray.length)
    return nearest


def check_level(model, label):
    if label == "ASSET":
        check_skin_uv(model.data)
    rig = model.parent
    assert rig.type == "ARMATURE" and model.modifiers["Deform"].object == rig
    assert len(rig.data.bones) == 26
    assert all(
        1 <= len(v.groups) <= 4 and abs(1 - sum(g.weight for g in v.groups)) < 1e-5 for v in model.data.vertices
    )
    assert not {"Meter", "Radio"}.intersection({b.name for b in rig.data.bones})
    data = rig.animation_data
    takes = [data.action] + [strip.action for track in data.nla_tracks for strip in track.strips]
    assert data.action.name == "Preflight" and len(takes) == 3 and {a.name for a in takes} == set(CLIPS)
    assert all(track.mute for track in data.nla_tracks)
    bones = rig.pose.bones
    points = np.empty((len(model.data.vertices), 3), np.float32)

    def indices(name):
        idx = model.vertex_groups[name].index
        return [p.index for p in model.data.vertices if any(g.group == idx and g.weight > 0.15 for g in p.groups)]

    feet = [indices("Boot." + s) for s in "RL"]
    # Pick the lash margins from the rest mesh. Measure actual separation in
    # deformed space through the full blink, independent of gaze and head roll.
    margins = []
    for side, sign in (("R", -1), ("L", 1)):

        def nearest_lid(name, z):
            target = pos(sign * 34.64, 88, z)
            return min(indices(name + "." + side), key=lambda i: (model.data.vertices[i].co - target).length)

        margins.append([nearest_lid("UpperLid", 5.75), nearest_lid("LowerLid", -5.81)])

    checks = list(shoulder_checks(model, indices))
    for clip in takes:
        gap = float("inf")
        data.action = clip
        end = CLIPS[clip.name]
        assert tuple(clip.frame_range) == (0, end)
        floors, ankles, shoulders, hands, hips, bends, blink, gaze, spine, heights = ([] for _ in range(10))
        for t in range(end + 1):
            bpy.context.scene.frame_set(t)
            posed = model.evaluated_get(bpy.context.evaluated_depsgraph_get())
            posed.data.vertices.foreach_get("co", points.ravel())
            assert np.isfinite(points).all()
            for arm, cloth, pad in checks:
                gap = min(gap, clearance(arm, cloth, pad, points))
            if not t:
                first = points.copy()
            floors.append([points[ids, 2].min() for ids in feet])
            ankles.append([bones["Boot." + s].head.copy() for s in "RL"])
            blink.append([np.linalg.norm(points[a] - points[b]) for a, b in margins])
            gaze.append(bones["Gaze.R"].rotation_quaternion.angle)
            spine.append(bones["Chest"].rotation_quaternion.angle)
            heights.append(bones["Hips"].head.z)
            for name, record in (("Thigh", hips), ("UpperArm", shoulders), ("Hand", hands)):
                record.append(bones[name + ".R"].head.y - bones[name + ".L"].head.y)
            for side in ("R", "L"):
                knee = bones["Shin." + side].head
                bends.append(
                    degrees((knee - bones["Thigh." + side].head).angle(bones["Boot." + side].head - knee))
                )
        assert np.max(np.abs(first - points)) < 1e-4, (label, clip.name, "seam")
        assert 1.72 < points[:, 2].max() < 1.87
        floors = np.array(floors)
        ankles = np.array(ankles)
        assert np.min(floors) > -0.003 and np.max(np.min(floors, axis=1)) < 0.004
        if clip.name == "Pilot_Walk":
            assert 3 < min(bends) < 27 and 40 < max(bends) < 96
            assert 0.025 < np.ptp(heights) < 0.046
            assert floors[8, 1] > 0.035 and floors[20, 0] > 0.035
            for i, t in enumerate((0, 12)):
                assert (-1) ** i * shoulders[t] > 0 and (-1) ** i * hips[t] < 0
                assert (-1) ** i * hands[t] > 0.25
                # Apply viewer travel. The entire flat foot stays planted
                # through mid-stance, between heel strike and toe roll.
                stance = ankles[t + 3 : t + 12, i].copy()
                stance[:, 1] -= np.arange(len(stance)) * 1.16 / 24
                assert np.max(np.abs(stance - stance[0])) < 1e-4
        else:
            assert np.max(np.abs(ankles - ankles[0])) < 1e-4
            assert np.ptp(spine) > 0.006
            for frame in ((21, 92, 149) if clip.name == "Preflight" else (41, 116)):
                assert max(blink[frame]) < 0.002 and min(blink[frame + 5]) > 0.010, (frame, blink[frame])
            if clip.name == "Preflight":
                assert max(gaze) > 0.11
        assert gap > 0.001, (label, clip.name, "sleeve broke through shoulder pad", gap)
        print(label, clip.name, "passed", end + 1, "poses, shoulder clearance mm", round(1000 * gap, 2))
    data.action = takes[0]
    return rig.data


def main():
    assert bpy.context.scene.render.fps == 24
    levels = {"ASSET": (22, 49000), "LOD1": (3, 13500), "LOD2": (2, 5600)}
    rigs = {check_level(inventory(name, budget), name) for name, budget in levels.items()}
    assert len(rigs) == 3


if __name__ == "__main__":
    main()
