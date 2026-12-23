"""Run inside Blender against a built technician. Optionally compare to an earlier hero."""

import argparse
import sys

import bpy
import numpy as np

CLIPS = {"Radio_Check", "Shift_Idle"}


def contents(name):
    collection = bpy.data.collections[name]
    collection.hide_viewport = False
    objects = {o.type: o for o in collection.objects}
    assert len(collection.objects) == 2 and set(objects) == {"MESH", "ARMATURE"}, name
    return objects["MESH"], objects["ARMATURE"]


def actions(rig):
    animation = rig.animation_data
    clips = [animation.action] + [strip.action for track in animation.nla_tracks for strip in track.strips]
    assert animation.action.name == "Radio_Check"
    assert len(clips) == 2 and {a.name for a in clips} == CLIPS
    return clips


def rest_pose(rig):
    return [
        (b.name, b.parent.name if b.parent else "", tuple(map(tuple, b.matrix_local))) for b in rig.data.bones
    ]


def hero_snapshot():
    """Plain values remain valid after opening the optional reference file."""
    model, rig = contents("ASSET")
    mesh = model.data
    return {
        "mesh": [(v.co[:], [(g.group, g.weight) for g in v.groups]) for v in mesh.vertices],
        "faces": [(tuple(f.vertices), f.material_index, f.use_smooth) for f in mesh.polygons],
        "uv": [v.uv[:] for v in mesh.uv_layers.active.data],
        "textures": {i.name: bytes(i.packed_file.data) for i in bpy.data.images if i.packed_file},
        "bones": rest_pose(rig),
        "clips": {
            a.name: [
                (
                    f.data_path,
                    f.array_index,
                    [
                        (k.co[:], k.handle_left[:], k.handle_right[:], k.interpolation)
                        for k in f.keyframe_points
                    ],
                )
                for f in a.fcurves
            ]
            for a in actions(rig)
        },
    }


def evaluate(model, frame):
    bpy.context.scene.frame_set(frame)
    posed = model.evaluated_get(bpy.context.evaluated_depsgraph_get())
    positions = np.empty((len(model.data.vertices), 3), np.float32)
    posed.data.vertices.foreach_get("co", positions.ravel())
    assert np.all(np.isfinite(positions)) and abs(positions[:, 2].min()) < 0.001, model.name
    return positions


def run():
    models = [contents(c) for c in ("ASSET", "LOD1", "LOD2")]
    assert len({r.data for _, r in models}) == 3
    original = hero_snapshot()
    assert len(original["textures"]) == 4 and len(original["bones"]) == 16
    reference_bounds = {}
    for level, (model, rig) in enumerate(models):
        mesh = model.data
        assert model.parent == rig and model.modifiers["Deform"].object == rig
        assert rest_pose(rig) == original["bones"]
        assert not mesh.validate()
        assert all(abs(sum(g.weight for g in v.groups) - 1) < 1e-6 for v in mesh.vertices)
        triangles = sum(len(p.vertices) - 2 for p in mesh.polygons)
        assert 0 < triangles <= (30000, 6500, 3000)[level]
        assert len(mesh.materials) == (13, 3, 2)[level]
        if level:
            assert len(mesh.color_attributes["Dye"].data) == len(mesh.loops)
        for action in actions(rig):
            rig.animation_data.action = action
            start = evaluate(model, 1)
            assert np.max(np.abs(start - evaluate(model, 55))) > 0.025
            assert np.allclose(start, evaluate(model, 145), atol=1e-5)
            for frame in (1, 45, 55, 99):
                xyz = evaluate(model, frame)
                bounds = np.stack([xyz.min(0), xyz.max(0)])
                hero = reference_bounds.setdefault((action.name, frame), bounds)
                assert np.max(np.abs(bounds - hero)) < 0.027, (model.name, action.name, frame)
        rig.animation_data.action = bpy.data.actions["Radio_Check"]
        print(model.name, triangles, "triangles", len(mesh.materials), "surfaces. Both clips passed.")
    return original


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--reference")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else [])
    current = run()
    if args.reference:
        bpy.ops.wm.open_mainfile(filepath=args.reference, load_ui=False)
        previous = hero_snapshot()
        for section in current:
            assert previous[section] == current[section], f"Hero changed in {section}"
        print("Original hero geometry, skin, UVs, textures, rest pose and clips match.")
