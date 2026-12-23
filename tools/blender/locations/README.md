# Review the artwork in Rustfield and Pilot Bay

These tools combine one location checkout with the rendering controls and
review scripts from this checkout in a **temporary project**. The viewer uses
the original location code, including the Rustfield generator or the Pilot
Bay module. The locations are frozen for visual inspection. No gameplay scene
loads the GLBs and no raid or live hub session is started.

## Inputs

Use the same game revision for the three graphics drafts. The renderer
checkout supplies this directory, the settings, graphics menu, bug report,
post-processing, night sky and surface material scripts listed in `build_viewer.py`,
plus the optional lighting, effects, frame sampling and resource helpers. Each location
checkout supplies a committed snapshot of its own project, scripts, scenes,
art, data and the listed test scenes. There is no branch merge. Build from a
clean rendering checkout to reproduce the same result.

Generate the models using the Blender guides in the Rustfield and hub
checkouts. Use [review.py](../README.md) to make self-contained exports.
Supply a flat external directory with three files for each model. For
example, the pilot needs `pilot.glb`, `pilot_lod1.glb` and `pilot_lod2.glb`.
Keep matching pivots, action names and clip lengths at all three levels.
For the port, copy the RGBA `apron.png` mask from the ground generator too.

| Site | Location | Model stems |
| --- | --- | --- |
| Rustfield | Container Port | yard_lift, salvage_pallet, freight, breakers_heap, dock_weeds |
| Rustfield | Old Foundry | yard_wreck, pipe_skid |
| Rustfield | Pump house | foundry_annex |
| Rustfield | Pallet lift | yard_lift_rig, salvage_pallet_rig and all Container Port inputs |
| Hub | Pilot Bay relay | shift_tech, relay_bench |
| Hub | Power service | grid_mechanic, charge_post |
| Hub | Pilot | pilot |
| Hub | Bay walk | Reuses the five standing crew and equipment models |
| Hub | Link pod | link_chair, seated_pilot |
| Rustfield | Pump drive | Reuses the pump house and the current starter robot |
| Hub | Bay traffic | Reuses the walking cast plus three pilots sharing pilot_lod1 |
| Hub | Departure | Reuses Bay traffic and the same room recording |

Use `--extended` for the three static Rustfield studies and four hub studies.
Use `--mechanisms` to include those studies plus the rigged lift and occupied
link pod. The lift replaces its two static counterparts in a separate copy of
the port. The link pod replaces only the occupied chair at mark 05 during
the proposal. Both scenes seek two separate ten-second clips from one clock,
including at middle and far detail. Keep both sets of models in each site’s
review folder.

Use `--motion` for the machinery and motion studies, up to twelve locations.
The Rustfield build needs `pump_house_record`, `pump_house_drive`,
`pump_house_chase` and `pump_house_playback` from the companion checkout.
The build records two drives at 60 Hz in the disposable copy, verifies
all 962 poses and keeps the compressed animation library in the viewer.
The recorder and driver scripts are removed from that copy before export.
The hub build needs `moving_bay_review` and `pilot_crowd_review`. It adds
Departure when the hub commit also contains the `timed_bay_review` scene,
script and UID. Earlier motion builds stop at Bay traffic. An incomplete
Departure file set fails staging. No additional GLB export is required.

The extended hub build also needs the colour study in
`tests/visual/pilot_appearance.gd` from the hub checkout. Choose a checkout
that includes this helper and its Godot UID. The pod also requires the
seated version of the colour helper for its separate skin binding.

## Make a private Windows review

Use Godot 4.8 standard with its corresponding export templates, Git and
Python 3.10 or newer. Run in the rendering checkout. The site checkouts
are sibling directories in this example. Choose an output folder outside
all Godot projects. Existing viewers and model directories are protected
against replacement. The exporter writes the first site, then adds the
second under its own name. No release preset, source project, playtest
archive or release page is modified.

