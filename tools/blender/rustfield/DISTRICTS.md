# Rustfield district art

See the [Blender catalogue](district_art/README.md) for the source models, mounting dimensions and assembly notes.

A single opt-in layer adds eight work sites and a pump house to **one generated Rustfield**. An ordinary launch needs no art pack. Other maps ignore this flag. No external files are shipped by these scripts.

For a developer build, pass `-- --rustfield-art=/absolute/path/to/models` after the game executable. Keep the path and flag together in quotes if the path contains spaces. Only use a trusted local pack. The game installs the art after the original game has spawned its actors, loot and events. A missing or incompatible pack leaves the raid running with its original art. A tool can call `DeployWorld.set_rustfield_art_visible(false)` and restore it with `true`. The visibility toggle is temporary.

| Area ID | Main equipment | Surroundings |
| --- | --- | --- |
| `rust_town` | Transformer and switchboard | Water tower, armored cables, salvage |
| `container_port` | Forklift, pallet and freight box | Gantry, loading lines, scrap |
| `scrap_hills` | Recovery winch | Crane, steel rails and scrap feed |
| `old_foundry` | Stripped tug and valve skid | Hall, drain and separate pump house |
| `pike_street` | Water filters | Water tower, supply pipes and valves |
| `vault_works` | Heavy vault door | Stack, concrete bunker and hydraulics |
| `redline_row` | Gatehouse | Water tower, boom and salvage pallet |
| `crusher_heap` | Twin rollers | Crane, feed rails and two scrap piles |

The 14 stems in `scripts/deploy/rustfield_art.gd` each need `.glb`, `_lod1.glb` and `_lod2.glb`. Use one batched static mesh per file, metres, floor pivot and +Z facing the aisle after import. Use the Blender batch output with one untransformed node per level. Preserve the `Textures/` directory when using shared images. The pack reader accepts embedded PNGs or `Textures/<sha256>.png` sidecars, checks their size, format and content IDs, and rejects linked files, external buffers, animations and non-local paths. Limits are 24 MiB per file, 640 MiB per set and 2048 × 2048 per map. This validates the expected package layout. Use your own trusted exports.

Godot loads the 42 meshes once per installation. Matching image content, samplers, material settings and vertex-colour mode let lower levels skip redundant image decoding. Only mesh resources are used. The imported scene tree is discarded. Weeds use one batch per site. Repeated piles share geometry but fade independently in a raid.

| Geometry | Near ends (m) | Middle ends (m) | Far ends (m) |
| --- | ---: | ---: | ---: |
| Equipment | 23 | 63 | 154 |
| Weeds | 12 | 31 | 65 |
| Pump house | 34 | 96 | 230 |

All three levels use a common visibility centre. Far art and all weeds cast no shadows. Procedural floor fittings end at 74 m, landmark steelwork at 117 m. The same upper-level fittings are reused on matching towers, cranes, gantries and stacks.

## Paint finishes

The optional art layer reads `--rustfield-palette=<id>` after `--`. The embedded review exposes the same IDs in `palette_ids()`. Call `set_palette(id)` to change the current finish and read `palette` for the active ID. An unknown API choice returns `false` and leaves the current selection alone. An absent or invalid launch argument starts in `district`.

| Selection | Result |
| --- | --- |
| `district` | Use asset choices, then district choices, then the authored finishes |
| `oxide`, `sand`, `slate`, `sage` | Force that paint family across every district, keeping secondary enamel and wear |
| `source` | Restore the original weathered GLB materials across all districts |

The game reads an optional `Rustfield-Palettes.json` beside the exported executable. An editor launch never looks there. For a test or a custom location, use `--rustfield-palette-file=/absolute/path/to/file.json`. The explicit path replaces the default file lookup. This layer never writes the file or a save.

```json
{"format":"scrapline-rustfield-v1","districts":{"rust_town":"sand","pike_street":"oxide"}}
```

Use any subset of the eight area IDs and the six supported values. Keep `districts` as an empty object for asset choices alone. The optional `assets` section can override one model at one site.

```json
{
  "format": "scrapline-rustfield-v1",
  "districts": {"rust_town": "oxide"},
  "assets": {"rust_town": {"town_substation": "sage", "salvage_pallet": "district"}}
}
```

In Rust Town this gives the substation sage panels and keeps the scrap pile oxide. The pallet returns to its authored sand finish because an individual `district` entry bypasses the area override. Repeated props share their site's choice. The pump house uses `old_foundry` and the asset stem `foundry_annex`. A global named finish or `source` takes precedence over every saved choice.

A missing file, malformed format, duplicate key, unknown district, unsupported finish, mismatched asset or file over 8 KiB discards all local choices. The file covers paintable models only. Use the exact site and stem pairs in `SITES` in [rustfield_palette.gd](../../../scripts/deploy/rustfield_palette.gd).

