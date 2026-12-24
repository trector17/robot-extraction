# Modular pilot wardrobe

The base and wardrobe pieces are skinned GLBs in metres with +Y up and +Z forward. The files share the 26 reference joints. The GLBs carry the rig and contain no animation clips. Drive their meshes with the existing pilot animation and seated-pose controller.

Read `manifest.json` for creator indices and LOD filenames. The base uses index 1 for the Average neutral mesh. Bald and the None options use no mesh. Set `Slim` or `Broad` to 1.0 on the base and matching wardrobe layers for the other body types.

The face, hands, boots, coverall and swept hairstyle come from the pilot and shift technician Blender sources. The base uses a charcoal undershirt, shorts and bare limbs. New pieces share the reference limb pattern and taper the width morphs near the shoulders, hips and neck. The GLB writer preserved the reference joint nodes and inverse bind matrices byte for byte.

LOD0 keeps the relevant pilot skin and eye material names. Distant LODs group the brows, eyes and boots with vertex colours to meet the surface limits. The lowest vest LOD groups the undershirt with its top surface. Glow housings that share one distant surface use vertex colours and an emissive mask.

## Measured budgets

| Piece | Triangles (LOD0 / LOD1 / LOD2) | Triangle limits | Surfaces (LOD0 / LOD1 / LOD2) | Surface limits |
| --- | ---: | ---: | ---: | ---: |
| `pilot_base` | 23,684 / 7,546 / 3,150 | 47,000 / 13,000 / 5,500 | 9 / 3 / 2 | 12 / 3 / 2 |
| `outfit_jacket` | 13,982 / 3,982 / 1,382 | 14,000 / 4,000 / 1,400 | 4 / 3 / 2 | 4 / 3 / 2 |
| `outfit_hoodie` | 5,620 / 2,528 / 876 | 14,000 / 4,000 / 1,400 | 3 / 3 / 2 | 4 / 3 / 2 |
| `outfit_vest` | 4,224 / 1,872 / 646 | 14,000 / 4,000 / 1,400 | 4 / 3 / 2 | 4 / 3 / 2 |
| `outfit_flight_suit` | 5,370 / 2,274 / 668 | 14,000 / 4,000 / 1,400 | 4 / 3 / 2 | 4 / 3 / 2 |
| `outfit_trench_coat` | 6,304 / 2,976 / 846 | 14,000 / 4,000 / 1,400 | 3 / 3 / 2 | 4 / 3 / 2 |
| `hair_short` | 1,340 / 284 / 110 | 4,500 / 1,400 / 450 | 1 / 1 / 1 | 2 / 1 / 1 |
| `hair_buzz` | 746 / 284 / 110 | 4,500 / 1,400 / 450 | 1 / 1 / 1 | 2 / 1 / 1 |
| `hair_mohawk` | 1,594 / 478 / 176 | 4,500 / 1,400 / 450 | 1 / 1 / 1 | 2 / 1 / 1 |
| `hair_long` | 2,394 / 1,084 / 326 | 4,500 / 1,400 / 450 | 1 / 1 / 1 | 2 / 1 / 1 |
| `hair_bun` | 2,298 / 1,018 / 206 | 4,500 / 1,400 / 450 | 1 / 1 / 1 | 2 / 1 / 1 |
| `hair_spikes` | 1,286 / 544 / 290 | 4,500 / 1,400 / 450 | 1 / 1 / 1 | 2 / 1 / 1 |
| `hair_swept` | 4,482 / 1,382 / 432 | 4,500 / 1,400 / 450 | 1 / 1 / 1 | 2 / 1 / 1 |
| `headset_visor` | 1,280 / 608 / 36 | 3,500 / 1,000 / 350 | 3 / 2 / 1 | 3 / 2 / 1 |
| `headset_goggles` | 1,020 / 294 / 52 | 3,500 / 1,000 / 350 | 3 / 2 / 1 | 3 / 2 / 1 |
| `headset_halo` | 2,950 / 982 / 222 | 3,500 / 1,000 / 350 | 3 / 2 / 1 | 3 / 2 / 1 |
| `headset_crown` | 1,368 / 728 / 190 | 3,500 / 1,000 / 350 | 3 / 2 / 1 | 3 / 2 / 1 |
| `facial_stubble` | 1,148 / 352 / 110 | 1,500 / 500 / 150 | 1 / 1 / 1 | 1 / 1 / 1 |
| `facial_beard` | 1,148 / 352 / 110 | 1,500 / 500 / 150 | 1 / 1 / 1 | 1 / 1 / 1 |
| `facial_moustache` | 432 / 132 / 48 | 1,500 / 500 / 150 | 1 / 1 / 1 | 1 / 1 / 1 |
| `accessory_backpack` | 944 / 376 / 184 | 5,000 / 1,500 / 500 | 2 / 2 / 1 | 3 / 2 / 1 |
| `accessory_scarf` | 630 / 380 / 200 | 5,000 / 1,500 / 500 | 1 / 1 / 1 | 3 / 2 / 1 |
| `accessory_shoulder_lamp` | 544 / 112 / 42 | 5,000 / 1,500 / 500 | 3 / 2 / 1 | 3 / 2 / 1 |
| `accessory_tool_belt` | 556 / 220 / 100 | 5,000 / 1,500 / 500 | 2 / 2 / 1 | 3 / 2 / 1 |
| `accessory_antenna_pack` | 1,186 / 426 / 210 | 5,000 / 1,500 / 500 | 3 / 2 / 1 | 3 / 2 / 1 |

