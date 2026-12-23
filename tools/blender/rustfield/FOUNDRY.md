# Old Foundry service yard

The T-93 is a decommissioned yard tractor with the hood stripped off,
the front reduction hub resting on cribbing and fragments of the cab
windows still in their seals. The M-08 is a water manifold with a domed
separator, isolation wheels, two pressure gauges and a sight tube.

These are static review models. Each has a floor-level origin at the
centre of its footprint, with Blender Z up and the front facing −Y.
The broken front hub and the open pipe flange are on the +X sides.
The glass fragments use an opaque reflective finish. The wheel valves,
axle and gauges are fixed in place.

| Model | Width × length × height in metres | ASSET triangles | LOD1 | LOD2 |
| --- | --- | ---: | ---: | ---: |
| yard_wreck | 2.281 × 4.611 × 2.677 | 37,568 | 10,502 | 3,756 |
| pipe_skid | 3.692 × 1.696 × 2.452 | 39,148 | 10,042 | 4,354 |

## Build the sources

Run from the game repository with Blender 4.3.2, NumPy and Pillow. The
stencils use the repository's Barlow Condensed Black font. Both materials
use one packed pair of 2048 × 2048 base colour and ORM maps per asset.
The ORM red channel is neutral. Green and blue store roughness and
metalness. All three levels share the material within the Blender file.

```sh
work=/tmp/foundry-review
kit=tools/blender/rustfield
blender -b --factory-startup -t 1 --python-exit-code 1 -P "$kit/yard_wreck.py" -- --output "$work/yard_wreck.blend"
blender -b --factory-startup -t 1 --python-exit-code 1 -P "$kit/pipe_skid.py" -- --output "$work/pipe_skid.blend"
blender -b --factory-startup -t 1 --python-exit-code 1 -P "$kit/test_service.py" -- "$work"
```

The test verifies all six collections, including the separate equipment
assemblies, packed maps, UV range, non-degenerate triangles, origins,
dimensions and progressively lower triangle counts. No camera or light
rig is saved in the sources.

Export each collection separately as binary glTF, joining static parts
into a single mesh per level. If the companion review tools are available,
these commands also check the files through Godot's editor importer.

```sh
python3 tools/blender/review.py "$work/yard_wreck.blend" --out "$work/godot" --batch-static --threads 1
python3 tools/blender/review.py "$work/pipe_skid.blend" --out "$work/godot" --batch-static --threads 1
```

## Compare the same location in Godot 4.8

The independent scene loads only `yard_wreck.glb` and `pipe_skid.glb`
from the supplied external directory. It uses the existing Rustfield
generation and weather review code, with seed 20417 and a fixed clear
afternoon. The pilot pose uses the same fixed composition as the port
study. The scene starts no raid, AI, HUD or save. These visual placements
do not alter the map's collisions or navigation.

```sh
export XDG_DATA_HOME="$work/test-data"
godot --headless --path . --import
godot --headless --path . res://tests/foundry_field_test.tscn -- --models="$work/godot"

scene=res://tests/visual/foundry_field_review.tscn
xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --audio-driver Dummy --resolution 1280x720 "$scene" -- --models="$work/godot" --dir="$work/foundry" --view=all --variant=both --gfx=high
xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --audio-driver Dummy --resolution 1280x720 "$scene" -- --models="$work/godot" --dir="$work/manifold" --view=detail --focus=skid --variant=both --gfx=high
```

Use separate output directories for the foundry, manifold and port.
They share the names `rustfield_<view>_<variant>.png`. Choose
`--view=pilot`, `hero` or `detail` for one angle. The detail view shows
the tractor unless `--focus=skid` is present. Use `--hour=15.25` to set
the daylight hour explicitly. Each pair toggles only the proposed models.

Without `--models` the headless test creates disposable GLBs matching each
footprint. Use the actual exported pair to verify their dimensions, ground
contact and batching. No generated files belong in the game repository.
