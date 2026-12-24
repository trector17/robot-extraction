# Pilot widths · Stage 1

[Full Slim](review/slim.jpg) · [Half Slim](review/slim_half.jpg) · [Average](review/average.jpg) · [Half Broad](review/broad_half.jpg) · [Full Broad](review/broad.jpg)

[Base at Slim](review/slim_base.jpg) · [Base at Broad](review/broad_base.jpg) · [Collars, belts and pockets](review/details.jpg) · [LOD1](review/lod1.jpg) · [LOD2](review/lod2.jpg)

Each full sheet uses the Stage 0b camera and lights. Rows show rest, walk frame 12 and seated. Columns show front, profile, three-quarter and rear views.

## Using the pieces

Load the five GLBs here for the chosen level and the existing swept hair and visor from the parent directory. The seven meshes stay separate on the same 26 joints. The [original Average set](../README.md) remains available. The new neutral meshes include local fit corrections at the soles, seat, knees, cuffs, belt attachments and underlayer. The far glove uses its cap at the knuckles to cover the palm.

Apply the same weights to all five meshes, including after a level change. Use one signed width value from −1 to +1. Set `Body_Slim` to max(0, −width) and `Body_Broad` to max(0, width). Clear the old weight before switching directions. Both default to zero. GLB weights are independent, so the caller enforces exclusivity. No game code is included.

| Setting | Slim | Broad | Width relative to Average | Visible body or inner layer through clothing |
|---|---:|---:|---:|---|
| Full Slim | 1 | 0 | 82% | None seen |
| Half Slim | 0.5 | 0 | 91% | None seen |
| Average | 0 | 0 | 100% | None seen |
| Half Broad | 0 | 0.5 | 111.5% | None seen |
| Full Broad | 0 | 1 | 123% | None seen |

Widths are transverse sections of the resting base at chest, shoulders, waist, hips, upper arm and thigh across all three levels. The Slim forearm taper keeps wrist gear clear during the walk. At the upper arm, the coarser triangles give 83.2% and 80.4% at full Slim and 91.6% and 90.2% at half Slim for LOD1 and LOD2 respectively. Only the lateral coordinate changes. Hands, gloves and boots shift sideways as units. The collar tapers to the fixed neck. The buckle stays centred, the wrist devices follow the cuffs and the harness, pads and pockets move with their mounting points.

## Review checks

- Reviewed the assembled views and checked visible surface IDs for the bodysuit and covered skin across five settings, three levels, three poses and four angles. Exposed fingers, head and neck are intentional. Results apply to the sampled poses and cameras.
- Checked body joins across 51 pose samples at each width and level. No gaps at the head, neck or hand connections in 765 samples. Across 24 walking frames the lower sleeves and wrist gear stayed clear of the torso and belt. The smallest measured separation for sleeve triangles entirely below 1.21 m in bind pose was 2.8 mm.
- Godot 4.8 loaded all 15 new GLBs. Both targets on each surface use the original vertex count and order. Indices, joint weights, bind matrices, UVs, colours and materials match the source pieces.

## File inventory

Each cell gives **triangles / surfaces / bytes**. The three columns correspond to the plain filename, `_lod1` and `_lod2` before the .glb extension.

| Piece | LOD0 | LOD1 | LOD2 |
|---|---:|---:|---:|
| base | 22,020 / 9 / 3,036,868 | 6,800 / 1 / 451,260 | 3,000 / 1 / 211,720 |
| outfit_jacket | 12,048 / 12 / 3,017,396 | 2,772 / 1 / 316,680 | 1,442 / 1 / 187,532 |
| trousers_cargo | 3,700 / 9 / 1,573,584 | 928 / 1 / 126,104 | 340 / 1 / 42,476 |
| boots_laced | 4,664 / 8 / 1,390,688 | 664 / 1 / 86,868 | 224 / 1 / 35,140 |
| gloves_fingerless | 1,040 / 2 / 500,916 | 76 / 1 / 18,360 | 20 / 1 / 12,272 |
| hair_swept | 6,000 / 2 / 373,396 | 1,800 / 1 / 97,224 | 524 / 1 / 35,572 |
| headset_visor | 5,000 / 7 / 907,720 | 960 / 1 / 60,372 | 450 / 1 / 32,836 |

Together the seven meshes have **54,472 / 14,000 / 6,000 triangles** and **49 / 7 / 7 surfaces**. Each distance mesh has a single `ST_Crowd cloth` surface.

## Colour inventory

The [manifest](manifest.json) lists the material names at LOD0 and matching linear RGB groups in COLOR_0 at LOD1 and LOD2. Empty arrays mean the group is absent. The hex keys truncate each linear component multiplied by 255. Use them as lookup keys.

- The base carries complexion, brows and crease at every level. Its small LOD0 Pilot_Hair surface is facial detail at the brow. Swept hair has Pilot_Hair and Pilot_Chestnut (locks).
- Pilot_Waxed cotton occurs on the jacket, cargo pockets and headset trim at every level and on boot gaiters at LOD0 and LOD1. Gloves have none of these dye groups.
- Pilot_Phosphor appears on both jacket and headset. Distance meshes store its colour in vertices. The inventory describes available colours only and leaves recolouring policy to the game.
