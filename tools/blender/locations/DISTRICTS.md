# District camera review

Each viewer loads one complete location. Rustfield keeps the same generated map at seed 20417 across eight districts. The hub keeps eleven zones in a single room. Jumping between areas changes the camera and relocates two study lights. It does not reload the world. These tools run in disposable projects and separate review profiles.

## Stage or export

Use Godot 4.8 standard, Git and Python 3.10 or newer. Supply a sibling checkout with the committed `tests/visual/rustfield_district_review.tscn` or `tests/visual/hub_district_review.tscn` and its script and UID. Each package needs only its own three-level models. The [builder](build_districts.py) lists the required stems. Each stem needs `.glb`, `_lod1.glb` and `_lod2.glb`. Use the unbundled Blender outputs for export. The model folder can be flat or contain a subdirectory named `rustfield` or `hub`.

```sh
tool=tools/blender/locations/build_districts.py
models=/tmp/scrapline-models
python3 "$tool" --site rustfield --models "$models" --inventory
python3 "$tool" --site hub --models "$models" --inventory

work=/tmp/district-editor
python3 "$tool" --source ../rustfield --site rustfield --stage "$work"
export XDG_DATA_HOME="$(mktemp -d)"
godot --headless --path "$work/game" --import
godot --headless --path "$work/game" -- --verify --resources --models="$models"
```

The inventory checks filenames and sizes. It reports every missing or empty file together. For a partial hub preview only, omit `--models` during staging and pass `--allow-partial` with the models to the staged editor. It marks the HUD, log and JSON as incomplete. Rustfield and packaged viewers require complete inputs. Use the headless verification for geometry, placement, cameras, display controls, level controls and shot timing. The optional `--resources` flag reports unique meshes, active materials and readable textures used by the proposed models. Image bytes include decoded mipmaps and exclude renderer overhead. These counts exclude the host world. Package size and process memory are separate measurements.

Repeat in a fresh directory with `--source ../hub --site hub`. Run `godot --headless --path . res://tests/district_assets_test.tscn` in the imported rendering checkout for generated geometry and lighting checks. Use `python3 -m unittest test_build_districts.py` in this tools directory to exercise staging and output isolation.

For Windows install the matching Godot export templates. Export from the rendering checkout into a new distribution folder outside both projects.

```sh
out=/tmp/district-distribution
python3 "$tool" --source ../rustfield --site rustfield --models "$models" --out "$out"
python3 "$tool" --source ../hub --site hub --models "$models" --out "$out"
```

Ship `Rustfield Districts.exe` with `Models/rustfield` and `Hub Districts.exe` with `Models/hub`. Keep each model folder's `Textures` directory intact. Both sites can share a distribution folder. The optional Linux target uses `--platform Linux` in another directory. Include the same license notices as the [location viewers](README.md). The executable omits the recorder and always uses its companion folder.

## Controls

| Action | Controls |
| --- | --- |
| Browse areas | Open the location title, use the arrows alongside it, or press Tab / Shift+Tab. |
| Change angle | Use 1–6 for the named camera marks. Pilot Bay has six. R restores the selected mark. |
| Move freely | Right-drag to look, wheel to zoom, WASD to move and Q/E for height. Shift accelerates. |
| Tour | K starts from the selected area. Each six-second move joins the first two marks, then cuts to the next area. Press K again or move to take control. |
| Inspect a pose | P pauses or resumes the tour or hub animation. In a tour, Left/Right step at 24 fps and Home rewinds this shot. |
| Compare artwork | Space holds the camera and clock while showing the original location. Press it again to resume with additions. |
| Rustfield paint | Press C or click the palette button to cycle District, Oxide, Sand, Slate, Sage and Source. The selection survives camera moves and quality changes. Pause a tour with P to compare a still frame. |
| Light | T changes day and night. V toggles the study lights. Rustfield uses a faint warm fill with very little shine. The hub keeps its warm key and cool rim. Rim lights are High and Ultra only. All study lights disappear in the original view. |
| Detail | L cycles Auto, Full, Middle and Far. Auto uses the host's per-model visibility ranges. Fixed levels retain each placement's outer culling distance. |
| Display | The graphics dropdown selects quality, Native through 4K and edge smoothing. A quality change reloads the world and restores the camera. F toggles fullscreen. |
| Frame sample | M starts or clears the existing two-second warm-up and eight-second frame sample. Keep the camera and settings still for a local reading. |
| Clean view | H hides or restores the controls. Esc exits. |

The lower readout counts **installed** additions for that area, including copies in instanced batches. Model count means distinct model stems. Auto shows the full-detail count for reference. A detail lock shows the selected tier’s count. The frame sampler covers the entire rendered frame, including the original world, UI and extra passes. It measures intervals between draw callbacks. It cannot separate CPU and GPU time.

## Rustfield palettes

