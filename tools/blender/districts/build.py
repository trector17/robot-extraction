"""Create one Blender file per machine and three genuinely separate meshes per file."""

import argparse
import importlib.util
import json
import re
import sys
from pathlib import Path

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
from finishes import prepare
from workshop import Workshop, xyz


def load(path):
    name = path.resolve(strict=True)
    sys.path.insert(0, str(name.parent))
    spec = importlib.util.spec_from_file_location("district_art_catalog", name)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def build(destination, model, clip, seconds, sheets, bounds):
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.render.fps = 24
    scene.frame_start = 0
    scene.frame_end = 24 * seconds if clip else 0
    stats = []
    for lod, name in enumerate(("ASSET", "LOD1", "LOD2")):
        collection = bpy.data.collections.new(name)
        scene.collection.children.link(collection)
        tool = Workshop(lod, sheets)
        model(tool)
        if not lod:
            action = tool.action(clip, seconds)
            joints = list(tool.motion)
        if list(tool.motion) != joints:
            raise ValueError("Joint order differs across tiers")
        obj = tool.finish(collection, action)
        if obj.data.validate():
            raise ValueError(f"{destination.stem}/{name}: mesh repairs were needed")
        obj.data.calc_loop_triangles()
        tris = len(obj.data.loop_triangles)
        if stats and tris >= stats[-1]["tris"]:
            raise ValueError("Insufficient reduction in triangle count for " + name)
        if len(obj.data.materials) != 2:
            raise ValueError("Use one finish sheet and one instrument sheet")
        lo = xyz(min(v.co[k] for v in obj.data.vertices) for k in range(3))
        hi = xyz(max(v.co[k] for v in obj.data.vertices) for k in range(3))
        for i in range(3):
            if lo[i] < bounds[0][i] - 1e-4 or hi[i] > bounds[1][i] + 1e-4:
                raise ValueError(f"{destination.stem}/{name}: outside assigned space {bounds}: {lo}, {hi}")
        stats.append(
            {"level": name, "tris": tris, "minimum": lo, "maximum": hi, "groups": len(obj.vertex_groups)}
        )
        collection.hide_render = collection.hide_viewport = lod != 0
    scene.frame_set(0)
    bpy.context.view_layer.objects.active = None
    bpy.context.view_layer.update()
    bpy.data.orphans_purge(do_recursive=True)
    bpy.context.preferences.filepaths.save_version = 0
    assert all(im.packed_file for im in bpy.data.images if im.type == "IMAGE")
    bpy.ops.wm.save_as_mainfile(filepath=str(destination.resolve()), compress=True)
    print("FABRICATED", destination.stem, json.dumps({"clip": clip, "levels": stats}), flush=True)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--catalog", required=True, type=Path)
    ap.add_argument("--out", required=True, type=Path)
    ap.add_argument("--models", nargs="+")
    ap.add_argument("--replace", action="store_true", help="Replace existing generated sources")
    args = ap.parse_args(sys.argv[sys.argv.index("--") + 1 :])
    output = args.out.resolve()
    if any((p / "project.godot").is_file() for p in [output, *output.parents]):
        ap.error("Keep generated files outside the game project")
    catalog = load(args.catalog)
    selected = args.models or list(catalog.models)
    if set(selected) - catalog.models.keys():
        ap.error("Models available in this catalog: " + ", ".join(catalog.models))
    if catalog.models.keys() != catalog.bounds.keys():
        ap.error("Each model needs a mounting envelope")
    for stem in selected:
        if not re.fullmatch(r"[a-z][a-z0-9_]*", stem):
            ap.error(f"Invalid asset name: {stem}")
        path = output / (stem + ".blend")
        if path.is_symlink() or (path.exists() and not args.replace):
            ap.error(f"Use a fresh output directory or --replace for {path}")
    output.mkdir(parents=True, exist_ok=True)
    for stem in selected:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        sheets = prepare(catalog.yard, catalog.plates)
        model, clip, seconds = catalog.models[stem]
        build(output / (stem + ".blend"), model, clip, seconds, sheets, catalog.bounds[stem])


if __name__ == "__main__":
    main()
