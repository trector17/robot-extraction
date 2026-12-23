"""Exercise the actual deformation of the two packed link station assets."""

import argparse
from pathlib import Path
import sys

import bpy
import numpy as np
from mathutils.bvhtree import BVHTree

sys.path.insert(0, str(Path(__file__).parent))
import pod_cycle as cycle
from grid_mesh import V, Z, turn
from pod_seat import PANEL, lamp
from test_pilot import check_skin_uv, shoulder_checks, clearance

PILOT = ((22, 49000), (3, 13500), (2, 5600))
CHAIR = ((15, 35000), (5, 11000), (2, 4900))
ALL = range(cycle.LAST + 1)


class Skin:
    def __init__(self, layer, budget, count):
        self.model = next(obj for obj in layer.objects if obj.type == "MESH")
        rig = self.model.parent
        assert len(layer.objects) == 2 and rig.type == "ARMATURE"
        assert self.model.modifiers["Deform"].object == rig
        self.bones = rig.pose.bones
        assert len(self.bones) == count
        animation = rig.animation_data
        assert animation.action.name.split(".")[0] == cycle.ACTION and not animation.nla_tracks
        assert tuple(animation.action.frame_range) == (0, cycle.LAST)
        mesh = self.model.data
        assert len(mesh.materials) == budget[0]
        assert not mesh.validate() and not mesh.shape_keys
        assert sum(len(f.vertices) - 2 for f in mesh.polygons) <= budget[1]
        for mat in mesh.materials:
            for node in mat.node_tree.nodes:
                if node.type == "TEX_IMAGE":
                    assert node.image.packed_file and mesh.uv_layers.active
        self.groups = {}
        for vertex in mesh.vertices:
            assert 1 <= len(vertex.groups) <= 4
            assert abs(1 - sum(g.weight for g in vertex.groups)) < 0.00001
            for w in vertex.groups:
                if w.weight > 0.15:
                    name = self.model.vertex_groups[w.group].name
                    self.groups.setdefault(name, []).append(vertex.index)
        self.points = np.empty((len(mesh.vertices), 3), np.float32)

    def evaluate(self, deps):
        posed = self.model.evaluated_get(deps)
        posed.data.vertices.foreach_get("co", self.points.ravel())
        assert np.isfinite(self.points).all()
        return self.points

    def at(self, name):
        return self.points[self.groups[name]]

    def check(self, name, expected):
        actual = self.bones[name].head
        assert (actual - expected).length < 0.0001, (name, actual, expected)


