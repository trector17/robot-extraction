# Old Foundry pump house

The M-08 service annex has an open vehicle aisle, two offset sliding
doors and a smaller rear gate. Four trusses sit on a 2.46 m pitch.
Separate objects hold the three side bays on each side, doors, footings,
roof, drive unit, flywheel, hoist and switchgear. Edit the assemblies
before joining them for export.

The full model measures 10.372 × 8.627 m on the ground and 7.929 m to
the top of the stack. Blender uses metres, Z up and the front facing −Y.
The footprint is centred at ground level. The finished floor is 0.20 m
above ground. The centre aisle keeps 2.20 m width and at least 3.10 m
headroom through both openings.

| Collection | Editable groups | Triangles | Visibility in the source |
| --- | ---: | ---: | --- |
| ASSET | 33 | 53,026 | Visible |
| LOD1 | 32 | 14,102 | Hidden |
| LOD2 | 30 | 6,162 | Hidden |

## Build and verify

Use Blender 4.3.2 with NumPy and Pillow. Run these commands from the
repository root. Keep all generated files outside the Godot project.

```sh
work=/tmp/annex-review
kit=tools/blender/rustfield
blender -b --factory-startup -t 1 --python-exit-code 1 -P "$kit/foundry_annex.py" -- --output "$work/foundry_annex.blend"
blender -b --factory-startup -t 1 --python-exit-code 1 -P "$kit/test_annex.py" -- "$work/foundry_annex.blend"
```

The test checks each authored level, including UVs, packed images,
triangle validity, the slab, a gap in the roof, clear approach lines
and both door leaves. Export the visible ASSET collection as
`foundry_annex.glb` and export the hidden LOD1 and LOD2 collections
separately with their original transforms. Join the static parts into
one mesh per level. With the companion review tools available, use

```sh
python3 tools/blender/review.py "$work/foundry_annex.blend" --out "$work/godot" --batch-static --threads 1
```

The annex reuses the M-08 manifold's base colour and ORM maps, including
the same control plates and Barlow stencils.
One material is sufficient for the whole building. Standalone GLBs
embed the same two 2048 × 2048 images in each file. A runtime loading
several of these models can share the textures.

## Inspect the building in Rustfield

`tests/visual/annex_field_review.tscn` loads only the annex file. It
places the front facing north, Y rotation 180°, at (−320, 0, −64) on the
seeded Old Foundry map. The centre of the opening runs along world Z.
The same generated structures, sky and weather stay in the before and
after frames. This study adds no collision or navigation. Its clear
aisle is geometric clearance for visual review.

```sh
export XDG_DATA_HOME="$work/test-data"
godot --headless --path . --import
godot --headless --path . res://tests/annex_field_test.tscn -- --models="$work/godot"
scene=res://tests/visual/annex_field_review.tscn
xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --audio-driver Dummy --resolution 1280x720 "$scene" -- --models="$work/godot" --dir="$work/annex" --view=all --variant=both --gfx=high
xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --audio-driver Dummy --resolution 1280x720 "$scene" -- --models="$work/godot" --dir="$work/inside" --view=detail --focus=inside --variant=both --gfx=high
```

The default angles show the robot on approach (`pilot`), the exterior
(`hero`) and the view into the pump house (`detail`). The last command
looks back out from inside. Use a separate output directory to preserve
both sets of `rustfield_detail_*.png` files. A host viewer can use
`set_view("inside")` directly. Without a model directory the headless
test creates a disposable open portal for placement and toggle checks.
