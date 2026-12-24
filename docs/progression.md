# Pilot progression

Pilot XP and levels, the Neural Link perk tree, the Job Board, and the
UI that shows them. Everything lives in `scripts/progression/` and
`data/progression.json`; other systems reach it through a few one-line hooks
marked `# progression:`.

![Pilot screen](screenshots/pilot.png)

## Files

| File | What it does |
|---|---|
| `data/progression.json` | All tuning: XP curve, XP per event, respec cost, branches, 21 perks (18 regular and 3 keystones; jobs: `data/jobs.json`) |
| `scripts/progression/progression.gd` | `Progression` (static): XP, level, perk ranks, last debrief, save/load |
| `scripts/progression/perks.gd` | `Perks` (static): the one query game systems use for perk numbers |
| `scripts/progression/run_tracker.gd` | `RunTracker` (Node in DeployWorld): counts kills, searches, strips, time, Red Yard; banks XP at run end |
| `scripts/progression/pilot_screen.gd` | `PilotScreen`: header (level, XP bar, points), perk tree, selected perk, tracked jobs, service record |
| `scripts/progression/perk_tree_view.gd` | `PerkTreeView`: 3 branch columns, perk nodes, prerequisite lines |
| `scripts/progression/run_debrief.gd` | `RunDebrief`: end-of-run XP breakdown in the mech bay |
| `scripts/progression/level_toast.gd` | `LevelToast`: level-up toast (CanvasLayer on the root) |
| `scripts/progression/pilot_style.gd` | Colours, theme and widgets matching the mech bay's dark/orange style |
| `scripts/hub/modules/pilot_terminal.gd` | Hub module: the Neural Link terminal in the Base (auto-loaded like other modules) |

`Progression`, `Perks` and `RunTracker` are `class_name` scripts with static
state, so there is no new autoload and `project.godot` is unchanged.

## XP

XP to go from level L to L+1 is `round_to(base + per_level * (L-1)^exponent)`:
300 XP for level 2, about 11,600 for level 30, about 143k in total.

| Event | XP |
|---|---|
| Kill: rogue bot / Red Yard elite / rival pilot / boss | 25 / 60 / 250 / 400 |
| Container searched (first search only) | 12 default, locker 20, server rack 25, safe 35 |
| Part in cargo at run end | 20 + 10 per tier (tier includes refine level) |
| Locked crate extracted | 120 per crate tier |
| Time linked | 1 per 5 s, capped at 360 |
| Extraction | +150 |
| Run entered the Red Yard | whole run x1.5 |
| Link severed | 35% of the run is banked |
| Job Board job torn off | its XP, in full (paid at the board, not in the run) |

A kill counts when the pilot's hit leaves the target dead (once per robot).
Tier comes from the robot: `boss` meta, `RivalRobot`, or `zone` meta `red`.
Melee kills are detected from the weapon that fired last.

`RunTracker.compute_breakdown(counts, extracted)` is the pure XP math; the
debrief stores each line, the subtotal, multipliers, XP
before/after and levels before/after in `Progression.last_debrief`. The mech
bay shows it once (`seen` flag).

## Perks

1 point per level after the first (29 at level 30, 37 ranks in the tree, so
you cannot max everything). Each perk has `ranks`, a grid `pos`, `effects`
(per rank) and optional `requires` (all, at a rank), `requires_any` (any one)
and `branch_points` (points already in the branch). Capstones need 6.

| Branch | Perk | Ranks | Per rank | Read in |
|---|---|---|---|---|
| Frame & Survival | Reinforced Frame | 3 | -5% part damage taken | `Robot.take_hit` |
| | Field Patch | 2 | +6% part health | `DeployWorld._spawn_player` |
| | Quick Thrusters | 2 | -15% dash cooldown | `PlayerRobot.try_dash` |
| | Wear Guard | 2 | -25% run wear | `GameState.apply_wear` |
| | Extract Protocol | 2 | -15% extract channel | `DeployWorld._ready` |
| | Last Stand (capstone) | 1 | killing blow on chassis/core leaves 1 HP, immune 3 s, once per run | `Robot.take_hit` |
| Weapons & Heat | Heat Sinks | 3 | +8% heat dissipation | `Robot.robot_tick` |
| | Overclocked Trigger | 3 | +4% weapon damage | `Robot.take_hit` |
| | Thermal Baffles | 2 | -7% heat generated | `Robot.add_heat` |
| | Salvage Cutter | 2 | +12% chance a part you break detaches intact | `Robot.take_hit` |
| | Vent Discipline | 2 | -10% damage while venting | `Robot.take_hit` |
| | Cold Start (capstone) | 1 | -40% overheat shutdown | `Robot.add_heat` |
| Scavenging & Stealth | Quick Hands | 3 | +12% strip, search and lift speed | `PlayerRobot`, `LootInteract` |
| | Soft Touch | 2 | -25% search noise | `LootInteract` |
| | Cargo Lattice | 2 | +2 cargo | `PlayerRobot` |
| | Long Scanner | 2 | +15% minimap scanner range | `Minimap._scanner_mult` |
| | Scrap Sense | 2 | +20% Scrap from wrecks | `PlayerRobot._handle_interact` |
| | Ghost Protocol (capstone) | 1 | -60% gate scan reveal time | `DeployWorld._ready` |

