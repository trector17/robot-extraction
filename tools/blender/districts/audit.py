"""Reopen the packed sources in Blender and test the evaluated meshes over a cycle."""

import argparse
import json
import sys
from pathlib import Path

import bpy
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build import load

LEVELS = ("ASSET", "LOD1", "LOD2")


def check(test, reason):
    if not test:
        raise ValueError(reason)


def read_coords(obj, graph):
    mesh = obj.evaluated_get(graph).data
    vertices = np.empty(3 * len(mesh.vertices), dtype=np.float32)
    mesh.vertices.foreach_get("co", vertices)
    return vertices.reshape((-1, 3))


def inspect_asset(source, model, limit, stride):
    bpy.ops.wm.open_mainfile(filepath=str(source.resolve(strict=True)), load_ui=False, use_scripts=False)
    _, clip, seconds = model
    scene = bpy.context.scene
    check(scene.render.fps == 24 and scene.frame_start == 0 and scene.frame_end == 24 * seconds, "Timing")
    check(any(i.packed_file for i in bpy.data.images), "Embedded sheets are missing")
    for im in bpy.data.images:
        if im.type == "IMAGE":
            check(im.packed_file and im.size[0] > 0, "Source has an external texture")
    checks = {}
    meshes = []
    rigs = []
    faces = []
    for name in LEVELS:
        layer = bpy.data.collections[name]
        layer.hide_viewport = False
        check(layer.hide_render == (name != "ASSET"), "Extra tiers would show up in a render")
        objs = list(layer.all_objects)
        shapes = [obj for obj in objs if obj.type == "MESH"]
        skeletons = [obj for obj in objs if obj.type == "ARMATURE"]
        check(len(shapes) == 1 and len(skeletons) == int(bool(clip)), "Single mesh and optional rig expected")
        obj = shapes[0]
        check(obj.matrix_world.is_identity, "Mounting transform is not applied")
        mesh = obj.data
        check(
            len(mesh.materials) == 2 and {f.material_index for f in mesh.polygons} == {0, 1}, "Surface layout"
        )
        uv = mesh.uv_layers.active
        check(uv and len(uv.data) == len(mesh.loops), "Missing UV set")
        texcoords = np.empty(2 * len(uv.data), dtype=np.float32)
        uv.data.foreach_get("uv", texcoords)
        check(texcoords.min() >= 0 and texcoords.max() <= 1, "Paint outside the sheet")
        mesh.calc_loop_triangles()
        tris = len(mesh.loop_triangles)
        check(tris > 0 and (not faces or tris < faces[-1]), "Detail tiers must reduce the triangle count")
        faces.append(tris)
        meshes.append(obj)
        if clip:
            rig = skeletons[0]
            check(rig.animation_data.action.name == clip and obj.parent == rig, "Wrong clip or mesh parent")
            deform = {g.index for g in obj.vertex_groups if g.name in rig.data.bones}
            check(
                all(sum(w.weight for w in v.groups if w.group in deform) == 1.0 for v in mesh.vertices),
                "Incomplete rigid skin",
            )
            rigs.append(rig)
        checks[name] = {"triangles": tris, "materials": len(mesh.materials)}
    if clip:
        check(all(rig.data.bones.keys() == rigs[0].data.bones.keys() for rig in rigs), "Unequal skeletons")
    low = np.array(limit[0]) - 0.0001
    high = np.array(limit[1]) + 0.0001
    moving = [False] * len(meshes)
    reference = []
    cycle = range(0, seconds * 24, stride)
    frames = [*cycle, seconds * 24]
    for frame in frames:
        scene.frame_set(frame)
        graph = bpy.context.evaluated_depsgraph_get()
        if clip:
            transforms = [np.array([bone.matrix for bone in rig.pose.bones]) for rig in rigs]
            check(all(np.allclose(t, transforms[0], atol=0.0001) for t in transforms), "Tier poses disagree")
        for i, obj in enumerate(meshes):
            points = read_coords(obj, graph)
            check(np.isfinite(points).all(), "Non-finite position")
            if not np.all(points.min(axis=0) >= low) or not np.all(points.max(axis=0) <= high):
                raise ValueError(
                    f"{obj.name} escapes its mount at frame {frame}: "
                    f"{points.min(axis=0)} ... {points.max(axis=0)}"
                )
            if not frame:
                reference.append(points)
            changed = np.max(np.abs(points - reference[i]))
            moving[i] |= bool(changed > 0.001)
            if frame == seconds * 24:
                check(changed < 0.0002, f"{obj.name} loop did not close")
    if clip:
        check(all(moving), "Mechanism failed to move at every tier")
    return {"clip": clip, "duration_s": seconds, "sampled_frames": len(frames), "meshes": checks}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--catalog", type=Path, required=True)
    parser.add_argument("--sources", type=Path, required=True)
    parser.add_argument("--stride", type=int, default=1, choices=range(1, 13))
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1 :])
    spec = load(args.catalog)
    for stem, model in spec.models.items():
        path = args.sources / (stem + ".blend")
        result = inspect_asset(path, model, spec.bounds[stem], args.stride)
        print("DISTRICT_SOURCE_OK", stem, json.dumps(result), flush=True)


if __name__ == "__main__":
    main()
