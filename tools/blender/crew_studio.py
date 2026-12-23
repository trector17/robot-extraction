"""Place the three authored hub characters in one editable Cycles lineup."""
import argparse
import sys
from math import radians
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import studio

# Metres. Each performer faces -Y in the source files. Keep the pilot a
# quarter-step forward so the technician's raised radio stays in silhouette.
CAST = (
    ("shift_tech", "Radio_Check", (-1.02, 0.08, 0), 14),
    ("pilot", "At_Rest", (0.0, -0.16, 0), 0),
    ("grid_mechanic", "Off_Duty", (1.02, 0.08, 0), -16),
)


def place(scene, source, clip, position, yaw):
    with bpy.data.libraries.load(str(source), link=False) as (existing, loaded):
        if "ASSET" not in existing.collections:
            raise ValueError(f"{source.name} has no ASSET collection")
        loaded.collections = ["ASSET"]
    group = loaded.collections[0]
    group.name = source.stem
    group.hide_render = group.hide_viewport = False
    scene.collection.children.link(group)
    root = bpy.data.objects.new(source.stem, None)
    group.objects.link(root)
    rigs = []
    for obj in list(group.all_objects):
        if obj.type not in {"ARMATURE", "MESH", "EMPTY"}:
            raise ValueError(f"Unexpected {obj.type} in {source.name}")
        if obj != root and obj.parent is None:
            obj.parent = root
        if obj.type == "ARMATURE":
            rigs.append(obj)
    if len(rigs) != 1 or clip not in bpy.data.actions:
        raise ValueError(f"{source.name} needs a single rig with {clip}")
    anim = rigs[0].animation_data_create()
    for track in anim.nla_tracks:
        track.mute = True
    anim.action = bpy.data.actions[clip]
    root.location = position
    root.rotation_euler.z = radians(yaw)
    return group


def posed_points(group):
    graph = bpy.context.evaluated_depsgraph_get()
    points = []
    for item in group.all_objects:
        if item.type == "MESH":
            obj = item.evaluated_get(graph)
            points.extend(obj.matrix_world @ v.co for v in obj.data.vertices)
    low, high = studio.low_high(points)
    if abs(low.z) > 0.04 or not 1.55 < high.z < 2.3:
        raise ValueError(f"Check the scale and ground contact of {group.name}")
    return points


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--assets", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--render", type=Path)
    parser.add_argument("--samples", type=int, default=28)
    parser.add_argument("--width", type=int, default=2400)
    parser.add_argument("--denoise", action="store_true")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    for name, ext in [(args.output, ".blend"), (args.render, ".png")]:
        if not name:
            continue
        target = name.resolve()
        if target.suffix != ext or target.exists() or any((p / "project.godot").exists() for p in target.parents):
            parser.error(f"Choose a fresh {ext} file outside the game")
        target.parent.mkdir(parents=True, exist_ok=True)
    render = bpy.context.scene.render
    thread_config = render.threads_mode, render.threads
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = studio.setup(args.width, round(args.width * 9 / 16), args.samples, args.denoise)
    scene.render.threads_mode, scene.render.threads = thread_config
    scene.unit_settings.system = "METRIC"
    scene.frame_start, scene.frame_end, scene.render.fps = 1, 144, 24
    groups = [place(scene, args.assets / (name + ".blend"), clip, position, yaw)
              for name, clip, position, yaw in CAST]
    scene.frame_set(56)
    bpy.context.view_layer.update()
    points = [p for group in groups for p in posed_points(group)]
    origin, right, forward, _ = studio.frame_camera(scene, points, 0, radians(4.5), 0.87, 72)
    studio.studio(origin, right, forward, 2.25)
    # Keep the sweep long enough behind the whole group, with separate
    # narrow rims against the dark side of both industrial helmets.
    for x, name, color in ((-1.25, "Radio rim", (0.51, 0.80, 1)), (1.25, "Service rim", (1, 0.63, 0.24))):
        studio.add_area(name, Vector((x, 1.04, 2.22)), (x, 0, 1.50), 32, 0.28, 1.24, color)
    linked = [item.name for lib in bpy.data.libraries for item in lib.users_id]
    missing = [img.name for img in bpy.data.images if img.source == "FILE" and img.users and not img.packed_file]
    if linked or missing:
        raise ValueError(f"Expected self-contained crew sources, found library links {linked} and loose images {missing}")
    scene.render.filepath = "//crew.png"
    bpy.ops.wm.save_as_mainfile(filepath=str(args.output.resolve()), compress=True)
    if args.render:
        scene.render.filepath = str(args.render.resolve())
        bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    main()
