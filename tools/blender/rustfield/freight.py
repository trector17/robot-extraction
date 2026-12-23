"""Author a 6.10 m Rustfield freight container in Blender, including its paired PBR atlases."""
import argparse
import math
from pathlib import Path
import random
import sys
import tempfile

import bmesh
import bpy
from mathutils import Vector, Matrix
import numpy as np
from PIL import Image, ImageDraw, ImageFont

args = argparse.ArgumentParser()
args.add_argument("--output", type=Path, required=True)
args = args.parse_args(sys.argv[sys.argv.index("--") + 1:])
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = "METRIC"
X, Y, Z = Vector((1,0,0)), Vector((0,1,0)), Vector((0,0,1))
PI, sin, cos = math.pi, math.sin, math.cos

# Pixel bounds in the shared 2K base-colour / ORM atlas. Each face gets
# direct UVs, including the recessed faces of the corrugated wall profiles.
regions = {
    "Side": (0, 0, 2048, 864), "Door": (0, 864, 820, 864),
    "Back": (820, 864, 820, 864), "Roof": (0, 1728, 2048, 320),
}
# x, y, width, height, RGB, roughness, metal, fraction of worn finish.
samples = {
    "Rail": (1640,864,204,288, (42,65,78), 187, 20, .75),
    "Rubber": (1844,864,204,288, (24,26,25), 221, 0, 0),
    "Steel": (1640,1152,204,288, (121,120,109), 154, 133, .57),
    "Rust": (1844,1152,204,288, (94,53,32), 212, 14, .68),
    "Amber": (1640,1440,204,288, (190,123,44), 188, 9, .68),
    "Casting": (1844,1440,204,288, (69,68,63), 176, 94, .67),
}
regions.update({name: values[:4] for name, values in samples.items()})
font_path = Path(__file__).resolve().parents[3] / "art/barlow/BarlowCondensed-Black.ttf"
font = ImageFont.truetype(str(font_path), 176)
ivory = "#d9cba9"
orange = "#c99042"
dark = "#252623"


def lettering(image, xy, size, content, ink=ivory):
    x,y = xy
    w,h = size
    bounds = font.getbbox(content)
    mask = Image.new("L",(bounds[2]-bounds[0], bounds[3]-bounds[1]))
    ImageDraw.Draw(mask).text((-bounds[0], -bounds[1]), content, font=font, fill=255)
    image.paste(ink, (x,y,x+w,y+h), mask.resize((w,h), Image.Resampling.LANCZOS))


def icon(draw, x, y, scale):
    for i in range(3):
        points = [(x+(i*63+u)*scale,y+v*scale) for u,v in [(0,152),(42,152),(111,0),(69,0)]]
        draw.polygon(points,fill=orange)


def printed_panel(section, w, h, color):
    im = Image.new("RGB",(w,h), color)
    pen = ImageDraw.Draw(im)
    def label(x,y,width,height,content,ink=ivory):
        lettering(im,(x,y),(width,height),content,ink)
    if section == "Side":
        icon(pen,118,257,1.29)
        label(459,253,1160,197,"RUSTFIELD")
        label(468,479,1070,56,"SALVAGE   &   RECOVERY",orange)
        # Leave the stamp clear of the louvred vent on the corner post.
        label(212,105,330,43,"RFYU  205117  4")
        label(213,159,99,31,"22G1")
        for j in range(5):
            x = 1695 + j*46
            pen.polygon([(x,664),(x+24,664),(x+56,606),(x+32,606)],fill=ivory)
        label(1695,685,230,36,"PORT  /  06")
        for x in [430,1430]:
            pen.rectangle((x,730,x+164,777),fill=orange)
            label(x+10,739,144,26,"FORK HERE",dark)
        # Slashed orange corners make the stack legible through dust.
        for i in range(3):
            x = 1630 + i*105
            pen.polygon([(x,39),(x+63,39),(x+149,215),(x+86,215)],fill=orange)
    if section == "Door":
        icon(pen,156,117,.553)
        label(139,228,160,33,"RUSTFIELD")
        label(496,111,191,42,"RFYU 205117 4")
        label(496,171,81,35,"22G1")
        pen.rectangle((494,268,678,431),fill=dark)
        for i,line in enumerate(["MAX   30 480 kg","TARE   2 240 kg","NET    28 240 kg","VOL     33.2 m³"]):
            label(505,279+38*i,159,20,line)
        pen.polygon([(210,323),(288,401),(210,479),(132,401)],fill=ivory)
        pen.polygon([(210,330),(281,401),(210,472),(139,401)],fill=orange)
        label(199,356,22,78,"!",dark)
        pen.rectangle((132,646,291,739),fill=ivory)
        label(142,654,137,23,"CAUTION",dark)
        label(142,692,136,15,"OPEN RIGHT FIRST",dark)
        for i in range(19):
            x = 500 + i*9
            pen.rectangle((x,682,x+3+(i*11)%5,730),fill=ivory)
        label(501,740,169,14,"DEPOT   •   RF-06")
    if section == "Back":
        icon(pen,106,157,1.15)
        label(415,154,295,185,"06",orange)
        label(108,397,588,119,"RUSTFIELD")
        label(115,550,556,48,"C O N T A I N E R    P O R T")
    if section == "Roof":
        label(189,78,682,137,"RFYU 205117 4")
    return im


