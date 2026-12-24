# Stage 2 · Pullover hoodie

[Compare the jacket and hoodie](review/compare.jpg) · [Base and hoodie only](review/base_hoodie.jpg) · [Hood, shoulders, pocket and hem](review/details.jpg)

[Slim](review/slim.jpg) · [Average](review/average.jpg) · [Broad](review/broad.jpg) · [LOD1](review/lod1.jpg) · [LOD2](review/lod2.jpg)

The three full sheets use the Stage 1 camera, lighting and poses. Rows show rest, walk frame 12 and seated. Columns show front, profile, three-quarter and back. The distance sheets include both halfway widths.

## Swapping the top

Use `outfit_hoodie` in the jacket slot with the matching [Stage 1](../stage1/README.md) base, cargo trousers, laced boots and fingerless gloves. Swept hair and the visor come from the original split. This keeps seven separate skinned meshes. The hoodie uses the same 26 joints and bind matrices.

Both shape weights default to zero. For a signed width from −1 to +1, set `Body_Slim` to max(0, −width) and `Body_Broad` to max(0, width) on all five fitted pieces. The caller clears the inactive weight and applies the same setting after a level change.

The [manifest](manifest.json) maps the cotton shell, hood exterior, pocket, ribbing and cuffs to the existing coat colour. LOD0 uses `Pilot_Waxed cotton`. The lining, patch, drawcord and steel details keep their own colours. Each distance level uses one `ST_Crowd cloth` surface with coat key `b22002` in COLOR_0, using Stage 1's linear RGB truncation rule. Fine stitching and hardware simplify at distance.

## Fit and lighting

- The review renders showed no exposed underlayer or waistband breaking through the hem. Checked visible surface IDs at 1080 × 1680 over five widths, three levels, three poses and four views. A separate 540 × 840 diagnostic flagged a single wrist pixel in the seated LOD0 profile at each width. It did not recur at review sampling resolution.
- Across 51 pose samples at each width and level, the cuffs contacted both the gloves and bare base, and the lower hem overlapped the trousers. The upper garment stayed at least 79 mm from swept hair and 63 mm from the headset. Lower sleeves stayed clear of the torso in all 24 walk frames.
- The visor's boom ends at the microphone. The descending cable and radio are on the jacket. Removing that mesh leaves no loose headset cord.
- Godot 4.8 imported all three GLBs. Each target has one position and normal delta per vertex in the surface's original order. The endpoint normals match the shaped geometry, including UV seam duplicates.
- [Stage 1 under identical lighting](review/lighting.jpg) shows Slim, Average and Broad. Both targets already contain NORMAL deltas on every surface of the 15 fitted files. Each knee strip translates rigidly, so its normal delta is zero. A narrow highlight can sample differently as it shifts across pixels. The shoulder plates change curvature and have nonzero normal deltas. No replacement Stage 1 files are needed.

## File inventory

Each cell gives **triangles / surfaces / bytes**. LOD0 uses the piece name followed by `.glb`. LOD1 and LOD2 add `_lod1` and `_lod2` before the extension. The last row is the comparison jacket, excluded from the hoodie totals.

| Piece | LOD0 | LOD1 | LOD2 |
|---|---:|---:|---:|
| base | 22,020 / 9 / 3,036,868 | 6,800 / 1 / 451,260 | 3,000 / 1 / 211,720 |
| outfit_hoodie | 9,618 / 4 / 1,165,516 | 2,190 / 1 / 177,680 | 1,012 / 1 / 95,208 |
| trousers_cargo | 3,700 / 9 / 1,573,584 | 928 / 1 / 126,104 | 340 / 1 / 42,476 |
| boots_laced | 4,664 / 8 / 1,390,688 | 664 / 1 / 86,868 | 224 / 1 / 35,140 |
| gloves_fingerless | 1,040 / 2 / 500,916 | 76 / 1 / 18,360 | 20 / 1 / 12,272 |
| hair_swept | 6,000 / 2 / 373,396 | 1,800 / 1 / 97,224 | 524 / 1 / 35,572 |
| headset_visor | 5,000 / 7 / 907,720 | 960 / 1 / 60,372 | 450 / 1 / 32,836 |
| outfit_jacket | 12,048 / 12 / 3,017,396 | 2,772 / 1 / 316,680 | 1,442 / 1 / 187,532 |

The hoodie is under all three targets of 10,000 / 2,500 / 1,200 triangles. The assembled hoodie outfit uses **52,042 / 13,418 / 5,570 triangles** and **41 / 7 / 7 surfaces**.
