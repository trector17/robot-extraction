# Lag probes (diagnosis, 2026-12-22)

Throwaway diagnostic scenes behind `/reports/lag-diagnosis-2026-12-22.md`. Not part of `run_all.sh`. Run one at a time.

- `lagprobe.tscn`: census (nodes, meshes, lights, materials), per-second CPU timeline, optional script ablation. Headless: `godot --headless --path . res://tests/lag_probes/lagprobe.tscn -- --scene=rustfield|hub|<map_id> --secs=20 --ablate=0`.
- `cycle.tscn`: hub -> raid -> hub memory/leak check (`--rounds=3`). Headless.
- `hudprobe.tscn`: raid HUD and minimap per-call cost, which UI nodes redraw every frame, per-widget `_process` cost. Headless. See `docs/raid-ui-performance.md`.
- `who.tscn`: mesh and triangle counts per top-level raid child. Headless.
- `hubab.tscn`: hub subtree process-mode ablation. Headless.
- `rprobe.tscn`, `etime.tscn`, `ltime.tscn`: draw calls and relative frame time. Need `VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run` in the cloud. Software renderer: only counts and rankings mean anything.

Locked maps fall back to Rustfield unless unlocked (the probes add every map to the mission access codes).
