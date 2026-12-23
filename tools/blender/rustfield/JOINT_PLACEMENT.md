# Rustfield joint placement checks

This optional headless scene replays the [sightline selections](PLACEMENT.md)
with all eligible studies present together. The existing audit and the
visual scenes keep their own behaviour. Nothing is installed into a raid.

## Run

Use Godot 4.8 standard at the repository root. Set `models` to the absolute
directory containing the full-detail static GLBs, apron mask and any shared
textures. Use the same models and seed list in both passes. A prior
`--sightlines` report for the same game revision can supply `poses` directly.

```sh
work=$(mktemp -d)
export XDG_DATA_HOME="$work/data" XDG_CONFIG_HOME="$work/config" XDG_CACHE_HOME="$work/cache"
nice -n 12 godot --headless --path . --import
poses="$work/poses.json"
nice -n 12 godot --headless --path . res://tests/visual/rustfield_placement_audit.tscn -- --models="$models" --out="$poses" --sightlines
nice -n 12 godot --headless --path . res://tests/visual/rustfield_joint_audit.tscn -- --models="$models" --out="$work/joint.json" --poses="$poses"
```

Append `--seeds=20417,13371337` to both scene commands for a shorter check.
The reference seed always runs first. Input is identified by SHA-256.
The runner recomputes exact anchors, physical exclusions and camera rays,
then checks that each imported mesh responds on the right private layer.
A failed control returns a nonzero exit. Route failures remain report data.

## What is measured

- Each site gets its own temporary collision layer using double-sided GLB
  triangles in the approved local frame. The generator's floor and solid
  collision stay active. The pump house retains the original allowance for
  the slab and rails below 24.5 cm, with 20 cm additional headroom tested.
- A rigid prop's oriented bounds are checked against the other studies'
  triangles. Pair counts compare occupied 2 m cells against the other
  occupied cells, the starter route, the preview robot and a 4 m wide
  pump-house access strip. Lane-to-lane overlap alone is informational.
  Hero and pilot rays are checked against the other studies as well.
- Each robot uses its `RobotBuilder` movement box. A straight sweep spans
  local Z −10 to +7.5 m, including the body length. The first test uses
  the selected X. If it fails, nearby parallel lines are checked at 20 cm
  intervals within the study window. Only the driving line can change.
- A centred half turn of a rectangular body sweeps a disk of radius half
  its diagonal. Cylinders test this volume every 0.5 m along a clear line
  and at the preview robot. Centre and perimeter support samples check for
  drops. `nearest_middle_turn` is the closest sampled pivot to local Z zero.
  The check assumes an upright body with in-place steering. It does not
  model acceleration, wheelbase, limbs, other active robots, continuous
  turning between samples or a path from spawn.

## Twelve-map result

The default set has 32 eligible studies, including eight maps with all
three. The three missing halls and the exhausted pump-house search on
seed 42 remain skipped. All **28 co-located pairs** cleared the other
studies' rigid bounds, reserved-cell and sightline checks. There were no
shared access cells and no peer blockers on the approved starter routes.
No art needed moving.

| Body and running gear | W × H × D (m) | Pivot diameter | Straight route | Pivot at centre | Pivot at all 36 stops |
| --- | --- | ---: | ---: | ---: | ---: |
| Light Frame, Scout Wheels | 1.90 × 2.05 × 1.50 | 2.421 m | 32/32 | 30/32 | 24/32 |
| Brawler Hull, Walker Legs | 2.30 × 2.75 × 1.80 | 2.921 m | 30/32 | 10/32 | 9/32 |
| Siege Body, Heavy Treads | 2.70 × 2.55 × 2.10 | 3.421 m | 23/32 | 9/32 | 3/32 |

All three bodies could pivot at all 32 preview robot positions. No failed
straight sweep was rescued by a nearby parallel line in the tested window.
The original 20 cm strip estimates and these exact-width physics sweeps
have different precision. Use the sweep to test a specific chassis.

| Site | Straight routes for starter / Brawler / Siege | Placement guidance |
| --- | --- | --- |
| Gantry | 12 / 11 / 10 of 12 | Keep large robots out of 65537. On 42 the Siege hits generated geometry and the Brawler has no sampled pivot along its lane. |
| Yard | 9 / 8 / 3 of 9 | The starter can move 0.5 m toward the approach before pivoting on 65537 and 987654321. The Siege passes only 9137, 20418 and 13371337. On those three its closest pivot is 1 m before centre. |
| Pump house | 11 / 11 / 10 of 11 | Use local Z −2 m for the Brawler's nearest pivot. On successful Siege routes the nearest pivot is −2.5 m. Seed 987654321 has a generated blocker for the Siege. |

Keep the pump house under review for heavy traffic. The actual submitted
triangles along local X −0.2 leave only about **3 cm per side** around a
straight Siege box. A small steering error could eliminate that gap. No
Brawler or Siege could pivot at the centre of a yard or pump house.

## Combined camera suggestion

Seed **13371337** has an approved service yard at hall offset (+12, +24),
yaw 0°, and an annex at district offset (−9, −10), yaw +90°. Use the whole
study transforms from the sightline report. Keep each model's existing
local orientation and hide the separate preview robots.

| Seed | Eye XYZ | Look at XYZ | Vertical FOV |
| ---: | --- | --- | ---: |
| 13371337 | (−314.111, 6, −101.858) | (−305.903, 2.42, −79.305) | 40° |
| 20417 | (−373.378, 15, −91.866) | (−341.204, 2.42, −64.868) | 47° |

The optional camera probe considers pairs within 45 m. It fits the
oriented model bounds at 16:9 and tests 21 rays against generated scenery
and the other proposal. These are suggested compositions. Objects without
collision, occlusion between samples and lighting still need visual review.