## Materials

| Piece | LOD0 | LOD1 | LOD2 |
| --- | --- | --- | --- |
| `pilot_base` | `Pilot_Complexion`, `Pilot_Brows`, `Pilot_Sclera`, `Pilot_Iris`, `Pilot_Pupil`, `Pilot_Glint`, `Pilot_Crease`, `Pilot_Charcoal`, `Pilot_Boots` | `Pilot_Complexion`, `Pilot_Brows`, `Pilot_Boots` | `Pilot_Complexion`, `Pilot_Boots` |
| `outfit_jacket` | `OutfitJacket_TintTop`, `OutfitJacket_TintPants`, `OutfitJacket_Harness`, `OutfitJacket_Safety orange` | `OutfitJacket_TintTop`, `OutfitJacket_TintPants`, `OutfitJacket_Harness` | `OutfitJacket_TintTop`, `OutfitJacket_TintPants` |
| `outfit_hoodie` | `OutfitHoodie_TintTop`, `OutfitHoodie_TintPants`, `OutfitHoodie_Hardware` | `OutfitHoodie_TintTop`, `OutfitHoodie_TintPants`, `OutfitHoodie_Hardware` | `OutfitHoodie_TintTop`, `OutfitHoodie_TintPants` |
| `outfit_vest` | `OutfitVest_TintTop`, `OutfitVest_TintPants`, `OutfitVest_Hardware`, `OutfitVest_Canvas undershirt` | `OutfitVest_TintTop`, `OutfitVest_TintPants`, `OutfitVest_Hardware` | `OutfitVest_TintTop`, `OutfitVest_TintPants` |
| `outfit_flight_suit` | `OutfitFlightSuit_TintTop`, `OutfitFlightSuit_TintPants`, `OutfitFlightSuit_Hardware`, `OutfitFlightSuit_Safety orange` | `OutfitFlightSuit_TintTop`, `OutfitFlightSuit_TintPants`, `OutfitFlightSuit_Hardware` | `OutfitFlightSuit_TintTop`, `OutfitFlightSuit_TintPants` |
| `outfit_trench_coat` | `OutfitTrenchCoat_TintTop`, `OutfitTrenchCoat_TintPants`, `OutfitTrenchCoat_Hardware` | `OutfitTrenchCoat_TintTop`, `OutfitTrenchCoat_TintPants`, `OutfitTrenchCoat_Hardware` | `OutfitTrenchCoat_TintTop`, `OutfitTrenchCoat_TintPants` |
| `hair_short` | `HairShort_TintHair` | `HairShort_TintHair` | `HairShort_TintHair` |
| `hair_buzz` | `HairBuzz_TintHair` | `HairBuzz_TintHair` | `HairBuzz_TintHair` |
| `hair_mohawk` | `HairMohawk_TintHair` | `HairMohawk_TintHair` | `HairMohawk_TintHair` |
| `hair_long` | `HairLong_TintHair` | `HairLong_TintHair` | `HairLong_TintHair` |
| `hair_bun` | `HairBun_TintHair` | `HairBun_TintHair` | `HairBun_TintHair` |
| `hair_spikes` | `HairSpikes_TintHair` | `HairSpikes_TintHair` | `HairSpikes_TintHair` |
| `hair_swept` | `HairSwept_TintHair` | `HairSwept_TintHair` | `HairSwept_TintHair` |
| `headset_visor` | `HeadsetVisor_TintGlow`, `HeadsetVisor_Hardware`, `HeadsetVisor_Brushed steel` | `HeadsetVisor_TintGlow`, `HeadsetVisor_Hardware` | `HeadsetVisor_TintGlow` |
| `headset_goggles` | `HeadsetGoggles_TintGlow`, `HeadsetGoggles_Hardware`, `HeadsetGoggles_Brushed steel` | `HeadsetGoggles_TintGlow`, `HeadsetGoggles_Hardware` | `HeadsetGoggles_TintGlow` |
| `headset_halo` | `HeadsetHalo_TintGlow`, `HeadsetHalo_Hardware`, `HeadsetHalo_Brushed steel` | `HeadsetHalo_TintGlow`, `HeadsetHalo_Hardware` | `HeadsetHalo_TintGlow` |
| `headset_crown` | `HeadsetCrown_TintGlow`, `HeadsetCrown_Hardware`, `HeadsetCrown_Brushed steel` | `HeadsetCrown_TintGlow`, `HeadsetCrown_Hardware` | `HeadsetCrown_TintGlow` |
| `facial_stubble` | `FacialStubble_TintHair` | `FacialStubble_TintHair` | `FacialStubble_TintHair` |
| `facial_beard` | `FacialBeard_TintHair` | `FacialBeard_TintHair` | `FacialBeard_TintHair` |
| `facial_moustache` | `FacialMoustache_TintHair` | `FacialMoustache_TintHair` | `FacialMoustache_TintHair` |
| `accessory_backpack` | `AccessoryBackpack_TintGlow`, `AccessoryBackpack_Hardware` | `AccessoryBackpack_TintGlow`, `AccessoryBackpack_Hardware` | `AccessoryBackpack_TintGlow` |
| `accessory_scarf` | `Scarf_WeatheredCloth` | `Scarf_WeatheredCloth` | `Scarf_WeatheredCloth` |
| `accessory_shoulder_lamp` | `AccessoryShoulderLamp_TintGlow`, `AccessoryShoulderLamp_Hardware`, `AccessoryShoulderLamp_Brushed steel` | `AccessoryShoulderLamp_TintGlow`, `AccessoryShoulderLamp_Hardware` | `AccessoryShoulderLamp_TintGlow` |
| `accessory_tool_belt` | `AccessoryToolBelt_Hardware`, `AccessoryToolBelt_Oiled leather` | `AccessoryToolBelt_Hardware`, `AccessoryToolBelt_Oiled leather` | `AccessoryToolBelt_Oiled leather` |
| `accessory_antenna_pack` | `AccessoryAntennaPack_TintGlow`, `AccessoryAntennaPack_Hardware`, `AccessoryAntennaPack_Brushed steel` | `AccessoryAntennaPack_TintGlow`, `AccessoryAntennaPack_Hardware` | `AccessoryAntennaPack_TintGlow` |

