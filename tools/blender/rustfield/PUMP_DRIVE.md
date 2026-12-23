# Driving through pump house M-08

The [steering study](APPROACHES.md) checks space for the hull. It allows a
raised tread plate under the robot. To find out whether the wheels and
legs can actually climb it, this separate scene runs the starter and
Brawler under gravity on Rustfield seed 20417.

## Reproduce the test

Use Godot 4.8 standard at the repository root. Set `models` to an absolute
directory containing the exported `foundry_annex.glb` and its textures.
Start with a fresh output path outside the project.

```sh
work=$(mktemp -d)
export XDG_DATA_HOME="$work/data" XDG_CONFIG_HOME="$work/config" XDG_CACHE_HOME="$work/cache"
nice -n 12 godot --headless --path . --import
nice -n 12 godot --headless --single-threaded-scene --path . --fixed-fps 60 res://tests/visual/pump_house_drive.tscn -- --models="$models" --out="$work/drives.json"
```

Expect 24 records and zero failed assertions. Two records are controls.
The detailed mesh is **expected to stop the starter**. If the art or
locomotion changes, check the actual result before updating that expectation.

## Route and collision

The 17 m run starts at X −0.20 m, Z −9.75 m, in the coordinates of the
staged room and finishes at Z +7.25 m. In the opposite direction the
robot faces the other door and drives forward. After settling, each run
records 481 poses spanning eight seconds at 60 Hz. A PlayerRobot subclass
supplies stick input and calls the existing locomotion, gravity, camera
and arm code. It ramps up to a requested 3.15 m/s and eases to a stop.
Yaw stays fixed. At an angle the driver strafes to hold a straight line.

| Probe | Result in this build |
|---|---|
| Original map collision, no added room collision | Starter reaches the far mark. |
| Full room triangles, both sides | Starter stops at Z −4.859 m at the sill. The controller reports 342 steep slide contacts with the study geometry. |
| Simplified threshold and retained shell | Both chassis cross both ways in all 20 headset runs. |

For the last probe, skip each triangle entirely below 24.5 cm. Use a
4.40 m wide convex drive strip in the centre. The deck sits 20.4 cm
above grade to Z ±3.74 m, then slopes to 5 cm below grade at ±4.32 m.
The slopes cross grade at ±4.206 m. The shell keeps the higher faces,
including door frames and machinery. This temporary shape covers the
tested aisle only. The side floors still need their own collision design.

Each chassis and direction uses the centre line and all four combinations
of ±10 cm lateral offset and ±5° yaw. All 20 runs stayed grounded, with
less than 0.31 mm drift from the requested line and no steep contacts.
The largest headset movement in one physics step was 6.54 cm.

## What the pilot sees

The test casts a ray from the body centre to the camera and checks a
90 mm radius sphere at the lens against layer 1. Both checks stayed clear
on all ramp runs. The continuously active drone still jumped **6.54 m**
in a single step. Switching the starter to its headset at 1.60 s on the
approach with the existing camera blend reduced the largest movement to
**0.54 m**. The test records the drone jump separately so a future camera
fix can improve it without invalidating the test.

These are scripted approaches at one location. They do not establish a
path from spawn, model traffic, test every steering input or make the
drone safe inside. The Siege lacks the measured steering margin to enter.
No raid loads this scene, changes collision or switches the player's camera.

## Following the robot through both doors

Add `--chase` to the user arguments and select a fresh JSON file. This
separate run tests the same 20 combinations with an authored drone shot.

```sh
nice -n 12 godot --headless --single-threaded-scene --path . --fixed-fps 60 res://tests/visual/pump_house_drive.tscn -- --models="$models" --out="$work/chase.json" --chase
```

On approach the shot tilts up, narrows the shoulder offset to 1 cm and
shortens the spring to 4.6 m. It brings the lens to 3.32 m above grade.
The standard spring, world clamp, camera orientation and arm aiming
remain active. The rig stays centred as the robot exits because the lens
can still be under the roof. This is a camera track for the straight
crossing. It assumes the two recorded headings with up to 5° error.

All 20 runs stayed in drone view. The largest step was 9.51 cm or less.
The starter on the centre line peaked at 9.19 cm going forward. Each
run also checks these three conditions.

- A 90 mm sphere can travel from the previous lens position to the new
  one without crossing a surface on the world layer.
- A 20 m centre ray misses the robot's own movement box, expanded by 4 cm.
- The centre of that box stays inside the camera frustum.

The test does not assess every weapon, speed, zoom, ramp, roof height
or player-directed camera turn. It makes no changes to normal drone play.
