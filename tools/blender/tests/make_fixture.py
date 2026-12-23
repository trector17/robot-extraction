"""Create tiny real .blend inputs for test_review.py in one background session."""

import sys
from pathlib import Path

import bpy

folder = Path(sys.argv[-1])
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = "METRIC"
# A camera and a light are allowed outside the asset and must never appear in the GLB.
bpy.ops.object.camera_add(location=(1, 1, 3))
camera = bpy.context.object
bpy.ops.object.light_add(type="SUN")
brass = bpy.data.materials.new("Brass")
brass.diffuse_color = (0.73, 0.35, 0.06, 1)
brass.metallic = 0.75
brass.roughness = 0.24


def save(name):
    bpy.ops.wm.save_as_mainfile(filepath=str(folder / (name + ".blend")), copy=True)


save("empty")
for name, segments in (("ASSET", 20), ("LOD1", 8)):
    group = bpy.data.collections.new(name)
    scene.collection.children.link(group)
    for x in (-0.5, 0.5):
        bpy.ops.mesh.primitive_cylinder_add(vertices=segments, radius=0.25, depth=1.5, location=(x, 0, 0.75))
        ob = bpy.context.object
        ob.data.materials.append(brass)
        for parent in list(ob.users_collection):
            parent.objects.unlink(ob)
        group.objects.link(ob)
    group.hide_viewport = group.hide_render = name == "LOD1"

save("two parts")
hero = bpy.data.collections["ASSET"]
group.objects.link(hero.objects[1])
save("shared")
group.objects.unlink(hero.objects[1])
group.name = "LOD2"
save("skipped")
group.name = "LOD1"
hero.objects.link(camera)
save("camera")
hero.objects.unlink(camera)
hero.objects[0].keyframe_insert(data_path="location", frame=1)
save("animated")
