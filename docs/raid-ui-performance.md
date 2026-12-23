# Raid HUD and minimap cost

Why: on a laptop at Medium, the raid HUD and minimap took about 40% of a frame at spawn. Most of it was work repeated every frame whose result had not changed: widgets queued a redraw each frame, labels had theme overrides re-applied each frame, and the minimap rescanned ~660 containers and redrew its static frame each frame.

Rule going forward: **a raid UI node updates the engine only when what it shows changed.** Keep a small state key (rounded values), compare, then `queue_redraw()` or set the property. Animations (pulses, flashes, charge) redraw per frame only while they are active. Health, heat, ammo, hit markers, the crosshair and alert text stay immediate.

## What changed

- `scripts/deploy/minimap.gd`: blip and extract lists are rescanned every 90 ms (`CACHE_INTERVAL_MS`), but each marker's position is read from its node every frame, so movement stays smooth. Containers are no longer scanned or drawn on the maps at all (Tyler 12/23); only a Survey Terminal marks them. The frame, corner ticks and zone labels live on a `Chrome` child that redraws only when the zone or size changes. The full map (M) and the public `_blips`, `_extracts` and `world_to_minimap` are unchanged and never use the cache.
- `scripts/ui/hud.gd`: part rows, heat, cargo, objective, banner text and shader parameters are set only on change. Banner placement re-runs when the viewport, radio panel or banner text changes, or every 0.25 s. Damage severity is cached per part.
- `reticle.gd`, `damage_silhouette.gd`, `belt_widget.gd`, `ability_widget.gd`, `extract_feedback.gd`, `compass_strip.gd`, `boss_bar.gd`, `control_hints.gd`, `scan_card.gd`: redraw only on a state key change. The compass recomputes its marker list every 0.15 s and re-measures from the live player position in between.

## Numbers (Rustfield seed 4242, release build, headless, idle at spawn)

| | before | after |
|---|---|---|
| Minimap corner draw, ms per frame | 1.22 to 1.40 | 0.28 to 0.35 |
| `Hud._process`, ms per call | 0.19 to 0.40 | 0.07 to 0.09 |
| `CompassStrip._process`, ms per call | 0.14 | 0.02 |
| Redraws in 120 frames: Reticle, DamageSilhouette, GadgetBeltWidget, ExtractFeedback | 120 each | 0 |
| Redraws in 120 frames: CompassStrip, AbilityWidget | 120 each | 16, 17 |
| Redraws in 120 frames: CenterBanner, heat label | 120 each | 3, 0 |
| Redraws in 120 frames: minimap Corner | 120 | 120 (it rotates with the player) |

Script work for the raid UI drops from about 1.7 ms to about 0.45 ms per frame. No GPU was measured, so the saving in canvas work (fewer redrawn items) is not in these numbers. Whole-frame ablation in a headless box is too noisy (swings of 2 to 20 ms) to quote.

## Known small timing changes

The boss bar can appear up to 0.1 s after a fight engages. Cargo text and banner position can lag up to 0.25 s for changes no cheap signature catches. Minimap blip membership (range, dead, searched) can lag up to 90 ms.

## Measuring

`godot --headless --path . res://tests/lag_probes/hudprobe.tscn -- --scene=rustfield --n=300` prints per-call costs, which nodes redraw in 120 frames, and per-widget `_process` cost.
