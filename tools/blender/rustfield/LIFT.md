# RF-17 handling study

`tests/visual/lift_field_review.tscn` is a separate, stationary demonstration
on the real Container Port gantry in Rustfield seed 20417. It replaces the
two static props **only in this review**. The cab stays empty. There is no
driver, vehicle simulation, navigation, gameplay collision or raid change.

## Motion

The two GLBs share the ten-second **Pallet_Lift** action at 40 samples per
second. One explicit clock drives the forklift and the loaded P-044. The
source keeps the authored wheels, cab, carriage, forged blades, pallet,
salvage, straps and packed finishes. The animated mast, its fittings and
tapered wear pads under the pallet deck are unique to the rigged variant.

| Seconds | Mechanical event |
| --- | --- |
| 0–0.40 | Blades already inside the pockets, load on ground |
| 0.40–0.90 | Forks take up 26 mm of clearance to seat on four pads |
| 0.90–4.00 | Raise the pallet 1.14 m with smooth velocity ramps |
| 4.00–5.45 | Hold the load, chassis stationary |
| 5.45–9.05 | Lower with a longer braking interval |
| 9.05–9.55 | Release the settled load without moving the truck |
| 9.55–10 | Hold at rest and loop |

Each cylinder extends 583 mm at full height. A moving sheave doubles the
stroke at the carriage. Pins on the two chains share one set of joints across
the mast. They follow a fixed vertical leg, a 132 mm radius crown and a
moving return leg. The hoses pass over adjacent guides on the same shaft.
The 19 active pitch joints bend around the sheaves. Straight sections outside
that range move with the chassis or carriage. Close detail has individual
rollers and interleaved side plates. Distant levels use lighter chain bands.

| Asset | Bones | Close triangles | Middle | Far |
| --- | ---: | ---: | ---: | ---: |
| RF-17 | 23 | 62,878 | 12,494 | 6,202 |
| P-044 | 2 | 17,326 | 3,698 | 1,902 |

## Build and check

Use Blender 4.3.2 and Godot 4.8 standard. Start with the static blends made by
[build.py](build.py) in `$source`. Keep all output outside the project.
Set `exporter` to the companion Blender review tool's `review.py`.

```sh
work=$(mktemp -d)
kit=tools/blender/rustfield
export XDG_DATA_HOME="$work/data" XDG_CONFIG_HOME="$work/config" XDG_CACHE_HOME="$work/cache"
blender -b --factory-startup -t 1 --python-exit-code 1 -P "$kit/lift_rig.py" -- --source "$source" --out "$work"
blender -b --factory-startup -t 1 --python-exit-code 1 -P "$kit/test_lift_rig.py" -- "$work"
for asset in yard_lift_rig salvage_pallet_rig
do
  python3 "$exporter" "$work/$asset.blend" --out "$work/godot" --threads 1 --require-clip Pallet_Lift
done
```

The Blender test samples the cylinder stroke, pins and pulley rotation on
all three levels. Rest and loaded meshes must clear both pockets. Lowering
the seated pallet by another 0.5 mm must create overlap at all four bearing
pads. A 0.15 mm tolerance accommodates rounding at export. This is a
kinematic check. It does not simulate load shift or hydraulic dynamics.

For an independent export select each sibling collection (ASSET, LOD1,
LOD2) with both its armature and skinned mesh. Export GLB with +Y up,
skins, normals, UVs and sampled actions. Use the asset stem without a
suffix for the close file and append `_lod1` or `_lod2` at distance.

## Run in Rustfield

Put the original port review assets alongside those six exports in
`$work/godot`. The inherited stage loads `yard_lift`, `salvage_pallet`,
`freight`, `breakers_heap` and `dock_weeds` GLBs plus `apron.png` and any
external texture folder. Setup takes the original transforms and frees
the two static counterparts. Import the project once on a fresh checkout.

```sh
godot --headless --path . --import
godot --headless --path . res://tests/visual/lift_field_test.tscn -- --models="$work/godot"
```

The test verifies real animation players, bone travel at all detail levels,
framing, matched before/after transforms and the absence of collision on the
review art. A host can call `setup(folder)`, `set_view(view)`,
`set_proposed(enabled)` and `pose("Pallet_Lift", seconds)`. Read the main
player from `animation`. Time wraps at ten seconds. The host controls playback.

Use `hero` for the original gantry composition, `pilot` for the robot view,
`detail` for a side view of the load, `mast` for the sheaves and `forks` for
the pocket openings. The inherited off-screen capture accepts `--seconds`,
with `--view=detail --focus=mast` or `--view=detail --focus=forks` for
the extra angles. Keep separate output directories for each angle and time.
