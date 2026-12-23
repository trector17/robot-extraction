"""A review-only Cycles studio. Run against an authored .blend in background mode."""

import argparse
import sys
from math import cos, radians, sin, tan
from pathlib import Path

import bpy
from mathutils import Vector


def setup(width, height, samples, denoise):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = denoise
    scene.cycles.max_bounces = 6
    scene.cycles.diffuse_bounces = 2
    scene.cycles.glossy_bounces = 3
    scene.cycles.transmission_bounces = 5
    scene.cycles.sample_clamp_indirect = 6.0
    scene.cycles.use_adaptive_sampling = True
    scene.cycles.adaptive_threshold = 0.018
    scene.cycles.seed = 7
    scene.render.resolution_percentage = 100
    scene.render.resolution_x = width
    scene.render.resolution_y = height
    scene.render.pixel_aspect_x = scene.render.pixel_aspect_y = 1.0
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGB"
    scene.render.image_settings.color_depth = "8"
    scene.render.film_transparent = False
    scene.render.use_compositing = False
    scene.render.use_sequencer = False
    scene.render.use_border = False
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"
    scene.view_settings.exposure = -0.89
    scene.world = bpy.data.worlds.new("Review ambient")
    scene.world.use_nodes = True
    scene.world.node_tree.nodes["Background"].inputs[0].default_value = (0.32, 0.43, 0.59, 1)
    scene.world.node_tree.nodes["Background"].inputs[1].default_value = 0.32
    return scene


def add_area(name, pos, target, energy, width, height, rgb):
    light = bpy.data.lights.new(name, "AREA")
    light.energy = energy
    light.color = rgb
    light.shape = "RECTANGLE"
    light.size, light.size_y = width, height
    obj = bpy.data.objects.new(name, light)
    bpy.context.scene.collection.objects.link(obj)
    obj.location = pos
    obj.rotation_euler = (Vector(target) - obj.location).to_track_quat("-Z", "Y").to_euler()
    return obj


def sweep(origin, right, forward, span):
    profile = [(-9, 0), (1.15, 0)]
    for a in range(5, 91, 5):
        profile.append((1.15 + 0.55 * sin(radians(a)), 0.55 * (1 - cos(radians(a)))))
    profile.append((1.70, 8))
    pts = [origin + span * (x * right + y * forward + Vector((0, 0, z))) for y, z in profile for x in (-9, 9)]
    mesh = bpy.data.meshes.new("Cove")
    mesh.from_pydata(pts, [], [(i, i + 1, i + 3, i + 2) for i in range(0, len(pts) - 2, 2)])
    for face in mesh.polygons:
        face.use_smooth = True
    backdrop = bpy.data.objects.new("Studio sweep", mesh)
    bpy.context.scene.collection.objects.link(backdrop)
    mat = bpy.data.materials.new("Powdered slate")
    mat.use_nodes = True
    nodes, link = mat.node_tree.nodes, mat.node_tree.links.new
    bsdf = nodes.get("Principled BSDF")
    bsdf.inputs["Roughness"].default_value = 0.65
    noise = nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 3.5 / span
    noise.inputs["Detail"].default_value = 5.0
    coord = nodes.new("ShaderNodeTexCoord")
    link(coord.outputs["Object"], noise.inputs["Vector"])
    shade = nodes.new("ShaderNodeValToRGB")
    shade.color_ramp.elements[0].color = (0.012, 0.016, 0.021, 1)
    shade.color_ramp.elements[1].color = (0.027, 0.035, 0.044, 1)
    link(noise.outputs["Fac"], shade.inputs[0])
    link(shade.outputs[0], bsdf.inputs["Base Color"])
    fine = nodes.new("ShaderNodeTexNoise")
    fine.inputs["Scale"].default_value = 220 / span
    fine.inputs["Detail"].default_value = 3.0
    link(coord.outputs["Object"], fine.inputs["Vector"])
    bump = nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.32
    bump.inputs["Distance"].default_value = 0.001 * span
    link(fine.outputs["Fac"], bump.inputs["Height"])
    link(bump.outputs[0], bsdf.inputs["Normal"])
    mesh.materials.append(mat)


def show_collection(source_objects, collection):
    # Keep unrelated scenery hidden, but leave our own camera, lights and cove intact.
    collection.hide_viewport = collection.hide_render = False
    for obj in source_objects:
        obj.hide_render = collection.all_objects.get(obj.name) is None
        if not obj.hide_render:
            obj.hide_viewport = False
    bpy.context.view_layer.update()


def hero_points(scene):
    asset = bpy.data.collections["ASSET"]
    show_collection(scene.objects, asset)
    graph = bpy.context.evaluated_depsgraph_get()
    coords = []
    for obj in asset.all_objects:
        if obj.type != "MESH":
            continue
        e = obj.evaluated_get(graph)
        mat = e.matrix_world
        coords.extend(mat @ v.co for v in e.data.vertices)
    return coords


