# Pilot Bay model review

This test scene runs the public Pilot Bay builder, assembly frame and robot, occupied link pods, walkers, pilot, night environment and post-processing in Godot 4.8. It skips the rest of the city, UI and gameplay. The station sits just south of the assembly hazard stripe and east of the painted walkway. It has no collision, interaction or progression hooks.

Keep the two review exports `shift_tech.glb` and `relay_bench.glb` together outside the repository. Use a fresh data directory so the game's startup autoloads create their starter profiles there. The review does not start a run or write a save. Run from the project root.

```sh
export XDG_DATA_HOME="$(mktemp -d)"
models=/absolute/path/to/exports
out=/absolute/path/to/captures
godot --headless --path . --import
godot --headless --path . res://tests/hub_field_review_test.tscn -- --models="$models" --gfx=high
xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --audio-driver Dummy \
  --resolution 1280x720 --windowed res://tests/visual/hub_field_review.tscn -- \
  --models="$models" --dir="$out" --view=all --variant=both --gfx=high
```

The headless test can run without `--models` for bay and framing checks alone. With the exports it checks imported materials, both clips and repeatable hand motion. Rendering requires a GPU or software Vulkan driver.

- `--view=player|hero|detail|radio|all` selects the normal follow view, a three-quarter view, the bench, a technician close-up or all four.
- `--variant=before|after|both` toggles the station. Pairs share one frozen scene and one camera. The proposal includes a warm overhead work light, a cool rack light and a local inspection lamp. Use `--lighting=bay` for the original bay lighting on both sides.
- `--clip=Radio_Check` and `--clip=Shift_Idle` sample the imported animations directly. The default still samples the radio check at 2.25 seconds. For motion, replace the view and variant flags with `--view=radio --variant=after --time=0 --frames=72 --fps=12`. This produces numbered PNGs from `radio_after_0000.png`, independent of rendering speed.
- The scene also works as a child of a review viewer. Call `stage(models)` once after adding it, check for `OK`, then use `set_view(view)`, `set_proposed(enabled)` and `pose(clip, seconds)`. The host tree continues running.
