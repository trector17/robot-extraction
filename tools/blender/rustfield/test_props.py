"""Run in Blender to check authored geometry and the RF-17 to P-044 fit."""
from pathlib import Path
import sys

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree


LEVELS = ("ASSET", "LOD1", "LOD2")
ROOT = Path(sys.argv[sys.argv.index("--") + 1]).resolve()


def model(filename):
    bpy.ops.wm.open_mainfile(filepath=str(ROOT / filename), load_ui=False)
    assert sorted(c.name for c in bpy.data.collections) == list(LEVELS), filename
    assert bpy.data.images and all(t.packed_file for t in bpy.data.images), filename
    meshes = {}
    previous = float("inf")
    for key in LEVELS:
        collection = bpy.data.collections[key]
        assert collection.hide_render == (key != "ASSET")
        assert collection.hide_viewport == (key != "ASSET")
        vertices, triangles = [], []
        for obj in collection.objects:
            assert obj.type == "MESH" and obj.data.uv_layers.active is not None, obj.name
            assert obj.material_slots and all(s.material for s in obj.material_slots), obj.name
            offset = len(vertices)
            vertices.extend(obj.matrix_world @ v.co for v in obj.data.vertices)
            triangles.extend(tuple(offset+i for i in f.vertices) for f in obj.data.loop_triangles)
        assert 0 < len(triangles) < previous, (filename, key, len(triangles))
        previous = len(triangles)
        low = Vector(min(v[i] for v in vertices) for i in range(3))
        high = Vector(max(v[i] for v in vertices) for i in range(3))
        assert abs(low.z) < .002, (filename, key, low)
        if filename == "freight.blend":
            assert (high - low - Vector((2.44, 6.10, 2.60))).length < .014
        print(filename, key, len(triangles), "triangles", high - low, "m")
        meshes[key] = (vertices, triangles)
    return meshes


def tree(mesh, delta):
    vertices, faces = mesh
    shift = Vector(delta)
    return BVHTree.FromPolygons([v+shift for v in vertices], faces, all_triangles=True)


lift = model("yard_lift.blend")
pallet = model("salvage_pallet.blend")
for key in LEVELS:
    fork = tree(lift[key], (0, 0, 0))
    aligned = tree(pallet[key], (0, -1.80, 0))
    assert not fork.overlap(aligned), f"{key} intersects at rest"
    # Positive control detects missing blades or pockets that have drifted.
    offset = tree(pallet[key], (.105, -1.80, 0))
    assert fork.overlap(offset), f"{key} misplaced blades did not contact a pocket wall"
    print(key, "aligned pallet clears both blades, displaced pallet hits the pocket wall")
model("freight.blend")
print("Rustfield prop checks passed")
