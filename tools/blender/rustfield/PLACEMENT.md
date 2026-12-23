# Rustfield placement audit

Use **20417** for the three fixed comparisons. It is the only seed in this
sample that passes all three studies. The placements are independent visual
studies. The audit adds no gameplay colliders, reservations or map edits.

## Reproduce

Use Godot 4.8 standard from the project root and the full-detail review
exports. Set `source` to the absolute GLB directory and `apron` to the
absolute path to the square RGBA apron mask. Keep the external `Textures`
folder alongside the GLBs when using shared textures.

```sh
work=$(mktemp -d)
export XDG_DATA_HOME="$work/data" XDG_CONFIG_HOME="$work/config" XDG_CACHE_HOME="$work/cache"
mkdir "$work/models"
for asset in yard_lift salvage_pallet freight breakers_heap dock_weeds yard_wreck pipe_skid foundry_annex
do
  ln -s "$source/$asset.glb" "$work/models/"
done
if test -d "$source/Textures"; then ln -s "$source/Textures" "$work/models/"; fi
ln -s "$apron" "$work/models/apron.png"
nice -n 10 godot --headless --path . --import
scene=res://tests/visual/rustfield_placement_audit.tscn
nice -n 10 godot --headless --path . "$scene" -- --models="$work/models" --out="$work/fit.json"
```

Import once on a fresh checkout. Append `--seeds=20417,42` to the last
command for a shorter run. The audit always runs the reference first and
returns nonzero on a failed control, input error or reference conflict.
Other seeds can have exclusions in a successful report.

## Starter clearance on 20417

All dimensions are metres. The starter collision box from `RobotBuilder`
is 1.90 wide, 2.05 high and 1.50 long. The table gives the widest straight
lane before and after each proposal. X is the centre of the full proposed
lane relative to the study anchor. Spare width is total across both sides.

| Study | Approach | Full passage | X | Spare |
| --- | ---: | ---: | ---: | ---: |
| Container Port | 16 → 16 | 16 → 3.8 | −6.1 | 1.9 |
| Service yard | 14 → 14 | 12.6 → 2.2 | +5.9 | 0.3 |
| Pump house | 4 → 3.8 | 4 → 2.4 | −0.2 | 0.5 |

Keep the **west side** of the port and **east side** of the yard open.
Neither has a straight centre lane. The pump house has a 2.0 m centred
strip at this resolution. Its floor stands 20 cm above the map. Any
future collision design needs both transitions and a clear aisle.

No pair of rigid props showed crossing triangle edges, including the
fork blades and pallet. All seven rigid models had level floor samples,
clear world collision boxes and clear robot preview poses. All 16 weed
origins and 81 apron samples had support.

## Fixed offsets across 12 maps

| Seed | Port | Yard | Pump house |
| ---: | --- | --- | --- |
| 20417 | clear | clear | clear |
| 0 | spawn | no hall | collision, narrow |
| 1 | clear | district edge, solid cell | collision, loot, narrow |
| 42 | narrow | road | collision, narrow |
| 9137 | spawn, narrow | skid, loot, narrow | collision, loot, narrow |
| 20416 | clear | no hall | spawn, solid cell, narrow |
| 20418 | clear | tug, skid, loot | collision |
| 65537 | narrow | tug | spawn, loot, solid cell |
| 310313 | clear | skid, loot | collision, loot, narrow |
| 13371337 | narrow | road | loot reservation |
| 987654321 | road | skid, floor, narrow | collision, narrow |
| 2147483647 | road | no hall | spawn, loot, solid cell |

The port passes 5/12 fixed placements. The yard passes 1/12 (1/9 with a
hall) and the pump house 1/12. For rejected poses, the runner also checks
the other gantry or the eight compass directions on 8 and 16 m grids
without turning the study. Only the second gantry on seeds 0 and
2147483647 passes, with 2.4 and 2.0 m lanes. The JSON records each
passing `alternative` separately from the fixed result.

The table lists principal exclusions. `hits` names props whose oriented
bounds intersect generated collision. A solid grid cell can reject a
physically clear box. A narrow lane is under 1.90 m in the test window.
On 42 and 13371337 the port lacked a straight lane before staging. On
9137 and 65537 it lost existing 5.0 m and 3.6 m lanes respectively.

## Interpreting the checks

- The runner uses the three study setup methods to read posed GLB triangles
  and builds each Rustfield map with the normal weather RNG, keep-clear
  circles and `WorldGen.build`. It verifies occupied gantry piers and
  foundry halls before querying `Robot.MOVE_MASK`.
- A rigid model needs nine walkable support samples within 2 cm of the
  floor, a ground pivot within 1 cm and clear bounds above 4 cm. The JSON
  reports measured local X/Y/Z sizes, world anchors and failed items.
- `approach` and `entry` span local Z −10 to −4.5 before and after the
  proposal. `before` and `after` continue to +7.5. Boxes include half the
  starter length at both ends. Each 20 cm strip checks world collision,
  metre-spaced floor samples and projected triangle spans at robot height.
  The pump house ignores its own sill and rails below 24.5 cm.
- Use the generation rectangles and inclusive 2 m cells from
  `scripts/deploy/world_gen.gd`. `rect_ok` normally requires free cells.
  The first gantry can span a road and reserves only free cells in its
  22 × 12 m plot. Only that gantry's own reservation is considered for
  cargo. Keep roads, bridges, slopes and other reservations clear.
