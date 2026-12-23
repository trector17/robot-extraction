"""Exercise both RF-17/P-044 rigs at actual keyed poses in Blender."""
from pathlib import Path
import sys

import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, str(Path(__file__).resolve().parent))
from lift_rig import AXLE, DURATION, FPS, LEVELS, PITCH, RADIUS, TAKEUP, TRAVEL, joint, motion, path


ROOT = Path(sys.argv[sys.argv.index("--") + 1]).resolve()
FRAMES = [0, 16, 26, 36, 52, 84, 125, 160, 194, 218, 245, 312, 350, 362, 372, 382, 400]
Z = Vector((0, 0, 1))


def snapshot(obj):
    mesh = obj.evaluated_get(bpy.context.evaluated_depsgraph_get()).data
    pts = [v.co.copy() for v in mesh.vertices]
    faces = [tuple(t.vertices) for t in mesh.loop_triangles]
    return pts, faces


def exercise(pallet):
    stem = "salvage_pallet" if pallet else "yard_lift"
    bpy.ops.wm.open_mainfile(filepath=str(ROOT / (stem + "_rig.blend")), load_ui=False)
    scene = bpy.context.scene
    assert (scene.frame_start, scene.frame_end, scene.render.fps) == (0, DURATION * FPS, FPS)
    assert len(bpy.data.actions) == 1 and bpy.data.actions[0].name == "Pallet_Lift"
    assert bpy.data.images and all(i.packed_file for i in bpy.data.images)
    levels, budget = {}, float("inf")
    for key in LEVELS:
        level = bpy.data.collections[key]
        level.hide_viewport = False
        rig = next(o for o in level.objects if o.type == "ARMATURE")
        mesh = next(o for o in level.objects if o.type == "MESH")
        assert len(level.objects) == 2 and mesh.parent == rig
        assert all(len(v.groups) == 1 and v.groups[0].weight == 1 for v in mesh.data.vertices)
        assert mesh.data.uv_layers and all(s.material for s in mesh.material_slots)
        assert 0 < len(mesh.data.loop_triangles) < budget
        budget = len(mesh.data.loop_triangles)
        print(stem, key, budget, "triangles", len(rig.data.bones), "bones")
        for frame in FRAMES:
            scene.frame_set(frame)
            carriage, load = motion(frame / FPS)

            def delta(name):
                bone = rig.pose.bones[name]
                return bone.matrix @ bone.bone.matrix_local.inverted()

            assert delta("Truck").translation.length < 1e-5
            if pallet:
                assert (delta("Load").translation - Z*load).length < 1e-5
            else:
                assert (delta("Carriage").translation - Z*carriage).length < 1e-5
                assert (delta("Rams").translation - Z*carriage*.5).length < 1e-5
                expected = Matrix.Rotation(-carriage*.5/RADIUS, 3, "X") @ Z
                assert (delta("Sheaves").to_3x3() @ Z - expected).length < 1e-5
                assert (delta("Sheaves") @ AXLE - AXLE - Z*carriage*.5).length < 1e-5
                prev = None
                for i in range(-36, 37):
                    point = delta(joint(i)) @ path(i, 0)[0]
                    assert (point - path(i, carriage*.5)[0]).length < 1e-5
                    if prev is not None:
                        # The chord is slightly shorter than pitch over the crown.
                        assert PITCH - .00036 < (point-prev).length < PITCH + .00001
                    prev = point
            if frame in (0, 160):
                levels[key, frame] = snapshot(mesh)
        level.hide_viewport = key != "ASSET"
    return levels


def tree(snap, delta):
    pts, faces = snap
    return BVHTree.FromPolygons([p + delta for p in pts], faces, all_triangles=True)


assert motion(0) == motion(10) == (0, 0)
assert motion(4) == motion(5.45) == (TRAVEL + TAKEUP, TRAVEL)
assert motion(.9) == motion(9.05) == (TAKEUP, 0)
lift, pallet = exercise(False), exercise(True)
for key in LEVELS:
    for frame in (0, 160):
        forks = tree(lift[key, frame], Vector((0, 0, 0)))
        pos = Vector((0, -1.8, 0))
        assert not forks.overlap(tree(pallet[key, frame], pos)), (key, frame, "steel intersected")
        if frame:
            # Lower by half a millimetre. All four liner patches must touch.
            pts, triangles = pallet[key, frame]
            hits = forks.overlap(tree((pts, triangles), pos-Z*.0005))
            pads = set()
            for _, tri in hits:
                point = pts[triangles[tri][0]]
                pads.add((point.x > 0, point.y > 0))
            assert len(pads) == 4, (key, pads)
        else:
            assert not forks.overlap(tree(pallet[key, frame], pos-Z*.024))
    print(key, "rest clearance, loaded fit and four contact patches verified")
