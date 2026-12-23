"""Check packed maintenance assets in Blender without rendering or importing them."""
from pathlib import Path
import sys

import bpy
from mathutils import Vector

ROOT = Path(sys.argv[sys.argv.index("--")+1]).resolve()


def check_model(stem, size, required):
    bpy.ops.wm.open_mainfile(filepath=str(ROOT / (stem + ".blend")), load_ui=False)
    levels = ("ASSET", "LOD1", "LOD2")
    assert sorted(c.name for c in bpy.data.collections) == list(levels)
    assert len(bpy.data.materials) == 1, stem
    assert len(bpy.data.images) == 2
    for texture in bpy.data.images:
        assert texture.packed_file and tuple(texture.size) == (2048, 2048)
    previous = 60000
    for i, key in enumerate(levels):
        collection = bpy.data.collections[key]
        assert collection.hide_render == collection.hide_viewport == (i != 0)
        pts = []
        count = 0
        for part in required:
            assert collection.objects.get(key + "_" + part), part
        for obj in collection.objects:
            assert obj.type == "MESH" and not obj.modifiers and not obj.parent, obj.name
            assert len(obj.material_slots) == 1 and obj.material_slots[0].material
            mesh = obj.data
            uv = mesh.uv_layers.active
            assert uv and all(0 <= a <= 1 for p in uv.data for a in p.uv), obj.name
            assert all(t.area > 1e-10 for t in mesh.loop_triangles), obj.name
            assert not mesh.validate(verbose=True), obj.name
            pts.extend(obj.matrix_world @ v.co for v in mesh.vertices)
            count += len(mesh.loop_triangles)
        low = Vector(min(v[a] for v in pts) for a in range(3))
        high = Vector(max(v[a] for v in pts) for a in range(3))
        assert abs(low.z) < .001, (key,low)
        assert max(abs(low[a]+high[a]) for a in (0,1)) < (.002 if i == 0 else .07), (key,low,high)
        assert (high-low-Vector(size)).length < (.01 if i == 0 else .102), (key,low,high)
        assert 0 < count < previous*.85, (stem,key,count)
        previous = count
        print(stem,key,high-low,count,"triangles",flush=True)


check_model("yard_wreck", (2.281,4.611,2.677), ("Live axles","Exposed diesel","Crushed cab"))
check_model("pipe_skid", (3.692,1.696,2.452), ("Isolation valves","Meter bridge","Header and return"))
print("Old Foundry maintenance checks passed")