```sh
tools=tools/blender/locations
models=/tmp/scrapline-models
out=/tmp/scrapline-viewer
python3 "$tools/build_viewer.py" --site rustfield --source ../rustfield --motion --models "$models" --out "$out"
python3 "$tools/build_viewer.py" --site hub --source ../hub --motion --models "$models" --out "$out"
(cd "$tools" && python3 -m unittest test_build_viewer.py test_prepare_placement.py test_prepare_match.py)
```

Without a scene selection flag each viewer includes only its first location and the
original three port models or two relay models. The optional Linux target
uses `--platform Linux` in a separate output folder. For distribution, include
Godot's license, third-party notices and the font license from
`art/barlow/OFL.txt`. Keep both model folders beside the executables, with
their own `Textures` directory intact. The packer copies identical image
payloads once per site.

The private review has separate location-specific user directories. It uses
the project's normal startup code in those directories. The main viewer
never needs a player save. Windows verification from the output directory
can be run in PowerShell.

```powershell
& '.\Rustfield.exe' --headless --audio-driver Dummy -- --verify
& '.\Pilot Bay.exe' --headless --audio-driver Dummy -- --verify
```

Look for `FIELD_REVIEW_OK` with the correct site name and a zero process exit
code. The check opens each scene, cycles all cameras and levels, compares
original and proposed visibility, tests display controls, resets moved
cameras and samples motion where available. Headless checks do not exercise
the GPU. Also inspect the off-screen output before distributing a build.

## Controls

| Input | Action |
| --- | --- |
| Location name, F1–F7 or Tab | Jump to a location or advance to the next one. In the full build, F4 opens the lift in Rustfield and F5 opens the link pod in the hub. |
| 1–5 | Change camera or choose the start time in Departure. The robot shot holds a fixed shoulder offset. The pilot views at the two stations show the current avatar. |
| Space | Compare the staged original and the proposal at the same camera position. The bay walk freezes when the original is shown. |
| Graphics menu | Change quality, resolution or screen-space edge smoothing. The label shows the 3D pixel dimensions. Changing quality reloads the scene. |
| K | Play the location’s camera take in 3D. Press it again or choose a numbered view to return. |
| V | Switch the proposed environment lighting on or off. |
| T | Switch Rustfield between 15:15 and 17:45 or toggle the hub's local lamps. |
| G, X | Hide the port apron treatment or run the Old Foundry effects loop. Each is available only at its location. |
| L | Cycle full, adaptive, middle and far detail. Adaptive uses 12 m and 32 m with a 0.5 m margin in each direction. |
| Y | In Pilot, Bay walk, Bay traffic, Departure or Link pod, cycle orange, navy, moss and bone. The three additional looks use the character creator's skin, hair and jacket colours. |
| C, P | Change the individual character's clip or pause and resume. P replays a finished crossing and also pauses active foundry effects. Camera 4 starts the mechanic's rounds. |
| Left, Right, Home | Pause and step the action by 1/30 second in Pump drive and 1/24 second elsewhere, or rewind. |
| M | Show or close the frame sample panel. |
| Right-drag, wheel | Look around or adjust the field of view. |
| WASD, Q/E, Shift | Fly relative to the camera, move down or up and hold Shift to go faster. |
| R, H, F, Esc | Reset the camera, hide controls, toggle fullscreen or exit. |

**Rustfield F5 · Pump drive.** Press 1 to follow the starter over the
temporary sloped drive strip. Press 2 for the approach that switches to
the headset at 1.60 s. Swapping between the feeds keeps the same clock
and pause state. Views 3 to 5 watch from the approach, doorway or aisle.
When leaving the headset, pull the free camera clear of the hull to see
the whole robot. The drone path is specific to this crossing.

**Pilot Bay F6 · Bay traffic.** Press C to swap just the three walking
pilots with the original bystanders. Watch the sweeper at 1.1 s from
camera 3 and pause the follow view near 2.75 s for the pedestrian.
The technician in teal keeps the radio. Y changes only the main pilot.

**Pilot Bay F7 · Departure.** The pilot walks for 14 seconds. Choose a start
on the room clock with 1–5. The walking time and pause state stay fixed
when you switch. The top bar shows the selected start and lane. Press P
midway through the walk, then alternate 2 and 3 to compare adjacent ticks
of the 60 Hz room clock. C changes the three pedestrians, Y changes the
pilot's suit and K replays the selected departure with the follow camera.

