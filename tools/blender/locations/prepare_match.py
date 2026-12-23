"""Prepare one of the three multi-rig Blender studios as a matched editor capture."""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
import shutil
import sys

# Blender starts without the script's directory on its Python path.
if __name__ == "__main__":
    sys.path.insert(0, str(Path(__file__).resolve().parent))
from prepare_capture import HERE, prepare

# The clips and frame rates are part of the authored models. Match the
# action's own first sample, which is frame one for the technician.
ROLES = {
    "crew": (24, {"shift_tech": "Radio_Check", "pilot": "At_Rest", "grid_mechanic": "Off_Duty"}),
    "lift": (40, {"yard_lift_rig": "Pallet_Lift", "salvage_pallet_rig": "Pallet_Lift"}),
    "pod": (24, {"link_chair": "Pod_Link", "seated_pilot": "Pod_Link"}),
}


def lens(scene) -> dict:
    r, cam = scene.render, scene.camera
    if not cam or cam.type != "CAMERA":
        raise ValueError("The studio needs an active camera")
    c = cam.data
    if (c.type != "PERSP" or c.sensor_fit != "HORIZONTAL" or c.shift_x or c.shift_y
            or r.pixel_aspect_x != r.pixel_aspect_y or r.resolution_percentage != 100 or r.use_border):
        raise ValueError("Use a centred perspective camera, horizontal fit, square pixels and the full frame")
    fov = math.degrees(2 * math.atan(c.sensor_width * r.resolution_y / (2 * c.lens * r.resolution_x)))
    if not 1 <= fov <= 179:
        raise ValueError("Outside Godot's perspective FOV range")
    return {"width": r.resolution_x, "height": r.resolution_y, "focal_mm": c.lens,
            "sensor_width_mm": c.sensor_width, "vertical_fov": fov}


def rigid(matrix) -> list:
    axes = matrix.to_3x3()
    if (not axes.is_orthogonal_axis_vectors or abs(axes.determinant() - 1) > 1e-5
            or any(abs(axis.length - 1) > 1e-5 for axis in axes.col)):
        raise ValueError("Use rigid, unit-scale studio roots and camera")
    return [list(col[:3]) for col in matrix.col]


def record(scene, study: str) -> dict:
    from mathutils import Matrix
    fps, roles = ROLES[study]
    if (scene.render.fps != fps or scene.render.fps_base != 1 or scene.frame_subframe
            or scene.unit_settings.scale_length != 1):
        raise ValueError("Use whole frames, metres and the source action rate")
    frame = scene.frame_current
    # Both cameras look along local -Z, with local +Y up. The scene basis
    # changes for the lens. The model roots change basis on both sides.
    change = Matrix.Rotation(-math.pi / 2, 4, "X")
    data = lens(scene)
    data.update(studio=study, frame=frame, fps=fps, transform=rigid(change @ scene.camera.matrix_world))
    data["actors"] = actors = {}
    for stem, clip in roles.items():
        root = scene.objects.get(stem if study == "crew" else stem + " origin")
        if not root or root.type != "EMPTY":
            raise ValueError("Missing studio root for " + stem)
        rigs = [obj for obj in root.children_recursive if obj.type == "ARMATURE"]
        if len(rigs) != 1 or not rigs[0].animation_data:
            raise ValueError("Expected one animated rig for " + stem)
        anim = rigs[0].animation_data
        action = anim.action
        if (not action or action.name.split(" / ")[-1] != clip
                or any(not track.mute for track in anim.nla_tracks)):
            raise ValueError("Use the original action without NLA blending for " + stem)
        start, end = action.frame_range
        if not start <= frame < end:
            raise ValueError("Choose a frame within the action for " + stem)
        actors[stem] = {"transform": rigid(change @ root.matrix_world @ change.inverted()),
                        "clip": clip, "seconds": (frame - start) / fps}
    if study != "crew" and len({a["seconds"] for a in actors.values()}) != 1:
        raise ValueError("The two mechanisms must use the same clock")
    return data


def stage_match(source: Path, out: Path, data: dict) -> Path:
    if data.get("studio") not in ROLES:
        raise ValueError("Choose the crew, lift or pod study")

    def install(game: Path) -> None:
        review = game / "review"
        shutil.copyfile(HERE / "match.gd", review / "match.gd")
        template = (HERE / "capture.tscn").read_text(encoding="utf8")
        (review / "match.tscn").write_text(template.replace("capture.gd", "match.gd"), encoding="utf8")
        (review / "camera.json").write_text(json.dumps(data, indent=2, allow_nan=False) + "\n", encoding="utf8")

    site = "rustfield" if data["studio"] == "lift" else "hub"
    return prepare(source, out, site, mechanisms=data["studio"] != "crew", customize=install)


if __name__ == "__main__":
    import bpy
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--studio", choices=ROLES, required=True)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    bpy.context.view_layer.update()
    result = record(bpy.context.scene, args.studio)
    game = stage_match(args.source, args.out, result)
    print(f"Prepared {game} at {result['width']}x{result['height']}")
