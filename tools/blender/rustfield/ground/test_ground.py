"""Run in Blender. The sole argument is a directory containing both built assets."""
from pathlib import Path
import sys

import bpy
import numpy as np


def check(filepath):
    bpy.ops.wm.open_mainfile(filepath=str(filepath.absolute()), load_ui=False)
    vegetation = filepath.stem == "dock_weeds"
    limits = (5000, 1400, 400) if vegetation else (18000, 5000, 2100)
    bounds = None
    material = None
    for name, limit in zip(("ASSET", "LOD1", "LOD2"), limits):
        collection = bpy.data.collections[name]
        collection.hide_viewport = False
        pieces = []
        triangles = 0
        for obj in collection.all_objects:
            assert obj.type == "MESH" and not obj.modifiers
            assert obj.location.length < 1e-6 and np.allclose(obj.scale, [1,1,1])
            mesh = obj.data
            assert not mesh.validate()
            material = material or obj.active_material
            assert len(mesh.materials) == 1 and mesh.materials[0] == material
            pieces.extend(tuple(v.co) for v in mesh.vertices)
            triangles += len(mesh.loop_triangles)
            if vegetation:
                assert len(mesh.color_attributes["Dye"].data) == len(mesh.vertices)
            else:
                assert len(mesh.uv_layers.active.data) == len(mesh.loops)
        points = np.array(pieces)
        assert np.isfinite(points).all()
        assert abs(points[:,2].min()) < .001
        new = np.stack([points.min(axis=0), points.max(axis=0)])
        if bounds is not None:
            assert np.allclose(new, bounds, atol=.07), (name, new, bounds)
        else:
            bounds = new
        assert 0 < triangles <= limit, (name, triangles)
        print(filepath.stem, name, triangles)
    if vegetation:
        assert not material.use_backface_culling
    else:
        images = [n.image for n in material.node_tree.nodes if n.type == "TEX_IMAGE"]
        assert len(images) == 2 and all(image.packed_file for image in images)


if __name__ == "__main__":
    for stem in ("dock_weeds", "breakers_heap"):
        check(Path(sys.argv[-1]) / (stem + ".blend"))