- `area_open` permits roads and reserved cells. Check candidate positions
  separately against spawn, outdoor loot, crate and patrol points using
  2.5, 1.2, 2.0 and 1.5 m respectively. A future implementation would
  need to reserve routes and prop bounds before those points are chosen.
- The yard is 26 m east and 3.5 m south of its hall. Skip it when the
  generator exhausts its hall attempts. The pump house is 20 m west and
  4 m north of the district centre, where other generation can place solids.

These conservative tests can reject usable space. They do not simulate
turns, AI, larger builds, contact on every triangle, visual-only clutter,
simultaneous proposals or a route from spawn. No asset is added to a raid.

## Optional landmark search

Run the same scene with `--search` to keep the fixed report and add
`samples[].search`. Search never changes a map, moves an actor or consumes
the generator's random stream.

```sh
nice -n 10 godot --headless --path . "$scene" -- --models="$work/models" --out="$work/search.json" --search
```

`fixed` keeps a passing comparison and `missing` skips a missing landmark.
For each failed study, the first accepted trial is `candidate`. If the
bounded search runs out of trials, the status is `exhausted`. The runner
visits centres in order of squared displacement. It tries Godot Y turns
of 0°, +90°, −90° and 180° and prioritizes a near fit over maximum width.
`rejected` counts the first recorded failure on each unsuccessful trial.

| Source | Candidate grid | Offset in the report |
| --- | --- | --- |
| `port`, `port2` | ±4 m X and ±2 m Z in 1 m steps | From the indicated gantry, in generation order |
| `yard` | 2 m steps around the hall, up to 28 m X and 24 m Z | From Old Foundry Hall |
| `annex` | ±24 m and a staggered ±60 m grid around the fixed study | From Old Foundry district centre |

The annex grid uses 2 m steps. The wider pass shifts the short axis by
1 m, centring it within a cell. This can fit the same 8.63 m depth into
five cells. Every touched cell still has to pass.

Add `offset` in world axes to the named landmark. Then turn **the whole
study** by `yaw_degrees` around that new point. This includes the robot,
ground dressing and route. `candidate.anchor` is the resulting world
position rounded to millimetres. Lane X still uses the rotated local frame.

A candidate must pass the fixed checks, keep the swept starter lane within
the district and, for the annex, retain a starter-width centred path. Port
cargo must stay inside the actual crane's plot. All accepted trials are
checked again with full diagnostics. The reference also tests a rotated
placement inside the occupied hall, an incorrect gantry claim, a missing
hall and the sign of a quarter turn.

### Comparison on the same seeds

| Study | Fixed pass | With search | Narrowest accepted lane |
| --- | ---: | ---: | ---: |
| Container Port | 5/12 | 12/12 | 2.0 m |
| Service yard | 1/12 | 9/12 | 2.2 m |
| Pump house | 1/12 | 11/12 | 2.4 m |

The yard skips all three missing halls. The pump house exhausts 17,139
trials on seed 42. Most hit a solid cell or road. Leave the shell out
there. The tightest port lanes leave only 10 cm total around the starter,
so verify turning and larger chassis before considering deployment.
The fixed results matched the separate run without search exactly.

Seed **9137** illustrates three recoveries. At the first gantry the fixed
cargo would block a 5 m straight lane and overlap a spawn candidate.
The original yard and annex both intersect generated solids and crowd
loot points. These alternatives all pass independently.

| Source on 9137 | World X, Z offset | Y turn | Proposed through lane |
| --- | ---: | ---: | ---: |
| Second gantry | 0, 0 | −90° | 2.8 m |
| Old Foundry Hall | −4, +22 | −90° | 2.8 m |
| Old Foundry centre | −21, +32 | +90° | 2.4 m |

### Camera checks for visual review

Add `--sightlines` to filter the above placements for **hero and pilot
composition**. This implies `--search` and keeps all physical checks.
Use the same isolated folder and model exports.

```sh
nice -n 10 godot --headless --path . "$scene" -- --models="$work/models" --out="$work/views.json" --sightlines --seeds=20417,9137
```

The runner reads both camera origins from each study's `set_view()`. It
casts seven rays per rigid model, one to the box centre and six to points
34% of each full dimension away along its local axes. The pilot view
includes seven more to the starter body. The entire rig rotates and moves
together. Any ray meeting generated layer 1 scenery rejects that pose.
The runner checks a known solid hall and an unobstructed ray above it.

On **9137**, the first clear route still leaves a crate across the wreck.
It blocks six hero samples and three pilot samples. For review, move
the yard 2 m south to hall offset **(−4, +24)** with the same −90° turn.
The annex loses six hero samples at +90°. Use **−90°** at the same
district offset **(−21, +32)**. The port stays unchanged. All three keep
the through widths above and clear every sampled ray.

Across the 12 maps, six of the 32 physically eligible studies changed
pose for visibility (two ports, one yard and three pump houses). All 32
retained a qualifying pose. The three missing halls and the excluded
pump house on seed 42 remain skipped.

Accepted `search` entries include `sightlines` with per-view blocked counts
and ray totals. `first_obstructed` records the first otherwise eligible
pose that failed. The original physical measurements remain separate.
This screen cannot guarantee framing or visibility between sample points.
It ignores non-colliding scenery and occlusion by the review models
themselves. Inspect the final images before choosing a composition.
