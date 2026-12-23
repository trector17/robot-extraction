"""Packed maintenance-yard paint atlas and metre-scale geometry tools for Blender."""
import collections
import math
from pathlib import Path
import random
import tempfile

import bmesh
import bpy
from mathutils import Matrix, Vector
import numpy as np
from PIL import Image, ImageDraw, ImageFont

V = Vector
X, Y, Z = V((1, 0, 0)), V((0, 1, 0)), V((0, 0, 1))
sin, cos, pi = math.sin, math.cos, math.pi
I = Matrix.Identity(3)


def rx(a):
    return Matrix.Rotation(a, 3, X)


def ry(a):
    return Matrix.Rotation(a, 3, Y)


def rz(a):
    return Matrix.Rotation(a, 3, Z)


# Nominal sRGB, roughness, metalness, fraction of oxide and enamel loss.
FINISHES = {
    "red": ((148, 66, 41), 187, 10, .86),
    "cream": ((183, 167, 132), 194, 6, .66),
    "cyan": ((53, 100, 102), 183, 10, .73),
    "amber": ((192, 128, 48), 189, 12, .64),
    "iron": ((60, 65, 69), 181, 88, .63),
    "steel": ((109, 113, 115), 164, 130, .33),
    "rust": ((114, 61, 35), 214, 12, .93),
    "brass": ((153, 107, 58), 157, 123, .41),
    "rubber": ((37, 36, 34), 221, 0, 0),
    "black": ((23, 24, 24), 188, 4, 0),
    "glass": ((52, 78, 85), 128, 8, 0),
    "chrome": ((145, 145, 136), 126, 190, 0),
}

WHITE = "#d4c6a5"
DARK = "#242725"
YELLOW = "#c68a3a"
VERMILION = "#96462b"
FONT_PATH = Path(__file__).resolve().parents[3] / "art/barlow/BarlowCondensed-Black.ttf"


