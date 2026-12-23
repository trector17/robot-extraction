# Robot part models

The catalog contains **240 part IDs and 720 GLBs**. Each row links three versions of the same [base](../../data/parts.json) or [builder](../../data/builder/) part. The six starter parts live in `starter/`. The other 234 live under `catalog/` by slot. The 227 player parts and 13 companion parts use the same IDs as `PartDB`. Both arm slots use `weapon` IDs.

[Chassis](#chassis) · [Heads](#heads) · [Locomotion](#locomotion) · [Weapons](#weapons) · [Cores](#cores) · [AI chips](#ai-chips) · [Rig data](#rig-data) · [Textures](#shared-textures)

## Detail levels

| File next to the original | Intended view | Average triangles | Range |
| --- | --- | ---: | ---: |
| **`<id>.glb`** | Close inspection | 8,026 | 4,210–14,960 |
| **`<id>_lod1.glb`** | Distance | 1,500 | 789–2,809 |
| **`<id>_lod2.glb`** | 100 m and beyond | 423 | 218–807 |

The numbers in the part tables are triangles per assembled part. They count each instance of shared geometry. Every LOD1 is 17.58–19.03% of its close model. LOD2 uses 4.86–5.41%. The original close models averaged 15,237 triangles.

Use the unsuffixed part ID for all three files. The glTF `asset.extras` object records `part_id`, `lod` and `triangles`. LOD2 also records `min_distance_m = 100`. These are standalone models. The game must select a file to switch levels. The distance models have automatic mesh LOD generation disabled in their Godot import settings.

All 26 Legendary and 22 Mystic parts have revised silhouettes. For example, Bastion has slatted shoulder shields, Vanguard has a forked prow, and Thornback has layered quills. The Mystic hulls use split slabs on Hollow Monolith, a vaulted arch on Iron Choir, and an open segmented halo on Warden’s Aegis.

## Rig data

Each glTF node carries `extras.rig_role` plus the fields that apply to its motion. Godot 4.8 exposes the dictionary through `node.get_meta("extras", {})`. Axes are signed unit vectors in **local Godot coordinates**. Positive X is right, positive Y is up and negative Z is forward. Use the vector directly, even when a node name contains a Blender axis letter.

| Nodes | Fields and units |
| --- | --- |
| Rotors, drives, fans, saw blade | `spin_axis` and `spin_speed` in radians per second around that axis. Where present, `spin_boost` adds angular speed on a shot and `spin_decay` removes it in radians per second squared. |
| **`Slide` and `Bolt`** | `travel_axis` is +Z, `travel_m` is 0.097 m and `return_speed` is 0.8 m/s. |
| **`Punch`** | `travel_axis` is −Z, `travel_m` is 0.119 m and `return_speed` is 0.8 m/s. |
| **`Blade`** | `travel_m` is zero. The disk turns around +X at 4 rad/s with a 13 rad/s boost. |
| **`Wheel*`, `Tyre*` and `Roll*`** | `wheel_radius` in metres. Rest speed is zero. Rotate by signed distance travelled divided by radius, in radians about `spin_axis`. The axis accounts for mirrored steering pivots. |
| Axles and jaws | `steer_axis`, `steer_limit` and `steer_speed`, or `bend_axis`, `bend_rad` and `bend_return_speed`. Angles use radians and rates use radians per second. |

### Treads

The five tracked drives have **one belt mesh per side**. Each bogie retains the first shoe pivot and its metal surface at their original transforms. The other shoe nodes are folded into that surface. The bogie's `belt_rest` array preserves each original shoe name, surface name, translation and quaternion in loop order. Other part nodes, pivots, transforms and facing are unchanged across levels.

`belt_surface` names the mesh. `belt_count` is the original link count. `belt_radius` and `belt_half_run` describe the path in metres. Close and LOD1 group the GLB vertices by shoe, with `vertices_per_shoe` vertices per group before engine import. LOD2 uses a continuous faceted band. Keep the belt origin fixed. A controller that moves each shoe node separately would move the entire merged belt. Rollers remain independent. The three chain weapons keep their articulated links.

## Shared textures

The GLBs contain named materials and vertex colors. The four 2048 × 2048 PNGs
are separate from the GLBs. Apply them by material name to reproduce the detailed
finishes. Preserve the vertex colors for contact shading and wear.

| Texture | Use | Materials |
| --- | --- | --- |
| [enamel_wear.png](starter/enamel_wear.png) | Multiply the paint color by the wear map | `Primary`, `Secondary`, `Trim` |
| [alloy.png](starter/alloy.png) | Base color for machined surfaces | `Metal` |
| [enamel_normal.png](starter/enamel_normal.png) | Tangent-space normal | `Primary`, `Secondary`, `Trim`, `Metal`, `Rubber` |
| [enamel_rm.png](starter/enamel_rm.png) | Green channel for roughness, blue for metalness | Roughness on `Primary`, `Secondary`, `Trim` and `Metal`. Metalness on `Primary` and `Secondary`. |

## Chassis

32 models in the `chassis` slot.

| Part ID | In-game name | Used by | Close GLB | Close tris | LOD1 tris | 100 m tris |
| --- | --- | --- | --- | ---: | ---: | ---: |
| `bastion_hull` | Bastion Hull | Player | [`art/robots/catalog/chassis/bastion_hull.glb`](catalog/chassis/bastion_hull.glb) | 14,850 | [2,748](catalog/chassis/bastion_hull_lod1.glb) | [727](catalog/chassis/bastion_hull_lod2.glb) |
| `brawler_hull` | Brawler Hull | Player | [`art/robots/catalog/chassis/brawler_hull.glb`](catalog/chassis/brawler_hull.glb) | 11,091 | [2,075](catalog/chassis/brawler_hull_lod1.glb) | [590](catalog/chassis/brawler_hull_lod2.glb) |
| `bunker_crate` | Bunker Crate | Player | [`art/robots/catalog/chassis/bunker_crate.glb`](catalog/chassis/bunker_crate.glb) | 9,881 | [1,854](catalog/chassis/bunker_crate_lod1.glb) | [534](catalog/chassis/bunker_crate_lod2.glb) |
| `comp_shell_bulwark` | Bulwark Plating | Companion | [`art/robots/catalog/chassis/comp_shell_bulwark.glb`](catalog/chassis/comp_shell_bulwark.glb) | 7,419 | [1,395](catalog/chassis/comp_shell_bulwark_lod1.glb) | [386](catalog/chassis/comp_shell_bulwark_lod2.glb) |
| `comp_shell_hound` | Hound Shell | Companion | [`art/robots/catalog/chassis/comp_shell_hound.glb`](catalog/chassis/comp_shell_hound.glb) | 6,344 | [1,192](catalog/chassis/comp_shell_hound_lod1.glb) | [342](catalog/chassis/comp_shell_hound_lod2.glb) |
| `comp_shell_skitter` | Skitter Shell | Companion | [`art/robots/catalog/chassis/comp_shell_skitter.glb`](catalog/chassis/comp_shell_skitter.glb) | 6,890 | [1,295](catalog/chassis/comp_shell_skitter_lod1.glb) | [358](catalog/chassis/comp_shell_skitter_lod2.glb) |
| `comp_shell_tinker` | Tinker Shell | Companion | [`art/robots/catalog/chassis/comp_shell_tinker.glb`](catalog/chassis/comp_shell_tinker.glb) | 7,552 | [1,419](catalog/chassis/comp_shell_tinker_lod1.glb) | [408](catalog/chassis/comp_shell_tinker_lod2.glb) |
| `conductor_frame` | Conductor Frame | Player | [`art/robots/catalog/chassis/conductor_frame.glb`](catalog/chassis/conductor_frame.glb) | 12,920 | [2,421](catalog/chassis/conductor_frame_lod1.glb) | [673](catalog/chassis/conductor_frame_lod2.glb) |
| `gantry_frame` | Gantry Frame | Player | [`art/robots/catalog/chassis/gantry_frame.glb`](catalog/chassis/gantry_frame.glb) | 8,570 | [1,598](catalog/chassis/gantry_frame_lod1.glb) | [448](catalog/chassis/gantry_frame_lod2.glb) |
| `hollow_monolith` | The Hollow Monolith | Player | [`art/robots/catalog/chassis/hollow_monolith.glb`](catalog/chassis/hollow_monolith.glb) | 11,210 | [2,106](catalog/chassis/hollow_monolith_lod1.glb) | [576](catalog/chassis/hollow_monolith_lod2.glb) |
| `hornet_hull` | Hornet Hull | Player | [`art/robots/catalog/chassis/hornet_hull.glb`](catalog/chassis/hornet_hull.glb) | 8,162 | [1,529](catalog/chassis/hornet_hull_lod1.glb) | [424](catalog/chassis/hornet_hull_lod2.glb) |
| `iron_choir` | The Iron Choir | Player | [`art/robots/catalog/chassis/iron_choir.glb`](catalog/chassis/iron_choir.glb) | 11,772 | [2,126](catalog/chassis/iron_choir_lod1.glb) | [620](catalog/chassis/iron_choir_lod2.glb) |
| `junk_frame` | Junk Frame | Player | [`art/robots/catalog/chassis/junk_frame.glb`](catalog/chassis/junk_frame.glb) | 8,688 | [1,624](catalog/chassis/junk_frame_lod1.glb) | [452](catalog/chassis/junk_frame_lod2.glb) |
| `kiln_hull` | Kiln Hull | Player | [`art/robots/catalog/chassis/kiln_hull.glb`](catalog/chassis/kiln_hull.glb) | 9,721 | [1,818](catalog/chassis/kiln_hull_lod1.glb) | [506](catalog/chassis/kiln_hull_lod2.glb) |
| `light_frame` | Light Frame | Player | [`art/robots/starter/light_frame.glb`](starter/light_frame.glb) | 10,553 | [1,984](starter/light_frame_lod1.glb) | [569](starter/light_frame_lod2.glb) |
| `nightglass_hull` | Nightglass Hull | Player | [`art/robots/catalog/chassis/nightglass_hull.glb`](catalog/chassis/nightglass_hull.glb) | 11,180 | [2,102](catalog/chassis/nightglass_hull_lod1.glb) | [558](catalog/chassis/nightglass_hull_lod2.glb) |
| `ore_drum` | Ore Drum | Player | [`art/robots/catalog/chassis/ore_drum.glb`](catalog/chassis/ore_drum.glb) | 8,525 | [1,602](catalog/chassis/ore_drum_lod1.glb) | [438](catalog/chassis/ore_drum_lod2.glb) |
| `pagoda_frame` | Pagoda Frame | Player | [`art/robots/catalog/chassis/pagoda_frame.glb`](catalog/chassis/pagoda_frame.glb) | 8,226 | [1,546](catalog/chassis/pagoda_frame_lod1.glb) | [444](catalog/chassis/pagoda_frame_lod2.glb) |
| `razorback_wedge` | Razorback Wedge | Player | [`art/robots/catalog/chassis/razorback_wedge.glb`](catalog/chassis/razorback_wedge.glb) | 7,788 | [1,464](catalog/chassis/razorback_wedge_lod1.glb) | [420](catalog/chassis/razorback_wedge_lod2.glb) |
| `relay_frame` | Relay Frame | Player | [`art/robots/catalog/chassis/relay_frame.glb`](catalog/chassis/relay_frame.glb) | 10,303 | [1,936](catalog/chassis/relay_frame_lod1.glb) | [536](catalog/chassis/relay_frame_lod2.glb) |
| `reliquary_frame` | Reliquary Frame | Player | [`art/robots/catalog/chassis/reliquary_frame.glb`](catalog/chassis/reliquary_frame.glb) | 8,350 | [1,553](catalog/chassis/reliquary_frame_lod1.glb) | [438](catalog/chassis/reliquary_frame_lod2.glb) |
| `ribcage_hull` | Ribcage Hull | Player | [`art/robots/catalog/chassis/ribcage_hull.glb`](catalog/chassis/ribcage_hull.glb) | 9,479 | [1,769](catalog/chassis/ribcage_hull_lod1.glb) | [504](catalog/chassis/ribcage_hull_lod2.glb) |
| `scrapper_cage` | Scrapper Cage | Player | [`art/robots/catalog/chassis/scrapper_cage.glb`](catalog/chassis/scrapper_cage.glb) | 9,268 | [1,726](catalog/chassis/scrapper_cage_lod1.glb) | [482](catalog/chassis/scrapper_cage_lod2.glb) |
| `siege_body` | Siege Body | Player | [`art/robots/catalog/chassis/siege_body.glb`](catalog/chassis/siege_body.glb) | 10,200 | [1,898](catalog/chassis/siege_body_lod1.glb) | [526](catalog/chassis/siege_body_lod2.glb) |
| `slag_bulwark` | Slag Bulwark | Player | [`art/robots/catalog/chassis/slag_bulwark.glb`](catalog/chassis/slag_bulwark.glb) | 11,187 | [2,102](catalog/chassis/slag_bulwark_lod1.glb) | [604](catalog/chassis/slag_bulwark_lod2.glb) |
| `stilt_rig` | Stilt Rig | Player | [`art/robots/catalog/chassis/stilt_rig.glb`](catalog/chassis/stilt_rig.glb) | 9,710 | [1,825](catalog/chassis/stilt_rig_lod1.glb) | [524](catalog/chassis/stilt_rig_lod2.glb) |
| `thornback` | Thornback | Player | [`art/robots/catalog/chassis/thornback.glb`](catalog/chassis/thornback.glb) | 10,631 | [1,992](catalog/chassis/thornback_lod1.glb) | [574](catalog/chassis/thornback_lod2.glb) |
| `tinker_crate` | Tinker Crate Hull | Player | [`art/robots/catalog/chassis/tinker_crate.glb`](catalog/chassis/tinker_crate.glb) | 9,636 | [1,812](catalog/chassis/tinker_crate_lod1.glb) | [520](catalog/chassis/tinker_crate_lod2.glb) |
| `turtle_dome` | Turtle Dome | Player | [`art/robots/catalog/chassis/turtle_dome.glb`](catalog/chassis/turtle_dome.glb) | 9,956 | [1,872](catalog/chassis/turtle_dome_lod1.glb) | [538](catalog/chassis/turtle_dome_lod2.glb) |
| `vanguard_shell` | Vanguard Shell | Player | [`art/robots/catalog/chassis/vanguard_shell.glb`](catalog/chassis/vanguard_shell.glb) | 8,348 | [1,568](catalog/chassis/vanguard_shell_lod1.glb) | [450](catalog/chassis/vanguard_shell_lod2.glb) |
| `wardens_aegis` | Warden's Aegis | Player | [`art/robots/catalog/chassis/wardens_aegis.glb`](catalog/chassis/wardens_aegis.glb) | 14,960 | [2,809](catalog/chassis/wardens_aegis_lod1.glb) | [807](catalog/chassis/wardens_aegis_lod2.glb) |
| `wasp_frame` | Wasp Frame | Player | [`art/robots/catalog/chassis/wasp_frame.glb`](catalog/chassis/wasp_frame.glb) | 8,228 | [1,547](catalog/chassis/wasp_frame_lod1.glb) | [438](catalog/chassis/wasp_frame_lod2.glb) |

## Heads

21 models in the `head` slot.

| Part ID | In-game name | Used by | Close GLB | Close tris | LOD1 tris | 100 m tris |
| --- | --- | --- | --- | ---: | ---: | ---: |
| `arc_antennae` | Arc Antenna Array | Player | [`art/robots/catalog/head/arc_antennae.glb`](catalog/head/arc_antennae.glb) | 7,612 | [1,419](catalog/head/arc_antennae_lod1.glb) | [396](catalog/head/arc_antennae_lod2.glb) |
| `bastion_cupola` | Bastion Cupola | Player | [`art/robots/catalog/head/bastion_cupola.glb`](catalog/head/bastion_cupola.glb) | 7,652 | [1,432](catalog/head/bastion_cupola_lod1.glb) | [382](catalog/head/bastion_cupola_lod2.glb) |
| `brawler_jaw` | Brawler Jaw | Player | [`art/robots/catalog/head/brawler_jaw.glb`](catalog/head/brawler_jaw.glb) | 7,029 | [1,315](catalog/head/brawler_jaw_lod1.glb) | [380](catalog/head/brawler_jaw_lod2.glb) |
| `bucket_helm` | Bucket Helm | Player | [`art/robots/catalog/head/bucket_helm.glb`](catalog/head/bucket_helm.glb) | 5,764 | [1,074](catalog/head/bucket_helm_lod1.glb) | [296](catalog/head/bucket_helm_lod2.glb) |
| `compound_eye` | Compound Eye Cluster | Player | [`art/robots/catalog/head/compound_eye.glb`](catalog/head/compound_eye.glb) | 6,641 | [1,248](catalog/head/compound_eye_lod1.glb) | [344](catalog/head/compound_eye_lod2.glb) |
| `crosshair_ring` | Crosshair Ring | Player | [`art/robots/catalog/head/crosshair_ring.glb`](catalog/head/crosshair_ring.glb) | 7,065 | [1,307](catalog/head/crosshair_ring_lod1.glb) | [344](catalog/head/crosshair_ring_lod2.glb) |
| `crown_of_wires` | Crown of Wires | Player | [`art/robots/catalog/head/crown_of_wires.glb`](catalog/head/crown_of_wires.glb) | 8,573 | [1,569](catalog/head/crown_of_wires_lod1.glb) | [455](catalog/head/crown_of_wires_lod2.glb) |
| `duskcowl_hood` | Duskcowl Hood | Player | [`art/robots/catalog/head/duskcowl_hood.glb`](catalog/head/duskcowl_hood.glb) | 6,179 | [1,154](catalog/head/duskcowl_hood_lod1.glb) | [320](catalog/head/duskcowl_hood_lod2.glb) |
| `junk_bucket` | Junk Bucket | Player | [`art/robots/catalog/head/junk_bucket.glb`](catalog/head/junk_bucket.glb) | 5,864 | [1,099](catalog/head/junk_bucket_lod1.glb) | [297](catalog/head/junk_bucket_lod2.glb) |
| `kiln_crest` | Kiln Crest | Player | [`art/robots/catalog/head/kiln_crest.glb`](catalog/head/kiln_crest.glb) | 6,076 | [1,124](catalog/head/kiln_crest_lod1.glb) | [322](catalog/head/kiln_crest_lod2.glb) |
| `lookout_dome` | Lookout Dome | Player | [`art/robots/catalog/head/lookout_dome.glb`](catalog/head/lookout_dome.glb) | 6,850 | [1,274](catalog/head/lookout_dome_lod1.glb) | [362](catalog/head/lookout_dome_lod2.glb) |
| `marksman_eye` | Marksman Eye | Player | [`art/robots/catalog/head/marksman_eye.glb`](catalog/head/marksman_eye.glb) | 8,239 | [1,543](catalog/head/marksman_eye_lod1.glb) | [440](catalog/head/marksman_eye_lod2.glb) |
| `nightjar_crest` | Nightjar Crest | Player | [`art/robots/catalog/head/nightjar_crest.glb`](catalog/head/nightjar_crest.glb) | 7,474 | [1,390](catalog/head/nightjar_crest_lod1.glb) | [384](catalog/head/nightjar_crest_lod2.glb) |
| `oracle_halo` | Oracle Halo | Player | [`art/robots/catalog/head/oracle_halo.glb`](catalog/head/oracle_halo.glb) | 10,494 | [1,969](catalog/head/oracle_halo_lod1.glb) | [550](catalog/head/oracle_halo_lod2.glb) |
| `periscope_mast` | Periscope Mast | Player | [`art/robots/catalog/head/periscope_mast.glb`](catalog/head/periscope_mast.glb) | 6,135 | [1,140](catalog/head/periscope_mast_lod1.glb) | [316](catalog/head/periscope_mast_lod2.glb) |
| `scrap_visor` | Scrap Visor | Player | [`art/robots/starter/scrap_visor.glb`](starter/scrap_visor.glb) | 9,605 | [1,806](starter/scrap_visor_lod1.glb) | [498](starter/scrap_visor_lod2.glb) |
| `seer_lantern` | Seer Lantern | Player | [`art/robots/catalog/head/seer_lantern.glb`](catalog/head/seer_lantern.glb) | 8,179 | [1,532](catalog/head/seer_lantern_lod1.glb) | [424](catalog/head/seer_lantern_lod2.glb) |
| `stag_skull` | Stag Skull | Player | [`art/robots/catalog/head/stag_skull.glb`](catalog/head/stag_skull.glb) | 6,966 | [1,304](catalog/head/stag_skull_lod1.glb) | [372](catalog/head/stag_skull_lod2.glb) |
| `twin_lens_binoculars` | Twin-Lens Binoculars | Player | [`art/robots/catalog/head/twin_lens_binoculars.glb`](catalog/head/twin_lens_binoculars.glb) | 9,852 | [1,845](catalog/head/twin_lens_binoculars_lod1.glb) | [532](catalog/head/twin_lens_binoculars_lod2.glb) |
| `war_mask` | War Mask | Player | [`art/robots/catalog/head/war_mask.glb`](catalog/head/war_mask.glb) | 7,071 | [1,321](catalog/head/war_mask_lod1.glb) | [353](catalog/head/war_mask_lod2.glb) |
| `welder_mask` | Welder Mask | Player | [`art/robots/catalog/head/welder_mask.glb`](catalog/head/welder_mask.glb) | 5,916 | [1,103](catalog/head/welder_mask_lod1.glb) | [318](catalog/head/welder_mask_lod2.glb) |

## Locomotion

37 models in the `legs` slot.

| Part ID | In-game name | Used by | Close GLB | Close tris | LOD1 tris | 100 m tris |
| --- | --- | --- | --- | ---: | ---: | ---: |
| `aurora_glide` | Aurora Glide | Player | [`art/robots/catalog/legs/aurora_glide.glb`](catalog/legs/aurora_glide.glb) | 7,398 | [1,390](catalog/legs/aurora_glide_lod1.glb) | [384](catalog/legs/aurora_glide_lod2.glb) |
| `bulldozer_tracks` | Bulldozer Tracks | Player | [`art/robots/catalog/legs/bulldozer_tracks.glb`](catalog/legs/bulldozer_tracks.glb) | 12,332 | [2,318](catalog/legs/bulldozer_tracks_lod1.glb) | [666](catalog/legs/bulldozer_tracks_lod2.glb) |
| `cartwheel_bogies` | Cartwheel Bogies | Player | [`art/robots/catalog/legs/cartwheel_bogies.glb`](catalog/legs/cartwheel_bogies.glb) | 10,916 | [2,052](catalog/legs/cartwheel_bogies_lod1.glb) | [588](catalog/legs/cartwheel_bogies_lod2.glb) |
| `centipede_rig` | Centipede Rig | Player | [`art/robots/catalog/legs/centipede_rig.glb`](catalog/legs/centipede_rig.glb) | 9,146 | [1,716](catalog/legs/centipede_rig_lod1.glb) | [494](catalog/legs/centipede_rig_lod2.glb) |
| `colossus_walker` | Colossus Walker | Player | [`art/robots/catalog/legs/colossus_walker.glb`](catalog/legs/colossus_walker.glb) | 12,276 | [2,308](catalog/legs/colossus_walker_lod1.glb) | [614](catalog/legs/colossus_walker_lod2.glb) |
| `comp_hound_legs` | Hound Legs | Companion | [`art/robots/catalog/legs/comp_hound_legs.glb`](catalog/legs/comp_hound_legs.glb) | 8,148 | [1,512](catalog/legs/comp_hound_legs_lod1.glb) | [436](catalog/legs/comp_hound_legs_lod2.glb) |
| `comp_hover_wheels` | Hover Wheels | Companion | [`art/robots/catalog/legs/comp_hover_wheels.glb`](catalog/legs/comp_hover_wheels.glb) | 8,770 | [1,648](catalog/legs/comp_hover_wheels_lod1.glb) | [474](catalog/legs/comp_hover_wheels_lod2.glb) |
| `comp_mini_treads` | Mini Treads | Companion | [`art/robots/catalog/legs/comp_mini_treads.glb`](catalog/legs/comp_mini_treads.glb) | 9,856 | [1,852](catalog/legs/comp_mini_treads_lod1.glb) | [532](catalog/legs/comp_mini_treads_lod2.glb) |
| `comp_skitter_legs` | Skitter Legs | Companion | [`art/robots/catalog/legs/comp_skitter_legs.glb`](catalog/legs/comp_skitter_legs.glb) | 9,808 | [1,842](catalog/legs/comp_skitter_legs_lod1.glb) | [530](catalog/legs/comp_skitter_legs_lod2.glb) |
| `creeper_crawlers` | Creeper Crawlers | Player | [`art/robots/catalog/legs/creeper_crawlers.glb`](catalog/legs/creeper_crawlers.glb) | 8,586 | [1,609](catalog/legs/creeper_crawlers_lod1.glb) | [446](catalog/legs/creeper_crawlers_lod2.glb) |
| `drift_lifter` | Drift Lifter | Player | [`art/robots/catalog/legs/drift_lifter.glb`](catalog/legs/drift_lifter.glb) | 8,236 | [1,528](catalog/legs/drift_lifter_lod1.glb) | [444](catalog/legs/drift_lifter_lod2.glb) |
| `grasshopper_jacks` | Grasshopper Jacks | Player | [`art/robots/catalog/legs/grasshopper_jacks.glb`](catalog/legs/grasshopper_jacks.glb) | 8,920 | [1,656](catalog/legs/grasshopper_jacks_lod1.glb) | [450](catalog/legs/grasshopper_jacks_lod2.glb) |
| `gyro_monowheel` | Gyro Monowheel | Player | [`art/robots/catalog/legs/gyro_monowheel.glb`](catalog/legs/gyro_monowheel.glb) | 7,642 | [1,436](catalog/legs/gyro_monowheel_lod1.glb) | [410](catalog/legs/gyro_monowheel_lod2.glb) |
| `heavy_treads` | Heavy Treads | Player | [`art/robots/catalog/legs/heavy_treads.glb`](catalog/legs/heavy_treads.glb) | 10,874 | [2,044](catalog/legs/heavy_treads_lod1.glb) | [586](catalog/legs/heavy_treads_lod2.glb) |
| `huntsman_stalker` | Huntsman Stalker | Player | [`art/robots/catalog/legs/huntsman_stalker.glb`](catalog/legs/huntsman_stalker.glb) | 8,188 | [1,538](catalog/legs/huntsman_stalker_lod1.glb) | [442](catalog/legs/huntsman_stalker_lod2.glb) |
| `junk_wheels` | Junk Wheels | Player | [`art/robots/catalog/legs/junk_wheels.glb`](catalog/legs/junk_wheels.glb) | 9,324 | [1,752](catalog/legs/junk_wheels_lod1.glb) | [502](catalog/legs/junk_wheels_lod2.glb) |
| `kick_jets` | Kick Jets | Player | [`art/robots/catalog/legs/kick_jets.glb`](catalog/legs/kick_jets.glb) | 7,858 | [1,476](catalog/legs/kick_jets_lod1.glb) | [408](catalog/legs/kick_jets_lod2.glb) |
| `lynx_runners` | Lynx Runners | Player | [`art/robots/catalog/legs/lynx_runners.glb`](catalog/legs/lynx_runners.glb) | 8,748 | [1,642](catalog/legs/lynx_runners_lod1.glb) | [472](catalog/legs/lynx_runners_lod2.glb) |
| `maglev_sled` | Maglev Sled | Player | [`art/robots/catalog/legs/maglev_sled.glb`](catalog/legs/maglev_sled.glb) | 8,721 | [1,640](catalog/legs/maglev_sled_lod1.glb) | [470](catalog/legs/maglev_sled_lod2.glb) |
| `mantis_stalkers` | Mantis Stalkers | Player | [`art/robots/catalog/legs/mantis_stalkers.glb`](catalog/legs/mantis_stalkers.glb) | 7,676 | [1,436](catalog/legs/mantis_stalkers_lod1.glb) | [398](catalog/legs/mantis_stalkers_lod2.glb) |
| `mudcrawler_treads` | Mudcrawler Treads | Player | [`art/robots/catalog/legs/mudcrawler_treads.glb`](catalog/legs/mudcrawler_treads.glb) | 10,218 | [1,920](catalog/legs/mudcrawler_treads_lod1.glb) | [552](catalog/legs/mudcrawler_treads_lod2.glb) |
| `ox_quad` | Ox Quad | Player | [`art/robots/catalog/legs/ox_quad.glb`](catalog/legs/ox_quad.glb) | 10,716 | [2,004](catalog/legs/ox_quad_lod1.glb) | [574](catalog/legs/ox_quad_lod2.glb) |
| `phantom_skids` | Phantom Skids | Player | [`art/robots/catalog/legs/phantom_skids.glb`](catalog/legs/phantom_skids.glb) | 6,128 | [1,144](catalog/legs/phantom_skids_lod1.glb) | [331](catalog/legs/phantom_skids_lod2.glb) |
| `pogo_struts` | Pogo Struts | Player | [`art/robots/catalog/legs/pogo_struts.glb`](catalog/legs/pogo_struts.glb) | 9,416 | [1,770](catalog/legs/pogo_struts_lod1.glb) | [506](catalog/legs/pogo_struts_lod2.glb) |
| `prowler_stilts` | Prowler Stilts | Player | [`art/robots/catalog/legs/prowler_stilts.glb`](catalog/legs/prowler_stilts.glb) | 8,370 | [1,572](catalog/legs/prowler_stilts_lod1.glb) | [452](catalog/legs/prowler_stilts_lod2.glb) |
| `razorrim_wheels` | Razorrim Wheels | Player | [`art/robots/catalog/legs/razorrim_wheels.glb`](catalog/legs/razorrim_wheels.glb) | 11,224 | [2,110](catalog/legs/razorrim_wheels_lod1.glb) | [606](catalog/legs/razorrim_wheels_lod2.glb) |
| `scout_wheels` | Scout Wheels | Player | [`art/robots/starter/scout_wheels.glb`](starter/scout_wheels.glb) | 12,484 | [2,346](starter/scout_wheels_lod1.glb) | [648](starter/scout_wheels_lod2.glb) |
| `seraph_jets` | Seraph Jets | Player | [`art/robots/catalog/legs/seraph_jets.glb`](catalog/legs/seraph_jets.glb) | 8,234 | [1,546](catalog/legs/seraph_jets_lod1.glb) | [444](catalog/legs/seraph_jets_lod2.glb) |
| `skate_casters` | Skate Casters | Player | [`art/robots/catalog/legs/skate_casters.glb`](catalog/legs/skate_casters.glb) | 12,752 | [2,396](catalog/legs/skate_casters_lod1.glb) | [688](catalog/legs/skate_casters_lod2.glb) |
| `skimmer_skirt` | Skimmer Hover Skirt | Player | [`art/robots/catalog/legs/skimmer_skirt.glb`](catalog/legs/skimmer_skirt.glb) | 5,468 | [1,028](catalog/legs/skimmer_skirt_lod1.glb) | [284](catalog/legs/skimmer_skirt_lod2.glb) |
| `slag_walkers` | Slag Walkers | Player | [`art/robots/catalog/legs/slag_walkers.glb`](catalog/legs/slag_walkers.glb) | 10,280 | [1,930](catalog/legs/slag_walkers_lod1.glb) | [554](catalog/legs/slag_walkers_lod2.glb) |
| `smelter_treads` | Smelter Treads | Player | [`art/robots/catalog/legs/smelter_treads.glb`](catalog/legs/smelter_treads.glb) | 11,460 | [2,154](catalog/legs/smelter_treads_lod1.glb) | [618](catalog/legs/smelter_treads_lod2.glb) |
| `strider_legs` | Strider Legs | Player | [`art/robots/catalog/legs/strider_legs.glb`](catalog/legs/strider_legs.glb) | 10,292 | [1,932](catalog/legs/strider_legs_lod1.glb) | [554](catalog/legs/strider_legs_lod2.glb) |
| `tick_rig` | Tick Spider Rig | Player | [`art/robots/catalog/legs/tick_rig.glb`](catalog/legs/tick_rig.glb) | 9,338 | [1,752](catalog/legs/tick_rig_lod1.glb) | [504](catalog/legs/tick_rig_lod2.glb) |
| `titan_stride` | Titan Stride | Player | [`art/robots/catalog/legs/titan_stride.glb`](catalog/legs/titan_stride.glb) | 12,572 | [2,364](catalog/legs/titan_stride_lod1.glb) | [678](catalog/legs/titan_stride_lod2.glb) |
| `walker_legs` | Walker Legs | Player | [`art/robots/catalog/legs/walker_legs.glb`](catalog/legs/walker_legs.glb) | 9,798 | [1,842](catalog/legs/walker_legs_lod1.glb) | [528](catalog/legs/walker_legs_lod2.glb) |
| `wisp_tripod` | Wisp Tripod | Player | [`art/robots/catalog/legs/wisp_tripod.glb`](catalog/legs/wisp_tripod.glb) | 6,472 | [1,210](catalog/legs/wisp_tripod_lod1.glb) | [332](catalog/legs/wisp_tripod_lod2.glb) |

## Weapons

89 models in the `weapon` slot.

| Part ID | In-game name | Used by | Close GLB | Close tris | LOD1 tris | 100 m tris |
| --- | --- | --- | --- | ---: | ---: | ---: |
| `anvil_hammer` | Anvil Hammer | Player | [`art/robots/catalog/weapon/anvil_hammer.glb`](catalog/weapon/anvil_hammer.glb) | 7,386 | [1,374](catalog/weapon/anvil_hammer_lod1.glb) | [384](catalog/weapon/anvil_hammer_lod2.glb) |
| `arc_caster` | Arc Caster | Player | [`art/robots/catalog/weapon/arc_caster.glb`](catalog/weapon/arc_caster.glb) | 8,544 | [1,594](catalog/weapon/arc_caster_lod1.glb) | [436](catalog/weapon/arc_caster_lod2.glb) |
| `augur_drill` | Augur Drill | Player | [`art/robots/catalog/weapon/augur_drill.glb`](catalog/weapon/augur_drill.glb) | 6,869 | [1,284](catalog/weapon/augur_drill_lod1.glb) | [370](catalog/weapon/augur_drill_lod2.glb) |
| `bloodletter` | Bloodletter | Player | [`art/robots/catalog/weapon/bloodletter.glb`](catalog/weapon/bloodletter.glb) | 10,297 | [1,900](catalog/weapon/bloodletter_lod1.glb) | [554](catalog/weapon/bloodletter_lod2.glb) |
| `boilermaker` | Boilermaker | Player | [`art/robots/catalog/weapon/boilermaker.glb`](catalog/weapon/boilermaker.glb) | 7,726 | [1,448](catalog/weapon/boilermaker_lod1.glb) | [410](catalog/weapon/boilermaker_lod2.glb) |
| `bolt_burster` | Bolt Burster | Player | [`art/robots/catalog/weapon/bolt_burster.glb`](catalog/weapon/bolt_burster.glb) | 8,870 | [1,644](catalog/weapon/bolt_burster_lod1.glb) | [460](catalog/weapon/bolt_burster_lod2.glb) |
| `brass_hornet` | Brass Hornet | Player | [`art/robots/catalog/weapon/brass_hornet.glb`](catalog/weapon/brass_hornet.glb) | 9,926 | [1,848](catalog/weapon/brass_hornet_lod1.glb) | [516](catalog/weapon/brass_hornet_lod2.glb) |
| `bunkerbuster` | Bunkerbuster Howitzer | Player | [`art/robots/catalog/weapon/bunkerbuster.glb`](catalog/weapon/bunkerbuster.glb) | 8,741 | [1,624](catalog/weapon/bunkerbuster_lod1.glb) | [472](catalog/weapon/bunkerbuster_lod2.glb) |
| `butcher_cleaver` | Butcher Cleaver | Player | [`art/robots/catalog/weapon/butcher_cleaver.glb`](catalog/weapon/butcher_cleaver.glb) | 6,790 | [1,277](catalog/weapon/butcher_cleaver_lod1.glb) | [350](catalog/weapon/butcher_cleaver_lod2.glb) |
| `buzz_saw` | Buzz Saw | Player | [`art/robots/starter/buzz_saw.glb`](starter/buzz_saw.glb) | 10,629 | [1,975](starter/buzz_saw_lod1.glb) | [574](starter/buzz_saw_lod2.glb) |
| `chain_whip` | Chain Whip | Player | [`art/robots/catalog/weapon/chain_whip.glb`](catalog/weapon/chain_whip.glb) | 6,771 | [1,250](catalog/weapon/chain_whip_lod1.glb) | [341](catalog/weapon/chain_whip_lod2.glb) |
| `cinder_hose` | Cinder Hose | Player | [`art/robots/catalog/weapon/cinder_hose.glb`](catalog/weapon/cinder_hose.glb) | 7,892 | [1,483](catalog/weapon/cinder_hose_lod1.glb) | [422](catalog/weapon/cinder_hose_lod2.glb) |
| `comp_arc_zapper` | Arc Zapper | Companion | [`art/robots/catalog/weapon/comp_arc_zapper.glb`](catalog/weapon/comp_arc_zapper.glb) | 8,863 | [1,643](catalog/weapon/comp_arc_zapper_lod1.glb) | [476](catalog/weapon/comp_arc_zapper_lod2.glb) |
| `comp_needle_laser` | Needle Laser | Companion | [`art/robots/catalog/weapon/comp_needle_laser.glb`](catalog/weapon/comp_needle_laser.glb) | 7,975 | [1,495](catalog/weapon/comp_needle_laser_lod1.glb) | [426](catalog/weapon/comp_needle_laser_lod2.glb) |
| `comp_snip_saw` | Snip Saw | Companion | [`art/robots/catalog/weapon/comp_snip_saw.glb`](catalog/weapon/comp_snip_saw.glb) | 6,728 | [1,260](catalog/weapon/comp_snip_saw_lod1.glb) | [362](catalog/weapon/comp_snip_saw_lod2.glb) |
| `comp_tack_driver` | Tack Driver | Companion | [`art/robots/catalog/weapon/comp_tack_driver.glb`](catalog/weapon/comp_tack_driver.glb) | 6,873 | [1,291](catalog/weapon/comp_tack_driver_lod1.glb) | [354](catalog/weapon/comp_tack_driver_lod2.glb) |
| `crucible_hammer` | Crucible Hammer | Player | [`art/robots/catalog/weapon/crucible_hammer.glb`](catalog/weapon/crucible_hammer.glb) | 7,769 | [1,444](catalog/weapon/crucible_hammer_lod1.glb) | [420](catalog/weapon/crucible_hammer_lod2.glb) |
| `doublewide_breacher` | Doublewide Breacher | Player | [`art/robots/catalog/weapon/doublewide_breacher.glb`](catalog/weapon/doublewide_breacher.glb) | 7,421 | [1,390](catalog/weapon/doublewide_breacher_lod1.glb) | [396](catalog/weapon/doublewide_breacher_lod2.glb) |
| `duskbore_cannon` | Duskbore Cannon | Player | [`art/robots/catalog/weapon/duskbore_cannon.glb`](catalog/weapon/duskbore_cannon.glb) | 9,289 | [1,746](catalog/weapon/duskbore_cannon_lod1.glb) | [482](catalog/weapon/duskbore_cannon_lod2.glb) |
| `flak_tosser` | Flak Tosser | Player | [`art/robots/catalog/weapon/flak_tosser.glb`](catalog/weapon/flak_tosser.glb) | 6,921 | [1,297](catalog/weapon/flak_tosser_lod1.glb) | [374](catalog/weapon/flak_tosser_lod2.glb) |
| `flare_pistol` | Flare Pistol | Player | [`art/robots/catalog/weapon/flare_pistol.glb`](catalog/weapon/flare_pistol.glb) | 8,014 | [1,493](catalog/weapon/flare_pistol_lod1.glb) | [420](catalog/weapon/flare_pistol_lod2.glb) |
| `flock_pod` | Flock Rocket Pod | Player | [`art/robots/catalog/weapon/flock_pod.glb`](catalog/weapon/flock_pod.glb) | 7,888 | [1,481](catalog/weapon/flock_pod_lod1.glb) | [426](catalog/weapon/flock_pod_lod2.glb) |
| `focus_lance` | Focus Lance | Player | [`art/robots/catalog/weapon/focus_lance.glb`](catalog/weapon/focus_lance.glb) | 8,798 | [1,641](catalog/weapon/focus_lance_lod1.glb) | [474](catalog/weapon/focus_lance_lod2.glb) |
| `grandmother_engine` | The Grandmother Engine | Player | [`art/robots/catalog/weapon/grandmother_engine.glb`](catalog/weapon/grandmother_engine.glb) | 12,802 | [2,406](catalog/weapon/grandmother_engine_lod1.glb) | [688](catalog/weapon/grandmother_engine_lod2.glb) |
| `grapple_claw` | Grapple Claw | Player | [`art/robots/catalog/weapon/grapple_claw.glb`](catalog/weapon/grapple_claw.glb) | 7,697 | [1,445](catalog/weapon/grapple_claw_lod1.glb) | [416](catalog/weapon/grapple_claw_lod2.glb) |
| `gravedigger_claw` | Gravedigger Claw | Player | [`art/robots/catalog/weapon/gravedigger_claw.glb`](catalog/weapon/gravedigger_claw.glb) | 8,666 | [1,613](catalog/weapon/gravedigger_claw_lod1.glb) | [468](catalog/weapon/gravedigger_claw_lod2.glb) |
| `gutter_scattergun` | Gutter Scattergun | Player | [`art/robots/catalog/weapon/gutter_scattergun.glb`](catalog/weapon/gutter_scattergun.glb) | 6,669 | [1,246](catalog/weapon/gutter_scattergun_lod1.glb) | [346](catalog/weapon/gutter_scattergun_lod2.glb) |
| `hailstorm_pod` | Hailstorm Pod | Player | [`art/robots/catalog/weapon/hailstorm_pod.glb`](catalog/weapon/hailstorm_pod.glb) | 8,355 | [1,540](catalog/weapon/hailstorm_pod_lod1.glb) | [434](catalog/weapon/hailstorm_pod_lod2.glb) |
| `harrier_burst` | Harrier Burst Rifle | Player | [`art/robots/catalog/weapon/harrier_burst.glb`](catalog/weapon/harrier_burst.glb) | 8,036 | [1,496](catalog/weapon/harrier_burst_lod1.glb) | [424](catalog/weapon/harrier_burst_lod2.glb) |
| `headsman_axe` | Headsman Axe | Player | [`art/robots/catalog/weapon/headsman_axe.glb`](catalog/weapon/headsman_axe.glb) | 7,818 | [1,464](catalog/weapon/headsman_axe_lod1.glb) | [406](catalog/weapon/headsman_axe_lod2.glb) |
| `hook_harpoon` | Hook Harpoon | Player | [`art/robots/catalog/weapon/hook_harpoon.glb`](catalog/weapon/hook_harpoon.glb) | 9,242 | [1,729](catalog/weapon/hook_harpoon_lod1.glb) | [458](catalog/weapon/hook_harpoon_lod2.glb) |
| `ion_laser` | Ion Laser | Player | [`art/robots/catalog/weapon/ion_laser.glb`](catalog/weapon/ion_laser.glb) | 8,420 | [1,569](catalog/weapon/ion_laser_lod1.glb) | [452](catalog/weapon/ion_laser_lod2.glb) |
| `kiln_mother` | The Kiln Mother | Player | [`art/robots/catalog/weapon/kiln_mother.glb`](catalog/weapon/kiln_mother.glb) | 9,846 | [1,842](catalog/weapon/kiln_mother_lod1.glb) | [532](catalog/weapon/kiln_mother_lod2.glb) |
| `kingfisher_grapple` | Kingfisher Grapple | Player | [`art/robots/catalog/weapon/kingfisher_grapple.glb`](catalog/weapon/kingfisher_grapple.glb) | 9,035 | [1,682](catalog/weapon/kingfisher_grapple_lod1.glb) | [486](catalog/weapon/kingfisher_grapple_lod2.glb) |
| `last_argument` | The Last Argument | Player | [`art/robots/catalog/weapon/last_argument.glb`](catalog/weapon/last_argument.glb) | 10,175 | [1,909](catalog/weapon/last_argument_lod1.glb) | [537](catalog/weapon/last_argument_lod2.glb) |
| `longsight_rifle` | Longsight Rifle | Player | [`art/robots/catalog/weapon/longsight_rifle.glb`](catalog/weapon/longsight_rifle.glb) | 8,587 | [1,600](catalog/weapon/longsight_rifle_lod1.glb) | [456](catalog/weapon/longsight_rifle_lod2.glb) |
| `magpie_rack` | Magpie Swarm Rack | Player | [`art/robots/catalog/weapon/magpie_rack.glb`](catalog/weapon/magpie_rack.glb) | 8,743 | [1,644](catalog/weapon/magpie_rack_lod1.glb) | [454](catalog/weapon/magpie_rack_lod2.glb) |
| `mantle_bore` | Mantle Bore | Player | [`art/robots/catalog/weapon/mantle_bore.glb`](catalog/weapon/mantle_bore.glb) | 8,979 | [1,670](catalog/weapon/mantle_bore_lod1.glb) | [484](catalog/weapon/mantle_bore_lod2.glb) |
| `maw_scattercannon` | Maw Scattercannon | Player | [`art/robots/catalog/weapon/maw_scattercannon.glb`](catalog/weapon/maw_scattercannon.glb) | 8,446 | [1,577](catalog/weapon/maw_scattercannon_lod1.glb) | [450](catalog/weapon/maw_scattercannon_lod2.glb) |
| `molten_lance` | Molten Lance | Player | [`art/robots/catalog/weapon/molten_lance.glb`](catalog/weapon/molten_lance.glb) | 9,211 | [1,714](catalog/weapon/molten_lance_lod1.glb) | [458](catalog/weapon/molten_lance_lod2.glb) |
| `mule_carbine` | Mule Carbine | Player | [`art/robots/catalog/weapon/mule_carbine.glb`](catalog/weapon/mule_carbine.glb) | 8,421 | [1,577](catalog/weapon/mule_carbine_lod1.glb) | [450](catalog/weapon/mule_carbine_lod2.glb) |
| `needle_rail` | Needle Rail | Player | [`art/robots/catalog/weapon/needle_rail.glb`](catalog/weapon/needle_rail.glb) | 8,473 | [1,593](catalog/weapon/needle_rail_lod1.glb) | [452](catalog/weapon/needle_rail_lod2.glb) |
| `nightfall_maul` | Nightfall Maul | Player | [`art/robots/catalog/weapon/nightfall_maul.glb`](catalog/weapon/nightfall_maul.glb) | 7,664 | [1,435](catalog/weapon/nightfall_maul_lod1.glb) | [404](catalog/weapon/nightfall_maul_lod2.glb) |
| `nightwatch_lmg` | Nightwatch LMG | Player | [`art/robots/catalog/weapon/nightwatch_lmg.glb`](catalog/weapon/nightwatch_lmg.glb) | 9,755 | [1,830](catalog/weapon/nightwatch_lmg_lod1.glb) | [506](catalog/weapon/nightwatch_lmg_lod2.glb) |
| `ninefold_halo` | Ninefold Halo | Player | [`art/robots/catalog/weapon/ninefold_halo.glb`](catalog/weapon/ninefold_halo.glb) | 11,599 | [2,177](catalog/weapon/ninefold_halo_lod1.glb) | [602](catalog/weapon/ninefold_halo_lod2.glb) |
| `pipe_club` | Pipe Club | Player | [`art/robots/catalog/weapon/pipe_club.glb`](catalog/weapon/pipe_club.glb) | 6,311 | [1,173](catalog/weapon/pipe_club_lod1.glb) | [340](catalog/weapon/pipe_club_lod2.glb) |
| `pipe_scatter` | Pipe Scatter | Player | [`art/robots/catalog/weapon/pipe_scatter.glb`](catalog/weapon/pipe_scatter.glb) | 6,710 | [1,252](catalog/weapon/pipe_scatter_lod1.glb) | [362](catalog/weapon/pipe_scatter_lod2.glb) |
| `piston_ram` | Piston Ram | Player | [`art/robots/catalog/weapon/piston_ram.glb`](catalog/weapon/piston_ram.glb) | 6,715 | [1,249](catalog/weapon/piston_ram_lod1.glb) | [356](catalog/weapon/piston_ram_lod2.glb) |
| `plasma_spitter` | Plasma Spitter | Player | [`art/robots/catalog/weapon/plasma_spitter.glb`](catalog/weapon/plasma_spitter.glb) | 9,250 | [1,724](catalog/weapon/plasma_spitter_lod1.glb) | [498](catalog/weapon/plasma_spitter_lod2.glb) |
| `pounder_cannon` | Pounder Cannon | Player | [`art/robots/catalog/weapon/pounder_cannon.glb`](catalog/weapon/pounder_cannon.glb) | 7,791 | [1,458](catalog/weapon/pounder_cannon_lod1.glb) | [420](catalog/weapon/pounder_cannon_lod2.glb) |
| `power_fist` | Power Fist | Player | [`art/robots/catalog/weapon/power_fist.glb`](catalog/weapon/power_fist.glb) | 7,978 | [1,481](catalog/weapon/power_fist_lod1.glb) | [424](catalog/weapon/power_fist_lod2.glb) |
| `prism_lance` | Prism Lance | Player | [`art/robots/catalog/weapon/prism_lance.glb`](catalog/weapon/prism_lance.glb) | 7,908 | [1,473](catalog/weapon/prism_lance_lod1.glb) | [426](catalog/weapon/prism_lance_lod2.glb) |
| `pyre_lance` | Pyre Lance | Player | [`art/robots/catalog/weapon/pyre_lance.glb`](catalog/weapon/pyre_lance.glb) | 8,505 | [1,584](catalog/weapon/pyre_lance_lod1.glb) | [448](catalog/weapon/pyre_lance_lod2.glb) |
| `rattler_smg` | Rattler SMG | Player | [`art/robots/catalog/weapon/rattler_smg.glb`](catalog/weapon/rattler_smg.glb) | 8,799 | [1,646](catalog/weapon/rattler_smg_lod1.glb) | [452](catalog/weapon/rattler_smg_lod2.glb) |
| `rebar_machete` | Rebar Machete | Player | [`art/robots/catalog/weapon/rebar_machete.glb`](catalog/weapon/rebar_machete.glb) | 5,906 | [1,090](catalog/weapon/rebar_machete_lod1.glb) | [306](catalog/weapon/rebar_machete_lod2.glb) |
| `requiem` | Requiem | Player | [`art/robots/catalog/weapon/requiem.glb`](catalog/weapon/requiem.glb) | 11,470 | [2,143](catalog/weapon/requiem_lod1.glb) | [568](catalog/weapon/requiem_lod2.glb) |
| `riot_scattercannon` | Riot Scattercannon | Player | [`art/robots/catalog/weapon/riot_scattercannon.glb`](catalog/weapon/riot_scattercannon.glb) | 8,199 | [1,527](catalog/weapon/riot_scattercannon_lod1.glb) | [432](catalog/weapon/riot_scattercannon_lod2.glb) |
| `ripsaw_bar` | Ripsaw Bar | Player | [`art/robots/catalog/weapon/ripsaw_bar.glb`](catalog/weapon/ripsaw_bar.glb) | 9,270 | [1,731](catalog/weapon/ripsaw_bar_lod1.glb) | [496](catalog/weapon/ripsaw_bar_lod2.glb) |
| `rivet_gun` | Rivet Gun | Player | [`art/robots/catalog/weapon/rivet_gun.glb`](catalog/weapon/rivet_gun.glb) | 7,123 | [1,330](catalog/weapon/rivet_gun_lod1.glb) | [374](catalog/weapon/rivet_gun_lod2.glb) |
| `rivet_storm` | Rivet Storm | Player | [`art/robots/catalog/weapon/rivet_storm.glb`](catalog/weapon/rivet_storm.glb) | 8,658 | [1,627](catalog/weapon/rivet_storm_lod1.glb) | [460](catalog/weapon/rivet_storm_lod2.glb) |
| `scrap_kings_scepter` | Scrap King's Scepter | Player | [`art/robots/catalog/weapon/scrap_kings_scepter.glb`](catalog/weapon/scrap_kings_scepter.glb) | 8,219 | [1,531](catalog/weapon/scrap_kings_scepter_lod1.glb) | [441](catalog/weapon/scrap_kings_scepter_lod2.glb) |
| `scrap_rifle` | Scrap Rifle | Player | [`art/robots/starter/scrap_rifle.glb`](starter/scrap_rifle.glb) | 7,699 | [1,438](starter/scrap_rifle_lod1.glb) | [400](starter/scrap_rifle_lod2.glb) |
| `seam_cutter` | Seam Cutter Beam | Player | [`art/robots/catalog/weapon/seam_cutter.glb`](catalog/weapon/seam_cutter.glb) | 8,276 | [1,531](catalog/weapon/seam_cutter_lod1.glb) | [442](catalog/weapon/seam_cutter_lod2.glb) |
| `searchlight_focus` | Searchlight Focus | Player | [`art/robots/catalog/weapon/searchlight_focus.glb`](catalog/weapon/searchlight_focus.glb) | 8,652 | [1,612](catalog/weapon/searchlight_focus_lod1.glb) | [467](catalog/weapon/searchlight_focus_lod2.glb) |
| `searing_edge` | Searing Edge | Player | [`art/robots/catalog/weapon/searing_edge.glb`](catalog/weapon/searing_edge.glb) | 7,043 | [1,324](catalog/weapon/searing_edge_lod1.glb) | [359](catalog/weapon/searing_edge_lod2.glb) |
| `shock_prod` | Shock Prod | Player | [`art/robots/catalog/weapon/shock_prod.glb`](catalog/weapon/shock_prod.glb) | 6,567 | [1,193](catalog/weapon/shock_prod_lod1.glb) | [351](catalog/weapon/shock_prod_lod2.glb) |
| `skyburst_quad` | Skyburst Quad | Player | [`art/robots/catalog/weapon/skyburst_quad.glb`](catalog/weapon/skyburst_quad.glb) | 9,267 | [1,716](catalog/weapon/skyburst_quad_lod1.glb) | [476](catalog/weapon/skyburst_quad_lod2.glb) |
| `skyhammer_launcher` | Skyhammer Launcher | Player | [`art/robots/catalog/weapon/skyhammer_launcher.glb`](catalog/weapon/skyhammer_launcher.glb) | 8,398 | [1,552](catalog/weapon/skyhammer_launcher_lod1.glb) | [448](catalog/weapon/skyhammer_launcher_lod2.glb) |
| `slag_mortar` | Slag Mortar | Player | [`art/robots/catalog/weapon/slag_mortar.glb`](catalog/weapon/slag_mortar.glb) | 9,264 | [1,732](catalog/weapon/slag_mortar_lod1.glb) | [481](catalog/weapon/slag_mortar_lod2.glb) |
| `slug_cannon` | Slug Cannon | Player | [`art/robots/catalog/weapon/slug_cannon.glb`](catalog/weapon/slug_cannon.glb) | 9,587 | [1,776](catalog/weapon/slug_cannon_lod1.glb) | [508](catalog/weapon/slug_cannon_lod2.glb) |
| `spade_claw` | Spade Claw | Player | [`art/robots/catalog/weapon/spade_claw.glb`](catalog/weapon/spade_claw.glb) | 6,988 | [1,301](catalog/weapon/spade_claw_lod1.glb) | [370](catalog/weapon/spade_claw_lod2.glb) |
| `staple_driver` | Staple Driver | Player | [`art/robots/catalog/weapon/staple_driver.glb`](catalog/weapon/staple_driver.glb) | 7,231 | [1,338](catalog/weapon/staple_driver_lod1.glb) | [378](catalog/weapon/staple_driver_lod2.glb) |
| `stormcaller_spindle` | Stormcaller Spindle | Player | [`art/robots/catalog/weapon/stormcaller_spindle.glb`](catalog/weapon/stormcaller_spindle.glb) | 9,443 | [1,746](catalog/weapon/stormcaller_spindle_lod1.glb) | [496](catalog/weapon/stormcaller_spindle_lod2.glb) |
| `sunflare_lobber` | Sunflare Lobber | Player | [`art/robots/catalog/weapon/sunflare_lobber.glb`](catalog/weapon/sunflare_lobber.glb) | 9,519 | [1,778](catalog/weapon/sunflare_lobber_lod1.glb) | [476](catalog/weapon/sunflare_lobber_lod2.glb) |
| `sunspear` | Sunspear | Player | [`art/robots/catalog/weapon/sunspear.glb`](catalog/weapon/sunspear.glb) | 10,430 | [1,958](catalog/weapon/sunspear_lod1.glb) | [550](catalog/weapon/sunspear_lod2.glb) |
| `tack_spitter` | Tack Spitter | Player | [`art/robots/catalog/weapon/tack_spitter.glb`](catalog/weapon/tack_spitter.glb) | 7,230 | [1,357](catalog/weapon/tack_spitter_lod1.glb) | [378](catalog/weapon/tack_spitter_lod2.glb) |
| `tempest_coil` | Tempest Coil | Player | [`art/robots/catalog/weapon/tempest_coil.glb`](catalog/weapon/tempest_coil.glb) | 9,669 | [1,803](catalog/weapon/tempest_coil_lod1.glb) | [500](catalog/weapon/tempest_coil_lod2.glb) |
| `the_undertow` | The Undertow | Player | [`art/robots/catalog/weapon/the_undertow.glb`](catalog/weapon/the_undertow.glb) | 9,751 | [1,829](catalog/weapon/the_undertow_lod1.glb) | [527](catalog/weapon/the_undertow_lod2.glb) |
| `thornball_mace` | Thornball Mace | Player | [`art/robots/catalog/weapon/thornball_mace.glb`](catalog/weapon/thornball_mace.glb) | 7,109 | [1,334](catalog/weapon/thornball_mace_lod1.glb) | [376](catalog/weapon/thornball_mace_lod2.glb) |
| `thunderclap` | Thunderclap | Player | [`art/robots/catalog/weapon/thunderclap.glb`](catalog/weapon/thunderclap.glb) | 11,934 | [2,216](catalog/weapon/thunderclap_lod1.glb) | [594](catalog/weapon/thunderclap_lod2.glb) |
| `triplet_carbine` | Triplet Carbine | Player | [`art/robots/catalog/weapon/triplet_carbine.glb`](catalog/weapon/triplet_carbine.glb) | 7,016 | [1,317](catalog/weapon/triplet_carbine_lod1.glb) | [374](catalog/weapon/triplet_carbine_lod2.glb) |
| `tunnelmouth_excavator` | Tunnelmouth Excavator | Player | [`art/robots/catalog/weapon/tunnelmouth_excavator.glb`](catalog/weapon/tunnelmouth_excavator.glb) | 9,508 | [1,783](catalog/weapon/tunnelmouth_excavator_lod1.glb) | [512](catalog/weapon/tunnelmouth_excavator_lod2.glb) |
| `veilpiercer_rifle` | Veilpiercer Rifle | Player | [`art/robots/catalog/weapon/veilpiercer_rifle.glb`](catalog/weapon/veilpiercer_rifle.glb) | 8,461 | [1,572](catalog/weapon/veilpiercer_rifle_lod1.glb) | [438](catalog/weapon/veilpiercer_rifle_lod2.glb) |
| `vespa_flak_hive` | Vespa Flak Hive | Player | [`art/robots/catalog/weapon/vespa_flak_hive.glb`](catalog/weapon/vespa_flak_hive.glb) | 9,815 | [1,832](catalog/weapon/vespa_flak_hive_lod1.glb) | [530](catalog/weapon/vespa_flak_hive_lod2.glb) |
| `violet_reaver` | Violet Reaver | Player | [`art/robots/catalog/weapon/violet_reaver.glb`](catalog/weapon/violet_reaver.glb) | 7,060 | [1,321](catalog/weapon/violet_reaver_lod1.glb) | [366](catalog/weapon/violet_reaver_lod2.glb) |
| `wardens_gavel` | Warden's Gavel | Player | [`art/robots/catalog/weapon/wardens_gavel.glb`](catalog/weapon/wardens_gavel.glb) | 11,095 | [2,081](catalog/weapon/wardens_gavel_lod1.glb) | [576](catalog/weapon/wardens_gavel_lod2.glb) |
| `widowmaker` | Widowmaker | Player | [`art/robots/catalog/weapon/widowmaker.glb`](catalog/weapon/widowmaker.glb) | 9,922 | [1,888](catalog/weapon/widowmaker_lod1.glb) | [512](catalog/weapon/widowmaker_lod2.glb) |
| `winch_grapple` | Winch Grapple | Player | [`art/robots/catalog/weapon/winch_grapple.glb`](catalog/weapon/winch_grapple.glb) | 8,057 | [1,505](catalog/weapon/winch_grapple_lod1.glb) | [430](catalog/weapon/winch_grapple_lod2.glb) |
| `wisp_lobber` | Wisp Lobber | Player | [`art/robots/catalog/weapon/wisp_lobber.glb`](catalog/weapon/wisp_lobber.glb) | 8,807 | [1,632](catalog/weapon/wisp_lobber_lod1.glb) | [468](catalog/weapon/wisp_lobber_lod2.glb) |

## Cores

29 models in the `core` slot.

| Part ID | In-game name | Used by | Close GLB | Close tris | LOD1 tris | 100 m tris |
| --- | --- | --- | --- | ---: | ---: | ---: |
| `abyss_reactor` | Abyss Reactor | Player | [`art/robots/catalog/core/abyss_reactor.glb`](catalog/core/abyss_reactor.glb) | 7,595 | [1,426](catalog/core/abyss_reactor_lod1.glb) | [409](catalog/core/abyss_reactor_lod2.glb) |
| `amethyst_coil` | Amethyst Coil | Player | [`art/robots/catalog/core/amethyst_coil.glb`](catalog/core/amethyst_coil.glb) | 4,856 | [900](catalog/core/amethyst_coil_lod1.glb) | [262](catalog/core/amethyst_coil_lod2.glb) |
| `battery_core` | Battery Core | Player | [`art/robots/starter/battery_core.glb`](starter/battery_core.glb) | 7,587 | [1,425](starter/battery_core_lod1.glb) | [394](starter/battery_core_lod2.glb) |
| `bellows_core` | Bellows Core | Player | [`art/robots/catalog/core/bellows_core.glb`](catalog/core/bellows_core.glb) | 6,320 | [1,150](catalog/core/bellows_core_lod1.glb) | [332](catalog/core/bellows_core_lod2.glb) |
| `comp_micro_cell` | Micro Cell | Companion | [`art/robots/catalog/core/comp_micro_cell.glb`](catalog/core/comp_micro_cell.glb) | 4,905 | [920](catalog/core/comp_micro_cell_lod1.glb) | [255](catalog/core/comp_micro_cell_lod2.glb) |
| `crucible_heart` | Crucible Heart | Player | [`art/robots/catalog/core/crucible_heart.glb`](catalog/core/crucible_heart.glb) | 7,278 | [1,363](catalog/core/crucible_heart_lod1.glb) | [386](catalog/core/crucible_heart_lod2.glb) |
| `dynamo_cell` | Dynamo Cell | Player | [`art/robots/catalog/core/dynamo_cell.glb`](catalog/core/dynamo_cell.glb) | 6,420 | [1,129](catalog/core/dynamo_cell_lod1.glb) | [340](catalog/core/dynamo_cell_lod2.glb) |
| `eclipse_engine` | Eclipse Engine | Player | [`art/robots/catalog/core/eclipse_engine.glb`](catalog/core/eclipse_engine.glb) | 7,484 | [1,399](catalog/core/eclipse_engine_lod1.glb) | [404](catalog/core/eclipse_engine_lod2.glb) |
| `furnace_heart` | Furnace Heart | Player | [`art/robots/catalog/core/furnace_heart.glb`](catalog/core/furnace_heart.glb) | 5,141 | [954](catalog/core/furnace_heart_lod1.glb) | [266](catalog/core/furnace_heart_lod2.glb) |
| `geode_core` | Geode Core | Player | [`art/robots/catalog/core/geode_core.glb`](catalog/core/geode_core.glb) | 5,550 | [1,043](catalog/core/geode_core_lod1.glb) | [300](catalog/core/geode_core_lod2.glb) |
| `glacier_core` | Glacier Core | Player | [`art/robots/catalog/core/glacier_core.glb`](catalog/core/glacier_core.glb) | 6,657 | [1,245](catalog/core/glacier_core_lod1.glb) | [359](catalog/core/glacier_core_lod2.glb) |
| `ion_lattice` | Ion Lattice Core | Player | [`art/robots/catalog/core/ion_lattice.glb`](catalog/core/ion_lattice.glb) | 4,210 | [789](catalog/core/ion_lattice_lod1.glb) | [218](catalog/core/ion_lattice_lod2.glb) |
| `junk_cell` | Junk Cell | Player | [`art/robots/catalog/core/junk_cell.glb`](catalog/core/junk_cell.glb) | 5,214 | [969](catalog/core/junk_cell_lod1.glb) | [282](catalog/core/junk_cell_lod2.glb) |
| `molten_core` | Molten Core | Player | [`art/robots/catalog/core/molten_core.glb`](catalog/core/molten_core.glb) | 7,506 | [1,406](catalog/core/molten_core_lod1.glb) | [403](catalog/core/molten_core_lod2.glb) |
| `ouroboros_core` | Ouroboros Core | Player | [`art/robots/catalog/core/ouroboros_core.glb`](catalog/core/ouroboros_core.glb) | 7,776 | [1,441](catalog/core/ouroboros_core_lod1.glb) | [418](catalog/core/ouroboros_core_lod2.glb) |
| `overclock_core` | Overclock Core | Player | [`art/robots/catalog/core/overclock_core.glb`](catalog/core/overclock_core.glb) | 5,038 | [939](catalog/core/overclock_core_lod1.glb) | [270](catalog/core/overclock_core_lod2.glb) |
| `prism_heart` | Prism Heart | Player | [`art/robots/catalog/core/prism_heart.glb`](catalog/core/prism_heart.glb) | 4,634 | [870](catalog/core/prism_heart_lod1.glb) | [240](catalog/core/prism_heart_lod2.glb) |
| `pulse_piston` | Pulse Piston | Player | [`art/robots/catalog/core/pulse_piston.glb`](catalog/core/pulse_piston.glb) | 6,158 | [1,140](catalog/core/pulse_piston_lod1.glb) | [316](catalog/core/pulse_piston_lod2.glb) |
| `rattle_battery` | Rattle Battery | Player | [`art/robots/catalog/core/rattle_battery.glb`](catalog/core/rattle_battery.glb) | 4,376 | [823](catalog/core/rattle_battery_lod1.glb) | [228](catalog/core/rattle_battery_lod2.glb) |
| `reactor_core` | Reactor Core | Player | [`art/robots/catalog/core/reactor_core.glb`](catalog/core/reactor_core.glb) | 6,202 | [1,159](catalog/core/reactor_core_lod1.glb) | [328](catalog/core/reactor_core_lod2.glb) |
| `redline_core` | Redline Core | Player | [`art/robots/catalog/core/redline_core.glb`](catalog/core/redline_core.glb) | 5,606 | [1,040](catalog/core/redline_core_lod1.glb) | [292](catalog/core/redline_core_lod2.glb) |
| `scrapheap_generator` | Scrapheap Generator | Player | [`art/robots/catalog/core/scrapheap_generator.glb`](catalog/core/scrapheap_generator.glb) | 5,583 | [1,049](catalog/core/scrapheap_generator_lod1.glb) | [290](catalog/core/scrapheap_generator_lod2.glb) |
| `signal_heart` | Signal Heart | Player | [`art/robots/catalog/core/signal_heart.glb`](catalog/core/signal_heart.glb) | 5,391 | [1,010](catalog/core/signal_heart_lod1.glb) | [280](catalog/core/signal_heart_lod2.glb) |
| `slag_furnace` | Slag Furnace | Player | [`art/robots/catalog/core/slag_furnace.glb`](catalog/core/slag_furnace.glb) | 4,226 | [793](catalog/core/slag_furnace_lod1.glb) | [224](catalog/core/slag_furnace_lod2.glb) |
| `stormheart` | Stormheart | Player | [`art/robots/catalog/core/stormheart.glb`](catalog/core/stormheart.glb) | 6,085 | [1,144](catalog/core/stormheart_lod1.glb) | [297](catalog/core/stormheart_lod2.glb) |
| `sunken_star` | The Sunken Star | Player | [`art/robots/catalog/core/sunken_star.glb`](catalog/core/sunken_star.glb) | 7,708 | [1,440](catalog/core/sunken_star_lod1.glb) | [416](catalog/core/sunken_star_lod2.glb) |
| `thunder_dynamo` | Thunder Dynamo | Player | [`art/robots/catalog/core/thunder_dynamo.glb`](catalog/core/thunder_dynamo.glb) | 6,759 | [1,236](catalog/core/thunder_dynamo_lod1.glb) | [353](catalog/core/thunder_dynamo_lod2.glb) |
| `tin_can_reactor` | Tin Can Reactor | Player | [`art/robots/catalog/core/tin_can_reactor.glb`](catalog/core/tin_can_reactor.glb) | 6,523 | [1,212](catalog/core/tin_can_reactor_lod1.glb) | [342](catalog/core/tin_can_reactor_lod2.glb) |
| `twin_cell` | Twin Cell | Player | [`art/robots/catalog/core/twin_cell.glb`](catalog/core/twin_cell.glb) | 6,554 | [1,228](catalog/core/twin_cell_lod1.glb) | [340](catalog/core/twin_cell_lod2.glb) |

## AI chips

32 models in the `chip` slot.

| Part ID | In-game name | Used by | Close GLB | Close tris | LOD1 tris | 100 m tris |
| --- | --- | --- | --- | ---: | ---: | ---: |
| `arcline_daemon` | Arcline Daemon | Player | [`art/robots/catalog/chip/arcline_daemon.glb`](catalog/chip/arcline_daemon.glb) | 5,111 | [958](catalog/chip/arcline_daemon_lod1.glb) | [258](catalog/chip/arcline_daemon_lod2.glb) |
| `bulwark_protocol` | Bulwark Protocol | Player | [`art/robots/catalog/chip/bulwark_protocol.glb`](catalog/chip/bulwark_protocol.glb) | 5,338 | [998](catalog/chip/bulwark_protocol_lod1.glb) | [278](catalog/chip/bulwark_protocol_lod2.glb) |
| `coolant_logic` | Coolant Logic | Player | [`art/robots/catalog/chip/coolant_logic.glb`](catalog/chip/coolant_logic.glb) | 5,079 | [948](catalog/chip/coolant_logic_lod1.glb) | [270](catalog/chip/coolant_logic_lod2.glb) |
| `featherweight` | Featherweight | Player | [`art/robots/catalog/chip/featherweight.glb`](catalog/chip/featherweight.glb) | 5,514 | [1,030](catalog/chip/featherweight_lod1.glb) | [286](catalog/chip/featherweight_lod2.glb) |
| `forge_mind` | Forge Mind | Player | [`art/robots/catalog/chip/forge_mind.glb`](catalog/chip/forge_mind.glb) | 7,980 | [1,512](catalog/chip/forge_mind_lod1.glb) | [412](catalog/chip/forge_mind_lod2.glb) |
| `ghost_routine` | Ghost Routine | Player | [`art/robots/catalog/chip/ghost_routine.glb`](catalog/chip/ghost_routine.glb) | 6,006 | [1,128](catalog/chip/ghost_routine_lod1.glb) | [312](catalog/chip/ghost_routine_lod2.glb) |
| `glacier_mind` | Glacier Mind | Player | [`art/robots/catalog/chip/glacier_mind.glb`](catalog/chip/glacier_mind.glb) | 5,951 | [1,114](catalog/chip/glacier_mind_lod1.glb) | [320](catalog/chip/glacier_mind_lod2.glb) |
| `hemomancer` | Hemomancer | Player | [`art/robots/catalog/chip/hemomancer.glb`](catalog/chip/hemomancer.glb) | 4,986 | [934](catalog/chip/hemomancer_lod1.glb) | [250](catalog/chip/hemomancer_lod2.glb) |
| `hotfoot` | Hotfoot | Player | [`art/robots/catalog/chip/hotfoot.glb`](catalog/chip/hotfoot.glb) | 5,518 | [1,030](catalog/chip/hotfoot_lod1.glb) | [286](catalog/chip/hotfoot_lod2.glb) |
| `ion_whisper` | Ion Whisper | Player | [`art/robots/catalog/chip/ion_whisper.glb`](catalog/chip/ion_whisper.glb) | 5,554 | [1,038](catalog/chip/ion_whisper_lod1.glb) | [288](catalog/chip/ion_whisper_lod2.glb) |
| `junk_chip` | Junk Chip | Player | [`art/robots/catalog/chip/junk_chip.glb`](catalog/chip/junk_chip.glb) | 4,824 | [900](catalog/chip/junk_chip_lod1.glb) | [250](catalog/chip/junk_chip_lod2.glb) |
| `kiln_logic` | Kiln Logic | Player | [`art/robots/catalog/chip/kiln_logic.glb`](catalog/chip/kiln_logic.glb) | 5,274 | [978](catalog/chip/kiln_logic_lod1.glb) | [274](catalog/chip/kiln_logic_lod2.glb) |
| `magpie_logic` | Magpie Logic | Player | [`art/robots/catalog/chip/magpie_logic.glb`](catalog/chip/magpie_logic.glb) | 5,599 | [1,046](catalog/chip/magpie_logic_lod1.glb) | [290](catalog/chip/magpie_logic_lod2.glb) |
| `null_saint` | Null Saint | Player | [`art/robots/catalog/chip/null_saint.glb`](catalog/chip/null_saint.glb) | 6,148 | [1,145](catalog/chip/null_saint_lod1.glb) | [330](catalog/chip/null_saint_lod2.glb) |
| `oracle_shard` | Oracle Shard | Player | [`art/robots/catalog/chip/oracle_shard.glb`](catalog/chip/oracle_shard.glb) | 5,908 | [1,097](catalog/chip/oracle_shard_lod1.glb) | [319](catalog/chip/oracle_shard_lod2.glb) |
| `overvolt_daemon` | Overvolt Daemon | Player | [`art/robots/catalog/chip/overvolt_daemon.glb`](catalog/chip/overvolt_daemon.glb) | 5,096 | [958](catalog/chip/overvolt_daemon_lod1.glb) | [264](catalog/chip/overvolt_daemon_lod2.glb) |
| `packmule_firmware` | Packmule Firmware | Player | [`art/robots/catalog/chip/packmule_firmware.glb`](catalog/chip/packmule_firmware.glb) | 4,905 | [920](catalog/chip/packmule_firmware_lod1.glb) | [260](catalog/chip/packmule_firmware_lod2.glb) |
| `pressure_valve` | Pressure Valve | Player | [`art/robots/catalog/chip/pressure_valve.glb`](catalog/chip/pressure_valve.glb) | 5,618 | [1,050](catalog/chip/pressure_valve_lod1.glb) | [292](catalog/chip/pressure_valve_lod2.glb) |
| `pyre_logic` | Pyre Logic | Player | [`art/robots/catalog/chip/pyre_logic.glb`](catalog/chip/pyre_logic.glb) | 5,970 | [1,110](catalog/chip/pyre_logic_lod1.glb) | [310](catalog/chip/pyre_logic_lod2.glb) |
| `red_mist` | Red Mist | Player | [`art/robots/catalog/chip/red_mist.glb`](catalog/chip/red_mist.glb) | 5,218 | [972](catalog/chip/red_mist_lod1.glb) | [270](catalog/chip/red_mist_lod2.glb) |
| `salvage_savant` | Salvage Savant | Player | [`art/robots/catalog/chip/salvage_savant.glb`](catalog/chip/salvage_savant.glb) | 5,771 | [1,077](catalog/chip/salvage_savant_lod1.glb) | [311](catalog/chip/salvage_savant_lod2.glb) |
| `scav_logic` | Scav Logic | Player | [`art/robots/catalog/chip/scav_logic.glb`](catalog/chip/scav_logic.glb) | 4,875 | [908](catalog/chip/scav_logic_lod1.glb) | [258](catalog/chip/scav_logic_lod2.glb) |
| `scrapper_instinct` | Scrapper Instinct | Player | [`art/robots/catalog/chip/scrapper_instinct.glb`](catalog/chip/scrapper_instinct.glb) | 5,185 | [975](catalog/chip/scrapper_instinct_lod1.glb) | [276](catalog/chip/scrapper_instinct_lod2.glb) |
| `signal_ghost` | Signal Ghost | Player | [`art/robots/catalog/chip/signal_ghost.glb`](catalog/chip/signal_ghost.glb) | 6,064 | [1,140](catalog/chip/signal_ghost_lod1.glb) | [314](catalog/chip/signal_ghost_lod2.glb) |
| `sprinter_daemon` | Sprinter Daemon | Player | [`art/robots/catalog/chip/sprinter_daemon.glb`](catalog/chip/sprinter_daemon.glb) | 5,229 | [974](catalog/chip/sprinter_daemon_lod1.glb) | [272](catalog/chip/sprinter_daemon_lod2.glb) |
| `steady_eye` | Steady Eye | Player | [`art/robots/catalog/chip/steady_eye.glb`](catalog/chip/steady_eye.glb) | 5,675 | [1,060](catalog/chip/steady_eye_lod1.glb) | [294](catalog/chip/steady_eye_lod2.glb) |
| `stonewall_logic` | Stonewall Logic | Player | [`art/robots/catalog/chip/stonewall_logic.glb`](catalog/chip/stonewall_logic.glb) | 7,977 | [1,504](catalog/chip/stonewall_logic_lod1.glb) | [420](catalog/chip/stonewall_logic_lod2.glb) |
| `tether_mind` | Tether Mind | Player | [`art/robots/catalog/chip/tether_mind.glb`](catalog/chip/tether_mind.glb) | 5,303 | [986](catalog/chip/tether_mind_lod1.glb) | [268](catalog/chip/tether_mind_lod2.glb) |
| `trigger_happy` | Trigger Happy | Player | [`art/robots/catalog/chip/trigger_happy.glb`](catalog/chip/trigger_happy.glb) | 4,809 | [900](catalog/chip/trigger_happy_lod1.glb) | [256](catalog/chip/trigger_happy_lod2.glb) |
| `tripwire_logic` | Tripwire Logic | Player | [`art/robots/catalog/chip/tripwire_logic.glb`](catalog/chip/tripwire_logic.glb) | 5,183 | [967](catalog/chip/tripwire_logic_lod1.glb) | [275](catalog/chip/tripwire_logic_lod2.glb) |
| `umbral_daemon` | Umbral Daemon | Player | [`art/robots/catalog/chip/umbral_daemon.glb`](catalog/chip/umbral_daemon.glb) | 5,138 | [964](catalog/chip/umbral_daemon_lod1.glb) | [274](catalog/chip/umbral_daemon_lod2.glb) |
| `warden_protocol` | Warden Protocol | Player | [`art/robots/catalog/chip/warden_protocol.glb`](catalog/chip/warden_protocol.glb) | 6,295 | [1,173](catalog/chip/warden_protocol_lod1.glb) | [326](catalog/chip/warden_protocol_lod2.glb) |
