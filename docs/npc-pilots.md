# Hub characters

Every NPC in the hub wears the new pilot body. `PilotModel.build(root, look)` is still the only call you need: it returns the same joints as before (`torso`, `head`, `arm_*`, `elbow_*`, `leg_*`, `knee_*`), and `scripts/hub/npc/npc_pilot.gd` copies them onto the skeleton each frame.

Shopkeepers and two clerks are the exception: a `figure` in the look puts a modelled person on the same skeleton. See [hub-vendors.md](hub-vendors.md).

- **Rotations:** figures face -Z and limbs hang down, so a positive `rotation.x` swings an arm or leg forward. Elbows rest at `PilotModel.ELBOW_REST`.
- **Held props:** parent them to `elbow_l` or `elbow_r`, `PilotModel.HAND_REACH` below it. `NpcPilot.set_grip(parts, "r", 1.0)` turns that palm up.
- **Seats:** `PilotModel.sit(parts, seat_height)`.
- **Looks:** `PilotModel.random_look(seed)`: jacket or hoodie, three widths, hair, headset, height, work colours. Coat colours are toned down in `NpcPilot.tame()`. A look with `"stock": true` builds the old primitive figure, which is also the fallback when the art is missing. The player's own pilot comes from `pilot_pieces.gd`, not from here.
- **Cost:** one skinned mesh per distance level (0-7, 7-18, 18-90 m), one shared material, colours as instance shader values, no shadow on the far level. The close-up mesh is only loaded within about 10 m.

The bodies in `art/hub/npc/` are baked from the pilot pieces. After changing `art/hub/pilot_pieces_v2/`, bake them again and run the test:

```
godot --headless --path . -s res://tools/bake_npc_pilots.gd
godot --headless --path . res://tests/npc_pilot_test.tscn
```

Pictures: `tests/visual/npc_pilot_shots.tscn` (poses) and `tests/visual/npc_hub_shots.tscn` (each kind of NPC in the real hub; add `--old` to compare with the previous figures).
