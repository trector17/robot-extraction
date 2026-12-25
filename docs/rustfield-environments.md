# Rustfield environments and worksite placement

The yard should still look like a working scrapyard when the camera turns away from the machinery. Compare the service roads, broken ground and old buildings from several angles. Keep the short approach to the equipment, driving lanes, hazards and exit prompts legible through the dust.

## Phase 9 district and route review

Follow the street or slope beyond the district model. For Pike Street, start at the gauge beside the pump and trace the pipes to the wall. At Scrap Hills, follow the winch lead to the anchor, check the lay of the track, then look back across the bank toward the crane. The lamps should reveal the hardware at dusk without washing out the rust.

Use the same finish file and Medium settings for both builds. The two districts use eleven views apiece. Compare the main view, close approach, bare site, road, view away, approach and overhead at seed 20417. Compare the robot HUD and 19:00 views separately. At seed 4242, repeat the site and reverse views. The bare view hides the optional models so that gaps in the surroundings are easier to identify.

### 45 route cameras

| Area | What to check | Camera keys |
| --- | --- | --- |
| Buildings and streets | Trace the fan ducts, entry fittings and upstairs benches. Keep the door openings and warehouse aisle clear. | `anvileast`, `anvilupper`, `canteen`, `hab`, `habroom`, `rivet`, `union`, `wardenroom`, `vaulthangar` |
| Banks, crane and Titan | Look for chipped sheet, disturbed soil, the path of the magnet, and a dark worn lip around the pivot in sun and shade. | `mound`, `hill`, `bonepile`, `deadman`, `rustymound`, `tinhill`, `cranecrest`, `cranelow`, `craneout`, `titan`, `titanwhole`, `titanroad` |
| River and crossings | Follow the channels downhill, check the underside of the bridges and watch for floating rock at the edges of the road. | `ringapproach`, `rivereast`, `riversouth`, `westbank`, `riveryard`, `ironway`, `millbridge`, `milldeck`, `rustbridge`, `flyunder`, `gulchreverse`, `passroad` |
| Exits and freight | Follow the turn from the service road, check the grate edges and stack vents, and make sure the signal stays readable. Capture `foundryon` alone. | `rustbeacon`, `portbeacon`, `relay`, `chute`, `vaultlift`, `redroof`, `hoist`, `smokestack`, `foundryon`, `portroad`, `fstack3`, `vstack2` |

Redline Roof retains its original ground-level call point. The recessed fans suggest a buried deck. The tracks, vents and covers add no new interactions. The live exit selection and the positions of the rings, guards and crates still come from the raid.

[Door fittings](../scripts/deploy/rustfield_entries.gd) use the free wall beside each entrance. [Crane bracing and wear](../scripts/deploy/rustfield_crane.gd) follow the boom angle. [Runoff](../scripts/deploy/rustfield_runoff.gd) follows the existing terrain. [Freight fittings](../scripts/deploy/rustfield_freight.gd) and [loading lanes](../scripts/deploy/rustfield_loading_lanes.gd) follow the actual stack and road placements. The new geometry uses the existing chunk and material system. Keep generation randomness, collision geometry and road reservations stable when changing these details.

## Phase 8 worksite checks

Start with `-near`, then stand back at `-site`, remove the optional equipment at `-bare` and approach from the road. Use the chosen district finishes on both sides. Recheck where a connecting run stops in the second layout. Ground contact, broken edges and dust should do most of the work in daylight. The warning paint, signals and exit markers have to stay easy to read.

| Location | Inspect |
| --- | --- |
| Vault Works | Segmented threshold over the old grate, service box and enclosed return toward the factory. The lock remains sealed scenery. |
| Scrap Hills | Follow the winch fairlead to the anchor and the two drag grooves to the graded shoulder. Keep gravel off the safety band. |
| Crusher Heap | Look for bent feed stock, a spill of smaller fragments, rail contact and the wheel path to the road. |
| Old Foundry | Follow the tire arcs to the tug, outfall and hall line. Check `old_foundry-annex` and `old_foundry-annexBare` at the separate pump house. Leave the pit edge visible. |
| Pike Street | Inspect the pipe returns, mineral marks and chamber outside the crossing. |
| Rust Town | Start at the transformer sockets. Trace the service covers toward the workshop. The covers stop at conflicts with other streets or structures. |
| Container Port | Check the forklift wheel turn and two narrow pallet scars. The raised light stands outside the container and away from the driving lane. |
| Redline Row | Follow the wheel marks to the stop, then trace the connection from the booth to the striped arm. This is a disused inspection lane. |