| Key | Room start | Lane |
| --- | --- | --- |
| 1 | 0 s | West |
| 2 | 6.483 s (tick 389) | West |
| 3 | 6.50 s (tick 390) | East |
| 4 | 10 s (default) | East |
| 5 | 14 s | East |

The same camera path drives both the recorder and live Tour. While touring,
press **P** to pause or replay. Use the arrows to step by a frame or Home
to rewind. Showing the original holds the same camera and time. Moving
with the mouse or flight keys hands the camera back at the current pose.
Changing lights, view distance or jacket colour leaves the take running.

Use a trailing `-- --gfx=medium` for a less demanding startup preset.
Use `--location=port`, `foundry`, `annex`, `lift` or `drive` in Rustfield.
Choose `relay`, `grid`, `pilot`, `route`, `pod`, `traffic` or `departure` in Pilot Bay.

### Measure on the target machine

Select the desired resolution, preset, camera and detail level, then press
**M**. The panel waits two seconds for warm-up, records at least eight
seconds of complete frame intervals and holds the result. Press **M** to
close the result, then press it again for a fresh run. Avoid changing
settings while the sample is running. A location swap discards the panel.

The rate and median (P50) and 95th percentile (P95) measure wall time
between completed draw callbacks. They include CPU work, VSync, frame caps
and stalls. The panel suppresses percentiles for fewer than 20 intervals.
Draw calls, objects and primitives are renderer averages including UI and
additional passes. Profiling a live raid, measuring GPU time and estimating
streamed texture residency require separate tests.

## Reproduce matched frames

Prepare a fresh editor copy. The capture script is only installed in this
copy. For a first-location-only export, use `--first-only`. The main viewer
uses a separate directory for each site's local state. For concurrent
captures give each process a separate `XDG_DATA_HOME`.

```sh
stage=/tmp/scrapline-frames
export XDG_DATA_HOME="$(mktemp -d)"
python3 tools/blender/locations/prepare_capture.py --site rustfield --source ../rustfield --out "$stage"
godot --headless --path "$stage/game" --import
godot --headless --path "$stage/game" -- --models=/tmp/scrapline-models --verify
xvfb-run -a -s "-screen 0 1920x1080x24" godot --path "$stage/game" --audio-driver Dummy \
  --windowed --resolution 1920x1080 --rendering-driver vulkan res://review/capture.tscn -- \
  --gfx=high --models=/tmp/scrapline-models --location=foundry --session=plates --dest=/tmp/foundry-stills
```

Add `--mechanisms` to `prepare_capture.py` for the two machinery studies. Use
`--location=lift` for the gantry, robot, profile, mast and fork views
(`hero,pilot,detail,mast,forks`). Use `--location=pod` for the chair,
row, optics, switch and mast (`hero,aisle,visor,controls,hinge`).

For motion scenes, give `prepare_capture.py` the options
`--motion --models="$models"` when staging. Rustfield uses Godot to
prepare the recording. Pass `--godot` if the binary is outside PATH.
After importing the staged project, reuse the capture command above
with `--smaa` and the appropriate arguments after the separator.

| Take | Capture arguments |
| --- | --- |
| Guided drone | `--location=drive --session=motion` |
| Drone to headset | `--location=drive --session=motion --focus=switch` |
| Moving pedestrians | `--location=traffic --session=motion --original-walkers` |
| Passing pilots | `--location=traffic --session=motion` |
| Last west departure | `--location=departure --session=motion --departure=6.483333333` |
| First east departure | `--location=departure --session=motion --departure=6.50` |

Departure records 336 frames at 24 fps. The capture option `--departure`
selects one of the five room starts above, rounded to the nearest room
tick. For a motion sequence the default is 10 seconds. Use
`--original-walkers` for a matching take with the original pedestrians.
For stills the capture pauses at five seconds into the walk. Omit the
start to compare all five stills, or use `--focus=tick389,tick390` to
compare the two lane choices. Use either `--departure` or `--focus` per run.

