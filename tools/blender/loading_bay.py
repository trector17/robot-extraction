"""Assemble the four review models in a scale study. This file never exports to the game."""

import argparse
import sys
from math import pi, radians
from pathlib import Path

import bpy
from mathutils import Matrix
from mathutils import Vector as V

sys.path.insert(0, str(Path(__file__).resolve().parent))
import studio

ap = argparse.ArgumentParser()
ap.add_argument("--assets", type=Path, required=True)
ap.add_argument("--output", type=Path, required=True)
args = ap.parse_args(sys.argv[sys.argv.index("--") + 1 :])
args.output = args.output.resolve()
if args.output.suffix.lower() != ".blend" or args.output in {
    (args.assets / (name + ".blend")).resolve()
    for name in ("yard_lift", "salvage_pallet", "shift_tech", "relay_bench")
}:
    ap.error("Use a separate .blend for the assembled scene")
if any((parent / "project.godot").exists() for parent in args.output.parents):
    ap.error("Keep the study outside the game")
args.output.parent.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = studio.setup(2304, 1296, 32, False)
scene.unit_settings.system = "METRIC"
scene.view_settings.exposure = -0.44
scene.world.node_tree.nodes.get("Background").inputs[1].default_value = 0.12
scene.frame_start, scene.frame_end, scene.render.fps = 1, 145, 24
stage = bpy.data.collections.new("Loading bay  /  review scenery")
scene.collection.children.link(stage)


def load(name, pos, yaw):
    with bpy.data.libraries.load(str(args.assets / (name + ".blend")), link=False) as (src, dst):
        if "ASSET" not in src.collections:
            raise ValueError(f"{name}.blend has no ASSET collection")
        dst.collections = ["ASSET"]
    collection = dst.collections[0]
    collection.name = name
    scene.collection.children.link(collection)
    group = bpy.data.objects.new(name, None)
    collection.objects.link(group)
    for o in collection.all_objects:
        if o.parent is None and o != group:
            o.parent = group
    group.location = pos
    group.rotation_euler.z = radians(yaw)
    return group


lift = load("yard_lift", (-2.19, 0.42, 0), 54)
load("salvage_pallet", lift.location + Matrix.Rotation(radians(54), 3, "Z") @ V((0, -1.8, 0)), 54)
tech = load("shift_tech", (0.86, -1.33, 0), -25)
bench = load("relay_bench", (2.75, 0.55, 0), -19)
scene.frame_set(56)
bpy.context.view_layer.update()


