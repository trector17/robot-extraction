"""Validate the packed shell, all detail levels and the full service route in Blender."""
from pathlib import Path
import sys

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

source = Path(sys.argv[sys.argv.index("--")+1]).resolve()
bpy.ops.wm.open_mainfile(filepath=str(source), load_ui=False)
levels = ("ASSET", "LOD1", "LOD2")
assert sorted(c.name for c in bpy.data.collections) == list(levels)
assert len(bpy.data.materials) == 1 and bpy.data.materials[0].name == "M08_Salvage"
assert len(bpy.data.images) == 2
for image in bpy.data.images:
    assert image.packed_file and tuple(image.size) == (2048,2048)


def bounds(points):
    return tuple(Vector(f(v[i] for v in points) for i in range(3)) for f in (min,max))


previous = 78000
for lod, level in enumerate(levels):
    collection = bpy.data.collections[level]
    assert collection.hide_render == collection.hide_viewport == bool(lod)
    for part in ["East slider","West slider","Flywheel","Hoist","Truss 1","Truss 4",
                 "Drive unit","Plinth","Stack","Controls","Service ladder"]:
        assert collection.objects.get(level+"_"+part), (level,part)
    vertices, faces = [], []
    for obj in collection.objects:
        assert obj.type == "MESH" and not obj.parent and not obj.modifiers
        assert len(obj.material_slots)==1 and obj.material_slots[0].material
        mesh = obj.data
        uv = mesh.uv_layers.active
        assert uv and all(0<=a<=1 for p in uv.data for a in p.uv), obj.name
        assert not mesh.validate(verbose=True), obj.name
        assert all(t.area>1e-10 for t in mesh.loop_triangles), obj.name
        offset = len(vertices)
        vertices.extend(obj.matrix_world @ v.co for v in mesh.vertices)
        faces.extend(tuple(offset+i for i in t.vertices) for t in mesh.loop_triangles)
    low,high = bounds(vertices)
    assert abs(low.z)<.001 and (high-low-Vector((10.372,8.627,7.929))).length < (.292 if lod else .01)
    assert 0 < len(faces) < previous*.8, (level,len(faces))
    previous = len(faces)
    tree = BVHTree.FromPolygons(vertices,faces,all_triangles=True)
    # Full-length lines across the approach, both doorways and interior.
    # The outer columns must register as a positive control.
    for x in range(-11,12):
        for z in range(3,35):
            hit = tree.ray_cast(Vector((x*.1,-5,z*.1)),Vector((0,1,0)),10)
            assert hit[0] is None, (level,"blocked service route",hit[0])
    for x in (-3.3,3.3):
        hit = tree.ray_cast(Vector((x,-5,1.2)),Vector((0,1,0)),2)
        assert hit[0] is not None, (level,"missing slider",x)
    for y in range(-36,37,4):
        hit = tree.ray_cast(Vector((0,y*.1,1.2)),Vector((0,0,-1)),2)
        assert hit[0] is not None and .166<=hit[0].z<=.213,(level,"floor",y,hit[0])
    # The torn east roof must leave a direct path for sunlight.
    assert tree.ray_cast(Vector((2.02,-.303,3.02)),Vector((0,0,1)),6)[0] is None
    print(level, len(collection.objects),"groups",len(faces),"triangles",high-low,"m",flush=True)
print("Foundry annex and open service route passed")