def low_high(points):
    return (
        Vector(min(p[i] for p in points) for i in range(3)),
        Vector(max(p[i] for p in points) for i in range(3)),
    )


def frame_camera(scene, points, angle, elevation, fill=0.84, lens=60.0):
    """Fit the projected vertices, including perspective and an asymmetric profile."""
    right = Vector((cos(angle), sin(angle), 0))
    forward = Vector((-sin(angle), cos(angle), 0))
    z = Vector((0, 0, 1))
    view = -forward * cos(elevation) + z * sin(elevation)
    cam = bpy.data.objects.new("Review camera", bpy.data.cameras.new("Review camera"))
    scene.collection.objects.link(cam)
    scene.camera = cam
    cam.data.lens = lens
    cam.data.sensor_fit = "HORIZONTAL"
    cam.data.clip_start = 0.005
    cam.data.clip_end = 500
    rotation = (-view).to_track_quat("-Z", "Y")
    cam.rotation_euler = rotation.to_euler()
    lo, hi = low_high(points)
    span = (hi - lo).length
    center = (lo + hi) * 0.5
    inv = rotation.inverted()
    local = [inv @ (v - center) for v in points]
    half_x = tan(cam.data.angle_x * 0.5)
    half_y = half_x * scene.render.resolution_y / scene.render.resolution_x
    # Intersect the ranges of camera offsets that fit each point.
    offsets = []
    distances = []
    for i, slope in enumerate([half_x * fill, half_y * fill]):
        left = min(p[i] - p.z * slope for p in local)
        rightmost = max(p[i] + p.z * slope for p in local)
        distances.append((rightmost - left) / (2 * slope))
        offsets.append((left + rightmost) * 0.5)
    cam.location = center + view * max(distances) + rotation @ Vector((*offsets, 0))
    return Vector((center.x, center.y, lo.z)), right, forward, span


def studio(origin, right, forward, span):
    sweep(origin, right, forward, span)

    def at(x, y, z):
        return origin + (x * right + y * forward + Vector((0, 0, z))) * span

    def box(name, xyz, power, w, h, rgb, target=(0, 0, 0.25)):
        return add_area(name, at(*xyz), at(*target), power * span**2, w * span, h * span, rgb)

    box("Softbox", (-0.78, -0.85, 1.25), 80, 0.85, 0.66, (1.0, 0.84, 0.68))
    box("Cool strip", (1.0, 0.23, 0.82), 53, 0.22, 1.05, (0.48, 0.76, 1.0))
    box("High window", (-0.52, 0.76, 1.2), 76, 0.90, 0.31, (0.77, 0.89, 1.0))
    box("Amber kick", (-1.0, 0.32, 0.4), 21, 0.12, 0.68, (1.0, 0.40, 0.16))
    box("Bounce", (0.18, -1.23, 0.45), 9, 1.3, 0.80, (0.87, 0.93, 1.0))
    box("Sweep wash", (0, 0.85, 0.5), 22, 1.2, 0.12, (0.43, 0.65, 1.0), (0, 1.67, 0.3))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--output", type=Path, required=True)
    ap.add_argument("--angle", type=float, default=35)
    ap.add_argument("--elevation", type=float, default=14)
    ap.add_argument("--width", type=int, default=1440)
    ap.add_argument("--height", type=int, default=1080)
    ap.add_argument("--samples", type=int, default=24)
    ap.add_argument("--frame", type=int)
    ap.add_argument("--denoise", action="store_true")
    ap.add_argument("--save-scene", type=Path)
    ap.add_argument("--render-lods", action="store_true")
    ap.add_argument(
        "--only-lods", action="store_true", help="Render distance levels after an existing close view"
    )
    args = ap.parse_args(sys.argv[sys.argv.index("--") + 1 :])
    scene = setup(args.width, args.height, args.samples, args.denoise)
    scene.frame_set(args.frame if args.frame is not None else scene.frame_start)
    source_objects = list(scene.objects)
    studio(*frame_camera(scene, hero_points(scene), radians(args.angle), radians(args.elevation)))
    scene.render.filepath = str(args.output.resolve())
    if args.save_scene:
        if args.save_scene.resolve() == Path(bpy.data.filepath).resolve():
            raise ValueError("Choose a new file for the studio")
        bpy.ops.wm.save_as_mainfile(filepath=str(args.save_scene.resolve()), compress=True, copy=True)
    if not args.only_lods:
        bpy.ops.render.render(write_still=True)
    if args.render_lods or args.only_lods:
        level = 1
        while (collection := bpy.data.collections.get(f"LOD{level}")) is not None:
            show_collection(source_objects, collection)
            scene.render.filepath = str(args.output.resolve().with_stem(args.output.stem + f"_lod{level}"))
            bpy.ops.render.render(write_still=True)
            level += 1


if __name__ == "__main__":
    main()
