# Scrubbing the pump-house drive

The separate recorder inherits the [M-08 drive test](PUMP_DRIVE.md).
It drives the starter forward through the ramp version of the study on
Rustfield seed 20417. The native Godot animation library contains two
eight-second clips, each with 481 poses including both endpoints.

- `chase` follows the robot through both doors on the authored spring rig.
- `switch` starts on the drone, requests the headset at 1.60 s, then
  keeps the pilot's lens, arm aiming and own-body culling.

## Record and test

Use Godot 4.8 standard at the imported project root. Set `models` to
the absolute directory holding the full-detail `foundry_annex.glb` and
its textures. Choose a new external output file for each recording.

```sh
work=$(mktemp -d)
export XDG_DATA_HOME="$work/data" XDG_CONFIG_HOME="$work/config" XDG_CACHE_HOME="$work/cache"
nice -n 14 godot --headless --single-threaded-scene --fixed-fps 60 --path . res://tests/visual/pump_house_record.tscn -- --models="$models" --out="$work/tracks.res"
```

The camera and physics are sampled at the start of each command, after
the previous step. The fixed frame rate also advances the game's visual
animation at 60 Hz. Each feed runs the inherited movement, collision and
lens checks. The recorder reloads the compressed resource without the
cache and seeks the feeds in alternating, nonsequential order. It checks
all 962 samples against independent world-space measurements of the
pilot, arm pivots and muzzles, wheels, core animation and camera, plus
mesh layers. It also tests fractional seeks, clamping, a missing clip,
free inspection and restoring two different starting views.

## Viewer contract

Include `pump_house_playback.gd`, the existing annex scene dependencies,
and the generated resource in the isolated review build. Only load a
trusted, packaged library. The viewer needs neither the drive controller
nor the recording scene. After the annex stage has completed `setup()`,
keep one playback instance for its lifetime.

```gdscript
var ride := preload("res://tests/visual/pump_house_playback.gd").new()

func start_ride(stage, tracks: Resource) -> Error:
    var err := ride.attach(stage, tracks)
    if err != OK:
        return err
    return ride.seek("chase", 0.0)
```

- `seek(feed, seconds, follow = true) -> Error` clamps to 0–8 s.
  Transform and lens interpolation happens between adjacent samples.
  Visibility and render masks change on their recorded ticks. Clip time
  is controlled solely by the caller.
- With `follow = false` the caller controls the camera position and
  lens. The mask includes the whole robot, even during the headset clip.
- `reset()` restores the previous static robot visibility and camera
  state captured on the first seek. Call it before changing the stage's
  regular view. Later seeks start a new session without rebuilding.

Pilot and camera poses are relative to the staged model group. The visual
copy uses the starter's named pivots, registered wheels, spinners and
pulses. It has no physics body or running animation controller. The
recording contains numeric value tracks only. If the model, rig, drive,
physics or lens changes, rerun the recorder before packaging. This ride
demonstrates one scripted route on the temporary ramp. It does not add
a driveable room to a raid or test other levels of detail.
