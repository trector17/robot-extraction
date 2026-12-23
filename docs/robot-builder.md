# Robot builder: design and interfaces

This is the spec for everything in the garage: part slots, budgets, unique part instances, families, AI chips, the workshop (repair, fuse, refine, break down, fabricate, research), the companion bot and the garage UI. Other systems (loot, deployment, arena, enemy AI) should talk to the builder only through the interfaces listed at the end.

## 1. Slots

| Slot | Takes | Count | Notes |
|---|---|---|---|
| `chassis` | chassis | 1 | Health, weight capacity, cargo, size class. Each body has a `style` (silhouette) and stat `mods` (tradeoffs). Destroyed = robot dies. |
| `head` | head | 1 | Optional. Each head has a `style` and `mods` (armor, aim, scanner range...). Empty = stock optics with no bonus. Has its own hitbox: a destroyed head means +50% spread and half scanner range. |
| `legs` | legs | 1 | Speed. Types: wheels, treads, legs, hover, spider, quad, jets. Destroyed = 35% speed. |
| `weapon_l`, `weapon_r` | weapon | 2 | Any mix of ranged and melee. Optional, but at least one is required. |
| `core` | core | 1 | Power output and cooling. Destroyed = robot dies. Mounted on the back. |
| `chip` | chip | 1 | AI chip. Optional, no hitbox. Gives stat mods now; its `behaviour` will drive the arena AI later. |

## 2. Budgets

- **Weight** vs chassis capacity. Going over never blocks deploy: every 10% over costs 15% speed (down to 40%).
- **Power** draw vs core output. Over budget blocks deploy.
- **Heat** (all maths in `scripts/combat/heat_model.gd`, tuning in `data/mechanics/heat.json`): the heat bar runs 0-100. A weapon's heat per shot is its raw `heat` x its model's multiplier x a small per-tier growth, so higher-tier guns run hotter. The core's cooling (squeezed so no core makes heat vanish) plus chip, set and mod cooling drains it, but past a knee (36/s) extra cooling only counts a quarter, and while a weapon is cycling only half of it works. The chassis sets the heat capacity: a heavier frame (95-140) takes more heat to fill and to empty. Locomotion sets a boost/dash heat multiplier (`move_heat`). At 100 the robot shuts down for 3 s (combat rule).
- The mech bay plays out both arms held down from cold with the raid's own rules (pilot heat perks counted): "Overheats after X s of full fire on both arms (redline at Y s)", plus capacity, cooling idle and while firing, and time back from redline. Part tooltips show a weapon's heat per second held and how long it lasts alone on your build, a core's cooling while firing, a chassis's heat capacity and a locomotion's boost heat, and the IF FITTED section shows the change in both-arm overheat time.
- Targets (`tests/heat_test.tscn`, `tests/heat_report.tscn` prints the table): the starter overheats after ~13 s of both arms, balanced tier 3-5 builds after ~7-8 s, dedicated cooling builds after 24-38 s, and damage/energy builds after ~5 s. New weapons: author raw heat so heat x fire rate is 15-25/s (rapid, beam, flame, saw) or 9-14/s (single-shot, charged, combo); tier scaling is automatic. New cores: raw cooling 12 (poor) to 60 (dedicated cooler).

## 3. Unique part instances (Tyler, 2026-12-12)

Every owned part is unique:

```json
{"uid": "p_12", "id": "ion_laser", "condition": 0.86, "stars": 1, "refine": 0, "affixes": [{"id": "reinforced", "value": 0.18}]}
```

| Field | Effect |
|---|---|
| `condition` 0-1 | At 0% a part has 60% health and 85% damage. Equipped parts lose 6% per extracted run and 25% when the link is severed. Salvage comes home at 55-90%. |
| `stars` 0-3 | From fusion. +6% to main stats per star. |
| `refine` 0-2 | +10% to main stats per level and +1 effective tier. |
| `affixes` | Rolled by Loot (`Loot.apply_affixes`), applied by BuildStats if the loot script exists. |
| `mods` | Mounted attachments `{socket: {uid, id}}`, applied by BuildStats. See [inventory.md](inventory.md). |

Saves are version 2. Version 1 saves (part counts) migrate automatically.

## 4. Families and set bonuses

Wear 2, 3 or 4 parts of one family (any slot; head and chip count) for its tiered bonus (C79). Tiers stack, so the 4-piece set also has the 2- and 3-piece bonuses. Two families have a mechanic at 4 pieces: every fitted weapon without its own on-hit special gets the set's (data/mechanics/weapons.json specials). Every Refined-and-up head and chip belongs to a family. Data: `families.<id>.tiers` in data/builder/00_core.json and 30_expansion.json.

