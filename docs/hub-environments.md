# Hub environments and placement

This pass brings the surrounding buildings, floors and light fixtures up to the detail of the district models. The aim is to keep entrances and activities legible from the normal pilot camera, including during a turn away from a feature.

## Phase 8 review

Start with the four placement checks. For each, keep the same pilot position and turn as the Phase 7 capture.

| Location | What to check | Camera keys |
| --- | --- | --- |
| Your Base | The tool case belongs in the bay between the bed and bench. Check the empty board and a board with three posters, plus the reading prompt with upgraded stations. | `base-site`, `base-hud`, `base-inside`, `base-mount`, `base-mountBare` |
| Lucky Bolt Casino | Trace the three neon strips, all 54 bulbs and the burgundy threshold. The outer crest clears the moving lights. The 4 m opening stays clear; no titles float over the tables. | `casino-hud`, `casino-bare`, `casino-wide` |
| Scrapline Plaza | Turn beside the east pipe. Check the clock face, its rear plate and the Neon Strip directions above the western street. | `plaza-obstruction`, `plaza-site`, `plaza-away` |
| Arcade | Turn away from the cabinet, then repeat against the control shelf and from the stools. Check the scoreboard and power drops. | `arcade-obstruction`, `arcade-site`, `arcade-hud` |

A camera-only layer in [the pilot controller](../scripts/hub/pilot.gd) keeps the spring arm outside the glass and cabinet sides. Near a guard the camera eases toward the pilot’s centerline. At the two saved turns the distance from the boom pivot shortens from 3.70 to 2.775 m and from 2.515 to 0.968 m respectively. The input angles, feet and field of view stay fixed. The normal shoulder offset returns once clear of the obstruction. Movement bodies, click masks and interaction radii are unchanged.

Check both the installed equipment and the original fixtures. A missing optional model should leave a usable venue. The street, hangar, arena, vendor and pilot bay service meshes use [a shared builder](../scripts/hub/visual/venue_detail.gd).

| Venue | Player check |
| --- | --- |
| Market Street | Follow the red supply line into the meter and the covered feed to the food truck. The standing strip ends before the green line. |
| Neon Strip | Look above the skewer awning for the exhaust and check the hatch beside the counter. Leave the pink lane clear. |
| Ring Road | Both speaker harnesses return to the rack below the ticker. Check the screen from the benches and the queue next to the stage. |
| The Ring | Inspect the emblem supports, cable returns and tier ends from the aisle. Retain the two gate colors. |
| Hangar | Follow the crane rail to the parked pendant. Check moving parts, hooks and the assembly lane along the full travel. |
| Pilot Bay | Check the workbench outlet, lead and tray from `pilot_bay-bench`. Preserve access to the pod lane and the technician’s raised radio. |
| Vendor Row | Verify that old price tags return with old merchandise. Check the case labels and controls with the district layer both ways. |

## Phase 7 surroundings

| Area | Look for | Starting cameras |
| --- | --- | --- |
| Market Street and Neon Strip | Recessed displays, distinct counters, visible stock, quieter windows and grime along the pedestrian band | `market-route`, `neon_strip-inside` |
| Plaza and Ring Road | Fixture pads, clock supports, screen truss, equipment shelves, seating and a readable live feed | `plaza-away`, `ring_road-inside` |
| The Ring and Your Base | Clear thresholds, worn seating rails, separate workshop bay, mat and legible notice board | `arena-bare`, `base-inside` |
| Hangar and Pilot Bay | Tool bank, hose, storage markings, hooded pod lights and unobstructed service lanes | `hangar-route`, `pilot_bay-bench` |
| Vendor Row, arcade and casino | Returned trim, delivery marks, shaded lights, kick plates, cabinet side art and wall panels | `vendors-away`, `arcade-away`, `casino-route` |

`scripts/hub/visual/hub_finish.gd` batches finish details by material. Street frontage, windows and civic work are in `scripts/hub/districts/`. The individual venue helpers live alongside the arcade, arena, base, casino, hangar and vendor modules. The street modules share slatted seating, bin fittings and three planting profiles from `scripts/hub/districts/street_furniture.gd`. The screen's camera has its own environment to avoid applying glow and color adjustments twice. The main camera's post-processing settings are unchanged.

## Reproduce the review

Use the standard build of Godot 4.8 from the repository root on Linux. The following commands isolate the editor, game state, captures and cache. A fresh checkout needs the import step. Run each capture in a new, empty output directory.

```bash
set -e
profile="$(mktemp -d)"
export XDG_DATA_HOME="$profile/data" XDG_CONFIG_HOME="$profile/config" XDG_CACHE_HOME="$profile/cache"
export SCRAPLINE_CAPTURE_HOME="$XDG_DATA_HOME"
godot --headless --path . --import
for suite in hub_placement hub_venue_services hub_streets hub_interiors hub_occlusion hub_field_review bay_route_review hub_bundled_art
do
    godot --headless --path . --audio-driver Dummy "res://tests/${suite}_test.tscn"
done
shots="plaza-obstruction,arcade-obstruction,plaza-site,plaza-away,base-site,base-mount,base-mountBare,casino-hud"
xvfb-run -a -s '-screen 0 1600x900x24 -nolisten tcp' \
    godot --path . --audio-driver Dummy --rendering-driver vulkan --disable-vsync \
    --disable-render-loop --single-threaded-scene --resolution 1600x900 --fixed-fps 60 \
    --quit-after 5000 res://tests/visual/hub_environment_shots.tscn -- \
    --dir="$profile/shots" --gfx=medium --take="$shots"
```

The 81 named positions are in [the camera catalogue](../tests/visual/hub_environment_cameras.json). Each array stores the pilot's three coordinates, yaw, pitch, district layer visibility, player and HUD visibility, and expected camera position. Use a comma-separated subset in `--take`. First check `plaza-inside`, `market-route` and `ring_road-inside` for the street furniture. Check `casino-route` and `vendors-away` for the revised lamp brightness. For a complete review, collect the keys in catalogue order. Smaller batches reduce peak memory on software rendering.

The street tests read placement and arrow transforms before they enter the rendering buffers. An off-screen Vulkan run of `hub_streets_test.tscn` checks the uploaded furniture poses as well.

The scene places the pilot and lets the real camera spring settle. A position error above 2 mm, an open panel or a mismatched active camera fails the shot. The output includes lossless PNGs and `play.json` with the lens, direction, position, zone and spring length. Compare the ordinary view with `-bare` (district art hidden), `-away` and `-hud`. Animated people, particles and the live arena feed can vary between captures. Use the stills for art review. Fixed simulation steps and explicit draws make them unsuitable for frame-rate claims.

[The placement scene](../tests/hub_placement_test.gd) samples 320 camera turns and checks loaded model bounds at three levels of detail. It also populates the board with test rivals. The [venue checks](../tests/hub_venue_services_test.gd) measure connections and clearance on the static batches. Native Windows performance, hand-held camera feel and a combined playthrough still need separate review.