Use `--session=samples` for a shorter framing check. For a fixed observer
throughout the drive choose `--focus=approach`, `door` or `aisle`. For
traffic choose `--focus=grid`, `aisle` or `relay`. Both studies default to
`follow`. Keep each pair on the same camera and clock when comparing.

Use a fresh or empty directory for each session. For the hub repeat with a
different staging directory, `--site hub` and the hub source checkout.

| Session | Result |
| --- | --- |
| `plates` | Matched original, models with base lighting, and tuned views. The port adds a bare apron, the service yard an effects frame, and the hub a pass without local task lamps. Use `--focus=hero,detail` to select cameras. |
| `levels` | Full, middle and far from the first two cameras. Use `--focus` to override the cameras. |
| `stills` | Tuned views at the requested resolution. Use `--focus` to select cameras and `--smaa` to turn on screen-space smoothing. |
| `palettes` | Navy, moss and bone on the pilot, under the same lights and at the same time as `stills`. Requires Pilot, Bay walk or Link pod. |
| `ui` | Each camera with viewer controls visible. Use `--focus` to select cameras. |
| `meter` | Wait for a frame report and save the controls and result on the first camera or each selected by `--focus`. |
| `effects` | Only the Old Foundry effects pass at 2.22 seconds. |
| `samples` | Evenly spaced frames along the camera take. Use `--samples=12` for twelve. |
| `motion` | A numbered PNG sequence at 30 fps for Pump drive or 24 fps elsewhere. Each frame uses an explicit camera and pose. |

The port, service yard and radio takes each run for six seconds. The pump
house runs for nine seconds, the inspection for 9.25 seconds, the pilot
close-up for eight seconds and the walk for 14 seconds. The lift and link
pod each produce 240 frames over ten seconds. Encode a take
outside the project with a tool such as FFmpeg.

```sh
ffmpeg -framerate 24 -i /tmp/foundry-motion/%04d.png -c:v libx264 -crf 16 -pix_fmt yuv420p -movflags +faststart /tmp/foundry.mp4
```

### Bring a Blender studio camera into the location

Open a saved [crew or paired studio](../README.md) in the background with
the script below. It reads the active camera, the individual rig origins and
the source frame for each action. It stages an editor project in a new
directory. The Blender file, game projects and normal viewer stay unchanged.

| `--studio` | Source checkout | `--location` | Default studio frame |
| --- | --- | --- | --- |
| `crew` | Hub | `route` | 56 at 24 fps |
| `pod` | Hub | `pod` | 42 at 24 fps |
| `lift` | Rustfield | `lift` | 190 at 40 fps |

Use the same models as the saved studio. Supply the complete inputs for
that location and all their distance levels. The crew stands together in
front of the Pilot Bay assembly frame, independent of the walk. The
technician's action starts at frame one. The other actions start at zero.
The paired scenes use the existing forklift mark and the occupied pod 05.

```sh
stage=/tmp/scrapline-link-camera
export XDG_DATA_HOME="$(mktemp -d)"
blender -b -t 1 --disable-autoexec /tmp/studios/pod.blend --python-exit-code 1 \
  -P "$PWD/tools/blender/locations/prepare_match.py" -- \
  --studio pod --source ../hub --out "$stage"
godot --headless --path "$stage/game" --import
size=2160x1440
xvfb-run -a -s "-screen 0 ${size}x24" godot --path "$stage/game" --audio-driver Dummy \
  --windowed --resolution "$size" --rendering-driver vulkan res://review/match.tscn -- \
  --models=/tmp/scrapline-models --location=pod --gfx=high --smaa --dest=/tmp/paired-pod
```

Use the size printed by Blender. Smaller captures must preserve that
aspect ratio. The source needs a centred perspective lens, horizontal
sensor fit, square pixels, unit scale and the original action rate. The
temporary camera scene disables HUD scaling so non-widescreen projections
are measured in actual output pixels.

Compare `lit.png` and `base.png` with the studio render. Both use full
detail. `middle.png` and `far.png` keep the proposed lighting and force
each distance model at the identical pose. These last two views magnify
the differences you would usually see from farther away. The four
`SCREEN` rows project reference points in local metres into output pixels.
The camera and action records are in `game/review/camera.json`.

