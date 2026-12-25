# The Vault Works vault

The round vault door in Rustfield's Vault Works opens onto a strongroom with one chest. Vault Works lies in the Red Yard, so the chest is an Elite one.

## In the game

- **With the right key:** a key of exactly the vault's tier opens it in 1.6 seconds, almost silently, and is used up. A key of another tier never fits.
- **Without a key:** the robot clamps a cracker onto the lock. It runs for 35 seconds, only while the robot stays within 12 m. It raises the alert the whole time and calls the bots in earshot every 7 seconds. The HUD chip in the top right shows the progress, or tells you to go back.
- **Then:** the door swings out to the right (97 degrees, a hazard post stands beyond that), the light comes on, and the chest can be searched from the doorway. The robot does not walk in: the doorway is 3 m across and starts half a metre up.

## Numbers

All in `data/loot/vault_works.json`: section `vault_works` (tier per zone, seconds, range, alert, noise) and loot table `room_chest_vault`. The chest rolls through the locked-room rules (`LockedRoom.roll_room`), so it holds at most one part or mod at the room tier.

## Code and models

| Piece | File |
| --- | --- |
| The vault | `scripts/deploy/vault_room.gd` (`VaultRoom`, a `LockedRoom` with its own door) |
| Where it is built | `scripts/deploy/rustfield_districts.gd`, in raids only. Every other scene keeps the plain `vault_lock` model |
| The hole in the concrete behind it | `_bunker(g, hollow)` in `scripts/deploy/rustfield_fittings.gd` |
| Progress chip | `scripts/ui/extract_feedback.gd` |
| Front of the door and its frame | `art/rustfield/vault_door*.glb`, `vault_frame*.glb`: cut from `vault_lock*.glb`, and painted with its materials |
| Back of the door, strongroom | `art/props/vault_bolts*`, `vault_room*` |
| Source of all four | `tools/blender/build_vault.py` (`split`, `bolts OUT`, `room OUT`) |
| Test and pictures | `tests/vault_room_test.tscn`, `tests/visual/vault_shots.tscn` |

If one of the models is missing, the raid keeps the old vault that does not open. If you replace `vault_lock.glb`, run `build_vault.py split` again.
