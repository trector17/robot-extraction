# Pilot pieces · Stage 0b

The bald base now has a continuous dark bodysuit through both shoulders, arms, palms, hips, legs and feet. The original face and exposed fingers remain. Jacket, cargo trousers, boots and gloves can be removed independently.

## Review the body first

[Base alone](review/base.png) · [Base with jacket, swept hair and headset](review/upper.png) · [Four clothing pieces](review/clothing.png)

The first two sheets show front, side, three-quarter and rear views at rest, at walk frame 12 and seated. The clothing sheet isolates each garment. The boot bands wrap the trouser legs when assembled. The glove detail shows one of the two gloves.

## Compare all seven pieces with the current pilot

[Rest](review/rest.png) · [Walk frame 12](review/walk_12.png) · [Seated](review/seated.png) · [Close-ups](review/closeups.png) · [Pixel counts](review/differences.csv)

Each row shows the source GLB, the assembled pieces and the absolute RGB difference. Both sides use the Stage 0 camera, lighting, background and pose. Across 17 LOD0 comparisons the biggest difference was 2,327 of 806,400 pixels (0.29%) in the rear walk view. In that image 19 pixels changed by more than 10 levels in any 8-bit channel. Small changes remain at seams, hair, headset, wrists and soles.

## Triangle counts

| Piece | LOD0 | LOD1 | LOD2 | Surfaces at each level |
|---|---:|---:|---:|---:|
| base | 22,020 | 6,800 | 3,000 | 9 / 1 / 1 |
| outfit_jacket | 12,048 | 2,772 | 1,442 | 12 / 1 / 1 |
| trousers_cargo | 3,700 | 928 | 340 | 9 / 1 / 1 |
| boots_laced | 4,664 | 664 | 224 | 8 / 1 / 1 |
| gloves_fingerless | 1,040 | 76 | 20 | 2 / 1 / 1 |
| hair_swept | 6,000 | 1,800 | 524 | 2 / 1 / 1 |
| headset_visor | 5,000 | 960 | 450 | 7 / 1 / 1 |
| **All seven** | **54,472** | **14,000** | **6,000** | **49 / 7 / 7** |
| Stage 0b targets | 55,000 | 14,000 | 6,000 | |

The assembly and hair meet all Stage 0b triangle targets. The headset retains seven close-up materials, three above the earlier four-surface limit. Every distance piece has a single ST_Crowd cloth surface. Hidden triangles were removed after multi-angle checks, including views of the hair without the headset.

## Verification and limits

Godot 4.8 imported all 21 files. Blender 4.3.2 joined the seven meshes at each level. Joint mismatches were `[]` at all three levels. Each file has one skinned mesh, the original 26 joint transforms and inverse binds, at most four influences per vertex, and no clips or blend shapes.

The [continuity sweep](review/continuity.csv) checked the joins from torso to neck, neck to head and hand components to the body at 51 samples per level. No separation was measured in 153 checks. The bodysuit itself is continuous. The face, neck, palms, fingers and cuff details meet by contact or overlap, so the whole character is not a single welded shell.

The [pair sweep](review/fit.csv) records 1,380 intersections in 3,213 pair checks. The full body overlaps the inside of the suit, gloves and footwear. Clothing also overlaps at the waist, cuffs and ankle bands. The distance meshes retain overlaps at the scalp and headset. These counts include internal geometry. The earlier 15 mm separation does not hold for this complete body.

The [manifest](manifest.json) maps dyes to source materials and linear RGB bytes. Dye values were checked on the exported files. The game loader expects a single pilot mesh and was not changed or tested with a modular wardrobe. Original pilot files and game code are unchanged. No Stage 1 work is included.

## Construction

* **Base** uses a blended anatomical surface reduced separately at each level, with weights derived from the existing joint positions. Palm and thumb panels follow the glove pattern and join the exposed hand skin. A raised neckline and fitted wrist hems finish the suit. The base uses a charcoal, rougher version of Pilot_Nitrile rubber.
* **Jacket** keeps the collar, sleeves, harness, pack, comms cable, hanging pouches, belt, cuffs and wrist hardware. **Cargo** carries the trousers, hip section, side pockets, knee pads and straps. **Boots** carry the laces, soles and high-visibility gaiters. **Gloves** contain the fingerless shells and knuckle pieces. These were partitioned by source mesh islands and skin bindings.
* **Swept and Visor** retain the fitted close-level surfaces from Stage 0 with hidden faces removed. At a distance the original pilot's coarser surfaces supply the silhouette and vertex pigments. Both pieces have unit Head weight.
* **Dyes** use the piece ID as well as the pigment. Apply the coat dye to Pilot_Waxed cotton on Jacket and Cargo, including the orange pocket cloth. Leave Pilot_Twill dark. Keep matching orange trim on unrelated pieces fixed. At LOD1 and LOD2 metal and glow details use vertex colors without separate metal or emissive surfaces.
* **Samples** include rest, eight idle times, 24 walk frames, eight accelerated walk samples, nine Preflight times and one seated pose. The checks cover these samples only. Four zero-area crease triangles inherited from the face are present at each of the first two levels.

## Close-up materials

* **base** uses `Pilot_Nitrile rubber`, `Pilot_Complexion`, `Pilot_Brows`, `Pilot_Hair`, `Pilot_Sclera`, `Pilot_Iris`, `Pilot_Pupil`, `Pilot_Glint`, `Pilot_Crease`.
* **outfit_jacket** uses `Pilot_Waxed cotton`, `Pilot_Twill`, `Pilot_Saddle leather`, `Pilot_Rescue orange`, `Pilot_Nitrile rubber`, `Pilot_Anodized`, `Pilot_Tool steel`, `Pilot_Brass`, `Pilot_Webbing`, `Pilot_Reflective tape`, `Pilot_Blue safety glass`, `Pilot_Phosphor`.
* **trousers_cargo** uses `Pilot_Waxed cotton`, `Pilot_Twill`, `Pilot_Rescue orange`, `Pilot_Nitrile rubber`, `Pilot_Anodized`, `Pilot_Tool steel`, `Pilot_Brass`, `Pilot_Webbing`, `Pilot_Top stitching`.
* **boots_laced** uses `Pilot_Waxed cotton`, `Pilot_Saddle leather`, `Pilot_Nitrile rubber`, `Pilot_Anodized`, `Pilot_Tool steel`, `Pilot_Brass`, `Pilot_Webbing`, `Pilot_Reflective tape`.
* **gloves_fingerless** uses `Pilot_Saddle leather`, `Pilot_Webbing`.
* **hair_swept** uses `Pilot_Hair`, `Pilot_Chestnut`.
* **headset_visor** uses `Pilot_Waxed cotton`, `Pilot_Nitrile rubber`, `Pilot_Anodized`, `Pilot_Tool steel`, `Pilot_Webbing`, `Pilot_Blue safety glass`, `Pilot_Phosphor`.