| Family | 2 pieces | 3 pieces | 4 pieces |
|---|---|---|---|
| Hydraulic | +8% weight capacity | +7% weight capacity, +10% part health | +5% part health; weapon hits stagger |
| Ion | +10% cooling | +15% cooling, +4 power output | +15% cooling, +2 power output |
| Arc | +2 power output | +10% weapon damage, +1 power output | +6% weapon damage, -10% weapon spread |
| Thermal | +12% cooling | +18% cooling, +5% part health | +10% cooling; weapon hits set targets on fire |
| Junk-Rig | +2 cargo | +2 cargo, +10% weight capacity | +3 cargo, +25% scanner range |
| Precision Optics | +10% cooling | +12% weapon damage | -20% weapon spread, +30% scanner range |
| Slagborn | +10% cooling | +10% cooling, +12% part health | +6% armor, +5% part health |
| Signal Corps | +4% speed | +4% speed, +8% weapon damage | +4% speed, +40% scanner range |

The 3-piece totals match the old single 3-piece bonus, so existing 3-piece builds keep their numbers.

## 5. Catalog

89 player parts: 39 weapons, 15 AI chips, 13 locomotion, 12 cores, 10 chassis, across tiers Junk to Mystic. Weapons cover rifles, chainguns, shotguns, railguns, cannons, rocket and missile pods, flamers, plasma, tesla, lasers and beam cutters, plus blades, cleavers, saws, chainsaws, drills, hammers, maces, fists, piston rams, claws and shock prods. Each has its own placeholder model.

Combat reads `kind`, `dmg_type`, `damage`, `fire_rate`, `range`, `heat`, `spread`, `model` and the `special` fields below (data/mechanics/weapons.json `specials`, code in `scripts/combat/projectile.gd` `apply_special`, `weapon_system.gd`, `combat_status.gd`, `special_fx.gd`). All of them work for the pilot, raid enemies and Ring bouts you pilot; the Ring's simulated bouts (`arena_sim.gd`) model pierce, shred and emp.

