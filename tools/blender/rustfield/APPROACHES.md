# Rustfield steering clearance

Run this optional headless probe from the repository root with Godot 4.8
standard. Use the same isolated environment, full-detail static models and
absolute path to the sightline JSON as in [joint placement](JOINT_PLACEMENT.md).

```sh
nice -n 12 godot --headless --path . res://tests/visual/rustfield_approach_audit.tscn -- --models="$models" --poses="$poses" --out="$work/steering.json"
```

Append `--seeds=20417,13371337` for a shorter check. Seed 20417 always
runs first. This extends the joint report, with the same poses, temporary
triangle proxies and generated world collision. Unavailable sites are
skipped. Neither the game nor the visual studies load these routes.

## Reading the report

In `samples[].sites[site].steering[body]`, `approved_line` records four
checks. An empty array means clear. `nominal` reuses the
original movement box result. `lateral` adds 10 cm on each side, `yaw`
allows a heading error of ±5°, and `combined` requires both at once.
For these body proportions the furthest horizontal projections occur at
5°. A box of width W cos(5°) + D sin(5°) + 0.20 m and depth
D cos(5°) + W sin(5°) encloses the full range. This can reject a corner
that an individual orientation would miss.

- `path` is an ordered list of local [X, Z] waypoints in metres. Rotate
  them by `yaw_degrees` about Godot +Y and add `anchor`. A through route
  always joins [approved_x, −10] to [approved_x, +7.5]. A `shift` or
  `bypass` connects these same endpoints by strafing at both ends, with
  no turn in the middle. Search alternates left and right in 10 cm steps
  within ±8 m at the port and ±10 m at the foundry. A pump-house route
  outside the central ±2 m must clear the entire measured shell.
- Each leg is a single swept box against generated physical blockers,
  the study's triangles and peer studies. A sideways leg adds another
  10 cm to both depth caps to allow cross-track error during the strafe.
  The whole footprint must stay in the generation plot. A floor ray and
  navigation check sample each edge and the centre along the sweep at
  most 50 cm apart. The joint audit's slab and headroom allowances apply.
- If the direct line fails, `turnback` can supply a second option. At
  least 1 m of forward progress is required. Try the original line,
  then offsets up to 3 m, at 50 cm intervals. Stop before the closest
  prop with at least 10 cm to spare beyond a full pivot, test a cylinder
  of radius half the body diagonal plus 10 cm, then check the entire
  return to the original entry. `stop` is world XYZ, `out` and `return`
  are local. A turnback is **not** a route through. `blocked` means
  neither option was verified in this bounded search.

## Twelve-map result

The same 32 placements were eligible. Three missing halls and one
exhausted pump-house search stay excluded. The first four columns test
the approved line. Transit counts every continuous entry-to-exit route
with **both** tolerances, including detours.

| Body | Nominal | ±10 cm | ±5° | Both | Transit | Return only | Blocked |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Starter | 32 | 32 | 32 | 32 | 32 | 0 | 0 |
| Brawler | 30 | 24 | 25 | 24 | 28 | 1 | 3 |
| Siege | 23 | 13 | 13 | 9 | 21 | 7 | 4 |

- **Pump house.** All 11 starter and Brawler routes pass through. Keep
  the Siege outside. Even a single tolerance eliminates all 10 nominal
  passes. Its steering box is 3.073 m wide. On every eligible map it
  can advance from (−0.2, −10) to (−0.2, −6.5), pivot within a 3.621 m
  diameter and return. Five maps also have a connected exterior bypass.
  Strafe to X +6.8 on 9137, 310313 and 2147483647, or −6.8 on 20418
  and 13371337. Drive to Z +7.5 and strafe back to X −0.2.
- **Service yard.** Seven of nine support both heavier bodies. On
  20417, 1, 42 and 310313 shift from X +5.9 to +6.1 for Brawler or
  +6.3 for Siege. On 9137, 20418 and 13371337 keep Brawler on X −5.6
  and shift Siege to −5.7. Rejoin the original line at Z +7.5. Generated
  geometry obstructs the padded entry for both on 65537 and 987654321.
- **Port.** Ten Brawler and nine Siege routes pass. On 65537 both can
  turn back at (+7, −5.5). Avoid the padded approaches on 42 for both
  heavy bodies and on 13371337 for Siege. The entry itself is blocked.

The probe checks rounded waypoints again, including the return and pivot.
A real gantry post between clear endpoints serves as a negative control.
Failures of those controls exit nonzero. A blocked route remains evidence.

These are low-speed geometric checks. The player can strafe at fixed
heading (`player_robot.gd`, `_move`). Stop before changing direction.
No stopping distance, dynamic actors, pilot input, approach from spawn or
AI navigation is simulated. Floor support is sampled. The box follows
the physical chassis, without decorative parts or animated limbs.
