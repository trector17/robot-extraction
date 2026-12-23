# GLB part models: trial results

Trial of the 240 ChatGPT-made part models (`art/robots/`, PR 259) inside the game.
Everything is behind a switch that is **off by default**: run with the user argument
`--glb-parts` (after `--`) or set `SCRAPLINE_GLB_PARTS=1`. Code: `scripts/robot/part_models.gd`,
hooks in `RobotBuilder.build()`. Tools: `tests/model_trial/` (turnaround, before/after pictures,
weight probe, 120-robot crowd probe). Test: `tests/part_models_test.tscn`.

All numbers come from a cloud container with a software renderer (no GPU), so frame times are
only good for comparing before and after. Triangle, draw-call, node and memory counts are real.

## Summary

* **Fit is very good.** All 240 part IDs match, scale and facing match, weapon muzzle points match
  the code-built ones exactly (89 of 89), leg joints and wheel/spinner nodes can be driven by the
  existing `RobotAnim`, hitboxes are unchanged, damage tint, paint shop, faction marks, wreck and
  salvage tests still work.
* **Weight is the problem.** A robot is 2 to 5 times the triangles (about 80k against 30k), the
  models skip the PR 256 mesh merge, and the download grows by about 115 MB.
* Recommendation: adopt them, but only together with far-away versions, a smaller full-detail
  model, merged tracks and an import fix list (see the end).

## Weight

| | Code-built today | GLB models |
|---|---:|---:|
| Triangles per part (average) | 3.8k to 10.9k | 10.1k to 18.8k |
| Triangles per robot (shipped enemy loadouts) | 16k to 41k | 58k to 110k |
| Mesh nodes per robot, before merge | 95 to 232 | 68 to 128 |
| Mesh nodes per robot, after PR 256 merge | about 53 | 68 to 128 (cannot merge) |
| Build time per robot | 14 to 27 ms | 11 to 18 ms |
| Source files in the repo | 0 | 239 MB of GLB |
| Imported size in the game | 0 | 103 MB meshes + 14 MB textures |
| Windows zip (now about 50 MB) | | about 165 MB (the meshes do not zip: 103 MB to 100 MB) |
| Shared textures in video memory | 0 | 14 MB (four 2048 px maps, compressed) |

120 robots spread 8 to 150 m in front of the camera (all in view, the worst case):

| | Code-built | GLB | GLB, Godot auto-LOD off |
|---|---:|---:|---:|
| Draw calls | 11.7k | 22.2k | 22.2k |
| Triangles drawn (incl. shadow passes) | 6.3M | 14.1M | 19.9M |
| Scene nodes | 8.8k | 16.6k | |
| Frame time (software renderer) | 1.2 s | 2.7 s | 3.1 s |
| Same fight, 5 to 60 m: triangles | 6.8M | 17.4M | 20.5M |

The import already turns on Godot's automatic mesh LOD, and it only saves about 30 percent. In a
real Rustfield raid (`tests/perf_report`, same seed) nodes go from 28.8k to 37.8k, draw calls in
view from 3.9k to 5.5k, triangles from 1.6M to 1.9M.

## Checks that pass with the switch on

IDs and slots, size and pivot of every chassis, leg height (legs sit 0.02 to 0.17 m up into the
chassis), muzzle position, biped / spider / quad / wheel / tread / hover / jet rigs, core rotors,
head halo rotor, team tint, damage tint, paint shop recolour (the wear textures are dropped on
painted parts), tests `anim_polish`, `c54_anim`, `c66_damage_look`, `faction_marks`,
`raid_wrecks`, `chassis_salvage`, `more_parts`, `companion`.

Tests that fail with the switch on, all expected: `mesh_bake_test` (GLB meshes do not merge),
`paint_test` (assumes the first chassis mesh is the primary colour), `builder_test` (compares
code-built shapes).

## Not done yet

* Pickups, shop shelves, inventory icons: `build_part_preview` still draws the code-built part.
* Weapon moving parts (`Slide`, `Punch`, `Blade`, `Bolt`, `ChainC`, `Elevated`): the arm still
  kicks, the parts do not move.
* Spin axes are guessed from the mesh shape because the node names (`RotorY`, `DriveX`) do not
  say which frame they are in.
* Robots with no head part get a small sensor puck (the models have no head, per the rules).
* Not checked by eye: that no two same-slot, same-rarity parts look alike (`part_looks_test`
  works on the code looks). Near-identical size and triangle count: `comp_hound_legs` and
  `lynx_runners`, and a few chips (`red_mist`, `forge_mind`, `sprinter_daemon`).

## Fix list to send back

1. Far versions of every part: `<id>_lod1.glb` at 15 to 20 percent of the triangles (about 2k)
   keeping the same node names, plus a very low one for 100 m and beyond.
2. Close-up version lighter: aim for an average of 8k triangles per part and no part over 15k.
3. Treads: one mesh per track (about 60 `Shoe` nodes per track are 80 to 94 draw calls per
   robot today).
4. Put rig data in node `extras`: spin axis and speed in Godot axes, travel of `Slide` / `Punch` /
   `Blade` / `Bolt`, wheel radius for `Wheel*` nodes.
5. Fewer, bigger meshes: one mesh per material per part is fine, no per-joint duplicates where the
   joint does not move.
