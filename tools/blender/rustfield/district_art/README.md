# Rustfield machines

Use the `tools/blender/districts/README.md` instructions in the rendering branch with this directory's `catalog.py`. After integration both are under `tools/blender`. The recipes use the rendering branch's common Blender primitives and its Barlow Condensed font. No model binaries are needed for an ordinary launch.

| District | Source and GLB stem | Key silhouette | Maximum size in metres, W × D × H |
| --- | --- | --- | --- |
| Rust Town | `town_substation` | Blue transformer, three porcelain terminals and a disconnect panel | 4.4 × 2.6 × 3.45 |
| Scrap Hills | `scrap_winch` | Recovery spool, roller fairlead and suspended hook | 4.2 × 2.85 × 3.05 |
| Pike Street | `pike_filter` | Twin water filters with flanged headers and gauge faces | 4.5 × 2.6 × 3.5 |
| Vault Works | `vault_lock` | Sealed wheel and ten locking dogs | 4.9 × 2.35 × 4.4 |
| Redline Row | `redline_checkpoint` | Gate office and inspection lights | 4.45 × 2.7 × 3.5 |
| Crusher Heap | `crusher_rolls` | Paired toothed rollers and open feed hopper | 4.25 × 2.85 × 3.45 |

All six are static, with a floor pivot, a negative Y face in Blender and the operator's side on Godot +Z. The welded runners and anti-slip strips belong to the mesh. The studio floor and lights do not. Turn off the near collection before inspecting a distance tier.

Container Port reuses the existing lift, pallet and freight studies. Old Foundry uses the original annex and pump parts. The same supporting catalogue supplies the wrecks, heaps and vegetation. Use the static lift and pallet here. Their animation studies have different pivots and are excluded from the placement inventory.

Running only the six builds produces 18 GLBs. The loaded district set has 42 including all support pieces and tiers. See the [map overview](../DISTRICTS.md) for the activation and placement checks.
