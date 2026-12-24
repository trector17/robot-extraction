# Phase 7 hub environments

This pass brings the surrounding buildings, floors and light fixtures up to the detail of the district models. The aim is to keep entrances and activities legible from the normal pilot camera, including during a turn away from a feature.

## What to review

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
for suite in hub_streets hub_interiors hub_occlusion hub_field_review bay_route_review hub_bundled_art
do
    godot --headless --path . --audio-driver Dummy "res://tests/${suite}_test.tscn"
done
shots="market-route,neon_strip-inside,plaza-away,base-inside,arena-bare,ring_road-inside"
xvfb-run -a -s '-screen 0 1600x900x24 -nolisten tcp' \
    godot --path . --audio-driver Dummy --rendering-driver vulkan --disable-vsync \
    --disable-render-loop --single-threaded-scene --resolution 1600x900 --fixed-fps 60 \
    --quit-after 5000 res://tests/visual/hub_environment_shots.tscn -- \
    --dir="$profile/shots" --gfx=medium --take="$shots"
```

The 79 named positions are in [the camera catalogue](../tests/visual/hub_environment_cameras.json). Each array stores the pilot's three coordinates, yaw, pitch, district layer visibility, player and HUD visibility, and expected camera position. Use a comma-separated subset in `--take`. First check `plaza-inside`, `market-route` and `ring_road-inside` for the street furniture. Check `casino-route` and `vendors-away` for the revised lamp brightness. For a complete review, collect the keys in catalogue order. Smaller batches reduce peak memory on software rendering.

The street tests read placement and arrow transforms before they enter the rendering buffers. An off-screen Vulkan run of `hub_streets_test.tscn` checks the uploaded furniture poses as well.

The scene places the pilot and lets the real camera spring settle. A position error above 2 mm, an open panel or a mismatched active camera fails the shot. The output includes lossless PNGs and `play.json` with the lens, direction, position, zone and spring length. Compare the ordinary view with `-bare` (district art hidden), `-away` and `-hud`. Animated people, particles and the live arena feed can vary between captures. Use the stills for art review. Fixed simulation steps and explicit draws make them unsuitable for frame-rate claims.

## Open placement work

- The parts case still cuts through pieces of the Wanted board in Your Base.
- The casino marquee still intersects the portal trim and central bulb.
- Near the plaza pipes or an arcade cabinet, a close turn can put the camera inside a fixture. Keep `plaza-obstruction` and `arcade-obstruction` for regression checks.

Keep the current model anchors, player controls, activities and interaction radii for this pass. Retest the four locations with the placement work and the real pilot camera before approving a release. Native Windows performance remains unverified.
