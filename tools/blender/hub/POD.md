# Public link pod 05

This opt-in study replaces one occupied chair in the frozen Pilot Bay. It starts with the orange pilot already seated. The pilot settles, watches the control, presses the amber plunger and closes their eyes. Twin cylinders drive the hood down. A separate trunnion seats the reader and the scan crosses the glass twice. A second press releases the lock.

The study supplies two independent assets. Each has a single skinned mesh, one rig and one **Pod_Link** take at each of three authored detail levels. Both share a floor origin. In Blender use metres, Z up and -Y forward. In Godot use Y up and +Z forward. Apply exactly the same transform and time to both roots. The moving parts use joint animation, including the optical scan, instrument lights and flexible leads. Playback requires no physics, IK or scripts.

| Local time | Blender frame | Useful view |
| --- | --- | --- |
| 0.0 s | 0 | Open portrait in `visor` |
| 1.0 s | 24 | Gaze down and forefinger lift in `controls` |
| 1.75 s | 42 | First press held |
| 3.17 s | 76 | Telescoping ram and intermediate hood position in `hinge` |
| 4.58 s | 110 | Reader crossing centre in `visor` |
| 5.79 s | 139 | Return pass in `hero` |
| 6.75 s | 162 | Release press |
| 9.17 s | 220 | Hood open and pilot recovering |
| 10 s | 240 | Duplicate of frame 0 for a seamless loop |

## Build and validate outside the project

Run from the repository root with Blender 4.3.2, NumPy, Pillow and the repository's Barlow Condensed fonts. The seated take reads a packed original pilot, rebakes the seated bind and adds an index joint in a **separate** file. The standing figure and its three takes stay intact. The artwork can also be built without the Godot review tools.

```sh
D="$(mktemp -d)"
SRC=tools/blender/hub
blender -b -t 1 --factory-startup --python-exit-code 1 -P "$SRC/build.py" -- --output "$D/shift_tech.blend"
blender -b -t 1 --disable-autoexec "$D/shift_tech.blend" --python-exit-code 1 -P "$SRC/pilot.py" -- --output "$D/pilot.blend"
blender -b -t 1 --disable-autoexec "$D/pilot.blend" --python-exit-code 1 -P "$SRC/seated_pilot.py" -- --output "$D/seated_pilot.blend"
blender -b -t 1 --factory-startup --python-exit-code 1 -P "$SRC/link_chair.py" -- --output "$D/link_chair.blend"
blender -b -t 1 "$D/seated_pilot.blend" --python-exit-code 1 -P "$SRC/test_pod.py" -- --chair "$D/link_chair.blend"
```

The paired Blender test samples all 241 frames at each level. It checks loop closure, rig weights, packed textures, UVs, boot and wrist stability, plunger and forefinger motion, piston alignment, instrument timing and head clearance. It also checks triangle intersections against the moving hood at 20 points across the action. For a combined render append the matching `ASSET`, `LOD1` or `LOD2` collection from each file. Keep the action already attached to each armature. Blender disambiguates their names on append.

To generate all six GLBs, point `PIPE` at the directory containing the Phase 2 `review.py`. The review tool verifies the GLB payloads and imports them in an isolated Godot 4.8 project.

```sh
for asset in link_chair seated_pilot
do
    python3 "$PIPE/review.py" "$D/$asset.blend" --out "$D/godot" --threads 1 --require-clip Pod_Link --require-filterable-uvs
done
export XDG_DATA_HOME="$D/data"
godot --headless --path . --import
godot --headless --path . res://tests/pod_field_review_test.tscn -- --models="$D/godot"
```

Omit `--models` on the test to exercise the bay, visibility and framing without art files. For visual review use the offscreen software Vulkan setup in the repository guide.

```sh
xvfb-run -a godot --path . --audio-driver Dummy --resolution 960x540 res://tests/visual/pod_field_review.tscn -- --models="$D/godot" --dir="$D/linked" --view=all --variant=both --time=4.58 --gfx=high
```

Select `aisle`, `hero`, `visor`, `controls` or `hinge`. Choose `before`, `after` or `both`. Task lights cover both versions by default. Use `--lighting=bay` to keep the stock lighting. `--frames` and `--fps` step forward from `--time` in seconds.

## Embedding the comparison

Add `res://tests/visual/pod_field_review.tscn` under a host and call `stage(models_directory)` once. Check for `OK`, select a view with `set_view(view)`, toggle the single pod with `set_proposed(enabled)` and seek both players with `pose("Pod_Link", seconds)`. The host remains active while bay simulation stays frozen. The pilot and chair are `tech` and `bench` with respective `review_asset` values `seated_pilot` and `link_chair`. Animation players are `animation` and `chair_animation`. A host swapping the independent levels must seek both incoming players to the same local time.

Neither this study nor its tests switch scenes, operate real link controls or update gameplay profiles. The floor and wall cables are fitted to this bay at staging time. The packed models contain the station-side plugs.
