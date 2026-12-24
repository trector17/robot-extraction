# Grid inventory and attachments

An extraction-style inventory: your robot on one side, a grid bag on the other. Everything you carry has a size in cells, and where it sits is up to you. Attachments (mods) can be mounted straight onto your build or carried loose in the bag.

| Mid-run (Tab) | Garage (INVENTORY) |
|---|---|
| ![Run](screenshots/inventory-run.jpg) | ![Garage](screenshots/inventory-garage.jpg) |

## 1. Where you see it

| Place | Open with | Left side | Grid |
|---|---|---|---|
| In a run | **Tab** or **I** (gamepad: D-pad down) | 3D model of your robot, every equipped part with its condition, destroyed state and mod sockets | Your **cargo bag** |
| Mech bay | **INVENTORY** button in the top bar | Same robot view, plus **Unequip** on optional slots (arms, chip) | Your **stash**: spare parts, loose mods, Vault valuables. Parts fitted to a robot aren't in it (see 4c) |
| Home hangar | Select **Open Stash** at **Robot Assembly** or an open **Robot Storage** bay | Swap and unequip parts on the active robot | The same stash as the Mech Bay |

In **Robot Storage**, use **Make Active** before modifying a saved build, then **Store Current** to save your changes to the bay. Closing the stash returns to the bay you were viewing.

While the bag is open mid-run your robot stops and can't fire. You're exposed while you sort, so find cover first. Esc or Tab closes it.

## 2. Controls

| Action | Input |
|---|---|
| Select an item | Left-click it (a plain click never moves it) |
| Move an item | Press and drag an item to move it (it lifts after ~6 px of movement); let go over a cell to drop it (green outline = fits, red = blocked). Let go outside the grid or on a blocked spot and it stays where it was |
| Rotate while dragging | **R** |
| Cancel a drag | Right-click or **Esc** (the item stays where it was) |
| Quick action | Right-click an item: a mod mounts on the first free matching socket; a stash part is equipped |
| Mount a mod | Drag it onto a socket, or select it and click the socket (sockets it fits light up green while dragging) |
| Take a mod off | Click a filled socket. It goes to the bag (run) or stash (garage) |
| Drop (run) | Select, then **Drop**. Parts land on the ground as pickups; valuables and mods are left behind |
| Equip (garage) | Select a stash part, then **Equip** (arms fill the empty arm first) |
| Scrap a mod (garage) | Select a loose mod, then **Scrap it** |

## 3. The cargo grid

- Size comes from the build's **cargo** stat: 6 columns wide, `ceil(cargo × 2 / 6)` rows. A Junk Frame (cargo 6) has a 6×2 bag, a Light Frame (8) is 6×3, and a cargo-16 chassis is 6×6. The **Cargo Rack** mod adds 2 cargo, so a bigger bag.
- Footprints (in `data/inventory.json`):

