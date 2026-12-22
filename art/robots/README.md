# Robot part models

Each of the 240 GLB filenames matches a `PartDB` ID in
[the base catalog](../../data/parts.json) or [the builder definitions](../../data/builder/).
The tables include 227 player parts and 13 companion parts. Both arm slots use
the `weapon` IDs. The six starter models live in `starter/` and the other models
are grouped by slot in `catalog/`.

[Chassis](#chassis) · [Heads](#heads) · [Locomotion](#locomotion) · [Weapons](#weapons) · [Cores](#cores) · [AI chips](#ai-chips)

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

| Part ID | In-game name | Used by | GLB path |
| --- | --- | --- | --- |
| `bastion_hull` | Bastion Hull | Player | [`art/robots/catalog/chassis/bastion_hull.glb`](catalog/chassis/bastion_hull.glb) |
| `brawler_hull` | Brawler Hull | Player | [`art/robots/catalog/chassis/brawler_hull.glb`](catalog/chassis/brawler_hull.glb) |
| `bunker_crate` | Bunker Crate | Player | [`art/robots/catalog/chassis/bunker_crate.glb`](catalog/chassis/bunker_crate.glb) |
| `comp_shell_bulwark` | Bulwark Plating | Companion | [`art/robots/catalog/chassis/comp_shell_bulwark.glb`](catalog/chassis/comp_shell_bulwark.glb) |
| `comp_shell_hound` | Hound Shell | Companion | [`art/robots/catalog/chassis/comp_shell_hound.glb`](catalog/chassis/comp_shell_hound.glb) |
| `comp_shell_skitter` | Skitter Shell | Companion | [`art/robots/catalog/chassis/comp_shell_skitter.glb`](catalog/chassis/comp_shell_skitter.glb) |
| `comp_shell_tinker` | Tinker Shell | Companion | [`art/robots/catalog/chassis/comp_shell_tinker.glb`](catalog/chassis/comp_shell_tinker.glb) |
| `conductor_frame` | Conductor Frame | Player | [`art/robots/catalog/chassis/conductor_frame.glb`](catalog/chassis/conductor_frame.glb) |
| `gantry_frame` | Gantry Frame | Player | [`art/robots/catalog/chassis/gantry_frame.glb`](catalog/chassis/gantry_frame.glb) |
| `hollow_monolith` | The Hollow Monolith | Player | [`art/robots/catalog/chassis/hollow_monolith.glb`](catalog/chassis/hollow_monolith.glb) |
| `hornet_hull` | Hornet Hull | Player | [`art/robots/catalog/chassis/hornet_hull.glb`](catalog/chassis/hornet_hull.glb) |
| `iron_choir` | The Iron Choir | Player | [`art/robots/catalog/chassis/iron_choir.glb`](catalog/chassis/iron_choir.glb) |
| `junk_frame` | Junk Frame | Player | [`art/robots/catalog/chassis/junk_frame.glb`](catalog/chassis/junk_frame.glb) |
| `kiln_hull` | Kiln Hull | Player | [`art/robots/catalog/chassis/kiln_hull.glb`](catalog/chassis/kiln_hull.glb) |
| `light_frame` | Light Frame | Player | [`art/robots/starter/light_frame.glb`](starter/light_frame.glb) |
| `nightglass_hull` | Nightglass Hull | Player | [`art/robots/catalog/chassis/nightglass_hull.glb`](catalog/chassis/nightglass_hull.glb) |
| `ore_drum` | Ore Drum | Player | [`art/robots/catalog/chassis/ore_drum.glb`](catalog/chassis/ore_drum.glb) |
| `pagoda_frame` | Pagoda Frame | Player | [`art/robots/catalog/chassis/pagoda_frame.glb`](catalog/chassis/pagoda_frame.glb) |
| `razorback_wedge` | Razorback Wedge | Player | [`art/robots/catalog/chassis/razorback_wedge.glb`](catalog/chassis/razorback_wedge.glb) |
| `relay_frame` | Relay Frame | Player | [`art/robots/catalog/chassis/relay_frame.glb`](catalog/chassis/relay_frame.glb) |
| `reliquary_frame` | Reliquary Frame | Player | [`art/robots/catalog/chassis/reliquary_frame.glb`](catalog/chassis/reliquary_frame.glb) |
| `ribcage_hull` | Ribcage Hull | Player | [`art/robots/catalog/chassis/ribcage_hull.glb`](catalog/chassis/ribcage_hull.glb) |
| `scrapper_cage` | Scrapper Cage | Player | [`art/robots/catalog/chassis/scrapper_cage.glb`](catalog/chassis/scrapper_cage.glb) |
| `siege_body` | Siege Body | Player | [`art/robots/catalog/chassis/siege_body.glb`](catalog/chassis/siege_body.glb) |
| `slag_bulwark` | Slag Bulwark | Player | [`art/robots/catalog/chassis/slag_bulwark.glb`](catalog/chassis/slag_bulwark.glb) |
| `stilt_rig` | Stilt Rig | Player | [`art/robots/catalog/chassis/stilt_rig.glb`](catalog/chassis/stilt_rig.glb) |
| `thornback` | Thornback | Player | [`art/robots/catalog/chassis/thornback.glb`](catalog/chassis/thornback.glb) |
| `tinker_crate` | Tinker Crate Hull | Player | [`art/robots/catalog/chassis/tinker_crate.glb`](catalog/chassis/tinker_crate.glb) |
| `turtle_dome` | Turtle Dome | Player | [`art/robots/catalog/chassis/turtle_dome.glb`](catalog/chassis/turtle_dome.glb) |
| `vanguard_shell` | Vanguard Shell | Player | [`art/robots/catalog/chassis/vanguard_shell.glb`](catalog/chassis/vanguard_shell.glb) |
| `wardens_aegis` | Warden's Aegis | Player | [`art/robots/catalog/chassis/wardens_aegis.glb`](catalog/chassis/wardens_aegis.glb) |
| `wasp_frame` | Wasp Frame | Player | [`art/robots/catalog/chassis/wasp_frame.glb`](catalog/chassis/wasp_frame.glb) |

## Heads

21 models in the `head` slot.

| Part ID | In-game name | Used by | GLB path |
| --- | --- | --- | --- |
| `arc_antennae` | Arc Antenna Array | Player | [`art/robots/catalog/head/arc_antennae.glb`](catalog/head/arc_antennae.glb) |
| `bastion_cupola` | Bastion Cupola | Player | [`art/robots/catalog/head/bastion_cupola.glb`](catalog/head/bastion_cupola.glb) |
| `brawler_jaw` | Brawler Jaw | Player | [`art/robots/catalog/head/brawler_jaw.glb`](catalog/head/brawler_jaw.glb) |
| `bucket_helm` | Bucket Helm | Player | [`art/robots/catalog/head/bucket_helm.glb`](catalog/head/bucket_helm.glb) |
| `compound_eye` | Compound Eye Cluster | Player | [`art/robots/catalog/head/compound_eye.glb`](catalog/head/compound_eye.glb) |
| `crosshair_ring` | Crosshair Ring | Player | [`art/robots/catalog/head/crosshair_ring.glb`](catalog/head/crosshair_ring.glb) |
| `crown_of_wires` | Crown of Wires | Player | [`art/robots/catalog/head/crown_of_wires.glb`](catalog/head/crown_of_wires.glb) |
| `duskcowl_hood` | Duskcowl Hood | Player | [`art/robots/catalog/head/duskcowl_hood.glb`](catalog/head/duskcowl_hood.glb) |
| `junk_bucket` | Junk Bucket | Player | [`art/robots/catalog/head/junk_bucket.glb`](catalog/head/junk_bucket.glb) |
| `kiln_crest` | Kiln Crest | Player | [`art/robots/catalog/head/kiln_crest.glb`](catalog/head/kiln_crest.glb) |
| `lookout_dome` | Lookout Dome | Player | [`art/robots/catalog/head/lookout_dome.glb`](catalog/head/lookout_dome.glb) |
| `marksman_eye` | Marksman Eye | Player | [`art/robots/catalog/head/marksman_eye.glb`](catalog/head/marksman_eye.glb) |
| `nightjar_crest` | Nightjar Crest | Player | [`art/robots/catalog/head/nightjar_crest.glb`](catalog/head/nightjar_crest.glb) |
| `oracle_halo` | Oracle Halo | Player | [`art/robots/catalog/head/oracle_halo.glb`](catalog/head/oracle_halo.glb) |
| `periscope_mast` | Periscope Mast | Player | [`art/robots/catalog/head/periscope_mast.glb`](catalog/head/periscope_mast.glb) |
| `scrap_visor` | Scrap Visor | Player | [`art/robots/starter/scrap_visor.glb`](starter/scrap_visor.glb) |
| `seer_lantern` | Seer Lantern | Player | [`art/robots/catalog/head/seer_lantern.glb`](catalog/head/seer_lantern.glb) |
| `stag_skull` | Stag Skull | Player | [`art/robots/catalog/head/stag_skull.glb`](catalog/head/stag_skull.glb) |
| `twin_lens_binoculars` | Twin-Lens Binoculars | Player | [`art/robots/catalog/head/twin_lens_binoculars.glb`](catalog/head/twin_lens_binoculars.glb) |
| `war_mask` | War Mask | Player | [`art/robots/catalog/head/war_mask.glb`](catalog/head/war_mask.glb) |
| `welder_mask` | Welder Mask | Player | [`art/robots/catalog/head/welder_mask.glb`](catalog/head/welder_mask.glb) |

## Locomotion

37 models in the `legs` slot.

| Part ID | In-game name | Used by | GLB path |
| --- | --- | --- | --- |
| `aurora_glide` | Aurora Glide | Player | [`art/robots/catalog/legs/aurora_glide.glb`](catalog/legs/aurora_glide.glb) |
| `bulldozer_tracks` | Bulldozer Tracks | Player | [`art/robots/catalog/legs/bulldozer_tracks.glb`](catalog/legs/bulldozer_tracks.glb) |
| `cartwheel_bogies` | Cartwheel Bogies | Player | [`art/robots/catalog/legs/cartwheel_bogies.glb`](catalog/legs/cartwheel_bogies.glb) |
| `centipede_rig` | Centipede Rig | Player | [`art/robots/catalog/legs/centipede_rig.glb`](catalog/legs/centipede_rig.glb) |
| `colossus_walker` | Colossus Walker | Player | [`art/robots/catalog/legs/colossus_walker.glb`](catalog/legs/colossus_walker.glb) |
| `comp_hound_legs` | Hound Legs | Companion | [`art/robots/catalog/legs/comp_hound_legs.glb`](catalog/legs/comp_hound_legs.glb) |
| `comp_hover_wheels` | Hover Wheels | Companion | [`art/robots/catalog/legs/comp_hover_wheels.glb`](catalog/legs/comp_hover_wheels.glb) |
| `comp_mini_treads` | Mini Treads | Companion | [`art/robots/catalog/legs/comp_mini_treads.glb`](catalog/legs/comp_mini_treads.glb) |
| `comp_skitter_legs` | Skitter Legs | Companion | [`art/robots/catalog/legs/comp_skitter_legs.glb`](catalog/legs/comp_skitter_legs.glb) |
| `creeper_crawlers` | Creeper Crawlers | Player | [`art/robots/catalog/legs/creeper_crawlers.glb`](catalog/legs/creeper_crawlers.glb) |
| `drift_lifter` | Drift Lifter | Player | [`art/robots/catalog/legs/drift_lifter.glb`](catalog/legs/drift_lifter.glb) |
| `grasshopper_jacks` | Grasshopper Jacks | Player | [`art/robots/catalog/legs/grasshopper_jacks.glb`](catalog/legs/grasshopper_jacks.glb) |
| `gyro_monowheel` | Gyro Monowheel | Player | [`art/robots/catalog/legs/gyro_monowheel.glb`](catalog/legs/gyro_monowheel.glb) |
| `heavy_treads` | Heavy Treads | Player | [`art/robots/catalog/legs/heavy_treads.glb`](catalog/legs/heavy_treads.glb) |
| `huntsman_stalker` | Huntsman Stalker | Player | [`art/robots/catalog/legs/huntsman_stalker.glb`](catalog/legs/huntsman_stalker.glb) |
| `junk_wheels` | Junk Wheels | Player | [`art/robots/catalog/legs/junk_wheels.glb`](catalog/legs/junk_wheels.glb) |
| `kick_jets` | Kick Jets | Player | [`art/robots/catalog/legs/kick_jets.glb`](catalog/legs/kick_jets.glb) |
| `lynx_runners` | Lynx Runners | Player | [`art/robots/catalog/legs/lynx_runners.glb`](catalog/legs/lynx_runners.glb) |
| `maglev_sled` | Maglev Sled | Player | [`art/robots/catalog/legs/maglev_sled.glb`](catalog/legs/maglev_sled.glb) |
| `mantis_stalkers` | Mantis Stalkers | Player | [`art/robots/catalog/legs/mantis_stalkers.glb`](catalog/legs/mantis_stalkers.glb) |
| `mudcrawler_treads` | Mudcrawler Treads | Player | [`art/robots/catalog/legs/mudcrawler_treads.glb`](catalog/legs/mudcrawler_treads.glb) |
| `ox_quad` | Ox Quad | Player | [`art/robots/catalog/legs/ox_quad.glb`](catalog/legs/ox_quad.glb) |
| `phantom_skids` | Phantom Skids | Player | [`art/robots/catalog/legs/phantom_skids.glb`](catalog/legs/phantom_skids.glb) |
| `pogo_struts` | Pogo Struts | Player | [`art/robots/catalog/legs/pogo_struts.glb`](catalog/legs/pogo_struts.glb) |
| `prowler_stilts` | Prowler Stilts | Player | [`art/robots/catalog/legs/prowler_stilts.glb`](catalog/legs/prowler_stilts.glb) |
| `razorrim_wheels` | Razorrim Wheels | Player | [`art/robots/catalog/legs/razorrim_wheels.glb`](catalog/legs/razorrim_wheels.glb) |
| `scout_wheels` | Scout Wheels | Player | [`art/robots/starter/scout_wheels.glb`](starter/scout_wheels.glb) |
| `seraph_jets` | Seraph Jets | Player | [`art/robots/catalog/legs/seraph_jets.glb`](catalog/legs/seraph_jets.glb) |
| `skate_casters` | Skate Casters | Player | [`art/robots/catalog/legs/skate_casters.glb`](catalog/legs/skate_casters.glb) |
| `skimmer_skirt` | Skimmer Hover Skirt | Player | [`art/robots/catalog/legs/skimmer_skirt.glb`](catalog/legs/skimmer_skirt.glb) |
| `slag_walkers` | Slag Walkers | Player | [`art/robots/catalog/legs/slag_walkers.glb`](catalog/legs/slag_walkers.glb) |
| `smelter_treads` | Smelter Treads | Player | [`art/robots/catalog/legs/smelter_treads.glb`](catalog/legs/smelter_treads.glb) |
| `strider_legs` | Strider Legs | Player | [`art/robots/catalog/legs/strider_legs.glb`](catalog/legs/strider_legs.glb) |
| `tick_rig` | Tick Spider Rig | Player | [`art/robots/catalog/legs/tick_rig.glb`](catalog/legs/tick_rig.glb) |
| `titan_stride` | Titan Stride | Player | [`art/robots/catalog/legs/titan_stride.glb`](catalog/legs/titan_stride.glb) |
| `walker_legs` | Walker Legs | Player | [`art/robots/catalog/legs/walker_legs.glb`](catalog/legs/walker_legs.glb) |
| `wisp_tripod` | Wisp Tripod | Player | [`art/robots/catalog/legs/wisp_tripod.glb`](catalog/legs/wisp_tripod.glb) |

## Weapons

89 models in the `weapon` slot.

| Part ID | In-game name | Used by | GLB path |
| --- | --- | --- | --- |
| `anvil_hammer` | Anvil Hammer | Player | [`art/robots/catalog/weapon/anvil_hammer.glb`](catalog/weapon/anvil_hammer.glb) |
| `arc_caster` | Arc Caster | Player | [`art/robots/catalog/weapon/arc_caster.glb`](catalog/weapon/arc_caster.glb) |
| `augur_drill` | Augur Drill | Player | [`art/robots/catalog/weapon/augur_drill.glb`](catalog/weapon/augur_drill.glb) |
| `bloodletter` | Bloodletter | Player | [`art/robots/catalog/weapon/bloodletter.glb`](catalog/weapon/bloodletter.glb) |
| `boilermaker` | Boilermaker | Player | [`art/robots/catalog/weapon/boilermaker.glb`](catalog/weapon/boilermaker.glb) |
| `bolt_burster` | Bolt Burster | Player | [`art/robots/catalog/weapon/bolt_burster.glb`](catalog/weapon/bolt_burster.glb) |
| `brass_hornet` | Brass Hornet | Player | [`art/robots/catalog/weapon/brass_hornet.glb`](catalog/weapon/brass_hornet.glb) |
| `bunkerbuster` | Bunkerbuster Howitzer | Player | [`art/robots/catalog/weapon/bunkerbuster.glb`](catalog/weapon/bunkerbuster.glb) |
| `butcher_cleaver` | Butcher Cleaver | Player | [`art/robots/catalog/weapon/butcher_cleaver.glb`](catalog/weapon/butcher_cleaver.glb) |
| `buzz_saw` | Buzz Saw | Player | [`art/robots/starter/buzz_saw.glb`](starter/buzz_saw.glb) |
| `chain_whip` | Chain Whip | Player | [`art/robots/catalog/weapon/chain_whip.glb`](catalog/weapon/chain_whip.glb) |
| `cinder_hose` | Cinder Hose | Player | [`art/robots/catalog/weapon/cinder_hose.glb`](catalog/weapon/cinder_hose.glb) |
| `comp_arc_zapper` | Arc Zapper | Companion | [`art/robots/catalog/weapon/comp_arc_zapper.glb`](catalog/weapon/comp_arc_zapper.glb) |
| `comp_needle_laser` | Needle Laser | Companion | [`art/robots/catalog/weapon/comp_needle_laser.glb`](catalog/weapon/comp_needle_laser.glb) |
| `comp_snip_saw` | Snip Saw | Companion | [`art/robots/catalog/weapon/comp_snip_saw.glb`](catalog/weapon/comp_snip_saw.glb) |
| `comp_tack_driver` | Tack Driver | Companion | [`art/robots/catalog/weapon/comp_tack_driver.glb`](catalog/weapon/comp_tack_driver.glb) |
| `crucible_hammer` | Crucible Hammer | Player | [`art/robots/catalog/weapon/crucible_hammer.glb`](catalog/weapon/crucible_hammer.glb) |
| `doublewide_breacher` | Doublewide Breacher | Player | [`art/robots/catalog/weapon/doublewide_breacher.glb`](catalog/weapon/doublewide_breacher.glb) |
| `duskbore_cannon` | Duskbore Cannon | Player | [`art/robots/catalog/weapon/duskbore_cannon.glb`](catalog/weapon/duskbore_cannon.glb) |
| `flak_tosser` | Flak Tosser | Player | [`art/robots/catalog/weapon/flak_tosser.glb`](catalog/weapon/flak_tosser.glb) |
| `flare_pistol` | Flare Pistol | Player | [`art/robots/catalog/weapon/flare_pistol.glb`](catalog/weapon/flare_pistol.glb) |
| `flock_pod` | Flock Rocket Pod | Player | [`art/robots/catalog/weapon/flock_pod.glb`](catalog/weapon/flock_pod.glb) |
| `focus_lance` | Focus Lance | Player | [`art/robots/catalog/weapon/focus_lance.glb`](catalog/weapon/focus_lance.glb) |
| `grandmother_engine` | The Grandmother Engine | Player | [`art/robots/catalog/weapon/grandmother_engine.glb`](catalog/weapon/grandmother_engine.glb) |
| `grapple_claw` | Grapple Claw | Player | [`art/robots/catalog/weapon/grapple_claw.glb`](catalog/weapon/grapple_claw.glb) |
| `gravedigger_claw` | Gravedigger Claw | Player | [`art/robots/catalog/weapon/gravedigger_claw.glb`](catalog/weapon/gravedigger_claw.glb) |
| `gutter_scattergun` | Gutter Scattergun | Player | [`art/robots/catalog/weapon/gutter_scattergun.glb`](catalog/weapon/gutter_scattergun.glb) |
| `hailstorm_pod` | Hailstorm Pod | Player | [`art/robots/catalog/weapon/hailstorm_pod.glb`](catalog/weapon/hailstorm_pod.glb) |
| `harrier_burst` | Harrier Burst Rifle | Player | [`art/robots/catalog/weapon/harrier_burst.glb`](catalog/weapon/harrier_burst.glb) |
| `headsman_axe` | Headsman Axe | Player | [`art/robots/catalog/weapon/headsman_axe.glb`](catalog/weapon/headsman_axe.glb) |
| `hook_harpoon` | Hook Harpoon | Player | [`art/robots/catalog/weapon/hook_harpoon.glb`](catalog/weapon/hook_harpoon.glb) |
| `ion_laser` | Ion Laser | Player | [`art/robots/catalog/weapon/ion_laser.glb`](catalog/weapon/ion_laser.glb) |
| `kiln_mother` | The Kiln Mother | Player | [`art/robots/catalog/weapon/kiln_mother.glb`](catalog/weapon/kiln_mother.glb) |
| `kingfisher_grapple` | Kingfisher Grapple | Player | [`art/robots/catalog/weapon/kingfisher_grapple.glb`](catalog/weapon/kingfisher_grapple.glb) |
| `last_argument` | The Last Argument | Player | [`art/robots/catalog/weapon/last_argument.glb`](catalog/weapon/last_argument.glb) |
| `longsight_rifle` | Longsight Rifle | Player | [`art/robots/catalog/weapon/longsight_rifle.glb`](catalog/weapon/longsight_rifle.glb) |
| `magpie_rack` | Magpie Swarm Rack | Player | [`art/robots/catalog/weapon/magpie_rack.glb`](catalog/weapon/magpie_rack.glb) |
| `mantle_bore` | Mantle Bore | Player | [`art/robots/catalog/weapon/mantle_bore.glb`](catalog/weapon/mantle_bore.glb) |
| `maw_scattercannon` | Maw Scattercannon | Player | [`art/robots/catalog/weapon/maw_scattercannon.glb`](catalog/weapon/maw_scattercannon.glb) |
| `molten_lance` | Molten Lance | Player | [`art/robots/catalog/weapon/molten_lance.glb`](catalog/weapon/molten_lance.glb) |
| `mule_carbine` | Mule Carbine | Player | [`art/robots/catalog/weapon/mule_carbine.glb`](catalog/weapon/mule_carbine.glb) |
| `needle_rail` | Needle Rail | Player | [`art/robots/catalog/weapon/needle_rail.glb`](catalog/weapon/needle_rail.glb) |
| `nightfall_maul` | Nightfall Maul | Player | [`art/robots/catalog/weapon/nightfall_maul.glb`](catalog/weapon/nightfall_maul.glb) |
| `nightwatch_lmg` | Nightwatch LMG | Player | [`art/robots/catalog/weapon/nightwatch_lmg.glb`](catalog/weapon/nightwatch_lmg.glb) |
| `ninefold_halo` | Ninefold Halo | Player | [`art/robots/catalog/weapon/ninefold_halo.glb`](catalog/weapon/ninefold_halo.glb) |
| `pipe_club` | Pipe Club | Player | [`art/robots/catalog/weapon/pipe_club.glb`](catalog/weapon/pipe_club.glb) |
| `pipe_scatter` | Pipe Scatter | Player | [`art/robots/catalog/weapon/pipe_scatter.glb`](catalog/weapon/pipe_scatter.glb) |
| `piston_ram` | Piston Ram | Player | [`art/robots/catalog/weapon/piston_ram.glb`](catalog/weapon/piston_ram.glb) |
| `plasma_spitter` | Plasma Spitter | Player | [`art/robots/catalog/weapon/plasma_spitter.glb`](catalog/weapon/plasma_spitter.glb) |
| `pounder_cannon` | Pounder Cannon | Player | [`art/robots/catalog/weapon/pounder_cannon.glb`](catalog/weapon/pounder_cannon.glb) |
| `power_fist` | Power Fist | Player | [`art/robots/catalog/weapon/power_fist.glb`](catalog/weapon/power_fist.glb) |
| `prism_lance` | Prism Lance | Player | [`art/robots/catalog/weapon/prism_lance.glb`](catalog/weapon/prism_lance.glb) |
| `pyre_lance` | Pyre Lance | Player | [`art/robots/catalog/weapon/pyre_lance.glb`](catalog/weapon/pyre_lance.glb) |
| `rattler_smg` | Rattler SMG | Player | [`art/robots/catalog/weapon/rattler_smg.glb`](catalog/weapon/rattler_smg.glb) |
| `rebar_machete` | Rebar Machete | Player | [`art/robots/catalog/weapon/rebar_machete.glb`](catalog/weapon/rebar_machete.glb) |
| `requiem` | Requiem | Player | [`art/robots/catalog/weapon/requiem.glb`](catalog/weapon/requiem.glb) |
| `riot_scattercannon` | Riot Scattercannon | Player | [`art/robots/catalog/weapon/riot_scattercannon.glb`](catalog/weapon/riot_scattercannon.glb) |
| `ripsaw_bar` | Ripsaw Bar | Player | [`art/robots/catalog/weapon/ripsaw_bar.glb`](catalog/weapon/ripsaw_bar.glb) |
| `rivet_gun` | Rivet Gun | Player | [`art/robots/catalog/weapon/rivet_gun.glb`](catalog/weapon/rivet_gun.glb) |
| `rivet_storm` | Rivet Storm | Player | [`art/robots/catalog/weapon/rivet_storm.glb`](catalog/weapon/rivet_storm.glb) |
| `scrap_kings_scepter` | Scrap King's Scepter | Player | [`art/robots/catalog/weapon/scrap_kings_scepter.glb`](catalog/weapon/scrap_kings_scepter.glb) |
| `scrap_rifle` | Scrap Rifle | Player | [`art/robots/starter/scrap_rifle.glb`](starter/scrap_rifle.glb) |
| `seam_cutter` | Seam Cutter Beam | Player | [`art/robots/catalog/weapon/seam_cutter.glb`](catalog/weapon/seam_cutter.glb) |
| `searchlight_focus` | Searchlight Focus | Player | [`art/robots/catalog/weapon/searchlight_focus.glb`](catalog/weapon/searchlight_focus.glb) |
| `searing_edge` | Searing Edge | Player | [`art/robots/catalog/weapon/searing_edge.glb`](catalog/weapon/searing_edge.glb) |
| `shock_prod` | Shock Prod | Player | [`art/robots/catalog/weapon/shock_prod.glb`](catalog/weapon/shock_prod.glb) |
| `skyburst_quad` | Skyburst Quad | Player | [`art/robots/catalog/weapon/skyburst_quad.glb`](catalog/weapon/skyburst_quad.glb) |
| `skyhammer_launcher` | Skyhammer Launcher | Player | [`art/robots/catalog/weapon/skyhammer_launcher.glb`](catalog/weapon/skyhammer_launcher.glb) |
| `slag_mortar` | Slag Mortar | Player | [`art/robots/catalog/weapon/slag_mortar.glb`](catalog/weapon/slag_mortar.glb) |
| `slug_cannon` | Slug Cannon | Player | [`art/robots/catalog/weapon/slug_cannon.glb`](catalog/weapon/slug_cannon.glb) |
| `spade_claw` | Spade Claw | Player | [`art/robots/catalog/weapon/spade_claw.glb`](catalog/weapon/spade_claw.glb) |
| `staple_driver` | Staple Driver | Player | [`art/robots/catalog/weapon/staple_driver.glb`](catalog/weapon/staple_driver.glb) |
| `stormcaller_spindle` | Stormcaller Spindle | Player | [`art/robots/catalog/weapon/stormcaller_spindle.glb`](catalog/weapon/stormcaller_spindle.glb) |
| `sunflare_lobber` | Sunflare Lobber | Player | [`art/robots/catalog/weapon/sunflare_lobber.glb`](catalog/weapon/sunflare_lobber.glb) |
| `sunspear` | Sunspear | Player | [`art/robots/catalog/weapon/sunspear.glb`](catalog/weapon/sunspear.glb) |
| `tack_spitter` | Tack Spitter | Player | [`art/robots/catalog/weapon/tack_spitter.glb`](catalog/weapon/tack_spitter.glb) |
| `tempest_coil` | Tempest Coil | Player | [`art/robots/catalog/weapon/tempest_coil.glb`](catalog/weapon/tempest_coil.glb) |
| `the_undertow` | The Undertow | Player | [`art/robots/catalog/weapon/the_undertow.glb`](catalog/weapon/the_undertow.glb) |
| `thornball_mace` | Thornball Mace | Player | [`art/robots/catalog/weapon/thornball_mace.glb`](catalog/weapon/thornball_mace.glb) |
| `thunderclap` | Thunderclap | Player | [`art/robots/catalog/weapon/thunderclap.glb`](catalog/weapon/thunderclap.glb) |
| `triplet_carbine` | Triplet Carbine | Player | [`art/robots/catalog/weapon/triplet_carbine.glb`](catalog/weapon/triplet_carbine.glb) |
| `tunnelmouth_excavator` | Tunnelmouth Excavator | Player | [`art/robots/catalog/weapon/tunnelmouth_excavator.glb`](catalog/weapon/tunnelmouth_excavator.glb) |
| `veilpiercer_rifle` | Veilpiercer Rifle | Player | [`art/robots/catalog/weapon/veilpiercer_rifle.glb`](catalog/weapon/veilpiercer_rifle.glb) |
| `vespa_flak_hive` | Vespa Flak Hive | Player | [`art/robots/catalog/weapon/vespa_flak_hive.glb`](catalog/weapon/vespa_flak_hive.glb) |
| `violet_reaver` | Violet Reaver | Player | [`art/robots/catalog/weapon/violet_reaver.glb`](catalog/weapon/violet_reaver.glb) |
| `wardens_gavel` | Warden's Gavel | Player | [`art/robots/catalog/weapon/wardens_gavel.glb`](catalog/weapon/wardens_gavel.glb) |
| `widowmaker` | Widowmaker | Player | [`art/robots/catalog/weapon/widowmaker.glb`](catalog/weapon/widowmaker.glb) |
| `winch_grapple` | Winch Grapple | Player | [`art/robots/catalog/weapon/winch_grapple.glb`](catalog/weapon/winch_grapple.glb) |
| `wisp_lobber` | Wisp Lobber | Player | [`art/robots/catalog/weapon/wisp_lobber.glb`](catalog/weapon/wisp_lobber.glb) |

## Cores

29 models in the `core` slot.

| Part ID | In-game name | Used by | GLB path |
| --- | --- | --- | --- |
| `abyss_reactor` | Abyss Reactor | Player | [`art/robots/catalog/core/abyss_reactor.glb`](catalog/core/abyss_reactor.glb) |
| `amethyst_coil` | Amethyst Coil | Player | [`art/robots/catalog/core/amethyst_coil.glb`](catalog/core/amethyst_coil.glb) |
| `battery_core` | Battery Core | Player | [`art/robots/starter/battery_core.glb`](starter/battery_core.glb) |
| `bellows_core` | Bellows Core | Player | [`art/robots/catalog/core/bellows_core.glb`](catalog/core/bellows_core.glb) |
| `comp_micro_cell` | Micro Cell | Companion | [`art/robots/catalog/core/comp_micro_cell.glb`](catalog/core/comp_micro_cell.glb) |
| `crucible_heart` | Crucible Heart | Player | [`art/robots/catalog/core/crucible_heart.glb`](catalog/core/crucible_heart.glb) |
| `dynamo_cell` | Dynamo Cell | Player | [`art/robots/catalog/core/dynamo_cell.glb`](catalog/core/dynamo_cell.glb) |
| `eclipse_engine` | Eclipse Engine | Player | [`art/robots/catalog/core/eclipse_engine.glb`](catalog/core/eclipse_engine.glb) |
| `furnace_heart` | Furnace Heart | Player | [`art/robots/catalog/core/furnace_heart.glb`](catalog/core/furnace_heart.glb) |
| `geode_core` | Geode Core | Player | [`art/robots/catalog/core/geode_core.glb`](catalog/core/geode_core.glb) |
| `glacier_core` | Glacier Core | Player | [`art/robots/catalog/core/glacier_core.glb`](catalog/core/glacier_core.glb) |
| `ion_lattice` | Ion Lattice Core | Player | [`art/robots/catalog/core/ion_lattice.glb`](catalog/core/ion_lattice.glb) |
| `junk_cell` | Junk Cell | Player | [`art/robots/catalog/core/junk_cell.glb`](catalog/core/junk_cell.glb) |
| `molten_core` | Molten Core | Player | [`art/robots/catalog/core/molten_core.glb`](catalog/core/molten_core.glb) |
| `ouroboros_core` | Ouroboros Core | Player | [`art/robots/catalog/core/ouroboros_core.glb`](catalog/core/ouroboros_core.glb) |
| `overclock_core` | Overclock Core | Player | [`art/robots/catalog/core/overclock_core.glb`](catalog/core/overclock_core.glb) |
| `prism_heart` | Prism Heart | Player | [`art/robots/catalog/core/prism_heart.glb`](catalog/core/prism_heart.glb) |
| `pulse_piston` | Pulse Piston | Player | [`art/robots/catalog/core/pulse_piston.glb`](catalog/core/pulse_piston.glb) |
| `rattle_battery` | Rattle Battery | Player | [`art/robots/catalog/core/rattle_battery.glb`](catalog/core/rattle_battery.glb) |
| `reactor_core` | Reactor Core | Player | [`art/robots/catalog/core/reactor_core.glb`](catalog/core/reactor_core.glb) |
| `redline_core` | Redline Core | Player | [`art/robots/catalog/core/redline_core.glb`](catalog/core/redline_core.glb) |
| `scrapheap_generator` | Scrapheap Generator | Player | [`art/robots/catalog/core/scrapheap_generator.glb`](catalog/core/scrapheap_generator.glb) |
| `signal_heart` | Signal Heart | Player | [`art/robots/catalog/core/signal_heart.glb`](catalog/core/signal_heart.glb) |
| `slag_furnace` | Slag Furnace | Player | [`art/robots/catalog/core/slag_furnace.glb`](catalog/core/slag_furnace.glb) |
| `stormheart` | Stormheart | Player | [`art/robots/catalog/core/stormheart.glb`](catalog/core/stormheart.glb) |
| `sunken_star` | The Sunken Star | Player | [`art/robots/catalog/core/sunken_star.glb`](catalog/core/sunken_star.glb) |
| `thunder_dynamo` | Thunder Dynamo | Player | [`art/robots/catalog/core/thunder_dynamo.glb`](catalog/core/thunder_dynamo.glb) |
| `tin_can_reactor` | Tin Can Reactor | Player | [`art/robots/catalog/core/tin_can_reactor.glb`](catalog/core/tin_can_reactor.glb) |
| `twin_cell` | Twin Cell | Player | [`art/robots/catalog/core/twin_cell.glb`](catalog/core/twin_cell.glb) |

## AI chips

32 models in the `chip` slot.

| Part ID | In-game name | Used by | GLB path |
| --- | --- | --- | --- |
| `arcline_daemon` | Arcline Daemon | Player | [`art/robots/catalog/chip/arcline_daemon.glb`](catalog/chip/arcline_daemon.glb) |
| `bulwark_protocol` | Bulwark Protocol | Player | [`art/robots/catalog/chip/bulwark_protocol.glb`](catalog/chip/bulwark_protocol.glb) |
| `coolant_logic` | Coolant Logic | Player | [`art/robots/catalog/chip/coolant_logic.glb`](catalog/chip/coolant_logic.glb) |
| `featherweight` | Featherweight | Player | [`art/robots/catalog/chip/featherweight.glb`](catalog/chip/featherweight.glb) |
| `forge_mind` | Forge Mind | Player | [`art/robots/catalog/chip/forge_mind.glb`](catalog/chip/forge_mind.glb) |
| `ghost_routine` | Ghost Routine | Player | [`art/robots/catalog/chip/ghost_routine.glb`](catalog/chip/ghost_routine.glb) |
| `glacier_mind` | Glacier Mind | Player | [`art/robots/catalog/chip/glacier_mind.glb`](catalog/chip/glacier_mind.glb) |
| `hemomancer` | Hemomancer | Player | [`art/robots/catalog/chip/hemomancer.glb`](catalog/chip/hemomancer.glb) |
| `hotfoot` | Hotfoot | Player | [`art/robots/catalog/chip/hotfoot.glb`](catalog/chip/hotfoot.glb) |
| `ion_whisper` | Ion Whisper | Player | [`art/robots/catalog/chip/ion_whisper.glb`](catalog/chip/ion_whisper.glb) |
| `junk_chip` | Junk Chip | Player | [`art/robots/catalog/chip/junk_chip.glb`](catalog/chip/junk_chip.glb) |
| `kiln_logic` | Kiln Logic | Player | [`art/robots/catalog/chip/kiln_logic.glb`](catalog/chip/kiln_logic.glb) |
| `magpie_logic` | Magpie Logic | Player | [`art/robots/catalog/chip/magpie_logic.glb`](catalog/chip/magpie_logic.glb) |
| `null_saint` | Null Saint | Player | [`art/robots/catalog/chip/null_saint.glb`](catalog/chip/null_saint.glb) |
| `oracle_shard` | Oracle Shard | Player | [`art/robots/catalog/chip/oracle_shard.glb`](catalog/chip/oracle_shard.glb) |
| `overvolt_daemon` | Overvolt Daemon | Player | [`art/robots/catalog/chip/overvolt_daemon.glb`](catalog/chip/overvolt_daemon.glb) |
| `packmule_firmware` | Packmule Firmware | Player | [`art/robots/catalog/chip/packmule_firmware.glb`](catalog/chip/packmule_firmware.glb) |
| `pressure_valve` | Pressure Valve | Player | [`art/robots/catalog/chip/pressure_valve.glb`](catalog/chip/pressure_valve.glb) |
| `pyre_logic` | Pyre Logic | Player | [`art/robots/catalog/chip/pyre_logic.glb`](catalog/chip/pyre_logic.glb) |
| `red_mist` | Red Mist | Player | [`art/robots/catalog/chip/red_mist.glb`](catalog/chip/red_mist.glb) |
| `salvage_savant` | Salvage Savant | Player | [`art/robots/catalog/chip/salvage_savant.glb`](catalog/chip/salvage_savant.glb) |
| `scav_logic` | Scav Logic | Player | [`art/robots/catalog/chip/scav_logic.glb`](catalog/chip/scav_logic.glb) |
| `scrapper_instinct` | Scrapper Instinct | Player | [`art/robots/catalog/chip/scrapper_instinct.glb`](catalog/chip/scrapper_instinct.glb) |
| `signal_ghost` | Signal Ghost | Player | [`art/robots/catalog/chip/signal_ghost.glb`](catalog/chip/signal_ghost.glb) |
| `sprinter_daemon` | Sprinter Daemon | Player | [`art/robots/catalog/chip/sprinter_daemon.glb`](catalog/chip/sprinter_daemon.glb) |
| `steady_eye` | Steady Eye | Player | [`art/robots/catalog/chip/steady_eye.glb`](catalog/chip/steady_eye.glb) |
| `stonewall_logic` | Stonewall Logic | Player | [`art/robots/catalog/chip/stonewall_logic.glb`](catalog/chip/stonewall_logic.glb) |
| `tether_mind` | Tether Mind | Player | [`art/robots/catalog/chip/tether_mind.glb`](catalog/chip/tether_mind.glb) |
| `trigger_happy` | Trigger Happy | Player | [`art/robots/catalog/chip/trigger_happy.glb`](catalog/chip/trigger_happy.glb) |
| `tripwire_logic` | Tripwire Logic | Player | [`art/robots/catalog/chip/tripwire_logic.glb`](catalog/chip/tripwire_logic.glb) |
| `umbral_daemon` | Umbral Daemon | Player | [`art/robots/catalog/chip/umbral_daemon.glb`](catalog/chip/umbral_daemon.glb) |
| `warden_protocol` | Warden Protocol | Player | [`art/robots/catalog/chip/warden_protocol.glb`](catalog/chip/warden_protocol.glb) |
