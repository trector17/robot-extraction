"""Wind-bent volunteer plants and broken aggregate on the margins of Rustfield."""
import argparse
from math import cos, sin, tau
from pathlib import Path
from random import Random
import sys

import bpy
import numpy as np
from mathutils import Vector as V

UP = V((0, 0, 1))


def tint(code):
    return V([((int(code[i:i+2], 16) / 255 + .055) / 1.055) ** 2.4 for i in (0, 2, 4)])


def at(a):
    return V((cos(a), sin(a), 0))


class Patch:
    """One two-sided opaque surface. Leaves taper to real points at every detail level."""
    def __init__(self, level):
        self.lod = level
        self.points, self.colors, self.faces = [], [], []

    def vertex(self, v, c):
        self.points.append(tuple(v))
        self.colors.append((*c, 1.0))
        return len(self.points) - 1

    def leaf(self, start, direction, height, run, width, color, curved, tilt, count, folded=True):
        forward, side = at(direction), at(direction + tau * .25)
        old = []
        for i in range(count + 1):
            u = i / count
            bend = u * (.35 + .65 * u)
            h = u * height + curved * (u - u*u)
            p = start + UP * h + forward * (run * bend) + side * (tilt * sin(u * 4.2) * run)
            tone = color * (.31 + .66 * u) + tint("7b5535") * (.13 * (1-u))
            if i == count:
                tip = self.vertex(p, color * 1.04 + tint("b29668") * .11)
                self.faces.extend((a, b, tip) for a,b in zip(old, old[1:]))
                return
            w = width * (.4 + .75 * sin(.46 + u * 2.5))
            twist = side * cos(u * 1.6) + forward * sin(u * 1.6)
            row = [self.vertex(p - twist * w, tone)]
            if folded:
                row.append(self.vertex(p + forward * w * .42, tone * 1.23))
            row.append(self.vertex(p + twist * w, tone * .81))
            if old:
                for j in range(1, len(row)):
                    self.faces.append((old[j-1], old[j], row[j], row[j-1]))
            old = row

    def stone(self, p, w, d, h, c, rng, sides=6):
        base = rng.uniform(0, tau)
        skirt, cap = [], []
        for i in range(sides):
            direction = i * tau / sides + rng.uniform(-.18, .18)
            local = at(base) * (w * cos(direction)) + at(base+tau/4) * (d * sin(direction))
            shade = c * rng.uniform(.43,.78)
            skirt.append(self.vertex(p + local * rng.uniform(.89,1.1), shade * .31))
            cap.append(self.vertex(p + local * rng.uniform(.61,.91) + UP * h * rng.uniform(.4, .84), shade))
        apex = self.vertex(p + UP*h + at(base)*w*.16, c*1.21)
        for i in range(sides):
            j = (i+1)%sides
            self.faces.extend(((skirt[i],skirt[j],cap[j],cap[i]), (cap[i],cap[j],apex)))
        self.faces.append(tuple(reversed(skirt)))

    def grass(self, p, size, seed):
        # Retain the same leading blades for all levels, thin the undergrowth last.
        rng = Random(seed)
        for j in range((32,16,7)[self.lod]):
            a = j * 2.39996 + seed
            base = p + at(a)*rng.uniform(.005,.046)
            dry = rng.choice(("94663d", "ac8a51", "676440", "776343", "897b4b", "b49968"))
            height = size * (.88 if j < 2 else rng.uniform(.13,.90))
            self.leaf(base,a,height,size*rng.uniform(.21,.67),rng.uniform(.006,.013)*(1+.25*self.lod),
                      tint(dry),size*rng.uniform(.07, .79),.13,(5,3,2)[self.lod],not self.lod)
        for j in range((5,3,1)[self.lod]):
            direction = j*1.4+seed
            sway = at(direction)*.077 + V((.042,.018,0))
            stalk = p + sway + UP * (size*(1.32-.145*j))
            color = tint("ac895b")
            # Thin triangular stems, with copper-coloured dry seed heads.
            low, high = [], []
            for n in range(3):
                a = at(n*tau/3)
                low.append(self.vertex(p + a*.003, color*.18))
                high.append(self.vertex(stalk + a*.0019, color))
            self.faces.extend((low[n-1], low[n], high[n], high[n-1]) for n in range(3))
            for i in range((8,5,3)[self.lod]):
                self.leaf(stalk-UP*(.059*i/(8,5,3)[self.lod]), direction+i*2.4,.034,.018,
                          .005,tint("ba975c"),.0,.0,2,False)

    def rosette(self, p, seed):
        rng = Random(seed)
        for j in range((17,11,6)[self.lod]):
            a = 2.39996*j + seed
            start = p + at(a)*.013
            green = tint(rng.choice(("7c7a52","84835e","616643","5d6243","926f43")))
            self.leaf(start,a,.074+.15*(1-(j%6)/6),.05+.13*((j%6)/6),
                      .019,green,.21,.11,(5,3,2)[self.lod],self.lod<2)

    def build(self):
        clusters = [(-.167,.048,.371),(.171,.004,.25),(-.379,-.042,.176),(.32,.038,.184)]
        for i, (x,y,h) in enumerate(clusters):
            self.grass(V((x,y,.0)),h,9131+i)
        self.rosette(V((.031,-.071,0)),801)
        self.rosette(V((.256,.082,0)),909)
        # Two bent blades at opposite edges keep the outline at grazing angles.
        for i in (-1, 1):
            root = V((.018 * i,.053 * i,0))
            self.leaf(root, i*tau/4, .123, .217, .014, tint("8d804a"), .36, .11,
                      (6,4,3)[self.lod], not self.lod)
        rng = Random(5372)
        for i in range((57,26,10)[self.lod]):
            x = rng.uniform(-.54,.54)
            y = rng.uniform(-.145,.145)
            w = rng.uniform(.022,.071) * (1 if i < 10 else .49)
            c = tint(rng.choice(("93806a","896c53","7e7260","6b635a","694936","715444","a2967c")))
            self.stone(V((x,y,0)),w,w*rng.uniform(.45,.92),w*rng.uniform(.37,.87),c,rng,5)

    def write(self, folder, material):
        mesh = bpy.data.meshes.new("Dock weeds " + folder.name)
        mesh.from_pydata(self.points,[],self.faces)
        if mesh.validate():
            raise ValueError("Invalid geometry " + folder.name)
        mesh.update()
        colors = mesh.color_attributes.new(name="Dye",type="FLOAT_COLOR",domain="POINT")
        colors.data.foreach_set("color",np.asarray(self.colors,np.float32).ravel())
        mesh.materials.append(material)
        folder.objects.link(bpy.data.objects.new(mesh.name,mesh))
        print(folder.name, len(mesh.loop_triangles), "triangles")


def save(path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    m = bpy.data.materials.new("Dry reeds and stone")
    m.use_nodes = True
    m.use_backface_culling = False
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = .92
    color = m.node_tree.nodes.new("ShaderNodeVertexColor")
    color.layer_name = "Dye"
    color.location = (-350,120)
    m.node_tree.links.new(color.outputs["Color"],bsdf.inputs["Base Color"])
    for level, name in enumerate(("ASSET","LOD1","LOD2")):
        collection = bpy.data.collections.new(name)
        scene.collection.children.link(collection)
        patch = Patch(level)
        patch.build()
        patch.write(collection,m)
        collection.hide_render = collection.hide_viewport = level > 0
    path.parent.mkdir(exist_ok=True,parents=True)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(path.absolute()),compress=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", required=True, type=Path)
    save(parser.parse_args(sys.argv[sys.argv.index("--")+1:]).output)