def paint(name, rgb, metal=0, rough=0.65, texture=0, glow=0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    link = mat.node_tree.links.new
    bs = nodes["Principled BSDF"].inputs
    bs["Base Color"].default_value = (*rgb, 1)
    bs["Roughness"].default_value = rough
    bs["Metallic"].default_value = metal
    if glow:
        bs["Emission Color"].default_value = (*rgb, 1)
        bs["Emission Strength"].default_value = glow
    if texture:
        coord = nodes.new("ShaderNodeNewGeometry")
        noise = nodes.new("ShaderNodeTexNoise")
        noise.inputs["Scale"].default_value = texture
        noise.inputs["Detail"].default_value = 7
        noise.inputs["Roughness"].default_value = 0.72
        link(coord.outputs["Position"], noise.inputs["Vector"])
        ramp = nodes.new("ShaderNodeValToRGB")
        for el, f, t in zip(ramp.color_ramp.elements, (0.49, 1.45), (0.32, 0.66)):
            el.color = (*(i * f for i in rgb), 1)
            el.position = t
        link(noise.outputs[0], ramp.inputs[0])
        link(ramp.outputs[0], bs["Base Color"])
        fine = nodes.new("ShaderNodeTexNoise")
        fine.inputs["Scale"].default_value = 135
        fine.inputs["Detail"].default_value = 3
        link(coord.outputs["Position"], fine.inputs["Vector"])
        bump = nodes.new("ShaderNodeBump")
        bump.inputs["Strength"].default_value = 0.40
        bump.inputs["Distance"].default_value = 0.002
        link(fine.outputs[0], bump.inputs["Height"])
        link(bump.outputs[0], bs["Normal"])
        ramp2 = nodes.new("ShaderNodeValToRGB")
        ramp2.color_ramp.elements[0].color = (0.095, 0.095, 0.095, 1)
        ramp2.color_ramp.elements[1].color = (0.95, 0.95, 0.95, 1)
        ramp2.color_ramp.elements[0].position = 0.33
        ramp2.color_ramp.elements[1].position = 0.71
        link(noise.outputs[0], ramp2.inputs[0])
        link(ramp2.outputs[0], bs["Roughness"])
    return mat


steel = paint("Anodized steel", (0.14, 0.16, 0.17), 0.76, 0.32)
wall = paint("Patinated wall", (0.087, 0.127, 0.14), 0.2, texture=2.5)
grey = paint("Slab", (0.044, 0.059, 0.076), 0.2, texture=1.9)
char = paint("Steelwork", (0.038, 0.056, 0.073), 0.576, 0.45)
black = paint("Rubber", (0.009, 0.013, 0.016), 0, 0.68)
oxide = paint("Oxide", (0.24, 0.068, 0.032), 0.5, texture=5)
yellow = paint("Floor paint", (0.87, 0.39, 0.055), 0.25, texture=4)
paper = paint("White enamel", (0.8, 0.768, 0.689), 0.15, texture=4)
teal = paint("Panel", (0.018, 0.092, 0.103), 0.43, texture=4)
frost = paint("Fluorescent", (0.45, 0.86, 1), glow=6)
sodium = paint("Sodium lamp", (1, 0.45, 0.1), glow=6)
light = paint("Window", (0.47, 0.72, 1), glow=2.7)
stack = {}


def box(m, p, size, edge=0, tilt=0):
    verts, faces = stack.setdefault((m, edge), ([], []))
    idx = len(verts)
    a, b, c = V(size) * 0.5
    rotation = Matrix.Rotation(tilt, 3, "Z")
    verts.extend(V(p) + rotation @ V((x, y, z)) for z in (-c, c) for y in (-b, b) for x in (-a, a))
    for face in [(0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (1, 3, 7, 5), (3, 2, 6, 7), (2, 0, 4, 6)]:
        faces.append(tuple(idx + i for i in face))


def pipe(m, coords, r, curve=False):
    data = bpy.data.curves.new("Conduit", "CURVE")
    data.dimensions = "3D"
    data.bevel_depth = r
    data.bevel_resolution = 3
    data.use_fill_caps = True
    data.resolution_u = 10
    s = data.splines.new("BEZIER" if curve else "POLY")
    points = s.bezier_points if curve else s.points
    points.add(len(coords) - 1)
    for pt, p in zip(points, coords):
        if curve:
            pt.co = p
            pt.handle_left_type = "AUTO"
            pt.handle_right_type = "AUTO"
        else:
            pt.co = (*p, 1)
    data.materials.append(m)
    stage.objects.link(bpy.data.objects.new("Conduit", data))


font = bpy.data.fonts.load(str(Path(__file__).resolve().parents[2] / "art/barlow/BarlowCondensed-Black.ttf"))
font.pack()
font.filepath = "//BarlowCondensed-Black.ttf"


def sign(label, m, p, size):
    data = bpy.data.curves.new("Stencil", "FONT")
    data.font = font
    data.body = label
    data.align_x = "CENTER"
    data.align_y = "CENTER"
    data.size = size
    data.extrude = 0.001
    data.materials.append(m)
    o = bpy.data.objects.new(label, data)
    stage.objects.link(o)
    o.rotation_euler.x = pi / 2
    o.location = p


# Floor expansion joints. Channels and safety markings flank the service area.
box(black, (0, 0, -0.095), (31, 23, 0.08))
for j in range(-5, 5):
    for i in range(-5, 6):
        box(grey, (i * 1.8 - 0.26, j * 1.8 + 0.04, -0.063), (1.791, 1.79, 0.125), 0.004)
for x in (4.22, -4.51):
    box(yellow, (x, 0, 0.0007), (0.066, 11, 0.001))
for y in (-2.43, 2.57):
    box(yellow, (-1.67, y, 0.0007), (5.63, 0.053, 0.001))
    for i in range(24):
        box(yellow, (-4.19 + i * 0.218, y - 0.122, 0.0007), (0.072, 0.164, 0.001), tilt=-0.49)
for x in (-4.84, 4.57):
    box(black, (x, 0, 0.001), (0.246, 10, 0.002))
    for j in range(-58, 59):
        box(steel, (x, 0.076 * j, 0.004), (0.238, 0.021, 0.009), 0.003)
# Shutter, masonry footer, pilasters, ribbed service doors and cable trays.
box(wall, (0, 4.55, 4.75), (28, 0.2, 9.5))
box(teal, (0, 4.40, 1.19), (28, 0.15, 2.38))
box(yellow, (0, 4.315, 2.34), (28, 0.03, 0.051))
box(char, (0, 4.19, 0.255), (28, 0.31, 0.51), 0.022)
for x in (-7.6, -5.18, -0.79, 1.69, 5.8, 8.15):
    box(char, (x, 4.11, 3.3), (0.246, 0.55, 6.6), 0.014)
    box(steel, (x, 3.8, 3.53), (0.319, 0.08, 7.06), 0.015)
    box(yellow, (x, 3.765, 0.61), (0.341, 0.092, 1.22), 0.01)
    for z in (0.15, 0.51, 0.93, 1.56, 3.03, 4.44):
        box(char, (x, 3.71, z), (0.353, 0.069, 0.098), 0.005)
    box(char, (x, 3.633, 2.49), (0.128, 0.162, 1.262), 0.022)
    box(frost, (x, 3.544, 2.49), (0.057, 0.026, 1.16), 0.007)
for x in (-2.99, 3.78):
    for i in range(21):
        z = 0.12 + i * 0.172
        box(char, (x, 4.192, z), (3.88, 0.126, 0.167), 0.013)
        box(steel, (x, 4.113, z - 0.04), (3.88, 0.026, 0.021), 0.004)
    box(teal, (x, 4, 3.79), (4, 0.44, 0.34), 0.019)
    box(black, (x, 3.776, 3.697), (2.49, 0.091, 0.096), 0.015)
    box(sodium, (x, 3.722, 3.697), (2.38, 0.047, 0.046), 0.008)
    for j in range(-2, 3):
        box(steel, (x + j * 0.76, 4.126, 4.78), (0.033, 0.2, 1.57))
        for z in (4.3, 4.83, 5.36):
            box(light, (x + j * 0.76, 4.21, z), (0.71, 0.036, 0.48))
for i in range(5):
    x = -6.59 + 0.17 * i
    pipe(oxide if i % 2 == 0 else char, [(x, 3.61, 0), (x, 3.61, 6.8)], 0.071)
    for z in (0.34, 2, 3.063, 4.548):
        pipe(steel, [(x, 3.61, z), (x, 3.61, z + 0.065)], 0.085)
for i, z in enumerate((3.18, 3.49, 5.78, 6.09)):
    pipe(oxide if i % 2 == 0 else steel, [(-10, 3.34, z), (10, 3.34, z)], 0.112)
    for x in (-6, -4.61, -0.36, 1.84, 5):
        pipe(char, [(x, 3.34, z), (x + 0.125, 3.34, z)], 0.148)
for n in range(3):
    pipe(
        black,
        [
            (-5.71, 3.25 - n * 0.046, 4.7),
            (-4.32, 3.22 - n * 0.046, 3.926 - n * 0.089),
            (-1.1, 3.21 - n * 0.046, 4.41),
            (0.36, 3.3, 4.09 - n * 0.124),
            (2.9, 3.11, 4.69),
        ],
        0.021,
        True,
    )
box(teal, (0.45, 4.091, 2.37), (1.883, 0.161, 1.31), 0.016)
sign("07", paper, (0.45, 4.002, 2.582), 1.1)
sign("TRANSFER", yellow, (0.45, 3.995, 2.127), 0.279)
box(yellow, (0.45, 4.002, 1.95), (1.14, 0.022, 0.028))
for x in (-7.93, 7.93):
    box(char, (x, 0, 3.5), (0.21, 18, 7))
    for y in (-5, -2, 1, 3):
        box(wall, (x * 0.98, y, 2), (0.23, 0.43, 5))
    for z in (1, 1.24, 1.48):
        pipe(steel, [(x * 0.935, -6, z), (x * 0.935, 4, z)], 0.086)
for i in range(6):
    box(steel, (0, 2.9 - i * 2, 6.12), (16, 0.24, 0.47))
box(char, (0, 0, 7.24), (20, 22, 0.35))
for (mat, width), (vertices, faces) in stack.items():
    mesh = bpy.data.meshes.new(mat.name)
    mesh.from_pydata(vertices, [], faces)
    mesh.materials.append(mat)
    obj = bpy.data.objects.new(mat.name, mesh)
    stage.objects.link(obj)
    if width:
        mod = obj.modifiers.new("Edge break", "BEVEL")
        mod.width = width
        mod.segments = 2
        mod.harden_normals = True
# Broad side sources, cooler backlight and local practicals.
area = studio.add_area
area("Open door", (-4.1, -4.68, 5.68), (-1.5, 0, 1), 920, 2.42, 2.72, (1, 0.67, 0.41))
area("Roof glass", (-1.5, 1.03, 5.66), (-1.75, 0, 1), 440, 2.6, 2.08, (0.67, 0.83, 1))
area("Work light", (2.2, -1.21, 4.37), (1.7, -1.57, 1.21), 470, 2.36, 1.32, (0.97, 0.93, 0.82))
area("Bay fill", (0.14, -4.98, 2.24), (0, 0, 1), 155, 4.7, 1.98, (0.62, 0.81, 1))
area("Window rim", (1.65, 2.62, 3.63), (1, -2, 1.14), 1150, 1.45, 1.8, (0.26, 0.62, 1))
area("Dock sodium", (-4.75, 1.73, 3.6), (-1, 0, 1.5), 1140, 1.74, 0.88, (1, 0.38, 0.09))
area("Pipe bounce", (0.32, 1.7, 2.95), (0.42, 4, 2), 24, 2.58, 0.82, (0.49, 0.76, 1))
for x in (-3, 3.78):
    area("Shutter strip", (x, 3.61, 3.68), (x, 4.01, 2.24), 46, 2.46, 0.072, (1, 0.32, 0.08))
for x in (-0.48, 0.48):
    area(
        "Task light",
        bench.matrix_world @ V((x, -0.244, 1.908)),
        bench.matrix_world @ V((x, 0, 0.99)),
        12,
        0.82,
        0.07,
        (1, 0.76, 0.51),
    )
area("Warm edge", (-5.54, 0.03, 3.19), (-1, -0.7, 1.3), 265, 0.42, 1.48, (1, 0.53, 0.18))
area("Bench rim", (4.9, 1.55, 3.26), (2.3, 0.64, 1.06), 360, 0.85, 0.44, (0.27, 0.77, 1))
area("Handset", (1.38, -3.05, 2.55), (0.64, -1.1, 1.6), 22, 0.57, 0.38, (1, 0.9, 0.81))
cam = bpy.data.cameras.new("Overview")
obj = bpy.data.objects.new("Overview", cam)
scene.collection.objects.link(obj)
scene.camera = obj
obj.location = (0.56, -10.98, 2.35)
focus = V((0.005, -0.26, 1.32))
obj.rotation_euler = (focus - obj.location).to_track_quat("-Z", "Y").to_euler()
cam.lens = 44.6
cam.dof.use_dof = True
cam.dof.focus_distance = (V((0, -0.67, 1)) - obj.location).length
cam.dof.aperture_fstop = 2.4
scene.render.filepath = "//loading_bay.png"
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=str(args.output.resolve()), compress=True)
