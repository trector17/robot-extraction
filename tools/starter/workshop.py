"""Hard surface tooling, in metres. Blender +Y becomes Godot -Z."""

import math
from collections import defaultdict
from math import cos, pi, sin, tau
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "art/robots/starter"
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = "METRIC"
font = bpy.data.fonts.load(str(ROOT / "art/barlow/BarlowCondensed-Black.ttf"))

# Material, sRGB, metallic, roughness, emission. Painted panels are tinted
# separately by the garage. The remaining fittings use baked vertex colour.
ivory, paint, black, rubber, trim, accent, ceramic, red, glass, glow, light, copper, graphite, brass, yellow = (
    range(15)
)
STOCK = {
    ivory: ("Primary", "CFC9B8", 0.18, 0.45, 0),
    paint: ("Secondary", "EF8E19", 0.16, 0.41, 0),
    black: ("Trim", "3B4853", 0.49, 0.405, 0),
    rubber: ("Rubber", "242A32", 0.04, 0.64, 0),
    trim: ("Metal", "C4CFDA", 0.58, 0.31, 0),
    accent: ("Metal", "8492A0", 0.58, 0.31, 0),
    ceramic: ("Ink", "F3EBD6", 0.13, 0.53, 0),
    red: ("Ink", "D03213", 0.16, 0.44, 0),
    glass: ("Glass", "0C3646", 0.32, 0.25, 0),
    glow: ("Glow", "21D9FF", 0.21, 0.2, 2.4),
    light: ("Emitter", "BBF9FF", 0.14, 0.19, 3.2),
    copper: ("Metal", "E08C5C", 0.58, 0.31, 0),
    graphite: ("Metal", "465463", 0.58, 0.31, 0),
    brass: ("Metal", "E3A153", 0.58, 0.31, 0),
    yellow: ("Ink", "FFAA17", 0.18, 0.44, 0),
}


def linear(c):
    return tuple(((n / 255 + 0.055) / 1.055) ** 2.4 for n in bytes.fromhex(c))


def material(key):
    label, c, metal, rough, emission = STOCK[key]
    m = bpy.data.materials.get(label)
    if m:
        return m
    m = bpy.data.materials.new(label)
    m.use_nodes = True
    m.use_backface_culling = True
    shader = m.node_tree.nodes.get("Principled BSDF")
    rgb = linear(c) if label not in ("Metal", "Ink") else (1.0, 1.0, 1.0)
    shader.inputs["Base Color"].default_value = (*rgb, 1.0)
    shader.inputs["Metallic"].default_value = metal
    shader.inputs["Roughness"].default_value = rough
    if emission:
        shader.inputs["Emission Color"].default_value = (*rgb, 1.0)
        shader.inputs["Emission Strength"].default_value = emission
    return m


def joint(name, pos=(0, 0, 0), parent=None):
    pivot = bpy.data.objects.new(name, None)
    scene.collection.objects.link(pivot)
    pivot.parent = parent
    pivot.location = pos
    return pivot


# Work in each joint's own local coordinates.
pivot = None


def mount(node=None):
    global pivot
    pivot = node


def finish(o, m, b=0):
    o["stock"] = m
    o.parent = pivot
    if b >= 0.0018:
        be = o.modifiers.new("Edge radius", "BEVEL")
        be.width = b
        be.segments = 2 if b >= 0.006 else 1
        be.harden_normals = True
        be.limit_method = "ANGLE"
        wn = o.modifiers.new("Face weights", "WEIGHTED_NORMAL")
        wn.keep_sharp = True
    return o


def obj(verts, faces, pos, m, b=0, n="Part", smooth=False):
    mesh = bpy.data.meshes.new(n)
    mesh.from_pydata(verts, [], faces)
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()
    o = bpy.data.objects.new(n, mesh)
    scene.collection.objects.link(o)
    o.location = pos
    if smooth:
        for f in mesh.polygons:
            f.use_smooth = len(f.vertices) == 4
    if m in (ivory, paint, black) or STOCK[m][0] in ("Metal", "Rubber"):
        # Box project before bevelling. A panel spans one tile so edge
        # abrasion lands at panel boundaries. UVs follow the part as it turns.
        uv = mesh.uv_layers.new()
        low = [min(p[k] for p in verts) for k in range(3)]
        size = [max(0.001, max(p[k] for p in verts) - low[k]) for k in range(3)]
        for face in mesh.polygons:
            axis = max(range(3), key=lambda k: abs(face.normal[k]))
            i, j = planes[axis]
            for loop in face.loop_indices:
                p = mesh.vertices[mesh.loops[loop].vertex_index].co
                if m in (ivory, paint, black):
                    uv.data[loop].uv = (
                        ((p[i] - low[i]) / size[i]) * 0.998 + 0.001,
                        ((p[j] - low[j]) / size[j]) * 0.998 + 0.001,
                    )
                else:
                    uv.data[loop].uv = (p[i] * 1.7 + 0.5, p[j] * 1.7 + 0.5)
    return finish(o, m, b)