def signs(tug, regions):
    """Header plates, fleet chevrons, safety plaques and dial face, with gutters."""
    label = Image.new("RGB", (2048, 512), DARK)
    pen = ImageDraw.Draw(label)
    font = ImageFont.truetype(str(FONT_PATH), 208)

    def block(name, x, y, w, h, color=DARK):
        pen.rectangle((x, y, x+w-1, y+h-1), fill=color)
        regions[name] = (x+4, y+1540, w-8, h-8)

    def line(x, y, w, h, text, color=WHITE):
        left, top, right, bottom = font.getbbox(text)
        shape = Image.new("L", (right-left, bottom-top))
        ImageDraw.Draw(shape).text((-left, -top), text, font=font, fill=255)
        label.paste(color, (x, y, x+w, y+h), shape.resize((w, h), Image.Resampling.LANCZOS))

    block("id", 0, 0, 780, 256)
    for i in range(3):
        x = 34 + i*56
        pen.polygon([(x, 166), (x+36, 166), (x+102, 38), (x+66, 38)], fill=YELLOW)
    line(278, 37, 452, 135, "T-93" if tug else "M-08")
    line(37, 196, 697, 28, "R U S T F I E L D    /    Y A R D   O P S", YELLOW)
    block("warn", 780, 0, 756, 180, WHITE)
    pen.rectangle((798, 16, 945, 163), fill=VERMILION)
    line(855, 32, 38, 110, "!")
    line(970, 20, 530, 70, "NO TOW" if tug else "ISOLATE", DARK)
    line(972, 114, 527, 39, "AXLE DAMAGE" if tug else "BEFORE SERVICE", DARK)
    block("stripe", 780, 180, 756, 76, YELLOW)
    for x in range(810, 1490, 108):
        pen.polygon([(x, 255), (x+50, 255), (x+102, 180), (x+52, 180)], fill=DARK)
    block("company", 0, 256, 898, 168, VERMILION if tug else "#315a5d")
    line(30, 276, 840, 116, "RUSTFIELD")
    block("capacity", 0, 424, 898, 88, YELLOW)
    line(41, 441, 811, 52, "PULL  •  14 000 kg" if tug else "WATER  •  16 bar", DARK)
    block("mark", 898, 256, 638, 126, WHITE)
    line(920, 272, 491, 88, "RECOVERY" if tug else "RETURN", DARK)
    pen.polygon([(1428, 306), (1463, 306), (1463, 279), (1515, 320), (1463, 359),
                 (1463, 333), (1428, 333)], fill=VERMILION)
    block("tag", 898, 382, 638, 130, YELLOW)
    line(920, 397, 589, 53, "RF  •  093  •  D" if tug else "LOCKOUT  08", DARK)
    line(922, 465, 586, 28, "SALVAGE ONLY" if tug else "DISCHARGE LINE", DARK)
    block("dial", 1536, 0, 512, 512, WHITE)
    for i in range(81):
        a = math.radians(135 + i*270/80)
        def pt(r):
            return (1792+cos(a)*r, 256+sin(a)*r)
        color = DARK if i < 65 else VERMILION
        pen.line([pt(222), pt(178 if i % 5 == 0 else 200)], fill=color, width=6 if i % 5 else 9)
        if i % 10 == 0:
            x, y = map(int, pt(149))
            line(x-19, y-17, 38, 34, str(i//5), color)
    line(1742, 322, 100, 37, "bar", DARK)
    line(1720, 393, 144, 24, "RF  /  16", VERMILION)
    return label


def paint(tug):
    """One packed albedo/ORM pair per prop. No custom nodes required in Godot."""
    rng = np.random.default_rng(93 if tug else 8)
    rnd = random.Random(23)
    albedo = Image.new("RGB", (2048, 2048))
    orm = Image.new("RGB", (2048, 2048), (255, 202, 4))
    regions = {}

    def noise(w, h=None):
        arr = rng.random((h or w, w), dtype=np.float32)
        return np.asarray(Image.fromarray(arr).resize((512, 512), Image.Resampling.BICUBIC))

    def rgb(data):
        return Image.fromarray(np.clip(data, 0, 255).astype(np.uint8))

    depth = np.arange(512, dtype=np.float32)[:, None]/511
    for i, (name, (base, rough, metal, damage)) in enumerate(FINISHES.items()):
        u, v = i % 4 * 512, i // 4 * 512
        regions[name] = (u+7, v+7, 498, 498)
        grain = noise(512)
        mottled = noise(6)*.46 + noise(15)*.33 + noise(49)*.21
        pitted = noise(40)*.34 + noise(97)*.28 + noise(234)*.23 + grain*.15
        streak = noise(163, 8)*.54 + noise(53, 7)*.46
        scratch = Image.new("L", (512, 512))
        runoff = Image.new("L", (512, 512))
        for _ in range(54):
            a, b = rnd.randrange(512), rnd.randrange(512)
            width, height = rnd.uniform(6, 83), rnd.uniform(-16, 16)
            for j in range(rnd.choice([1, 1, 2, 3])):
                ImageDraw.Draw(scratch).line((a, b+2*j, a+width, b+height+2*j),
                                             fill=rnd.randint(70, 246), width=1)
        for _ in range(26):
            a, b = rnd.randrange(512), rnd.randint(-75, 456)
            dy = rnd.randint(33, 179)
            pen = ImageDraw.Draw(runoff)
            pen.polygon([(a-4, b), (a, b-8), (a+5, b), (a+1, b+dy)], rnd.randint(77, 182))
            pen.line([(a+6, b), (a+7, b+dy*.55)], rnd.randint(86, 169), 1)
        scars = np.asarray(scratch, dtype=np.float32)/255
        drip = np.asarray(runoff, dtype=np.float32)/255
        chips = .47*pitted + .32*mottled + .1*streak + .11*grain + .21*drip + .34*scars
        # The oxide bloom spreads wider than its exposed core. Continuous
        # rubbed metal is restricted to the chrome bearing/rod swatch.
        wear = damage * (1.16 if tug else .92)
        oxide = np.clip((chips-.702+.14*wear)*22, 0, 1) if damage else np.zeros_like(chips)
        rim = np.clip((chips-.656+.14*wear)*15, 0, 1) * (1-oxide) * wear
        contact = np.clip(scars*.91 + (pitted-.54)*1.9, 0, 1)
        bare = oxide * contact * (.09 if name == "rust" else 1)
        shade = 1 + .57*(mottled-.5) + .22*(pitted-.5) + .14*(streak-.5) + .15*(grain-.5)
        if name in ("glass", "chrome"):
            shade = .58 + .42*shade
        color = np.array(base)*shade[:, :, None]
        rust = np.array([126, 63, 33])*(.30 + .78*mottled + .68*grain)[:, :, None]
        color *= 1-(.36*rim + .23*drip*damage)[:, :, None]
        color += (scars*22)[:, :, None]
        color = color*(1-oxide[:, :, None]) + rust*oxide[:, :, None]
        color = color*(1-bare[:, :, None]) + ((76+grain*66)*bare)[:, :, None]
        # Soot drifts in from upper seams. Warm powder collects in streaks
        # around the lower edges of the UV swatches.
        smoke = np.clip((.65-mottled + .38*streak - .56*depth)*.65, 0, .36)
        grit = np.clip((.61*mottled + .23*streak + .16*grain + .34*depth - .60)*1.3, 0, .57)
        dust = (.045 + grit) * (1-.87*contact)
        if name in ("glass", "chrome", "black"):
            dust *= .44
        color *= 1-smoke[:, :, None]
        color = color*(1-dust[:, :, None]) + np.array([158,127,88])*dust[:, :, None]
        if not tug and name == "cyan":
            stain = np.clip((streak*.5 + mottled*.5 + .24*depth-.782)*10, 0, 1)
            color *= 1-stain[:, :, None]*.41
        r = rough + (grain-.5)*21 + (mottled-.5)*45 + oxide*33 + rim*42
        r = np.clip(r*(1-bare)+130*bare + dust*45, 117, 247)
        m = (metal*(1-oxide) + bare*179) * (1-dust)
        albedo.paste(rgb(color), (u, v))
        orm.paste(rgb(np.dstack([np.ones_like(m)*255, r, m])), (u, v))
    sign = np.asarray(signs(tug, regions), dtype=np.float32)
    # A dry veil across the ochre and chalk, keeping the dial legible.
    smudge = np.hstack([noise(32, 6) for _ in range(4)])
    sign *= (rng.uniform(.82, 1.06, sign.shape[:2]) - .14*np.maximum(0, smudge-.3))[:, :, None]
    sign[rng.uniform(size=sign.shape[:2]) > .986] = (100, 72, 49)
    albedo.paste(rgb(sign), (0, 1536))

    key = "T93" if tug else "M08"
    mat = bpy.data.materials.new(key + "_Salvage")
    mat.use_nodes = True
    tree = mat.node_tree
    bsdf = tree.nodes["Principled BSDF"]
    with tempfile.TemporaryDirectory() as tmp:
        for channel, image in [("Base", albedo), ("ORM", orm)]:
            path = Path(tmp) / f"{key}_{channel}.png"
            image.save(path)
            tex = tree.nodes.new("ShaderNodeTexImage")
            tex.image = bpy.data.images.load(str(path))
            tex.image.pack()
            tex.image.filepath = "//" + path.name
            tex.location = (-810, 260 if channel == "Base" else -120)
            if channel == "Base":
                tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
            else:
                tex.image.colorspace_settings.name = "Non-Color"
                split = tree.nodes.new("ShaderNodeSeparateColor")
                split.location = (-420, -60)
                tree.links.new(tex.outputs["Color"], split.inputs["Color"])
                for output, socket in [("Green", "Roughness"), ("Blue", "Metallic")]:
                    tree.links.new(split.outputs[output], bsdf.inputs[socket])
    return mat, regions


class Kit:
    """Construct independent detail levels. Bake bevels and area-weighted normals."""
    def __init__(self, lod, material, regions):
        self.lod = lod
        self.material = material
        self.regions = regions
        self.section = "Frame"
        self.parts = collections.defaultdict(lambda: [[], [], []])
        self.stamps = []

    def mesh(self, finish, vertices, faces, bevel=0):
        if self.lod:
            bevel = bevel if self.lod == 1 and bevel >= .027 else 0
        vv, ff, names = self.parts[self.section, bevel]
        k = len(vv)
        vv.extend(vertices)
        ff.extend([tuple(k+i for i in face) for face in faces])
        names.extend([finish]*len(faces))

    def box(self, finish, center, dims, b=0, rotation=I):
        verts = [V(center)+rotation @ V((x*dims[0]/2, y*dims[1]/2, z*dims[2]/2))
                 for z in (-1, 1) for x, y in [(-1,-1), (1,-1), (1,1), (-1,1)]]
        faces = [(3,2,1,0), (4,5,6,7)] + [(i, (i+1)%4, 4+(i+1)%4, i+4) for i in range(4)]
        self.mesh(finish, verts, faces, b)

    def beam(self, finish, a, b, w, depth=None, edge=0):
        d = V(b)-V(a)
        self.box(finish, (V(a)+V(b))/2, (w, depth or w, d.length), edge,
                 d.to_track_quat("Z", "Y").to_matrix())

    def sheet(self, finish, outline, start, end, axis=0, b=0):
        n = len(outline)
        vertices = [[(c,x,y), (x,c,y), (x,y,c)][axis] for c in (start,end) for x,y in outline]
        faces = [list(reversed(range(n))), list(range(n,2*n))]
        faces += [(i,(i+1)%n,n+(i+1)%n,n+i) for i in range(n)]
        self.mesh(finish, vertices, faces, b)

    def turn(self, finish, origin, axis, profile, sides=24, open_bore=False):
        """Turn a sectional profile around the supplied axis. Close the section for tubes."""
        n = max(6, round(sides*(1, .54, .32)[self.lod]))
        axis = V(axis).normalized()
        u = axis.cross(Z if abs(axis.z) < .93 else Y).normalized()
        v = axis.cross(u)
        radial = [u*cos(i*2*pi/n)+v*sin(i*2*pi/n) for i in range(n)]
        verts = [V(origin)+axis*t+ray*r for t,r in profile for ray in radial]
        faces = []
        for j in range(len(profile) if open_bore else len(profile)-1):
            a, c = n*j, n*((j+1)%len(profile))
            for i in range(n):
                k = (i+1)%n
                faces.append((a+i, a+k, c+k, c+i))
        if not open_bore:
            faces += [list(reversed(range(n))), list(range(len(verts)-n, len(verts)))]
        self.mesh(finish, verts, faces)

    def rod(self, finish, a, b, radius, n=12):
        d = V(b)-V(a)
        self.turn(finish, a, d, [(0,radius), (d.length,radius)], n)

    def ring(self, finish, at, axis, radius, wire, n=24, sides=6):
        count = max(4, sides - self.lod*2)
        self.turn(finish, at, axis, [(sin(i*2*pi/count)*wire, radius+cos(i*2*pi/count)*wire)
                                     for i in range(count)], n, True)

    def hose(self, finish, knots, r, n=8, steps=4):
        """A parallel-transported tube through Catmull-Rom control points."""
        if self.lod:
            steps, n = (2, max(5, n//2)) if self.lod == 1 else (1, max(5, n//3))
        p = list(map(V, knots))
        p = [p[0]] + p + [p[-1]]
        path = []
        for a,b,c,d in zip(p,p[1:],p[2:],p[3:]):
            for k in range(steps):
                t = k/steps
                path.append((2*b+(c-a)*t+(2*a-5*b+4*c-d)*t*t+(3*b-a-3*c+d)*t*t*t)*.5)
        path.append(p[-2])
        u = (path[1]-path[0]).orthogonal().normalized()
        verts, faces = [], []
        for i, at in enumerate(path):
            axis = (path[min(i+1,len(path)-1)]-path[max(0,i-1)]).normalized()
            u = (u-axis*u.dot(axis)).normalized()
            v = axis.cross(u)
            for j in range(n):
                verts.append(at+(u*cos(2*pi*j/n)+v*sin(2*pi*j/n))*r)
                if i:
                    a, b = i*n+j, i*n+(j+1)%n
                    faces.append((a-n,b-n,b,a))
        faces += [list(reversed(range(n))), list(range(len(verts)-n, len(verts)))]
        self.mesh(finish, verts, faces)

    def bolt(self, point, axis, r=.016, finish="steel"):
        if self.lod == 0:
            self.rod(finish, V(point)-axis*.005, V(point)+axis*r*.76, r, 6)

    def stamp(self, name, at, width, height, normal, up=Z, segments=0):
        """Map the entire plate rectangle or a circular gauge to a single face."""
        h, w, p = up*height/2, up.cross(normal)*width/2, V(at)
        corners = [(-1,-1), (1,-1), (1,1), (-1,1)]
        if segments:
            n = max(8, segments >> self.lod)
            corners = [(cos(i*2*pi/n), sin(i*2*pi/n)) for i in range(n)]
        self.stamps.append((name, corners, [p+w*x+h*y for x,y in corners]))

    def assemble(self, collection):
        assemblies = collections.defaultdict(list)
        keys = list(FINISHES)
        for (section, bevel), (verts, faces, names) in self.parts.items():
            mesh = bpy.data.meshes.new(section)
            mesh.from_pydata(verts, [], faces)
            # Carry finish ids through Blender's bevel operation as temporary face slots.
            for _ in keys:
                mesh.materials.append(self.material)
            for face, key in zip(mesh.polygons, names):
                face.material_index = keys.index(key)
            bm = bmesh.new()
            bm.from_mesh(mesh)
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
            for edge in bm.edges:
                edge.smooth = edge.calc_face_angle(0) < .70
            bm.to_mesh(mesh)
            bm.free()
            obj = bpy.data.objects.new(section, mesh)
            collection.objects.link(obj)
            assemblies[section].append(obj)
            bpy.context.view_layer.objects.active = obj
            if bevel:
                mod = obj.modifiers.new("Rolled edges", "BEVEL")
                mod.width = bevel
                mod.segments = 2 if self.lod == 0 and bevel >= .013 else 1
                mod.angle_limit = .70
                mod.harden_normals = True
                mod.material = keys.index("rust") if bevel > .02 else -1
                bpy.ops.object.modifier_apply(modifier=mod.name)
            uv = mesh.uv_layers.new()
            for poly in mesh.polygons:
                poly.use_smooth = True
                x, y, width, height = self.regions[keys[poly.material_index]]
                normal = max(range(3), key=lambda j: abs(poly.normal[j]))
                i, j = (1 if normal == 0 else 0), (1 if normal == 2 else 2)
                # Metric projection for small hardware. Larger faces contract
                # to the atlas cell, preserving texel density on nearby parts.
                pts = [mesh.vertices[mesh.loops[k].vertex_index].co for k in poly.loop_indices]
                center = poly.center
                def map_axis(index):
                    base = center[index]*.66+.384
                    offset = base - math.floor(base)
                    data = [(p[index]-center[index])*.66 for p in pts]
                    extent = max(data)-min(data)
                    if extent >= 1:
                        return [(a-min(data))/extent for a in data]
                    offset = max(-min(data), min(1-max(data), offset))
                    return [a+offset for a in data]
                for k,a,c in zip(poly.loop_indices, map_axis(i), map_axis(j)):
                    uv.data[k].uv = ((x+a*width)/2048, 1-(y+(1-c)*height)/2048)
                poly.material_index = 0
            mesh.materials.clear()
            mesh.materials.append(self.material)
            weighted = obj.modifiers.new("Area normals", "WEIGHTED_NORMAL")
            weighted.keep_sharp = True
            bpy.ops.object.modifier_apply(modifier=weighted.name)

        for name, objects in assemblies.items():
            bpy.ops.object.select_all(action="DESELECT")
            for obj in objects:
                obj.select_set(True)
            bpy.context.view_layer.objects.active = objects[0]
            if len(objects) > 1:
                bpy.ops.object.join()
            objects[0].name = collection.name + "_" + name
            objects[0].data.name = objects[0].name
        bpy.ops.object.select_all(action="DESELECT")
        if not self.stamps:
            return
        mesh = bpy.data.meshes.new("Service placards")
        verts, faces = [], []
        for _,_,points in self.stamps:
            faces.append(list(range(len(verts),len(verts)+len(points))))
            verts += points
        mesh.from_pydata(verts, [], faces)
        mesh.materials.append(self.material)
        uv = mesh.uv_layers.new()
        for poly,(key,corners,_) in zip(mesh.polygons, self.stamps):
            x, y, w, h = self.regions[key]
            for k,(a,c) in zip(poly.loop_indices, corners):
                uv.data[k].uv = ((x+w*(a+1)/2)/2048, 1-(y+h*(1-c)/2)/2048)
        collection.objects.link(bpy.data.objects.new(collection.name+"_Service placards", mesh))


def save(output, model, tug):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    material, regions = paint(tug)
    for lod, name in enumerate(("ASSET", "LOD1", "LOD2")):
        group = bpy.data.collections.new(name)
        scene.collection.children.link(group)
        kit = Kit(lod, material, regions)
        model(kit)
        kit.assemble(group)
        bpy.context.view_layer.update()
        if not lod:
            corners = [V(v) for obj in group.objects for v in obj.bound_box]
            shift = V([-(max(v[i] for v in corners)+min(v[i] for v in corners))*.5
                       for i in (0, 1)] + [0])
        for obj in group.objects:
            for vert in obj.data.vertices:
                vert.co += shift
                if -.008 < vert.co.z < .008:
                    vert.co.z = 0
            obj.data.update()
        count = sum(len(o.data.loop_triangles) for o in group.objects)
        print(name, count, "triangles", len(group.objects), "assemblies", flush=True)
        group.hide_viewport = group.hide_render = lod != 0
    bpy.context.view_layer.objects.active = None
    bpy.data.orphans_purge(do_recursive=True)
    bpy.context.preferences.filepaths.save_version = 0
    output.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(output.resolve()), compress=True)