## Verification

- Blender 4.3.2 loaded all 75 GLBs into one scene. After checking each joint name, parent and local rest matrix, the check rebound the meshes to the reference armature. Mismatches were `[]`.
- Godot 4.8 imported all 75 GLBs. Each imported skin had 26 binds and the same rest transforms as the reference.
- A GLB audit checked counts, four-influence skin weights, morph target names, embedded image dimensions and neutral tint channels. The largest file was `pilot_base.glb` at 3.75 MiB.
- The LOD0 triangle intersection scan evaluated 38,403 pairings across the three body types and the sampled reference poses. It flagged 11 distinct pairs.
- At morph weight 1.0, the sampled upper-torso width measured 82% for Slim and 123% for Broad on the base and every outfit. The full-height sheets were inspected at both extremes.
- The final sweep sampled the reference rest pose, eight idle poses, all 24 walk frames, eight 60 Hz walk samples at a travel rate of 9 m/s, the game’s bench pose and nine Preflight poses.

Eight LOD0 turnaround sheets cover the six requested outfit combinations, including all three Hoodie, Short, Beard, Visor and Scarf body types. Each sheet shows four angles at rest, on frame 12 of the imported walk and in the game’s bench pose. A separate front-view sheet compares the base and all five outfits at full Slim and Broad weights.

## Remaining fit work

Triangle contacts remain, including at sleeve/glove and trousers/boot joins. The scan also reports contacts between concealed layers. Some sample pairs fall short of the required 15 mm clearance. The assets still need fit work before the wardrobe can be called intersection-free.
Outfits with base intersections include flight suit, hoodie, jacket, trench coat, vest.
The sampled LOD0 hair and headset pairs had zero triangle intersections.
Hair and accessory contacts remain for long with scarf.
Accessory and outfit contacts remain for flight suit with tool belt, hoodie with tool belt, jacket with tool belt.