planes = ((1, 2), (0, 2), (0, 1))


def principal(a, c, z, axis):
    return ((z, a, c), (a, z, c), (a, c, z))[axis]


def prism(pos, coords, d, m, b=0.002, axis=1, n="Plate", rot=(0, 0, 0)):
    vs = [principal(x, y, h, axis) for h in [-d * 0.5, d * 0.5] for x, y in coords]
    length = len(coords)
    fs = [list(range(length)), list(range(length, length * 2))] + [
        (i, (i + 1) % length, (i + 1) % length + length, i + length) for i in range(length)
    ]
    o = obj(vs, fs, pos, m, b, n)
    o.rotation_euler = rot
    return o


def plate(pos, d, m, b=0.002, cut=0, axis=1, n="Armor", rot=(0, 0, 0)):
    i, j = planes[axis]
    x, y = d[i] / 2, d[j] / 2
    t = min(cut, 0.94 * x, 0.94 * y)
    p = (
        [(-x + t, -y), (x - t, -y), (x, -y + t), (x, y - t), (x - t, y), (-x + t, y), (-x, y - t), (-x, -y + t)]
        if t
        else [(-x, -y), (x, -y), (x, y), (-x, y)]
    )
    return prism(pos, p, d[axis], m, b, axis, n, rot)


def cyl(pos, r, d, m, axis=1, b=0.001, seg=24, n="Turned part"):
    p = [(r * cos(tau * i / seg), r * sin(tau * i / seg)) for i in range(seg)]
    o = prism(pos, p, d, m, b, axis, n)
    if seg > 10:
        for f in o.data.polygons:
            f.use_smooth = len(f.vertices) == 4
    return o


def lathe(pos, profile, m, axis=1, seg=32, b=0, smooth=True):
    """Closed radial section, specified as (radius, axial distance)."""
    vs = [
        principal(r * cos(tau * i / seg), r * sin(tau * i / seg), h, axis) for r, h in profile for i in range(seg)
    ]

    def idx(i, k):
        return (k % len(profile)) * seg + i % seg

    faces = [
        (idx(i, k), idx(i + 1, k), idx(i + 1, k + 1), idx(i, k + 1))
        for k in range(len(profile))
        for i in range(seg)
    ]
    return obj(vs, faces, pos, m, b, "Turned profile", smooth)


def sleeve(pos, inner, outer, depth, m, axis=1, seg=32, b=0.002):
    t = depth / 2
    return lathe(pos, [(inner, -t), (outer, -t), (outer, t), (inner, t)], m, axis, seg, b, False)


def ring(pos, r, t, m, axis=1, seg=32):
    return lathe(pos, [(r + t * cos(i * pi / 3), t * sin(i * pi / 3)) for i in range(6)], m, axis, seg)


def bolt(x, y, z, axis=1, direction=1, r=0.008):
    # Socket and hex recess share a dark seat.
    for radius, offset, material, seg in [(1.22, 0, rubber, 10), (0.96, 0.21, trim, 8), (0.53, 0.42, graphite, 6)]:
        p = [x, y, z]
        p[axis] += direction * offset * r
        cyl(p, r * radius, r * 0.29, material, axis, 0, seg, "Socket")


def strut(a, b, r, m, seg=12):
    v = Vector(b) - Vector(a)
    o = cyl(Vector(a) + v * 0.5, r, v.length, m, 2, 0, seg, "Link")
    o.rotation_euler = v.to_track_quat("Z", "Y").to_euler()
    return o


def hose(pts, rad, m, smooth=True):
    cv = bpy.data.curves.new("Flex", "CURVE")
    cv.dimensions = "3D"
    cv.bevel_depth = rad
    cv.bevel_resolution = 1
    cv.resolution_u = 4
    if smooth:
        sp = cv.splines.new("BEZIER")
        sp.bezier_points.add(len(pts) - 1)
        for point, c in zip(sp.bezier_points, pts):
            point.co = c
            point.handle_left_type = "AUTO"
            point.handle_right_type = "AUTO"
    else:
        sp = cv.splines.new("POLY")
        sp.points.add(len(pts) - 1)
        for point, c in zip(sp.points, pts):
            point.co = (*c, 1.0)
    o = bpy.data.objects.new("Harness", cv)
    scene.collection.objects.link(o)
    finish(o, m)


def stencil(label, pos, sz, m, face="front"):
    cv = bpy.data.curves.new("Stencil", "FONT")
    cv.body = label
    cv.size = sz
    cv.font = font
    cv.align_x = "CENTER"
    cv.align_y = "CENTER"
    cv.resolution_u = 2
    o = bpy.data.objects.new("Serial", cv)
    scene.collection.objects.link(o)
    o.location = pos
    o.rotation_euler = {
        "front": (pi / 2, 0, pi),
        "rear": (pi / 2, 0, 0),
        "side": (pi / 2, 0, pi / 2),
        "other": (pi / 2, 0, -pi / 2),
        "top": (0, 0, pi),
        "board": (0, 0, 0),
    }[face]
    finish(o, m)