def atlas_pair():
    base = Image.new("RGB",(2048,2048))
    orm = Image.new("RGB",(2048,2048))
    rng = np.random.default_rng(205117)
    random_marks = random.Random(117)
    for name,(x,y,w,h) in regions.items():
        rgb,rough,metal,wear = samples.get(name, (0,0,0,0,(46,75,93),187,9,.83))[4:]
        def noise(cols, rows):
            a = rng.random((rows,cols),dtype=np.float32)
            return np.asarray(Image.fromarray(a).resize((w,h), Image.Resampling.BICUBIC))

        raw = np.asarray(printed_panel(name,w,h,rgb),dtype=np.float32)
        # Chipped edges, rust runoff from the upper rail and abrasion below.
        big = noise(18,13)*.62 + noise(54,28)*.38
        grit = noise(w,h)
        fine = noise(w//6,h//6)*.6 + noise(w//3,h//3)*.4
        drip = noise(w//7,5)*.64 + noise(w//21,8)*.36
        t = np.linspace(0,1,h,dtype=np.float32)[:,None]
        edge = np.maximum(np.exp(-t*12),np.exp((t-1)*8))
        base_wear = big*.26 + fine*.43 + grit*.16 + drip*.15
        pits = base_wear + edge*.17
        scratches = Image.new("L",(w,h))
        pen = ImageDraw.Draw(scratches)
        for _ in range(max(15, w//9)):
            px = random_marks.randrange(w)
            py = int(random_marks.choice([random_marks.uniform(0,1),random_marks.uniform(.63,1)])*h)
            run = random_marks.uniform(.005,.084)*w
            angle = random_marks.uniform(-.19,.19)
            for n in range(random_marks.choice([1,1,1,2,3])):
                pen.line((px,py+n*4,px+run,py+n*4+angle*run),
                         fill=random_marks.randrange(45,156),width=random_marks.choice([1,1,2,3]))
        pits += np.asarray(scratches,dtype=np.float32)/255
        if name in ("Side","Back","Door"):
            # Accents fall on the welds just inside the structural frame.
            pits += .09*(np.exp(-np.abs(t-.075)*60)+np.exp(-np.abs(t-.927)*60))
        # The intact enamel has a cool, chalked cast. Keep the broad
        # oxide halo darker than the narrow scratches on the locking gear.
        oxide = np.clip((pits-.666)*19,0,1) * min(1,wear*1.9)
        bloom = np.clip((pits-.618)*13,0,1) * wear * (1-oxide)
        rubbed = np.asarray(scratches,dtype=np.float32)/255
        bare = np.clip((pits-.752)*19,0,1) * np.clip(2*rubbed+.43*edge,0,1) * wear
        run_off = np.clip((drip-.553)*3.8,0,1)*edge*wear
        grunge = (big-.5)*.42 + (drip-.5)*.22 + (grit-.5)*.16 - edge*.17
        raw *= (1+grunge-.28*bloom)[:,:,None]
        raw = raw*(1-run_off[:,:,None]) + np.array([112,59,32])*run_off[:,:,None]
        corrosion = np.array([126,64,32])*(.52+grit[:,:,None]*.84)
        raw = raw*(1-oxide[:,:,None])+corrosion*oxide[:,:,None]
        raw = raw*(1-bare[:,:,None])+np.array([111,103,88])*bare[:,:,None]
        # Dry earth kicks up from the sill. The shoulder below the roof
        # stays smoke-stained, with darker trails following the corrugations.
        dirt = .55*big + .23*drip + .22*fine
        if name in ("Side","Back","Door"):
            dust = np.clip((dirt + .43*t**3 - .57)*1.3, 0, .60)
            soot = np.clip((drip + .42*big - .48)*.68,0,.33)*np.exp(-t*5)
            raw *= (1-soot)[:,:,None]
        elif name == "Roof":
            dust = np.clip((dirt-.25)*.97, 0, .55)
        else:
            dust = np.clip((dirt-.34)*.82, 0, .36)
        dust = (.035+dust)*(1-bare)
        raw = raw*(1-dust[:,:,None]) + np.array([160,129,91])*dust[:,:,None]
        roughness = rough + (fine-.5)*55 + oxide*39 + dust*52
        roughness = np.clip(roughness*(1-bare)+126*bare, 123, 247)
        metallic = (metal*(1-oxide)+bare*177)*(1-dust)
        packed = np.dstack([np.full_like(fine,255),roughness,metallic])
        base.paste(Image.fromarray(raw.clip(0,255).astype("uint8")),(x,y))
        orm.paste(Image.fromarray(packed.clip(0,255).astype("uint8")),(x,y))
    return base,orm


def make_material():
    mat = bpy.data.materials.new("Rustfield • RFYU 205117")
    mat.use_nodes = True
    graph = mat.node_tree
    p = graph.nodes["Principled BSDF"]
    with tempfile.TemporaryDirectory() as temp:
        for i,im in enumerate(atlas_pair()):
            path = Path(temp) / ("port_orm.png" if i else "port_enamel.png")
            im.save(path)
            tex = graph.nodes.new("ShaderNodeTexImage")
            tex.location = (-710,-310 if i else 250)
            tex.image = bpy.data.images.load(str(path))
            if i:
                tex.image.colorspace_settings.name = "Non-Color"
            tex.image.pack()
            tex.image.filepath = "//"+path.name
            if not i:
                graph.links.new(tex.outputs["Color"],p.inputs["Base Color"])
            else:
                split = graph.nodes.new("ShaderNodeSeparateColor")
                split.location = (-406,-240)
                graph.links.new(tex.outputs["Color"],split.inputs["Color"])
                graph.links.new(split.outputs["Green"],p.inputs["Roughness"])
                graph.links.new(split.outputs["Blue"],p.inputs["Metallic"])
    return mat


def uv(section, point, normal):
    px,py,w,h = regions[section]
    x,y,z = point
    if section == "Side":
        u,v = .5 + math.copysign(1,x)*y/6.1, z/2.6
    elif section in ("Door","Back"):
        u,v = .5 + (x if section == "Door" else -x)/2.44, z/2.6
    elif section == "Roof":
        u,v = .5 + y/6.1, .5 + x/2.44
    else:
        axis = max(range(3),key=lambda j:abs(normal[j]))
        u = .5 + (y/6.1 if axis == 0 else x/2.44)
        v = (.5 + y/6.1) if axis == 2 else z/2.6
    return ((px+4+u*(w-8))/2048, 1-(py+4+(1-v)*(h-8))/2048)


class Fabrication:
    """Solid steel parts grouped by edge radius, then joined by assembly."""
    tags = list(regions)

    def __init__(self, detail):
        self.detail = detail
        self.pieces = {}

    def shape(self, tag, verts, faces, radius=0):
        if self.detail:
            radius = 0
        vv,ff,tt = self.pieces.setdefault(radius,([],[],[]))
        offset = len(vv)
        vv.extend(verts)
        ff.extend(tuple(j+offset for j in face) for face in faces)
        tt.extend([tag]*len(faces))

    def box(self, tag, center, size, radius=0, rotation=Matrix.Identity(3)):
        verts = [Vector(center)+rotation@Vector((x*size[0]/2,y*size[1]/2,z*size[2]/2))
                 for z in (-1,1) for x,y in [(-1,-1),(1,-1),(1,1),(-1,1)]]
        faces = [(3,2,1,0),(4,5,6,7)] + [(i,(i+1)%4,4+(i+1)%4,i+4) for i in range(4)]
        self.shape(tag,verts,faces,radius)

    def cylinder(self,tag,center,axis,length,r,n=12):
        n = n if not self.detail else 6
        u = axis.orthogonal().normalized()
        v = axis.cross(u)
        verts = [Vector(center)+axis*d*length*.5+(u*cos(i*2*PI/n)+v*sin(i*2*PI/n))*r
                 for d in (-1,1) for i in range(n)]
        faces = [list(reversed(range(n))),list(range(n,n*2))]
        faces.extend((i,(i+1)%n,(i+1)%n+n,i+n) for i in range(n))
        self.shape(tag,verts,faces)

    def sheet(self,tag,center,across,up,out,width,height,pitch_count,depth):
        # Folded sheet skin. Independent backplate closes the whole interior.
        start = Vector(center)-across*width*.5-up*height*.5
        edges = []
        for i in range(pitch_count):
            for k,j in [(0,0),(.14,1),(.61,1),(.75,0)]:
                edges.append(start+across*((i+k)*width/pitch_count)+out*(j*depth))
        edges.append(start+across*width)
        count = len(edges)
        verts = edges+[p+up*height for p in edges]
        faces = [(i,i+1,i+count+1,i+count) for i in range(count-1)]
        if across.cross(up).dot(out)<0:
            faces = [tuple(reversed(f)) for f in faces]
        self.shape(tag,verts,faces)

    def commit(self,name,collection,mat):
        final = bmesh.new()
        for radius,(verts,faces,tags) in self.pieces.items():
            # Radius per stock thickness keeps the small hinge bevels from
            # constraining the cast corners.
            new = [final.verts.new(v) for v in verts]
            fs = []
            for ids,tag in zip(faces,tags):
                f = final.faces.new([new[i] for i in ids])
                f.material_index = self.tags.index(tag)
                fs.append(f)
            if not radius:
                continue
            edges = {e for f in fs for e in f.edges if e.calc_face_angle(0)>.79}
            bmesh.ops.bevel(final,geom=list(edges),offset=radius,segments=2 if radius>.006 else 1,
                            clamp_overlap=True,affect="EDGES")
        mesh = bpy.data.meshes.new(name)
        final.to_mesh(mesh)
        final.free()
        mesh.materials.append(mat)
        coords = mesh.uv_layers.new()
        for face in mesh.polygons:
            tag = self.tags[face.material_index]
            for k in face.loop_indices:
                v = mesh.vertices[mesh.loops[k].vertex_index].co
                coords.data[k].uv = uv(tag,v,face.normal)
            face.material_index = 0
        mesh.update()
        obj = bpy.data.objects.new(collection.name+"_"+name,mesh)
        collection.objects.link(obj)
        self.pieces.clear()

    def shell(self):
        # Wall creases terminate behind the top and bottom frame rails.
        self.box("Rail",(0,0,1.292),(2.294,5.822,2.474))
        for s in [-1,1]:
            if self.detail==2:
                self.box("Side",(s*1.174,0,1.298),(.037,5.866,2.39))
            else:
                self.sheet("Side",(s*1.155,0,1.30),Y,Z,X*s,5.855,2.398,18,.046)
            for z in [.083,2.533]:
                self.box("Rail",(s*1.156,0,z),(.119,5.931,.139 if z<1 else .118),.008)
            for t in [-1,1]:
                self.box("Rail",(s*1.145,t*2.963,1.305),(.14,.163,2.458),.008)
                for z in [.071,2.529]:
                    self.box("Casting",(s*1.137,t*2.955,z),(.166,.19,.142),.011)
                    if self.detail==0:
                        # Dark recessed twist-lock slots on three exposed faces.
                        self.box("Rubber",(s*1.219,t*2.953,z),(.006,.102,.059),.002)
                        self.box("Rubber",(s*1.136,t*3.049,z),(.077,.006,.062),.002)
                        if z>1:
                            self.box("Rubber",(s*1.136,t*2.958,2.598),(.068,.106,.007),.003)
                if self.detail<2:
                    self.box("Amber",(s*1.215,t*2.962,2.246),(.006,.107,.328))
                    self.box("Amber",(s*1.215,t*2.962,.329),(.006,.104,.19))
                    self.box("Rust",(s*1.205,t*2.868,1.31),(.017,.027,2.327))
                if self.detail==0:
                    self.box("Casting",(s*1.207,t*2.649,2.296),(.013,.204,.103),.004)
                    for i in range(3):
                        self.box("Rubber",(s*1.215,t*2.649,2.266+.03*i),(.008,.165,.013))
                    for dz in [-.047,.047]:
                        self.cylinder("Steel",(s*1.216,t*2.649,2.296+dz),X,.013,.011,6)
            for y in [-1.52,1.452]:
                self.box("Amber",(s*1.214,y,.086),(.01,.337,.117),.004)
                self.box("Rubber",(s*1.22,y,.086),(.005,.301,.087),.002)
        for y in [-2.967,2.967]:
            self.box("Rail",(0,y,.077),(2.181,.143,.113),.007)
            self.box("Rail",(0,y,2.524),(2.18,.151,.126),.008)
        if self.detail==2:
            self.box("Back",(0,2.989,1.3),(2.162,.068,2.363))
            self.box("Roof",(0,0,2.523),(2.254,5.867,.063))
        else:
            self.sheet("Back",(0,2.961,1.3),X,Z,Y,2.165,2.364,8,.059)
            self.sheet("Roof",(0,0,2.543),Y,X,Z,5.875,2.245,22,.029)
        if not self.detail:
            for y in [-1.52,1.452]:
                self.box("Casting",(0,y,.047),(2.311,.333,.066),.006)
            for i in range(11):
                self.box("Rail",(0,-2.70+i*.54,.045),(2.342,.087,.08),.005)

    def doors(self):
        # Horizontal recesses are folded into the two leaves. The frame and
        # hinges remain separate pieces so weather seals are visible in profile.
        self.box("Rubber",(0,-2.912,1.298),(2.17,.056,2.358))
        for side in [-1,1]:
            self.box("Door",(side*.535,-2.949,1.294),(.996,.023,2.263),.004)
            if self.detail<2:
                self.sheet("Door",(side*.535,-2.961,1.295),Z,X,-Y,2.251,.985,5,.014)
                for x in [.045,1.023]:
                    self.box("Rail",(side*x,-2.967,1.299),(.045,.031,2.28),.004)
                for z in [.181,2.403]:
                    self.box("Rail",(side*.536,-2.968,z),(.996,.036,.051),.003)
                for z in [.304,.958,1.686,2.284]:
                    self.box("Steel",(side*1.019,-2.997,z),(.205,.035,.073),.005)
                    self.cylinder("Casting",(side*1.108,-3.008,z),Z,.151,.032)
                    if not self.detail:
                        for j in [-1,1]:
                            self.cylinder("Rust",(side*1.108,-3.008,z+j*.051),Z,.036,.036)
                        for x in [.967,1.032,1.169]:
                            self.cylinder("Steel",(side*x,-3.023,z),Y,.03,.014,6)
            for slot in [.175,.907]:
                x = side*slot
                self.cylinder("Steel",(x,-3.001,1.299),Z,2.339,.019,12)
                if self.detail==2:
                    continue
                for z in [.161,.711,1.517,2.112,2.431]:
                    self.box("Casting",(x,-2.988,z),(.117,.035,.086),.004)
                    self.cylinder("Steel",(x,-3.001,z),Z,.071,.027,10)
                    if not self.detail:
                        for dx in [-.047,.047]:
                            self.cylinder("Steel",(x+dx,-3.014,z),Y,.027,.01,6)
                for z in [.14,2.45]:
                    self.box("Rust",(x,-3.01,z),(.105,.05,.098),.005)
                    self.box("Steel",(x,-3.019,z),(.152,.033,.035),.004)
                # A steel handle folds toward the middle of either leaf. The
                # paired ratchets sit on a keeper with a tamper seal.
                d = side if slot<.5 else -side
                z = .932 if slot<.5 else 1.035
                self.cylinder("Rust",(x,-3.001,z),Z,.089,.034,10)
                self.box("Steel",(x+d*.167,-3.027,z),(.353,.019,.039),.006)
                self.box("Casting",(x+d*.213,-2.994,z),(.078,.044,.148),.004)
                self.box("Amber",(x+d*.214,-3.038,z),(.047,.02,.118),.004)
                if not self.detail:
                    self.cylinder("Casting",(x+d*.214,-3.044,z+.036),Y,.012,.013,6)
                    self.box("Rubber",(x+d*.312,-3.028,z),(.083,.028,.045),.003)
                    self.box("Rust",(x+d*.214,-3.041,z-.071),(.018,.015,.08),.003)


material = make_material()
for level,name in enumerate(["ASSET","LOD1","LOD2"]):
    collection = bpy.data.collections.new(name)
    scene.collection.children.link(collection)
    build = Fabrication(level)
    build.shell()
    build.commit("Welded frame",collection,material)
    build.doors()
    build.commit("Door leaves",collection,material)
    collection.hide_render = collection.hide_viewport = level != 0
    print(name, sum(len(obj.data.loop_triangles) for obj in collection.objects), "triangles")
args.output.parent.mkdir(parents=True,exist_ok=True)
bpy.context.preferences.filepaths.save_version=0
bpy.ops.wm.save_as_mainfile(filepath=str(args.output),compress=True)
