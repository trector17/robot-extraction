# Container Port ground study

The optional port review adds a broken blower, wheel, sheet metal, pipe offcuts and a bent bumper beside the freight box. Sixteen plant clusters share one mesh and one MultiMesh batch. The packed pavement mask matches the tyre spacing and tread pitch of the RF-17, the freight bay footprint, and the slab joints at this specific gantry. It is a 16 m square drawn just above the flat apron. It would need different object transforms and terrain projection at other locations.

All files are generated outside the game. The scene lives under tests, uses no collisions for the proposed assets and creates no map placements in a raid.

## Build and inspect

Run from the project root. This uses the same Blender environment as the [yard salvage models](../README.md), the M-08 service kit atlas, Python with NumPy and Pillow, and the optional shared Blender export tools. Set `yard_glbs` to the directory with the three full-detail yard review models.

```sh
work=$(mktemp -d)
export XDG_DATA_HOME="$work/profile"
kit=tools/blender/rustfield/ground
models="$work/Models"
mkdir -p "$models"
cp "$yard_glbs/yard_lift.glb" "$yard_glbs/freight.glb" "$yard_glbs/salvage_pallet.glb" "$models/"
for id in dock_weeds breakers_heap; do
  blender -b --factory-startup -t 1 --python-exit-code 1 -P "$kit/$id.py" -- --output "$work/$id.blend"
  python3 tools/blender/review.py "$work/$id.blend" --out "$models" --batch-static --threads 1
done
python3 "$kit/bake_apron.py" --out "$models/apron.png"
python3 "$kit/test_masks.py"
blender -b --factory-startup -t 1 --python-exit-code 1 -P "$kit/test_ground.py" -- "$work"
godot --headless --path . --import
godot --headless --path . res://tests/port_ground_test.tscn -- --models="$models"
xvfb-run -a -s "-screen 0 1920x1080x24" godot --path . --audio-driver Dummy --resolution 1920x1080 \
  res://tests/visual/port_ground.tscn -- --models="$models" --dir="$work/pairs" --gfx=high --variant=both
```

Use `--view=detail --closeup=heap` and a separate output directory for the scrap close-up. Run the headless test without `--models` for surface and batching checks that need no Blender files. The shader reads all four channels as linear data. R contains joint dirt and tracks, G worn yellow paint, B oil coverage and A oxide staining. Preserve RGB data even where A equals zero.

| Asset | Close | Middle | Far | Surfaces per level |
| --- | ---: | ---: | ---: | ---: |
| Breaker's heap | 17,014 | 4,766 | 1,928 | 1 |
| Weed cluster | 4,586 | 1,274 | 370 | 1 |

Triangle counts are per instance. The plant batch still submits each tuft's triangles. The regular scene shows the full assets for inspection. These figures do not measure GPU time.