def fit(pilot, chair, lod):
    if lod == 0:
        check_skin_uv(pilot.model.data)
    scene = bpy.context.scene
    # Contacts with the flexible pads and the plunger are intentional.
    # Never allow hard parts of the moving hood to strike the pilot.
    moving = set(i for k in ("Hood", "Boom", "Sweep", "Barrel", "Rod") for i in chair.groups[k])
    moving_faces = {f.index for f in chair.model.data.polygons if any(i in moving for i in f.vertices)}
    heights = []
    clearances = []
    shoulders = list(shoulder_checks(pilot.model, pilot.groups.__getitem__))
    eyelid = pilot.bones["UpperLid.R"]
    for f in ALL:
        scene.frame_set(f)
        deps = bpy.context.evaluated_depsgraph_get()
        body = pilot.evaluate(deps)
        for arm, cloth, pad in shoulders:
            assert clearance(arm, cloth, pad, body) > 0.001, (lod, f, arm.name, "sleeve hits pad")
        housing = chair.evaluate(deps)
        if f == 0:
            rest = (body.copy(), housing.copy())
            soles = pilot.at("Boot.L").copy()
            open_eye = eyelid.rotation_quaternion.copy()
            assert abs(housing[:, 2].min()) < 1e-5
            assert housing[:, 2].max() > 2.5
            assert 1.68 < body[:, 2].max() < 1.74
            assert np.max(np.abs(body[:, 0])) < 0.485
        if f == cycle.LAST:
            assert np.allclose(body, rest[0], atol=1e-5) and np.allclose(housing, rest[1], atol=1e-5)
        pilot.check("Hips", cycle.HIP)
        for s, side in [(-1, ".R"), (1, ".L")]:
            pilot.check("Hand" + side, cycle.wrist(s))
            pilot.check("Boot" + side, cycle.ankle(s))
            boot = pilot.at("Boot" + side)
            surface = np.asarray(cycle.footrest(s) @ Z)
            height = np.min((boot - np.asarray(cycle.ankle(s))) @ surface)
            assert abs(height + 0.1259) < 0.0001
        assert np.allclose(pilot.at("Boot.L"), soles, atol=1e-5)
        # Independent rig locations in world space guarantee that a glTF
        # viewer can seek either clip without running constraints.
        chair.check("Boom", cycle.HINGE)
        chair.check("Hood", cycle.gimbal(f))
        chair.check("Sweep", cycle.lens_center(f))
        sweep = chair.bones["Sweep"].matrix.to_3x3()
        expected = cycle.hood(f) @ turn(z=cycle.scan(f))
        assert np.allclose(np.asarray(sweep), np.asarray(expected), atol=1e-5)
        chair.check("Barrel", cycle.JACK)
        chair.check("Rod", cycle.pin(f))
        piston = chair.bones["Rod"].head - chair.bones["Barrel"].head
        assert 0.34 < piston.length < 0.51
        for joint in ("Barrel", "Rod"):
            actual = chair.bones[joint].matrix.to_3x3() @ (cycle.PIN - cycle.JACK)
            assert actual.angle(piston) < 0.001
        for index in range(5):
            offset = PANEL @ V((0, -0.013 * cycle.level(f, index), 0))
            chair.check(f"Level{index}", lamp(index) + offset)
        key = cycle.KEY - Z * cycle.KEY_TRAVEL * cycle.pressure(f)
        chair.check("Input", key)
        height = chair.at("Input")[:, 2].max()
        assert abs(height - key.z) < 1e-5
        # Measure at the plunger itself. The shared distant glove cap
        # includes geometry that stays curled away from its contact point.
        index = pilot.at("Index.L")
        above = index[np.linalg.norm(index[:, :2] - np.asarray(key)[:2], axis=1) < 0.0175]
        assert len(above), (lod, f, "missed plunger")
        heights.append(above[:, 2].min() - height)
        if f in range(95, 161):
            assert open_eye.rotation_difference(eyelid.rotation_quaternion).angle > 0.16
        # Track the crown against the curved inner lining on every frame,
        # then check complete triangle meshes throughout the move.
        head = pilot.at("Head")
        local = (head - np.asarray(cycle.gimbal(f))) @ np.asarray(cycle.hood(f)) + np.asarray(cycle.GIMBAL)
        clearances.append(1.731 - local[:, 2].max())
        if f in (0, 36, 60, 68, 74, 79, 83, 87, 92, 96, 105, 120, 145, 161, 170, 175, 182, 188, 196, 208):
            a, b = [BVHTree.FromObject(skin.model, deps) for skin in (pilot, chair)]
            assert not any(i in moving_faces for _, i in a.overlap(b)), (lod, f, "hood collision")
    assert min(clearances) > 0.005, (lod, min(clearances))
    contact = [heights[f] for f in ALL if not 12 < f < 34 and not 135 < f < 153]
    assert max(heights) > 0.01, (lod, max(heights), "finger did not lift")
    assert max(map(abs, contact)) < 0.0005, (lod, min(contact), max(contact))
    print(
        cycle.LEVELS[lod],
        "Pod_Link pose checks passed, minimum head clearance",
        round(min(clearances) * 1000, 2),
        "mm",
    )


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--chair", type=Path, required=True)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1 :])
    scene = bpy.context.scene
    assert scene.render.fps == cycle.FPS and scene.frame_end == cycle.LAST and scene.frame_start == 0
    pilots = [bpy.data.collections[name] for name in cycle.LEVELS]
    with bpy.data.libraries.load(str(args.chair.resolve()), link=False) as (_, loaded):
        loaded.collections = list(cycle.LEVELS)
    for lod, (p, c) in enumerate(zip(pilots, loaded.collections)):
        scene.collection.children.link(c)
        p.hide_viewport = c.hide_viewport = False
        bpy.context.view_layer.update()
        fit(Skin(p, PILOT[lod], 27), Skin(c, CHAIR[lod], 12), lod)
        p.hide_viewport = c.hide_viewport = True


if __name__ == "__main__":
    main()
