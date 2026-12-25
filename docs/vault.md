# The Vault Works vault

The round vault door in Rustfield's Vault Works opens onto a strongroom that a robot drives into. Vault Works lies in the Red Yard, so its loot is Elite.

## In the game

- **Every raid has its own four-digit code.** It is written on a code slip, a loot item that turns up while you search containers anywhere on the map. The chance grows in the Red Yard and is best within 60 m of the vault. The 14th container you search always holds one, if you have not found it earlier. The log tells you the digits, and so do the slip's name and description.
- **Punch it in.** Press [E] at the keypad left of the door. The view moves in on it. Type with the number keys or the number pad, click the buttons, or use the D-pad and A. [E] or Esc steps away, and so does taking damage.
- **Three wrong codes** lock the keypad for 20 seconds, raise the alert and call nearby bots.
- **The right code** swings the door open, slides out a ramp and turns the lights on. Inside: one strongroom chest at the back, a safe on the left and a weapon locker on the right.
- The code is the only way in. Keys do nothing here. A slip is worthless after the raid.

## Numbers

All in `data/loot/vault_works.json`: section `vault_works` (chances, tries, lockout, noise, tier by zone) and loot table `room_chest_vault`. Everything inside rolls through the locked-room rules (`LockedRoom.roll_room`), so the chest holds at most one part or mod at the room tier and the other two pay less.

## Code and models

| Piece | File |
| --- | --- |
| The vault: code, slip, door, room, walls | `scripts/deploy/vault_room.gd` (`VaultRoom`, a `LockedRoom` with its own door) |
| The keypad | `scripts/deploy/vault_keypad.gd` (`VaultKeypad`) |
| The slip in a searched container | `LootContainer.roll_contents()` calls `VaultRoom.slip_for()`; its picture is `_code_slip` in `scripts/inventory/item_models.gd` |
| The plot it stands on | `Sites.VAULT` in `scripts/deploy/rustfield_sites.gd`, 9.9 x 12 m |
| Where it is built | `scripts/deploy/rustfield_districts.gd` |
| Front of the door and its frame | `art/rustfield/vault_door*.glb`, `vault_frame*.glb`: cut from `vault_lock*.glb`, painted with its materials, drawn 1.25 times as big |
| Back of the door, lining of the doorway, deposit boxes, shelves | `art/props/vault_bolts*`, `vault_ring*`, `vault_bank*`, `vault_rack_a*`, `vault_rack_b*` |
| Source of all of them | `tools/blender/build_vault.py` |
| Test and pictures | `tests/vault_room_test.tscn`, `tests/visual/vault_shots.tscn` |

If one of the models is missing, the raid keeps the old vault that does not open. If you replace `vault_lock.glb`, run `build_vault.py split` again. The door may not swing wider than about 97 degrees: a hazard post stands beyond that. The doorway is 3.56 m wide and 3.85 m high for robots; the widest build is 3.3 m and the tallest 3.65 m.
