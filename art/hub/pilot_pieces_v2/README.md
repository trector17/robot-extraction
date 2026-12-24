# Pilot pieces · Stage 0

The assembled pilot matches the original in all 15 paired LOD0 renders. The four pieces retain all source triangles and shading data. **Stage 0 is open for visual review. The fit and per-piece budgets still have failures.** No game code, original art or generator files changed.

## Review images

Each sheet shows the original, the four pieces together and their absolute RGB difference. Black means identical pixels. Front, side, back, three-quarter and portrait views each had zero differing pixels after 3× supersampling. The same orthographic camera, studio lights, material order and background were used for each pair. The separate quality-target pictures were unavailable, so the setup is a new studio comparison. These are OpenGL renders using Godot poses, not in-game captures.

[Rest](review/rest.png) · [Pilot Walk at frame 12 of 24](review/walk_12.png) · [Seated on the bench](review/seated.png)

## Mesh budgets

Each cell gives actual / limit. Bold marks a failed cap.

| Piece | LOD0 triangles | LOD1 | LOD2 | LOD0 surfaces | LOD1 | LOD2 |
|---|---:|---:|---:|---:|---:|---:|
| base | 17,848 / 25,000 | 5,731 / 7,000 | 2,516 / 3,000 | 9 / 12 | 3 / 3 | 2 / 2 |
| outfit_jacket | 21,452 / 30,000 | 4,504 / 8,000 | 2,224 / 3,000 | **13 / 12** | 3 / 3 | 2 / 2 |
| hair_swept | **7,466 / 6,000** | **2,390 / 1,800** | 560 / 600 | 2 / 4 | 1 / 2 | 1 / 1 |
| headset_visor | 2,832 / 5,000 | 996 / 1,400 | **544 / 450** | **7 / 4** | **3 / 2** | **2 / 1** |
| Combined | 49,598 / 65,000 | 13,621 / 18,000 | 5,844 / 7,500 | 31 | 10 | 7 |

The source crop and locks need 7,466 and 2,390 triangles at the first two levels. The distant headset needs 544. Keeping each source material separate requires 13 close jacket surfaces and 7 / 3 / 2 headset surfaces. Meeting the lower caps would require changing the source geometry or merging material slots. This draft preserves those details.

## Fit findings

The sweep covered six pairs at three matching LODs over 51 samples each, for 918 pair checks. The samples cover rest, eight At_Rest times, all 24 walk frames, eight accelerated walk samples at 9 m/s, nine Preflight times and the bench pose.

* **612 checks found intersections.** Base against Jacket, Swept and Visor, plus Swept against Visor, intersect in all samples at all three LODs. The original face, hair, ear cups, glove edges and neck were built as overlapping surfaces. Removing the inset panels from the base check still leaves base–jacket intersections.
* **The 15 mm test fails.** The inset shirt and shorts intersect internal suit geometry in all 153 samples. They are hidden in the comparison views. The insert is a cut-down pattern for the clothed pilot, not a complete standalone anatomical body.
* Jacket–Swept minimum gaps were 18.48 / 18.69 / 18.89 mm. Jacket–Visor minima were 2.21 / 6.31 / 4.94 mm. The cord stays on Jacket. The LOD1 cord gap exceeds 5 mm.
* At LOD0 both cuff housings, knee pads, thigh pockets and belt pouches had zero minimum distance to their supports in every sample. This measures contact somewhere on the mounting surface. Full strap coverage and hardware gaps at lower LODs were not separately tested.

The [per-pose measurements](review/fit.csv) include separate rows for the dark layer and the original base faces. Only the sampled transforms were tested.

## How the pieces were separated

The Blender 4.3.2 shift technician and pilot generators were run outside the checkout. Face groups from jacket, head, eye, crop and headset calls identified the source regions at each LOD. The final triangles came directly from the three shipped GLBs. A triangle multiset comparison using every vertex attribute, winding, material parameters and image bytes found zero missing or changed source triangles at 47,266 / 13,016 / 5,510. The additional 2,332 / 605 / 334 triangles are inward copies of source panels.

* **Base** keeps the head, neck, eyes, brows, lashes and exposed hand skin. The source has neither an undersuit nor complete bare palms. The shirt, short sleeves and shorts are inset cuts of the torso, arm, hip and thigh panels. Inset glove panels fill in the palms and thumbs where the source has them. The low LOD hands keep their simplified shapes. The dark fabric uses the existing rubber material at LOD0.
* **Jacket** keeps the coverall, laced boots, harness, collar, pockets, knee protection, ankle bands, reinforced glove shells, comm cuffs and the bending ear-to-pack cable. Boots belong to the outfit only.
* **Swept** keeps the crop and strand geometry, excluding brows and lashes.
* **Visor** keeps the original padded band, ear cups, lights and boom microphone. Both head pieces have unit Head weights.

## Import checks

Godot 4.8 imported all twelve GLBs with one skinned mesh, one skeleton, 26 bindings, matching rest transforms and no animation players. Each file has at most four weights per vertex and embeds its textures at up to 1024 × 1024. The largest file is 2,951,372 bytes. Joint nodes and inverse bind matrices match the original. The joined Blender joint mismatch lists were `[]` at LOD0, `[]` at LOD1 and `[]` at LOD2. No morphs or later-stage pieces are included. No game integration or gameplay tests were run.

## Material slots

The original names and lower-level vertex pigments are retained on extracted faces. The manifest records tint purposes without renaming the source materials.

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