| special | what it does | per-part knobs |
|---|---|---|
| `burn` | ignites the target (heat and a small damage over time) | |
| `stagger` | short stun (charge weapons stagger on a full swing anyway) | |
| `splash` | the shell's blast, sized by `splash_radius` | `splash_radius` |
| `pierce` | the shot carries on after a hit and strikes up to `pierce` more parts in its line (the same bot's other parts, then the next bot), each half as hard as the last. Walls and wrecks stop it. Hitscan rails and the Duskbore shell | `pierce` (extra parts) |
| `chain` | a beam hit forks to up to `chain` other live hostile bots within 6 m with a clear line, nearest first, each arc half the hit and 20% weaker per jump. One-on-one it only does the beam. Never forks to friendlies or wrecks | `chain` (jumps) |
| `shred` | each hit strips armour: +`shred_pct` % damage taken per stack, 5 stacks, 4 s after the last. Beams and saws add one stack per 0.4 s | `shred_pct` |
| `emp` | jams the target's weapons for 1 s (it can still move) and adds 10 heat, then it is immune for 2 s so a prod can't lock a bot out for good | |

The player sees it too: pierce leaves sparks and a crack at each part, chain draws extra arcs, shred throws shavings, an EMP'd bot crackles while jammed, and when the pilot's own bot is jammed the heat readout says `EMP: WEAPONS JAMMED`. Sounds are `fx_pierce`, `fx_chain`, `fx_shred`, `fx_emp` (`sound_synth_extra.gd`). Test: `tests/weapon_specials_test.tscn`.

## 5b. Body and head variety (Tyler, 2026-12-12)

Every body and head looks different and trades one strength for a weakness. New mod keys: `armor_pct` (incoming damage, capped at 30%), `spread_pct` (weapon spread; negative is tighter), `scanner_pct` (minimap scanner range). Data: `data/builder/40_heads.json`. Looks: `scripts/robot/robot_styles.gd`.

| Body style | Example | Strength | Drawback |
|---|---|---|---|
| frame | Light Frame, Stilt Rig | speed or sensors | thin armor |
| boxy | Brawler Hull | armor | slower |
| bulwark | Siege Body, Bastion Hull | big armor | much slower |
| wedge | Wasp Frame, Razorback Wedge | speed, aim or damage | thin armor |
| dome | Turtle Dome | heavy armor | worse aim, slower |
| barrel | Ore Drum, Kiln Hull | cooling, cargo | slower or thinner |
| crate | Tinker Crate Hull | cargo | runs hot |
| spine | Conductor Frame | damage | runs hot |
| monolith | The Hollow Monolith | armor, sensors | slow |

| Head | Strength | Drawback |
|---|---|---|
| Scrap Visor | tighter aim | shorter scanner |
| Bucket Helm | armor | much shorter scanner |
| Lookout Dome | +60% scanner | fragile, less armor |
| Marksman Eye | -30% spread | shorter scanner |
| Brawler Jaw | +8% damage | +20% spread |
| Periscope Mast | scanner, aim | less armor |
| Kiln Crest | cooling | shorter scanner |
| Arc Antenna Array | damage, scanner | runs hot |
| Compound Eye Cluster | aim, scanner | less armor |
| Bastion Cupola | armor, scanner | slower |
| Oracle Halo | huge scanner, aim, damage | runs hot |

The garage tooltip lists each part's strengths (green) and drawbacks (red) and how armor, spread and scanner range change for the build. The stat tiles show build Armor, Spread and Scanner.

## 6. Workshop (Scrap costs for now; add Credits when the economy lands)

| Action | Rule |
|---|---|
| Repair | `ceil((1 - condition) * (10 + 15 * effective tier))` Scrap to 100%, plus Credits above Scrap tier (C76: `data/workshop.json` `repair_full` by effective tier, times the missing condition). "Repair all equipped" button. |
| Break down | `(4 + 6 * tier) * (0.4 + 0.6 * condition) * (1 + stars)` Scrap. Not for equipped or junk parts. |
| Fuse | 3 copies of the same part at the same star level make one with +1 star (max 3), fully repaired. Keeps the best affixes. Costs `20 * (tier + 1) * (stars + 1)` Scrap plus `fuse[tier] * (stars + 1)` Credits (`data/workshop.json`). |
| Refine | +1 refine level (max 2, never above Mystic). Needs 50% condition. Costs `50 * (tier + refine + 1)` Scrap plus `refine_to[new tier]` Credits (`data/workshop.json`). |
| Fabricate | Parts with `fab_cost`. Tier 1 needs no research; tier 2-3 recipes need a research project (`fab_research`). |
| Research | 13 projects, 50-380 Scrap, in chains (e.g. Scrap Ballistics → Breaching Charges → Rocketry; Rail Theory needs Lens Grinding and Charged Particles). |

## 7. Companion bot and logic chips

- A small helper robot follows the player into the yard (junkyard runs too; `config.on_junk_runs` in `data/builder/20_companion.json`).
- The player's companion can't die and is never attacked (Tyler 12/18 #6): `Robot.make_untouchable()` (group `player_companion`) makes every kind of damage, burn, knockback and stagger a no-op and takes its hitboxes off the hitbox layer so shots pass through; enemy `target` / `player_target` / `last_attacker` redirect it to the pilot (`Robot.aggro_redirect`), and rivals, sentries, mines, melee magnet, rams, cones and the boss slam skip it. Only the player's companion is untouchable: any other `CompanionRobot` is an ordinary robot. The "My health is below" / "I was hit in the last" conditions stay in the vocabulary for other hosts but never fire for it.
- 4 frames (Tinker Drone, Bulwark Pup, Skitter Scout, Spark Hound) and 4 weapons. Locked ones are bought with Scrap.
- Rules are IF/THEN, checked top to bottom, first match wins. 2 chip slots to start, up to 8 (60 to 560 Scrap each).
- 14 conditions (enemy within X m, player health below X%, my heat above X%, player carrying loot, ...) and 11 actions (follow, attack nearest, attack the player's attacker, guard, retreat, repair player, hold, scout ahead, ping enemies, cool down, collect scrap). Presets: Medic, Bodyguard, Hunter, Scout, Scavenger.
- `RuleEngine` is generic so the enemy AI and the async arena can reuse it (see section 9).

## 8. Garage UI

Build mode: slot rows (left) with condition, stars, refine and family; budget bars, stat tiles and set bonus progress; a 3D turntable (drag to rotate, scroll to zoom, the selected slot glows); a stash grid (right) with filters, sort, search and tooltips that compare against what's equipped. Workshop mode has tabs for Repair, Fuse, Refine, Break down, Fabricate, Research and Companion.

## 9. Interfaces for other threads

| Need | Call |
|---|---|
| Add a part to the stash | `GameState.add_part(instance_or_id, condition := 1.0) -> uid` |
| Remove / look up | `GameState.remove_part(uid)`, `get_instance(uid)`, `instances_of(id)`, `owned(id)` |
| Equip | `GameState.equip(slot, uid) -> error`, `equip_id(slot, id)`, `equipped`, `loadout` (ids mirror) |
| Build stats | `GameState.compute_stats(loadout, instances)` → `BuildStats.compute`; `part_data` holds the effective numbers robots use |
| Spawn a robot with instances | `robot.setup(loadout, team, junk, instances)` (player defaults to its equipped instances) |
| Rule engine | `RuleEngine.shared().evaluate(rules, sensors)` → `{index, action, param, rule}` |
| New data | Add a file in `data/builder/` (loaded in sorted order; `part_patches` add fields to existing parts) |

Parts flagged `companion_only` are internal to the companion and should be skipped by loot tables.

## 10. Not built yet

- Credits as a repair/research currency (waiting for the economy).
- Red Yard death rules for instances (unprotected equipped parts going into the wreck): Deployment thread.
- Chip `behaviour` driving the arena AI: Overworld/arena thread, using RuleEngine.