Each branch also has a **keystone** below its capstone (it needs the capstone plus the branch points). A keystone is a strong bonus with a drawback, and `bay_perks.keystone_limit` (1) caps how many can be linked at once:

| Branch | Keystone | Bonus | Drawback |
|---|---|---|---|
| Frame & Survival | Bulwark Core | parts take 15% less damage, deploy with 15% more health | dash cooldown 60% longer, extract channel 25% slower |
| Weapons & Heat | Overdrive Link | weapons deal 25% more damage | 30% more heat from firing, boosting and dashing; overheat shutdowns 50% longer |
| Scavenging & Stealth | Pack Rat | +4 cargo, 30% more Scrap from wrecks | searching makes 50% more noise, weapons deal 15% less damage |

Query API (`Perks`):

```gdscript
Perks.mult("heat_dissipation")         # 1 + sum(rank * value), min 0.05
Perks.add("cargo")                     # sum(rank * value)
Perks.robot_mult(robot, key)           # mult() for the pilot's PlayerRobot, 1.0 for anyone else
Perks.incoming_mult(victim, attacker)  # armour, vent, weapon damage, Last Stand immunity
```

Rogue bots, rivals and arena fighters never get perk bonuses. Respec refunds
all points for `150 + 20 * points spent` Credits, paid through
`HubState.change("credits", ...)`.

## Job Board (C44)

The old daily challenges and Vendor Row contracts are one system now:
`JobBoard` (`scripts/progression/job_board.gd`, tuning in `data/jobs.json`),
shown on the in-world Job Board on Vendor Row (`contract_wall.gd`).

- Each day the board pins `per_day` notes (3 run jobs, 1 hub job), rolled with
  a date seed from jobs whose `min_level` the pilot has reached and whose
  `maps` (if any) are unlocked. `retired` jobs never roll but still finish and
  pay on old saves.
- A job counts either a `stat` (HubState.stats or GameState extracts / runs /
  scrap_banked, from the moment it was taken) or a RunTracker event `type`
  (`scope: run` = best single run, otherwise adds up over runs).
- The pilot tracks up to `max_tracked` (2). Tracked jobs show on the in-run HUD
  (`JobBoard.hud_lines()`), on the Pilot screen, survive day rollover, and can
  be dropped by clicking the note twice. RunTracker banners `JOB DONE` once.
- Pay (XP via `Progression.award_xp`, Credits and Fame via the HubState
  ledger, reason `job`) happens when the glowing note is torn off; the run
  debrief only names finished jobs.
- State lives in `HubState.flags["jobs"]`. The first read migrates old saves:
  accepted contracts keep their baseline, unpaid finished challenges become
  ready jobs, challenges in progress are tracked while slots last.

## Hooks in shared files

All marked `# progression:`.

| File | Hook |
|---|---|
| `scripts/autoload/game_state.gd` | save/load/new game of the `progression` key; Wear Guard in `apply_wear` |
| `scripts/deploy/deploy_world.gd` | `RunTracker.attach` / `run_ended`; extract and gate-scan times; player part health |
| `scripts/deploy/minimap.gd` | scanner range multiplier |
| `scripts/garage/garage.gd` | PILOT button in the top bar; run debrief on open |
| `scripts/loot/loot_interact.gd` | search/lift speed, search noise, search counter |
| `scripts/robot/player_robot.gd` | cargo, dash cooldown, strip speed, wreck Scrap, strip counter |
| `scripts/robot/robot.gd` | heat, damage, Last Stand, Salvage Cutter |

## Saves

`GameState` writes `Progression.to_dict()` under `"progression"`. Saves
without it load as a level 1 pilot; unknown perks are dropped, ranks clamped
to the data and to the points the level allows.

## Tests and screenshots

```bash
godot --headless --path . res://tests/progression_test.tscn   # 112 checks
# Screenshots (needs a renderer): --mode=pilot (default) or debrief
xvfb-run -a godot --path . --rendering-driver vulkan res://tests/progression_screenshot.tscn -- --out=/tmp/pilot.png --mode=pilot
```