[Worksites](../scripts/deploy/rustfield_worksites.gd) and [depot connections](../scripts/deploy/rustfield_depot_runs.gd) separate permanently installed features from fittings that must move or disappear with their machine. [Wear geometry](../scripts/deploy/rustfield_yard_wear.gd) uses the existing material families. Cable runs and the rear utility chase follow the generated layout. Local props add no movement blockers or objectives. The two freight bays use raised guarded lamps. The winch, crusher and vault redirect their existing inspection lights toward the working surfaces. Low retains the emissive glass with no local beams.

Run [the contact test](../tests/rustfield_worksite_contacts_test.gd) with the bundled GLBs in a fresh Godot import. It checks each connection against triangles across three detail levels. The [worksite tests](../tests/rustfield_worksites_test.gd) cover rotated layouts, clearances, determinism, fallback and mesh budgets. No additional art pack is required.

At `pike_street-near`, look for the level gauge, the outfall and its stain. Turn back from the junction to check the weathered parapets, vent pipes and small rooftop tanks against the sky. At `scrap_hills-away`, check that the dark seams follow the slope and break up irregularly. The [workshop tests](../tests/rustfield_workshops_test.gd) exercise roof fittings across building variants. The [ridge tests](../tests/rustfield_ridges_test.gd) check the exposed layers against the ground.

## Phase 7 surroundings

| Where | Look for | Camera keys |
| --- | --- | --- |
| Scrap Hills and Crusher Heap | Cut slopes, crimped panels, loose rock and dirt covering parts of the asphalt margin | `scrap_hills-away`, `crusher_heap-bare`, `cranecrest` |
| Rust Town and Pike Street | Pickup details, trench lids, valve chamber, shed openings and tower footings | `rust_town-near`, `pike_street-bare`, `pikewater` |
| Redline Row and Vault Works | Inspection apron, recessed lock, wall returns and rooflines | `redline_row-site`, `vault_works-bare`, `vaulthangar` |
| Container Port and Old Foundry | Worn gantry feet, corner castings, pipe brackets, service aisle and underground chamber | `portfront`, `old_foundry-away`, `undercroft` |
| Travel routes | Perimeter dirt, river crossings, clear canyon floor, flyover undersides and visible gate controls | `ringapproach`, `rustbridge`, `gulchfloor`, `flyunder`, `eastgate` |
| Interiors and hilltops | Recognizable room uses, trimmed landings, buried cable and slope-following paths | `wardenroom`, `habroom`, `anvilupper`, `signalhill`, `tinhill` |

For a quick check away from the district models, try `drop` for the two maintenance plates and outbound tracks, `flyover` for deck repairs, `foundryramp` for the low wall guards and `toll` for the worn stop stripe. Check the panel at `coil` and the inspection covers at `redwater`. Turn toward the bridge at `hill` and `deadman` to check the foreground against the bank. In another layout the outgoing road, hill approaches and nearby debris can face different ways.

Look at the same district with equipment visible (`-site`), the imported art hidden (`-bare`), facing away (`-away`) and approaching with the robot and HUD visible (`-hud`). Concrete, drains and other fixed ground features stay in the bare frame. A hidden machine keeps its collision. Lighting changes at dusk are reviewed separately from the daytime views.

## Reproduce a comparison

Use Godot 4.8 standard with an off-screen Vulkan display on Linux. A fresh checkout needs an import. Isolate settings, cache, game state and output from the player profile. Run these commands at the project root.