To change an individual default, edit `SITES[district_id][asset_stem]` in `scripts/deploy/rustfield_palette.gd`. The three entries are finish ID, lightness multiplier and the primary enamel cell in the asset's 4 × 4 atlas. For example, `pipe_skid` has slate panels in Old Foundry and oxidized panels in Pike Street. `COATS` supplies each finish's main and trim colours. `SHEETS` restricts replacement to known surface names. When repacking the GLBs, retain those names, atlas cells and the shared roughness/metallic texture.

The shader reuses the GLB textures. It estimates exposed paint from UV cells, pigments and material channels, so mixed pixels at rust and wear boundaries can shift slightly. Labels on the separate graphics sheet, lights and weeds retain their original surfaces. Paint choices leave the worn bollards, contact stains and pad markings in place. Those use the existing fitting materials and vertex colours.

## Placement limits

The search tries surviving landmarks, then centrally located plots, then the rest of the **same district**. It checks free navigation cells, terrain, solid scenery, spawn and interaction clearances, and previously selected sites. The port may use the reserved area beneath its gantry. A 3.8 m aisle remains open in front. Equipment bounds include all authored levels. In raids, additional actors, loot, interaction areas and the straight legs of initial patrol loops can force alternate locations. If the pump house cannot fit at a grid centre, the search also tests 55 cm shifts within the same cells. When no plot passes, the site is omitted.

These are visual studies. The models have no collision, game interactions, cover, rewards or pathfinding. Pilots and moving actors can travel through them. The checks cover initial placement and a straight approach, not later combat or a route across the entire map. Small decorative debris without physics can still overlap. Nothing is removed from the generator.

## Live camera protection

Only the populated launch attaches `PilotClearance`. It checks distance to equipment and the active view to the pilot against the visible model's near-level triangles. A machine fades on approach and disappears at a direct camera cut inside it. Open structures and floor fittings use local surface probes so a clear pump room doorway stays visible. Solid equipment uses conservative boxes for proximity, which can begin a fade before exact contact. The check changes only that visual placement across all levels. Shared materials, scenery, camera movement and physics are untouched. The standalone review keeps every model visible at its usual distance.

## Reproduce the checks

Use an imported Godot 4.8 checkout. The optional populated test creates disposable game state, so give every run its own external data directory. These Linux examples run serially. The output paths must be new.

```bash
pack=/absolute/path/to/models
work=$(mktemp -d)
check_districts() {
    local name="$1"
    shift
    XDG_DATA_HOME="$work/$name/data" XDG_CONFIG_HOME="$work/$name/config" \
    XDG_CACHE_HOME="$work/$name/cache" godot --headless --single-threaded-scene \
      --fixed-fps 60 --path . res://tests/visual/rustfield_district_test.tscn \
      -- --out="$work/$name.json" "$@"
}
XDG_DATA_HOME="$work/paint/data" XDG_CONFIG_HOME="$work/paint/config" \
XDG_CACHE_HOME="$work/paint/cache" godot --headless --path . \
  res://tests/visual/rustfield_palette_test.tscn
check_districts survey --models="$pack"
check_districts populated --raid=population --models="$pack"
check_districts before --raid=off
check_districts after --raid=on --rustfield-art="$pack"
check_districts missing --raid=missing --rustfield-art="$work/incomplete"
cmp "$work/before.json" "$work/after.json"
cmp "$work/before.json" "$work/missing.json"
```

The standalone palette check needs no model pack. It exercises the tracker format, override precedence, material sharing and source restoration. On the reference map the survey also checks paint coverage, texture reuse and restoration across all geometry levels.

The survey and populated checks default to 12 seeds. Add `--seeds=20417` for the reference map alone. The survey checks support rays, physical overlaps, view positions, focus and the first camera move. The populated pass builds real `DeployWorld` instances and reuses the pack across them. It sweeps a padded heavy chassis envelope, 2.33 × 2.51 × 3.08 m in local XYZ, across each aisle. The three single-raid checks exercise the actual launch argument at seed 20417 and compare navigation, actor loadouts and routes, loot, collider counts and random sequences. The enabled launch also checks malformed GLB headers, bad texture paths and local camera obstruction, including an unobstructed pump house entrance. Add `--profile` to a single-raid check to measure 120 headless simulation steps after 30 warmup steps. It does not measure graphics performance.

## Review scene

`res://tests/visual/rustfield_district_review.tscn` generates the original map and weather without starting a raid. When embedded, call `setup(models, seed)`, then `set_view(area_id, index)`, `set_proposed(bool)` or `set_night(bool)`. Each member of `areas` includes an ID, name, focus and three global camera views. Only interpolate between views 0 and 1. View 2 can cut to a separate building.

For an off-screen capture, launch the scene through the project's off-screen renderer with `-- --models=/absolute/path/to/models --dir=/absolute/fresh/output --seed=20417 --area=rust_town --view=0 --variant=both`. Use `all` for area or view and `--night` for the second time of day. The before/after toggle changes only `DistrictAssets`.