**District** starts with the authored choices for each area. To try your tracker selections, put its exported `Rustfield-Palettes.json` beside the Windows preview EXEs and relaunch. Choose District to see those choices again after trying a single finish across the map. **Source** shows the weathered Blender materials without recoloring. Space shows the older world without the proposed models.

For a viewer or capture, add `--rustfield-palette=oxide` after Godot's `--` separator. The accepted IDs are `district` (default), `oxide`, `sand`, `slate`, `sage` and `source`. For an editor test, pass `--rustfield-palette-file=/absolute/path/Rustfield-Palettes.json` to supply a tracker file. The file path stays out of capture metadata. The hub and older Rustfield hosts have no palette button. Older hosts still run without palette options.

## Matched captures

Run the staged editor project on an off-screen display. The example saves the first Container Port view in three states, each using the same camera and clock. A fresh `--dest` folder is required for each run.

```sh
xvfb-run -a -s '-screen 0 1920x1080x24' godot --path "$work/game" --resolution 1920x1080 \
  res://review/district_capture.tscn -- --models="$models" --area=container_port --view=1 \
  --session=plates --dest=/tmp/port-comparison --time=day --gfx=high --smaa
```

Use `--area=<id>` to limit the pass to one district. The headless log prints all IDs. Omit `--view` to capture all marks, numbered from 1. Use `--time=day|night`, `--original`, `--detail=auto|full|middle|far` or `--gfx=low|medium|high|ultra`. The default uses automatic detail, High quality and proposed art.

Rustfield starts by day with the game's own lighting. The hub starts at night with study lights on. Use `--study-light` to enable the extra lights or `--base-light` to turn them off. If both flags are present, base lighting wins. These controls affect the review only.

| Session | Output |
| --- | --- |
| `stills` | One clean PNG per selected mark at `--seconds=0` by default. |
| `ui` | Same camera marks with the review controls visible. |
| `plates` | Matched `-before`, `-art` and `-lit` PNGs for original, additions under game lighting and additions with study lights. This sequence always uses all three states regardless of the starting light setting. |
| `palettes` | Rustfield only. Capture all six palettes at each mark with the same time, camera and lighting. Defaults to game lighting. Use `--study-light` for an illuminated set. Omit `--original`. |
| `levels` | Each camera with the full, middle and far geometry locked in turn. |
| `motion` | Numbered PNGs at 24 fps, 144 frames per district. Omit `--view`. |
| `samples` | The same path at `--samples=5` evenly spaced poses by default. Choose 2–144. |

For example, replace the plate session in the command above with `--session=palettes --dest=/tmp/port-colors` for six matched files from `container_port-01-district.png` through `container_port-01-source.png`. Omit both `--area` and `--view` for every mark. In every session, frames showing the recolorable Rustfield additions include their `palette` ID in `districts.json`.

`districts.json` accompanies the images. Each frame records its global camera position, forward and up vectors and vertical field of view in degrees. Each inventory row lists the three tier totals in full, middle and far order. Surfaces count mesh sections per placement group, including one submission group for a MultiMesh. The per-frame viewport counters cover all visible and shadow submissions in the scene where the renderer reports them. They are separate from the installed inventory. Compare real hardware and matched images before changing game defaults.

## Private playable preview

[build_playtest.py](build_playtest.py) makes a separate game build from the three committed checkouts. It retains the normal launch screen, controls and gameplay. Choose **Free Play** for open maps and a funded workshop. The preview uses a separate Godot user folder named `Scrapline District Playtest`. The standard game and both camera viewers keep their own settings and saves.

Use the distribution above with both complete, verified `Models` folders. The builder checks their contents and refuses unexpected or conflicting changes to runtime files. It prints each source commit. Run these commands from the rendering checkout. The first command prepares a disposable editor project and the last adds only `Scrapline District Playtest.exe` to the distribution.

```sh
play=tools/blender/locations/build_playtest.py
out=/tmp/district-distribution
work=/tmp/district-playtest
python3 "$play" --rustfield ../rustfield --hub ../hub --models "$out/Models" --stage "$work"
export XDG_DATA_HOME="$(mktemp -d)"
godot --headless --path "$work/game" --import
godot --headless --path "$work/game" --quit-after 4 -- --models="$out/Models"
python3 "$play" --rustfield ../rustfield --hub ../hub --out "$out"
```

An editor run defaults to `Models` beside the `game` directory. Use the absolute override shown above for a different location. A complete startup prints `DISTRICT_PLAYTEST_READY`. Run `python3 -m unittest test_build_playtest.py` from this tools directory for the staging checks.

Double-click the EXE after extracting the whole folder. It checks the shared files beside it once at launch. A missing or changed file triggers a warning and uses the original artwork for **both** locations for that session. Restore the matching files and restart. Keep this preview separate from release builds.