def arc(pos, inner, outer, start, end, depth, m, axis=0, seg=16, b=0.003):
    coords = [
        (r * cos(a), r * sin(a))
        for r, angles in [(inner, range(seg + 1)), (outer, reversed(range(seg + 1)))]
        for i in angles
        for a in [start + (end - start) * i / seg]
    ]
    return prism(pos, coords, depth, m, b, axis, "Arch")


def bake(groups, use_ao):
    """Bake small contact shadows once. Moving joints cannot shadow each other."""
    # Raycast in joint space, excluding the other moving assemblies.
    solids = defaultdict(list)
    for (jo, label), obs in groups.items():
        if label not in ("Glow", "Emitter", "Ink"):
            solids[jo].extend(obs)
    trees = {}
    if use_ao:
        for jo, obs in solids.items():
            vertices = []
            polys = []
            for o in obs:
                start = len(vertices)
                xf = o.matrix_local
                vertices.extend(xf @ v.co for v in o.data.vertices)
                polys.extend(tuple(v + start for v in p.vertices) for p in o.data.polygons)
            trees[jo] = BVHTree.FromPolygons(vertices, polys)
    rays = []
    for i in range(22):
        z = math.sqrt((i + 0.5) / 22)
        r = math.sqrt(1 - z * z)
        rays.append(Vector((r * cos(i * 2.4), r * sin(i * 2.4), z)))
    for (jo, label), obs in groups.items():
        for o in obs:
            mesh = o.data
            m = o["stock"]
            mesh.materials.clear()
            mesh.materials.append(material(m))
            if label in ("Glow", "Emitter", "Glass"):
                continue
            colors = mesh.color_attributes.new(name="Tint", type="FLOAT_COLOR", domain="POINT")
            mesh.color_attributes.active_color = colors
            rgb = linear(STOCK[m][1]) if label in ("Metal", "Ink") else (1.0, 1.0, 1.0)
            tree = trees.get(jo)
            xf = o.matrix_local
            for v in mesh.vertices:
                ao = 1.0
                if tree and label != "Ink":
                    norm = (xf.to_3x3() @ v.normal).normalized()
                    basis = norm.to_track_quat("Z", "Y")
                    origin = xf @ v.co + norm * 0.001
                    for ray in rays:
                        dist = tree.ray_cast(origin, basis @ ray, 0.095)[3]
                        if dist is not None:
                            ao -= 0.65 * (1.0 - dist / 0.095) / len(rays)
                colors.data[v.index].color = (*(c * ao for c in rgb), 1.0)


def export(name, use_ao=True, link_instances=None):
    # Collapse the modelling pieces into ONE render surface per finish
    # per rigid joint. Keep the joint transforms for animation in Godot.
    bpy.ops.object.select_all(action="DESELECT")
    pieces = [o for o in scene.objects if o.type != "EMPTY"]
    for o in pieces:
        o.select_set(True)
    bpy.context.view_layer.objects.active = pieces[0]
    bpy.ops.object.convert(target="MESH")
    bpy.context.view_layer.update()
    groups = defaultdict(list)
    for o in pieces:
        groups[o.parent, STOCK[o["stock"]][0]].append(o)
    bake(groups, use_ao)
    total = 0
    for (jo, label), obs in groups.items():
        bpy.ops.object.select_all(action="DESELECT")
        for o in obs:
            o.select_set(True)
        o = obs[0]
        bpy.context.view_layer.objects.active = o
        if len(obs) > 1:
            bpy.ops.object.join()
        # Move the origin to the joint rather than the first piece.
        o.data.transform(o.matrix_local)
        o.matrix_basis = Matrix.Identity(4)
        o.name = label + ("_" + jo.name if jo else "")
        o.data.name = o.name
        o.data.calc_loop_triangles()
        total += len(o.data.loop_triangles)
        del o["stock"]
    # Re-use identical meshes at all four corners instead of exporting
    # the tyres, lugs and suspension detail four times.
    if name == "scout_wheels":
        src = scene.objects["AxleFR"]
        for code in ("FL", "RR", "RL"):
            ax = src.copy()
            scene.collection.objects.link(ax)
            ax.name = "Axle" + code
            if code[0] == "R":
                ax.location.y *= -1
            if code[1] == "L":
                ax.location.x *= -1
                ax.rotation_euler.z = pi

            def duplicate(parent, target):
                for child in parent.children:
                    copy = child.copy()
                    scene.collection.objects.link(copy)
                    copy.name = child.name.replace("FR", code)
                    copy.parent = target
                    duplicate(child, copy)

            duplicate(src, ax)
    if link_instances:
        link_instances()
    bpy.context.view_layer.update()
    print("MODEL", name, total, "unique triangles,", len(groups), "unique surfaces", flush=True)
    path = OUT / (name + ".glb")
    result = bpy.ops.export_scene.gltf(
        filepath=str(path),
        export_format="GLB",
        export_yup=True,
        export_vertex_color="ACTIVE",
        export_tangents=False,
        export_animations=False,
    )
    assert "FINISHED" in result
    mount()
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete()