```bash
set -eu
profile="$(mktemp -d)"
export XDG_DATA_HOME="$profile/data" XDG_CONFIG_HOME="$profile/config" XDG_CACHE_HOME="$profile/cache"
export SCRAPLINE_CAPTURE_HOME="$XDG_DATA_HOME"
godot --headless --path . --import
for suite in rustfield_entries rustfield_scrap_hills rustfield_crossings rustfield_freight rustfield_worksites rustfield_worksite_contacts rustfield_terrain rustfield_footing rustfield_ridges rustfield_workshops rustfield_structures rustfield_service_bays rustfield_landmark_detail
do
    godot --headless --path . --audio-driver Dummy "res://tests/${suite}_test.tscn"
done

capture_rustfield_views() {
    directory="$1"
    shift
    xvfb-run -a -s "-screen 0 1600x900x24 -nolisten tcp" \
        godot --path . --audio-driver Dummy --rendering-driver vulkan --disable-vsync \
        --disable-render-loop --single-threaded-scene --resolution 1600x900 --fixed-fps 60 \
        --quit-after 5000 res://tests/visual/rustfield_environment_shots.tscn -- \
        --dir="$profile/$directory" --gfx=medium --rustfield-palette=district "$@"
}
capture_rustfield_views day --take=pike_street-site,pike_street-near,pike_street-bare,pike_street-away,scrap_hills-site,scrap_hills-near,scrap_hills-bare,scrap_hills-away
capture_rustfield_views routes --take=anvilupper,cranecrest,titanroad,ringapproach,milldeck,redroof,smokestack
capture_rustfield_views robot --take=pike_street-hud,scrap_hills-hud
capture_rustfield_views alternate --seed=4242 --take=pike_street-second,pike_street-reverse,scrap_hills-second,scrap_hills-reverse
capture_rustfield_views evening --hour=19 --take=pike_street-dusk,scrap_hills-dusk
capture_rustfield_views beacon --take=foundryon
```

Each run needs a new output directory. The [camera catalogue](../tests/visual/rustfield_environment_cameras.json) stores layout seed, eye position, view direction, field of view, equipment visibility and game hour. The 177 views fall into five separate runs or smaller batches.

| Group | Views | Selection |
| --- | ---: | --- |
| Day | 143 | Fixed cameras at seed 20417 and 15.25 hours, excluding the active Foundry beacon |
| Robot | 9 | All eight `-hud` views and `gulchpilot` with the real pilot camera |
| Alternate | 16 | All `-second` and `-reverse` views at seed 4242 |
| Evening | 8 | All `-dusk` views at 19 hours |
| Beacon | 1 | `foundryon` alone, which selects a run with the exit active |

The [capture scene](../tests/visual/rustfield_environment_shots.gd) creates the populated raid, checks the roster and holds actors for the still. It validates the view and writes PNGs plus `play.json`. Using `--headless` without a display checks the camera and produces metadata only. Check the files and process exit code. An incomplete batch can leave a partial record. Fonts, loot, help prompts, moving characters and hardware can change the image. Do not use fixed-step captures as a frame rate benchmark.

## Code and scope

- `scripts/deploy/world_gen.gd` and `terrain_features.gd` route the Rustfield-specific geometry into existing material batches. `rustfield_spoil.gd`, `rustfield_ridges.gd`, `rustfield_roadside.gd` and `rustfield_streets.gd` handle the yards, summits and road edges.
- `relief.gd`, `rustfield_cut.gd`, `rustfield_channel.gd` and `rustfield_crossings.gd` handle cut grades, ground contact, river banks and bridge details. Vault Cut changes terrain height under the crossing. Props and spawn points on the repaired floor can move vertically. Test the ramps and underside clearance with the actual terrain.
- `rustfield_footing.gd` makes the drawn ridges, benches and spoil solid. It reads their height off the triangles once per metre, spreads every sheer face into a bank a robot can climb (robots cannot step up), wears the drawn edge down to that bank, builds the collision from it and adds it to `TerrainRelief.height_at`, so a robot, a loot box and a loose plate all stand on the same surface. Use `TerrainRelief.base_height` for the land under a ridge. Open ground (FREE, ROAD and RESERVED cells) is levelled to y = 0 before anything is placed on it.
- Put loose pieces down with `_lie` (follows the slope, null where the ground is too broken), leaning blocks with `_settle` (no corner in the air) and wrecked cars with `_car_rest` in `world_gen.gd`. [The footing test](../tests/rustfield_footing_test.gd) checks them, the ridges and that every place stays reachable.
- `rustfield_structures.gd`, `rustfield_workshops.gd`, `rustfield_tower_rooms.gd` and `rustfield_service_bays.gd` dress the buildings, gate hardware and underground rooms. Existing gate logic and exit eligibility still control access.
- `rustfield_fittings.gd`, `rustfield_clearance.gd` and `rustfield_service_lights.gd` finish the generated plots after site selection. Lamps fade with daylight and distance. Low uses glowing glass without local beams. The district palette and existing machine anchors stay under the original controls. A prop turns see-through only while it stands between the camera and the robot, and hides only with the camera inside it. Walking up to it changes nothing.

Check the work lights from a moving robot at dusk on target hardware. Confirm native Windows performance and watch for popping at the detail boundaries before release.