### Inspect a second Rustfield layout

In the Rustfield checkout, generate a search report with the same map
revision and models used for capture. See `tools/blender/rustfield/PLACEMENT.md`
in that checkout. To reproduce the reference and second layout only, include
`--search --seeds=9137` in the audit arguments. Add `--sightlines` to
reject poses with solid scenery across the main shots. The audit always includes
20417 as a control. Then return to the rendering checkout.

```sh
stage=/tmp/scrapline-alt-9137
export XDG_DATA_HOME="$(mktemp -d)"
python3 tools/blender/locations/prepare_placement.py --source ../rustfield --out "$stage" \
  --report /tmp/placement.json --seed 9137
godot --headless --path "$stage/game" --import
xvfb-run -a -s "-screen 0 1920x1080x24" godot --path "$stage/game" --audio-driver Dummy \
  --windowed --resolution 1920x1080 --rendering-driver vulkan res://review/placement.tscn -- \
  --gfx=high --models=/tmp/scrapline-models --location=port --focus=hero,pilot --dest=/tmp/port-9137
```

This changes the map seed only inside a new disposable editor project. Use
`port`, `foundry` or `annex` with a separate output directory for each one.
A missing landmark or an exhausted search has no pose to capture. The
recorder validates the original landmark and the selected offset against
the regenerated world to within 1 mm. It moves the model group, robot and
camera together, leaving generated scenery in place. Each view produces a
matched original and tuned image. The Windows viewers keep their fixed
reference seed.

Use a fresh local audit. The recorder checks the resulting coordinates.
It cannot detect every change to the map without a fresh physics search.
The three studies are independent. Passing the straight corridor check
does not guarantee clear sightlines, turns or a route to an extraction.

### Frame both Old Foundry studies together

The optional joint audit in the Rustfield checkout can identify a shared
16:9 camera for the yard and pump house. Use the exact `--sightlines` file
that supplied its poses. The recorder verifies that file’s hash, both
placements, shared reservations and a finite camera with a valid lens.
A passing view does not certify vehicle access.

```sh
stage=/tmp/scrapline-joint-13371337
export XDG_DATA_HOME="$(mktemp -d)"
python3 tools/blender/locations/prepare_placement.py --source ../rustfield --out "$stage" \
  --report /tmp/placement.json --joint /tmp/joint.json --seed 13371337
godot --headless --path "$stage/game" --import
xvfb-run -a -s "-screen 0 1920x1080x24" godot --path "$stage/game" --audio-driver Dummy \
  --windowed --resolution 1920x1080 --rendering-driver vulkan res://review/placement.tscn -- \
  --gfx=high --models=/tmp/scrapline-models --location=foundry --session=overview --dest=/tmp/foundry-joint
```

The six frames compare the original, artwork under the base sky, and tuned
lighting at 15:15 and 17:45. The generator runs once. Both full-detail
groups appear in the same world with the robot hidden. In the reference
audit the shared camera was also available on seed 20417. Each seed needs
its own temporary directory and empty destination.

## Interpretation

The original pass is the same location draft with the review group hidden.
The pilot portrait swaps the current avatar and the study on the same mark
under the same queue lamps. In the two workstation studies the task lamps
belong to the new equipment. Compare the separate ambient-only pass to
isolate their contribution. The night sky module is in its settled indoor
state. In the bay walk, the extra actors and their workstations toggle
together with the proposed pilot. In Bay traffic the moving controllers
are the same on both sides of the C comparison. In Pump drive the robot
keeps following the recorded path even when the model group is hidden.
Space compares the artwork while preserving the recorded pose.

The viewer retains all levels for quick comparisons and seeks alternate
animation players to the same clock. It measures neither streamed residency
nor frame time in a live deployment. The route uses the authored stride on
a fixed curve. Free cameras can pass through uncollidable artwork. Review
procedural placement, collision, AI, saved appearances, animation transitions
and target GPU budgets separately before a wider rollout. The palette
study keeps one body, outfit and hairstyle and never reads a player profile.
