# Pilot pieces · Stage 0

**Stage 0 review.** All 153 dark-layer clearance checks pass. The minimum gap is 16.22 mm. Of 918 piece-pair checks, 915 pass, up from 306. The three remaining intersections are the original bench hand position against the knees at each LOD.

## Visual review

[Rest](review/rest.png) · [Pilot Walk, frame 12](review/walk_12.png) · [Seated](review/seated.png) · [Profile and three-quarter detail](review/closeups.png)

The comparison sheets show the original GLB, assembled pieces and absolute RGB differences. The three supplied pictures guided the review of the face, layered hair, glowing ear cups, boom, harness, cuffs, boots and fabric detail. Each pair uses the same studio lighting, background, orthographic camera and pose. The studio setup approximates the supplied pictures. The difference images compare against fresh renders of the source model.

The images are visually close, with small pixel changes around cut edges, the collar, hair, cuffs and moving fabric. Of the 17 LOD0 pairs, the largest changed fraction was 3,959 of 576,000 pixels (0.69%) in the walking portrait. In that view 222 pixels differed by more than 10 levels in any 8-bit channel. Black means zero difference. [Pixel counts](review/differences.csv)

## Remaining bench contact

[Current pose and diagnostic wrist adjustment](review/bench-test.png)

The bench target places the hands inside the trouser and knee-pad geometry. Moving the hands by changing mesh weights also changed the walking silhouette and wrist alignment. This draft preserves the original hand motion. A separate Godot test raised the wrist target from 70 to 165 mm above the hip. All 18 pair checks passed at that test position, with 4.20 mm between the LOD0 hand skin and leg. This is a diagnostic only. The game pose is unchanged and the reported sweep uses the shipping target.

## Geometry and budget exceptions

Each cell gives actual / requested limit. **Bold** indicates an exception. The original materials and source detail take priority over these limits. Extra triangles come from cutting the boundaries of overlapping surfaces and opening internal suit panels around the dark layer. The table includes the assembled limits as well.

| Piece | LOD0 triangles | LOD1 | LOD2 | LOD0 surfaces | LOD1 | LOD2 |
|---|---:|---:|---:|---:|---:|---:|
| base | 19,038 / 25,000 | 5,940 / 7,000 | 2,542 / 3,000 | 9 / 12 | 3 / 3 | 2 / 2 |
| outfit_jacket | 22,245 / 30,000 | 5,949 / 8,000 | **3,595 / 3,000** | **13 / 12** | 3 / 3 | 2 / 2 |
| hair_swept | **11,229 / 6,000** | **5,101 / 1,800** | **2,000 / 600** | 2 / 4 | 1 / 2 | 1 / 1 |
| headset_visor | **6,141 / 5,000** | **3,367 / 1,400** | **1,361 / 450** | **7 / 4** | **3 / 2** | **2 / 1** |
| Assembled | 58,649 / 65,000 | **20,353 / 18,000** | **9,498 / 7,500** | 31 | 10 | 7 |

Swept and Visor exceed the triangle caps at all levels. Jacket exceeds the distant triangle cap. Separate jacket cloth, leather, stitching, hardware and emissive slots take 13 surfaces up close. The headset padding, metal, glass, trim and lights require 7 / 3 / 2 surfaces. No material slots were merged or detail levels substituted.

## Fit sweep

[Per-pose measurements](review/fit.csv) cover all six pairs at matching LODs. The 51 samples include rest, eight At_Rest times, all 24 walk frames, eight accelerated walk samples at 9 m/s, nine Preflight times and the game's bench pose. Rows for the dark layer, original skin and palm inserts give additional detail on the base–jacket pair and are excluded from the pair count.

* Dark layer to Jacket minima were 16.22 / 18.71 / 16.47 mm. The 15 mm requirement applies to the covered shirt and shorts. At the exposed skin and head seams the meshes fit closely, with some measured gaps under 0.01 mm.
* The headset cord belongs to Jacket. Its nearest distances to Visor were 2.21 / 2.26 / 2.75 mm. LOD0 cuff housings, knee pads, thigh pockets and belt pouches touched their supports in every sample. This checks closest contact. Full strap coverage and individual hardware gaps at distant levels were not measured.
* Only the listed poses were tested. No gameplay integration or continuous-time collision test was run.

## Asset and rig checks

Godot 4.8 imported all 12 GLBs with one skinned mesh each, 26 bindings, matching rest transforms and no animation players. Blender 4.3.2 joint mismatches after joining were `[]` at each level. The original joint nodes and inverse bind matrices match exactly, with at most four weights per vertex. All original material parameters and texture bytes match. The largest file is 3,012,560 bytes and the largest texture is 1024 × 1024.

Only the new pilot_pieces_v2 folder changed. No existing pilot assets, game scripts, morphs or later-stage options are included.

## Construction

The Blender shift technician and pilot generators identified the jacket, face, eyes, crop and headset regions. The split uses the shipped GLBs and their original shading, including the lower-level vertex pigments. New cut edges interpolate the source data.

* **Base** retains the face, neck, brows, lashes, eyes and exposed hands. The original has no separate undersuit or complete bare palms. Inset cuts of the original torso, sleeves, hip, thigh and glove panels form a short-sleeved dark layer, high-cut shorts and palm inserts. This is a clothed character base. It is incomplete as standalone anatomy. The lower neck ends inside the collar, and the rear neck follows the head near the hairline.
* **Jacket** retains the harness, webbing, collar, coverall, reinforced glove shells, wrist devices, pockets, pads, ankle bands and laced boots. Boots belong only to Jacket. Internal panel openings leave room for the base through the sampled poses.
* **Swept** retains the crop and locks with trimmed scalp contacts. The lashes stay with Base.
* **Visor** retains the original ear cups, band, hinges, lights and boom microphone. The headset and hair are rigidly weighted to Head.

## Material slots


### base

* LOD0 `Pilot_Nitrile rubber`, `Pilot_Complexion`, `Pilot_Brows`, `Pilot_Hair`, `Pilot_Sclera`, `Pilot_Iris`, `Pilot_Pupil`, `Pilot_Glint`, `Pilot_Crease`
* LOD1 `ST_Crowd cloth`, `Pilot_Phosphor`, `ST_Crowd hardware`
* LOD2 `ST_Crowd cloth`, `Pilot_Phosphor`

### outfit_jacket

* LOD0 `Pilot_Waxed cotton`, `Pilot_Twill`, `Pilot_Saddle leather`, `Pilot_Rescue orange`, `Pilot_Nitrile rubber`, `Pilot_Anodized`, `Pilot_Tool steel`, `Pilot_Brass`, `Pilot_Webbing`, `Pilot_Reflective tape`, `Pilot_Blue safety glass`, `Pilot_Phosphor`, `Pilot_Top stitching`
* LOD1 `ST_Crowd cloth`, `Pilot_Phosphor`, `ST_Crowd hardware`
* LOD2 `ST_Crowd cloth`, `Pilot_Phosphor`

### hair_swept

* LOD0 `Pilot_Hair`, `Pilot_Chestnut`
* LOD1 `ST_Crowd cloth`
* LOD2 `ST_Crowd cloth`

### headset_visor

* LOD0 `Pilot_Waxed cotton`, `Pilot_Nitrile rubber`, `Pilot_Anodized`, `Pilot_Tool steel`, `Pilot_Webbing`, `Pilot_Blue safety glass`, `Pilot_Phosphor`
* LOD1 `ST_Crowd cloth`, `Pilot_Phosphor`, `ST_Crowd hardware`
* LOD2 `ST_Crowd cloth`, `Pilot_Phosphor`