| Thing | Cells |
|---|---|
| Chassis, locomotion | 2×2 |
| Core | 2×1 |
| Weapon | 1×2 (2×2 if weight is 15 or more) |
| AI chip | 1×1 |
| Valuable | 1×1, stacks of 5 (components don't stack) |
| Attachment | 1×1 (Cargo Rack 2×1) |

- Parts that don't fit are left on the ground as pickups, like before. Valuables and mods that don't fit stay in the container they came from.
- "Cargo full" now means not even a 1×2 part fits. The HUD shows `Cargo 13/18 cells`.
- Locked crates are still carried in the robot's arm, not in the bag.

## 4. Attachments

Every part type has named sockets. An attachment fits one socket type and changes that part's own stats.

| Part | Sockets |
|---|---|
| Ranged weapon | Muzzle, Optic, Feed |
| Melee weapon | Edge, Grip |
| Chassis | Plating |
| Locomotion | Drive |
| Core | Regulator |
| AI chip | none |

| Attachment | Tier | Socket | Effect |
|---|---|---|---|
| Flash Baffle | Scrap | Muzzle | -20% spread, -5% heat |
| Choke Collar | Standard | Muzzle | +8% damage, +15% spread |
| Long Bore Sleeve | Refined | Muzzle | +30% range, -5% fire rate |
| Ranging Lens | Scrap | Optic | +15% range |
| Steady Gyro | Standard | Optic | -30% spread |
| Hunter Optic | Legendary | Optic | +10% damage, +20% range |
| Drum Feeder | Standard | Feed | +15% fire rate, +12% heat |
| Coolant Jacket | Standard | Feed | -25% heat |
| Serrated Teeth | Scrap | Edge | +12% damage |
| Arc-Honed Edge | Refined | Edge | +20% damage, +10% heat |
| Servo Wrist | Standard | Grip | +15% fire rate |
| Shock Dampers | Scrap | Grip | +20% arm health |
| Spall Liner | Scrap | Plating | +12% health, +2 weight |
| Cargo Rack | Standard | Plating | +2 cargo, +3 weight |
| Servo Booster | Standard | Drive | +8% speed, +1 power draw |
| Reinforced Struts | Scrap | Drive | +20% health, -3% speed |
| Fin Array | Scrap | Regulator | +15% cooling |
| Overvolt Coil | Refined | Regulator | +4 power output, -10% cooling |

**Where they come from.** Searched containers sometimes hold one (toolboxes 35%, server racks 25%, lockers and safes 20%, others 10-15%), and rogue bot loot bags 8% of the time. Red Yard rolls better tiers. New pilots, and existing saves the first time they load this version, get a Flash Baffle and a Spall Liner.

**Keeping them.** Anything picked up during a run is "found" (orange dot) until you extract:

- Extract: bag mods join the stash; found mods on equipped or carried parts are secured.
- Link severed: the bag is lost as before, **and** found mods mounted on equipped parts are lost. A mod you take off into the bag mid-run counts as found too. This stops "mount it to keep it" from beating the death rules.
- Red Yard death: an equipped part that's lost takes its mods with it.
- Selling, fusing or breaking down a part at base returns its mods to the stash.
- Saves never store unsecured mods, so quitting mid-run doesn't keep them.

Mounting a mod on an equipped part mid-run updates the robot's live stats right away (health keeps its ratio). Taking off a Cargo Rack is refused if the smaller bag couldn't hold what you carry.

Junkyard bots have no part records, so their parts show no sockets.

## 4b. Chassis holds (nested storage)

Not all cargo space is equal. The chassis you **wear** sets your cargo bag (its cargo stat: a Junk Frame gives 6 x 2, a Hollow Monolith 6 x 6). A chassis you **carry** (looted, sitting in the bag or the stash) is a container of its own, like a backpack in an extraction shooter.

| Chassis (cargo) | Worn: cargo bag | Carried: hold |
|---|---|---|
| Junk Frame (6) | 6 x 2 | 4 x 2 |
| Wasp Frame (7) / Light Frame (8) | 6 x 3 | 4 x 2 |
| Brawler Hull (10) | 6 x 4 | 4 x 3 |
| Siege Body / Tinker Crate Hull (12) | 6 x 4 | 4 x 3 |
| Bastion Hull / Ore Drum (14) | 6 x 5 | 4 x 4 |
| Hollow Monolith (16) | 6 x 6 | 4 x 4 |

- **Double-click** a chassis tile to open its hold in a window over the robot panel. Drag things in and out, right-click an item in the hold to move it straight back to the bag / stash. Esc closes the hold window first, then the screen.
- **Drop an item onto a chassis tile** to store it inside (first free spot).
- **Opening:** a single tap of **E** on a container or wreck opens its loot window (no hold, no search bar). Opening an unsearched container makes its search noise. Locked crates are still lifted with a hold of E.
- **Searching:** everything inside starts as a grey "?" box in its real footprint (no name, rarity or value). The window searches the items one at a time, top-left first, while it's open; the tile being searched says "Searching..." with a progress bar, and Refined and better items flash when revealed. Time per item comes from `data/loot.json` `reveal`: `base` 0.4 s + `per_tier` 0.25 s per tier (Junk 0.4 s .. Mystic 1.65 s), sped up by the Quick Hands perk. Wreck parts go through the same search.
- **Taking:** a revealed item can be taken right away (double-click, drag or right-click) while the rest keep searching; taking things never pauses or resets the search. Hidden items can't be taken ("Still searching that one."), and **F** / Take all takes only revealed items that fit.
- **Close and come back:** closing the window pauses the search; reopening resumes where it stopped and revealed items stay revealed (the state lives on the container / wreck).
- **Compare with what you're wearing (raids):** click a part in your bag (Tab inventory or loot window) or a revealed part in a container, and the **VS FITTED** panel beside the details shows its effective stats (condition, stars, refine, affixes and mounted mods counted) against the part in the matching slot. Weapons compare against both arms (L ARM / R ARM columns). Green / red deltas (lower is better for heat, spread, weight and power draw), the fitted part's live HP this raid (or DESTROYED), the part's tradeoff mods, and **IF WORN IN** the slot Wear would use: DPS, total HP, speed, weight vs capacity, power draw vs output and cargo for the whole build. Wear (swap) still fits it (scripts/inventory/raid_compare.gd).
- **Dropping while looting:** your own bag items can be dropped from the loot window too: click one to select it, then **DROP** or **G**, or drag it out of the window. Parts land on the ground beside you; valuables and mods are left behind (same as Drop in the Tab bag). Drag a bag item onto the container's grid instead to stash it inside (not into a wreck). Neither touches the container's hidden items or its search.
- **No spilling:** containers, supply drops and dig caches never drop loot on the ground. Whatever doesn't fit in the bag stays inside ("No room in the bag") to take later. Locked crates still appear beside the container because you carry them by hand, and a part you **Drop** from your own bag still lands on the ground.
- **Loot window too:** double-click a chassis in your bag while looting and its hold opens as a third column. Drag loot from the container straight into it (skipping the bag), drop loot on a chassis tile to store it, or right-click in the hold to move something to the bag. Wreck parts dragged into a hold land there at once. Drag something from the open hold onto the container's or wreck's grid to put it straight there (no stop in the bag); right-click still sends it to the bag.
- Chassis tiles show a `HOLD used/total` tag; the details panel lists both the worn bag size and the carried hold size.
- **Quick-take stacks first:** double-click, right-click, Take all and Best value (and anything handed over without the window, such as dig sites) put a valuable on a part-filled stack you already carry before using a free cell: the bag's stack, then stacks inside carried chassis. It works with a full bag. Dragging to a bag cell keeps the item in the bag.
- Rules: no chassis inside a chassis (one level deep). Mods inside a hold must come out before they can be mounted.
- **Keys and tools** can be stowed. A key in a hold still opens rooms and a treasure map in one still marks its dig site, whether the chassis is in your bag or in the stash at home (`Keyring`). Keys are spent from the bag, then carried holds, then the Vault, then stashed chassis. Tools only ride in a hold during a run; at home they go on the tool rack.
- Contents travel with the chassis: drop it and the ground pickup keeps them, sever and it's all lost.
- **Extract unpacks every hold:** whatever is inside a chassis you carried, at any depth, becomes ordinary haul before it is banked (`HoldStock.unpack_haul`, called by `FieldSwap.settle`), so the debrief, LAST RUN and the stash each count it once and the chassis comes home empty. The stash grows to fit, so nothing is left over. A chassis shipped by the Courier Uplink is unpacked too. A chassis you filled at home stays filled.
- Garage: equipping a chassis, or selling / scrapping it (anything that calls `GameState.remove_part`), empties its hold into the stash first.
- Tuning: `data/inventory.json` `hold` (`columns`, `cells_per_cargo`, `min_cells`); a chassis can set `"hold_grid": [w, h]`.
- Code: `scripts/inventory/holds.gd` (`Holds`) and `hold_stock.gd` (`HoldStock`: lookups across holds, stack top-up, unpacking). Contents live on the instance as `inst["hold"] = {items, atts, parts, layout}`; hold grid keys start with `h:`. `CargoOps.take_out` / `put_in` move payloads in and out of the run bag. Tests: `tests/holds_test.tscn`, `tests/hold_stock_test.tscn`. Shots: `tests/visual/holds_shots.tscn`.

| Hold open (run): the **HOLD 0/12** badge on the Brawler Hull | Hold open (stash): the Buzz Saw stored inside the Light Frame |
|---|---|
| ![Run](screenshots/inventory-run.jpg) | ![Stash](screenshots/hold-stash.jpg) |

## 4c. What the stash lists

Parts fitted to the current robot, or to a robot in a **built** Robot Storage bay, are left out of the Build tab's STASH list, its count and the inventory grid. Take the part off (or swap it) and it comes back to the list.

A saved loadout whose number has no built bay is only a **template** (`GameState.is_template`): it remembers parts but owns none, so they stay listed and can be fitted or sold.

The Workshop lists the current robot's parts too, so they can be repaired, fused, refined and rerolled while fitted.

## 5. Code and interfaces

| File | What |
|---|---|
| `scripts/inventory/grid_bag.gd` (`GridBag`) | Pure grid model: place, move, rotate, find a spot, auto-layout with saved positions |
| `scripts/inventory/inv_items.gd` (`InvItems`) | Footprints, stacks, cargo grid size, entries for the cargo bag and the stash |
| `scripts/inventory/attachments.gd` (`Attachments`) | Catalog, sockets, fit checks, mount/unmount on instance dicts, stat application, drop rolls |
| `scripts/inventory/cargo_ops.gd` (`CargoOps`) | Mid-run actions: move, drop, mount from bag, unmount to bag, `on_run_end` |
| `scripts/inventory/inventory_screen.gd` (`InventoryScreen`) | The screen, `setup_run(player)` or `setup_garage()` |
| `scripts/inventory/grid_view.gd` | Draws the grid and maps clicks to cells |
| `data/inventory.json`, `data/attachments.json` | All tuning |

Data shapes:

```json
// part instance (Builder) gains "mods"
{"uid": "p_12", "id": "scrap_rifle", "condition": 0.86, "stars": 0, "refine": 0, "affixes": [],
 "mods": {"muzzle": {"uid": "a_3", "id": "flash_baffle"}}}
// loose attachment (GameState.attachments, PlayerRobot.cargo_attachments)
{"uid": "a_4", "id": "steady_gyro"}            // + "found": true while unsecured in a run
// loot drop kind
{"kind": "attachment", "instance": {"uid": "...", "id": "hunter_optic"}}
```

| Need | Call |
|---|---|
| Stash attachments | `GameState.add_attachment(id_or_inst)`, `remove_attachment(uid)`, `get_attachment(uid)`, `attachments` |
| Mount / remove at base | `GameState.attach_mod(part_uid, socket, att_uid)`, `detach_mod(part_uid, socket)` |
| Scrap one | `GameState.break_down_attachment(uid)` |
| Remove a part and lose its mods | `GameState.remove_part(uid, false)` (default `true` returns them) |
| Robot cargo | `player.cargo_bag()`, `can_stow_part(id)`, `stowable_items(id, n)`, `add_cargo_attachment(inst)`, `cargo_full()` |
| Run end | `CargoOps.on_run_end(player, extracted)` before `GameState.finish_run` (DeployWorld and the classic yard call it) |
| Stats | `BuildStats.effective_part` applies `inst["mods"]` through `Attachments.apply` |

Saves: `attachments`, `next_att_uid` and `stash_layout` were added to `user://scrapline_save.json`. Older saves load and get the starter mods.

Tests: `tests/inventory_test.tscn` (121 checks). Screenshots: `tests/inventory_screenshot.tscn -- --mode=run|garage` (needs a real renderer, see the file header).

## 6. Not built yet

- Swapping whole parts mid-run (only mods can change in the field).
- Packing a loadout bag in the garage to bring spare mods or parts into a run.
- Buying or fabricating attachments (vendors, workshop). They only come from loot and the starter pair for now.

