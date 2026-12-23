"""Append and light two matched mechanisms for a complete editable Blender take."""
import argparse
from math import radians
from pathlib import Path
import sys

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import studio

# Source models face -Y. The pallet pivot follows the stillage, the link
# chair and its seated operator are both authored about the pod's floor mark.
SETS = {
    "lift": ("Pallet_Lift", ("yard_lift_rig", "salvage_pallet_rig"), (0, -1.80, 0), 40, 190, 52, 13),
    "pod": ("Pod_Link", ("link_chair", "seated_pilot"), (0, 0, 0), 24, 42, 25, 9),
}


def append_asset(scene, source, clip, position):
    with bpy.data.libraries.load(str(source), link=False) as (library, requested):
        if "ASSET" not in library.collections:
            raise ValueError("Expected ASSET in " + source.name)
        requested.collections = ["ASSET"]
    group = requested.collections[0]
    group.hide_viewport = group.hide_render = False
    group.name = source.stem
    scene.collection.children.link(group)
    rigs = [node for node in group.all_objects if node.type == "ARMATURE"]
    if len(rigs) != 1 or not rigs[0].animation_data or not rigs[0].animation_data.action:
        raise ValueError(f"Expected one rig and a bound action in {source.name}")
    # Two distinct actions have the same name in separate source files.
    # Preserve each local binding, including Blender's automatic .001 suffix.
    action = rigs[0].animation_data.action
    if action.name.partition(".")[0] != clip or tuple(action.frame_range) != (0.0, 10 * scene.render.fps):
        raise ValueError(f"Expected a ten-second {clip} take at {scene.render.fps} fps in {source.name}")
    action.name = source.stem + " / " + clip
    for track in rigs[0].animation_data.nla_tracks:
        track.mute = True
    pivot = bpy.data.objects.new(group.name + " origin", None)
    group.objects.link(pivot)
    for node in group.all_objects:
        if node.type not in ("MESH", "ARMATURE", "EMPTY"):
            raise ValueError("Unexpected object in " + source.name)
        if node is not pivot and node.parent is None:
            node.parent = pivot
    pivot.location = position
    return group, action


def vertices(scene, group, frame):
    scene.frame_set(frame)
    graph = bpy.context.evaluated_depsgraph_get()
    result = []
    for node in group.all_objects:
        if node.type == "MESH":
            posed = node.evaluated_get(graph)
            result.extend(posed.matrix_world @ v.co for v in posed.data.vertices)
    if not result:
        raise ValueError(f"No posed geometry in {group.name}")
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--set", choices=SETS, required=True)
    parser.add_argument("--assets", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--render", type=Path)
    parser.add_argument("--frame", type=int)
    parser.add_argument("--samples", type=int, default=24)
    parser.add_argument("--width", type=int, default=1920)
    parser.add_argument("--angle", type=float)
    parser.add_argument("--denoise", action="store_true")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    clip, models, delta, fps, frame, angle, elevation = SETS[args.set]
    frame = args.frame if args.frame is not None else frame
    if not 0 <= frame <= 10 * fps or args.samples < 1 or args.width < 128:
        parser.error(f"Use frame 0–{10 * fps}, positive samples and width at least 128")
    for path, suffix in ((args.output, ".blend"), (args.render, ".png")):
        if not path:
            continue
        target = path.resolve()
        if target.suffix != suffix or target.exists() or any((p / "project.godot").is_file() for p in target.parents):
            parser.error(f"Choose a fresh {suffix} outside the game")
        target.parent.mkdir(parents=True, exist_ok=True)
    threads = bpy.context.scene.render.threads_mode, bpy.context.scene.render.threads
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = studio.setup(args.width, round(args.width * 2 / 3), args.samples, args.denoise)
    scene.render.threads_mode, scene.render.threads = threads
    scene.unit_settings.system = "METRIC"
    scene.frame_start, scene.frame_end, scene.render.fps = 0, 10 * fps - 1, fps
    for seconds, caption in [(0, "Ready"), (1.5, "Engage"), (4.75, "Hold"), (8.0, "Release")]:
        scene.timeline_markers.new(caption, frame=round(seconds * fps))
    pairs = [append_asset(scene, args.assets / (name + ".blend"), clip, pos)
             for name, pos in zip(models, [(0, 0, 0), delta], strict=True)]
    if pairs[0][1] == pairs[1][1]:
        raise ValueError("The two rigs must retain their distinct actions")
    # Frame both ends of the stroke as well as the selected pose. Hold one
    # lens through the entire cycle, with a stable sweep at ground level.
    points = []
    for group, _ in pairs:
        rest = vertices(scene, group, 0)
        hold = vertices(scene, group, round(4.75 * fps))
        change = max((a - b).length for a, b in zip(rest, hold, strict=True))
        if not 0.02 < change < 3.0:
            raise ValueError(f"Inspect motion of {group.name} at the hold")
        print(f"{group.name} maximum travel at hold {change:.4f} m")
        points.extend(rest)
        points.extend(hold)
        points.extend(vertices(scene, group, frame))
    camera = radians(args.angle if args.angle is not None else angle)
    origin, right, forward, span = studio.frame_camera(scene, points, camera, radians(elevation), 0.87, 66)
    if abs(origin.z) > 0.03:
        raise ValueError("Expected a common floor datum")
    studio.studio(Vector((origin.x, origin.y, 0)), right, forward, span)
    if any(lib.users_id for lib in bpy.data.libraries) or any(
            img.users and img.source == "FILE" and not img.packed_file for img in bpy.data.images):
        raise ValueError("Expected a complete scene with packed maps")
    scene.render.filepath = "//" + args.set + ".png"
    bpy.ops.wm.save_as_mainfile(filepath=str(args.output.resolve()), compress=True)
    if args.render:
        scene.render.filepath = str(args.render.resolve())
        bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    main()
