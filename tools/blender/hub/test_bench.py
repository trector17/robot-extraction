"""Check an authored workbench in background Blender."""

import bpy
from mathutils import Vector


def check_level(name, budget):
    level = bpy.data.collections[name]
    assert level.hide_render == (name != "ASSET"), name
    assert level.hide_viewport == (name != "ASSET"), name
    objects = list(level.all_objects)
    assert all(obj.type == "MESH" and not obj.modifiers and obj.parent is None for obj in objects)
    points = [obj.matrix_world @ v.co for obj in objects for v in obj.data.vertices]
    low = Vector(min(p[i] for p in points) for i in range(3))
    high = Vector(max(p[i] for p in points) for i in range(3))
    assert abs(low.z) < 0.001, (name, low.z)
    assert (high - low - Vector((2.44, 0.96, 2.11))).length < 0.065, (name, low, high)
    triangles = sum(len(o.data.loop_triangles) for o in objects)
    assert 0 < triangles <= budget, (name, triangles)
    assert all(o.data.uv_layers.active and o.material_slots for o in objects)
    materials = {slot.material for obj in objects for slot in obj.material_slots}
    for key in ("Markings", "Scope", "Strip"):
        assert bpy.data.materials["Bay07_" + key] in materials
    screen = bpy.data.materials["Bay07_Scope"].node_tree.nodes["Principled BSDF"].inputs
    assert screen["Emission Strength"].default_value > 0 and screen["Emission Color"].is_linked
    textures = {node.image for mat in materials for node in mat.node_tree.nodes if node.type == "TEX_IMAGE"}
    assert len(textures) == 14 and all(image.packed_file for image in textures)
    print(name, triangles, "triangles,", len(materials), "materials,", len(textures), "embedded images")
    return materials


shared = check_level("ASSET", 37000)
assert check_level("LOD1", 8000) == shared
assert check_level("LOD2", 3000) == shared
print("Relay bench checks passed")
