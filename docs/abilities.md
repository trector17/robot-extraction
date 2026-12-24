# Core abilities (Overdrive)

Every core part grants one active ability. Press **C** on the keyboard or **View/Back** on a gamepad. All of the code lives in `scripts/abilities/` and all of the numbers live in `data/abilities.json`.

![Abilities](screenshots/abilities.jpg)

## Rules

- **One ability per core.** Swap the core in the mech bay to change the ability. The core's tooltip in the garage shows it.
- **Cooldown** starts when the ability fires. **Combat charges it**: while it is recharging, every point of damage you deal to an enemy shaves `charge_per_damage` seconds off (set per ability, 0.03-0.07), and damage you take counts 1.5x (`charge.taken_mult`). One hit shaves at most 15% of the full cooldown (`charge.max_hit_frac`); nothing banks while it is ready or running. The widget flares the charged part of the sweep and shows "CHARGE +N.Ns", and the bloom ring fires when combat fills it. Rogue bots and rivals stay on time-only cooldowns (`charge.ai: false`). **Heat cost** is added when it fires. An ability won't fire if that heat would overheat you ("Too hot... Vent first").
- **Power by tier.** `tier_power` scales the strength of each ability by the core's tier: Junk 60%, Scrap 80%, Standard 95%, Refined 105%, Legendary 115%, Mystic 130%. Each ability lists its `scaled` params (value x power) and `scaled_bonus` params (1 + (value - 1) x power). Cooldowns and durations are not scaled.
- You can't use an ability while staggered, overheated or dead. Heat Purge is the exception: it works during an overheat shutdown.
- Abilities need no save data. Old saves load unchanged.

## Controls

| Action | Keyboard | Gamepad |
|---|---|---|
| Use the core ability | C | View / Back |
| Phase Step direction | hold a move key (no key = forward) | left stick |

The `core_ability` action is registered at runtime by `AbilityInput.ensure_actions()`, so `scripts/input/input_setup.gd` is untouched. Every face button, shoulder, stick click and D-pad direction was already taken, so the ability uses View/Back. That button was only a third copy of the camera toggle, so the camera keeps **Y** and **D-pad up**.

## Abilities

| id | Name | Cooldown | Duration | Heat | What it does |
|---|---|---|---|---|---|
| `bulwark` | Bulwark | 22 s | 5 s | 12 | Hex dome over your front that absorbs 140 damage (x power) from hits inside a 220° arc. Breaks early if it runs out. Hits from behind get through |
| `overclock` | Overclock | 28 s | 6 s | 0 | Weapons cycle 1.5x faster and you move 1.3x faster (bonus x power), but all heat counts double |
| `phase_step` | Phase Step | 9 s | - | 14 | Blinks 11 m (x power) toward your move input. A body motion test with your own collider stops it short of walls and robots. Fails with no cooldown spent if there is less than 1.5 m of room |
| `shock_pulse` | Shock Pulse | 16 s | - | 18 | 9 m ring: knockback 26 (x power, falls off with distance), a 0.6 s stagger and 10 energy damage. Walls shield robots behind them |
| `echo_ping` | Echo Ping | 30 s | 8 s | 8 | Hostile bots within 80 m show through walls (diamond marker and distance) and on the minimap. They hear it: rogue bots come to investigate your position and rivals learn where you are. +6 alert |
| `mend_field` | Mend Field | 34 s | 6 s | 10 | Ring on the ground (6 m) that repairs 16 HP/s (x power) on the most damaged part of every friendly robot inside it, including your companion |
| `magnet_lure` | Scrap Magnet | 18 s | 3 s | 6 | Loose part pickups within 28 m slide to you (into pickup range). Wrecks in range dump their scrap into your cargo |
| `heat_purge` | Heat Purge | 24 s | - | 0 | Vents all heat (ends an overheat shutdown) as a 9 m, 55° burning cone: 30 energy damage (x power, +40% at full heat) and sets targets on fire |

## Which core gets which ability

Lookup order (`AbilityDB.for_core`): `cores[id]`, then `families[family]`, then `risk[risk]`, then `by_tier[tier]`, then `default`. Cores added later in other data files (for example `data/builder/30_expansion.json`) get an ability automatically.

| Core | Tier | Ability |
|---|---|---|
| Junk Cell | Junk | Shock Pulse (60%) |
| Battery Core | Scrap | Bulwark |
| Dynamo Cell | Scrap | Shock Pulse |
| Scrapheap Generator | Scrap | Scrap Magnet |
| Reactor Core | Standard | Echo Ping |
| Furnace Heart | Standard | Heat Purge |
| Overclock Core | Refined | Overclock |
| Ion Lattice Core | Refined | Phase Step |
| Glacier Core | Refined | Bulwark |
| Redline Core | Refined | Overclock |
| Stormheart | Legendary | Shock Pulse |
| The Sunken Star | Mystic | Mend Field |
| Micro Cell (companion) | Scrap | Mend Field |

