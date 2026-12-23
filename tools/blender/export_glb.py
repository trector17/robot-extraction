"""Called inside Blender by review.py. Keep the open .blend unmodified on disk."""

import argparse
import json
import math
import re
import sys
from pathlib import Path

import bpy


def collections():
    root = bpy.data.collections.get("ASSET")
    if not root:
        raise ValueError("Put the complete model and any rig in a collection named ASSET")
    found = sorted(
        (int(c.name[3:]), c) for c in bpy.data.collections if re.fullmatch(r"LOD[1-9][0-9]*", c.name)
    )
    if [n for n, c in found] != list(range(1, len(found) + 1)):
        raise ValueError("Optional LOD collections must start at LOD1 and be consecutive")
    levels = [root] + [c for _, c in found]
    # Check before joining any objects. Joining can unlink a shared object
    # from a different level and make an accidental overlap invisible.
    seen = set()
    for level in levels:
        if seen.intersection(level.all_objects):
            raise ValueError(f"{level.name}: keep LODs in separate sibling collections")
        seen.update(level.all_objects)
    return levels


def expose(layer):
    layer.exclude = False
    layer.hide_viewport = False
    layer.collection.hide_viewport = False
    layer.collection.hide_select = False
    for child in layer.children:
        expose(child)


def select_asset(collection):
    bpy.ops.object.select_all(action="DESELECT")
    objects = list(collection.all_objects)
    meshes = []
    for obj in objects:
        if obj.type not in {"MESH", "ARMATURE", "EMPTY"} or obj.instance_type != "NONE":
            raise ValueError(
                f"{obj.name}: convert geometry to meshes and keep studio objects outside {collection.name}"
            )
        if obj.parent and obj.parent not in objects:
            raise ValueError(f"{obj.name}: parent must be in {collection.name}")
        if obj.type == "MESH":
            if obj.data.shape_keys:
                raise ValueError(
                    f"{obj.name}: shape keys need a dedicated export, blanket modifier application would lose them"
                )
            if (
                not obj.data.polygons
                or not obj.material_slots
                or any(not s.material for s in obj.material_slots)
            ):
                raise ValueError(f"{obj.name}: supply faces and a material for each slot")
            for mod in obj.modifiers:
                if mod.type == "ARMATURE" and mod.object not in objects:
                    raise ValueError(f"{obj.name}: missing armature in {collection.name}")
            for slot in obj.material_slots:
                mat = slot.material
                if mat.use_nodes:
                    for node in mat.node_tree.nodes:
                        if node.type != "TEX_IMAGE" or not node.image or node.image.has_data:
                            continue
                        if (
                            not node.image.packed_file
                            and not Path(bpy.path.abspath(node.image.filepath)).is_file()
                        ):
                            raise ValueError(f"{obj.name}: missing texture {node.image.name}")
            meshes.append(obj)
        obj.hide_select = False
        obj.hide_viewport = False
        obj.hide_set(False)
        obj.select_set(True)
    if not meshes or set(bpy.context.selected_objects) != set(objects):
        raise ValueError(f"{collection.name}: expected one or more visible meshes in the current scene")
    bpy.context.view_layer.objects.active = meshes[0]
    bpy.context.view_layer.update()
    graph = bpy.context.evaluated_depsgraph_get()
    points = [
        e.matrix_world @ v.co for m in meshes for e in [m.evaluated_get(graph)] for v in e.data.vertices
    ]
    lo = [min(p[a] for p in points) for a in range(3)]
    hi = [max(p[a] for p in points) for a in range(3)]
    if not all(map(math.isfinite, lo + hi)) or max(b - a for a, b in zip(lo, hi)) <= 0:
        raise ValueError(f"{collection.name}: invalid bounds")
    return {
        "source_meshes": len(meshes),
        "blender_min": lo,
        "blender_max": hi,
        "armatures": sum(o.type == "ARMATURE" for o in objects),
    }


def batch_static(collection):
    """Merge material-compatible parts only in memory. Keep the editable source intact."""
    objects = list(collection.all_objects)
    if any(
        o.type != "MESH"
        or o.animation_data
        or o.constraints
        or o.parent
        or o.modifiers
        or o.data.animation_data
        for o in objects
    ):
        raise ValueError("Static batching needs independent, modifier-applied static meshes")
    if len(objects) > 1 and "FINISHED" not in bpy.ops.object.join():
        raise ValueError("Could not combine static parts")
    bpy.context.view_layer.objects.active.name = collection.name + "_batch"


def run():
    ap = argparse.ArgumentParser()
    ap.add_argument("--output", type=Path, required=True)
    ap.add_argument("--batch-static", action="store_true")
    args = ap.parse_args(sys.argv[sys.argv.index("--") + 1 :])
    scene = bpy.context.scene
    if abs(scene.unit_settings.scale_length - 1.0) > 1e-6:
        raise ValueError("Use one Blender unit per metre")
    if bpy.context.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")
    expose(bpy.context.view_layer.layer_collection)
    scene.frame_set(scene.frame_start)
    manifest = {"blender": bpy.app.version_string, "models": []}
    for i, collection in enumerate(collections()):
        record = select_asset(collection)
        if args.batch_static:
            batch_static(collection)
        path = args.output if i == 0 else args.output.with_stem(args.output.stem + f"_lod{i}")
        result = bpy.ops.export_scene.gltf(
            filepath=str(path),
            export_format="GLB",
            use_selection=True,
            export_yup=True,
            export_apply=True,
            export_texcoords=True,
            export_normals=True,
            export_materials="EXPORT",
            export_vertex_color="MATERIAL",
            export_all_vertex_colors=False,
            export_lights=False,
            export_cameras=False,
            export_skins=True,
            export_animations=True,
            export_animation_mode="ACTIONS",
            export_force_sampling=True,
            export_anim_single_armature=True,
            export_armature_object_remove=True,
            export_current_frame=False,
            export_morph=False,
            export_extras=False,
            export_draco_mesh_compression_enable=False,
        )
        if "FINISHED" not in result or not path.is_file():
            raise RuntimeError(f"Export failed for {collection.name}")
        manifest["models"].append(dict(record, file=path.name, collection=collection.name))
    args.output.with_suffix(".source.json").write_text(json.dumps(manifest, indent=2))


run()