Tier fallbacks (`by_tier`) start with Shock Pulse at tier 0, so no starter core is left with a non-combat ability. Family fallbacks: ion Phase Step, tesla (Arc) Shock Pulse, thermal Heat Purge, scavenger (Junk-Rig) Scrap Magnet, hydraulic Bulwark, optics Echo Ping. Volatile cores fall back to Overclock.

## AI use

`AbilityAI.think(robot, dt)` runs from the AI think loops. Only these robots use abilities (`ai.profiles`), with cooldowns x1.6:

| Who | Rule |
|---|---|
| Red Yard elites (meta `zone == "red"`) | Bulwark when below 65% total HP while in combat |
| Vault Warden boss (meta `boss`) | Shock Pulse when you're within 7 m; Bulwark below 60% HP |
| Rival pilots | Phase Step away from the threat when they flee (right after their smoke); sometimes Overclock while engaging |

A failed `chance` roll waits 3 s before rolling again. Outer Yard bots never use abilities, so the Outer Yard plays as before. Tests can force a profile with `robot.set_meta("ability_profile", "elite")`.

## HUD

`AbilityWidget` sits left of the heat bar (mirroring the gadget belt on the right). It shows the icon, the name, the key (C or View), a dark cooldown sweep with seconds, a draining ring while the effect lasts, the dome's strength for Bulwark, and a ring that blooms out when it's ready again.

## Files

| File | Role |
|---|---|
| `ability_db.gd` (`AbilityDB`) | Loads `data/abilities.json`: catalog, core lookup, tier power, scaled params, AI profiles, garage tooltip line |
| `core_ability.gd` (`CoreAbility`) | Node on a robot: input, cooldowns, effect timers, Bulwark absorb. Static hook helpers (`absorb`, `speed_mult`, `heat_mult`, `fire_rate_mult`, `is_pinged`) |
| `ability_effects.gd` (`AbilityEffects`) | Gameplay of each ability: `activate`, `tick`, `deactivate`, `blink`, `pulse`, `ping`, `mend`, `magnet_tick`, `purge` |
| `ability_fx.gd` (`AbilityFx`) | VFX: hex dome shader, overclock aura, blink ghost and streak, shock front, ping pillar and through-walls markers, mend ring, magnet swirl and tethers, purge flame cone |
| `mend_field.gd` | The Mend Field node in the world |
| `ability_ai.gd` (`AbilityAI`) | Which AI bots use abilities, and when |
| `ability_widget.gd` (`AbilityWidget`), `ability_icon.gd` (`AbilityIcon`) | HUD widget and procedural icons |
| `ability_input.gd` (`AbilityInput`) | Runtime input action |

## Hooks into shared files

Each hook is one line (Bulwark's is three) marked `# abilities:`.

| File | Hook |
|---|---|
| `scripts/robot/player_robot.gd` | `CoreAbility.attach(self)` |
| `scripts/robot/robot.gd` | `take_hit`: Bulwark absorbs (returns early if the dome soaked the whole hit). `add_heat`: `* CoreAbility.heat_mult`. `move_speed`: `* CoreAbility.speed_mult` |
| `scripts/combat/combat_status.gd` | `arm_rate_mult` `* CoreAbility.fire_rate_mult` (Overclock fire rate, guns and beams) |
| `scripts/ui/hud.gd` | `add_child(AbilityWidget.create(player))` |
| `scripts/garage/part_tooltip.gd` | Core tooltips show the ability (`AbilityDB.tooltip_line`) |
| `scripts/deploy/minimap.gd` | Pinged bots and rivals show regardless of scanner range |
| `scripts/ai/ai_brain.gd` | `AbilityAI.think(body, dt)` at the end of `_think` |
| `scripts/deploy/rival_robot.gd` | `AbilityAI.think(self, 0.4)` in `_think` |
| `scripts/progression/perks.gd` | Comment only: `Perks.mult("ability_cooldown")` (default 1.0) scales the player's cooldowns. No perk uses it yet |

The hook helpers only read robot metadata (`abl_*`), so robots without an active ability pay almost nothing.

## Tests

- `tests/abilities_test.tscn` (headless, 112 checks): data and every core resolving to an ability, including fallbacks for unknown cores; tier power; input bindings (C, View/Back, camera keeps its pad buttons); garage tooltip; each effect measured on real robots (dome absorbs front hits, lets rear hits through, breaks and passes the excess; overclock fire-rate, speed and heat x2 and reset; blink distance, wall stop, no-room refusal; pulse knockback, stagger, range and wall cover; ping reveal, marker, alert and expiry; mend heals you and a friendly bot but not enemies; magnet pulls pickups and wreck scrap; purge vents heat, burns the front only, works when overheated); cooldowns, heat gate, stagger and death; AI (ordinary bots never, hurt elite domes, boss pulses, fleeing rival blinks); and a scripted run in the real DeployWorld with the `core_ability` action (C fires, cooldown blocks, C + D blinks right, no use while paused, a spawned rival blinks away, the save has no ability data).
- `tests/abilities_screenshot.tscn` (needs a renderer) saves shots of every ability mid-effect with the HUD widget, plus a 2x2 composite (Bulwark, Shock Pulse, Heat Purge, Echo Ping).
