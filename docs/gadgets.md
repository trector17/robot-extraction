# Gadget belt

Consumable gadgets the pilot carries into a run. All of the code lives in
`scripts/gadgets/` and all of the numbers live in `data/gadgets.json`.

![Gadgets](screenshots/gadgets.png)

## Rules

- **Belt:** 4 slots (`belt_slots`). Each slot holds one gadget type, up to its
  `stack` size. Spare gadgets wait in the stash (`GameState.gadgets`).
- **Use:** one charge per use. Each gadget type has a `cooldown` (the same
  type can't be used again for N seconds; other types still can).
- **Death and extraction:** a severed link loses the whole belt, like the haul.
  On extract, whatever is left stays on the belt for the next run. Junkyard bots
  deploy without the belt (junk runs cost nothing), so the belt stays in the
  stash untouched whatever happens to them.
- **Getting gadgets:** buy with Credits (HubState ledger, reason `gadget_buy`),
  craft with Scrap, or receive them from other systems through
  `GameState.add_gadget(id, n)`. A new pilot, or an old save that has no gadget data,
  gets `starter_belt` (2 Patch Nanites, 2 Shrapnel Pucks, 1 Murk Canister).

## Controls

| Action | Keyboard | Gamepad |
|---|---|---|
| Use slot N | 1-4 (tap = instant/place; hold = aim a throw, release = throw) | |
| Select next / previous loaded slot | Q | D-pad right / left |
| Use selected slot | F (same hold-to-aim rule) | RB |

The actions (`gadget_1`..`gadget_4`, `gadget_cycle`, `gadget_cycle_back`,
`gadget_use`) are registered at runtime by `GadgetInput.ensure_actions()`, so
`scripts/input/input_setup.gd` is not touched. The HUD hint switches to pad
labels when `PadInput.using_gamepad` is set.

## Gadgets

| id | Name | Tier | Use | What it does |
|---|---|---|---|---|
| `patch_nanites` | Patch Nanites | Scrap | self | Heals the most damaged part (70 HP over 4 s). It won't fire on a healthy bot |
| `cryo_flask` | Cryo Flask | Junk | self | Heat to 0, ends an overheat shutdown |
| `murk_canister` | Murk Canister | Scrap | throw | 6.5 m smoke cloud for 13 s that blocks AI sight lines (`GadgetSmoke.blocks`) |
| `arc_snare` | Arc Snare | Standard | throw | 6 m stun for 2.6 s (releases weapons, stops movement) plus 6 damage |
| `shrapnel_puck` | Shrapnel Puck | Scrap | throw | 5.5 m blast, 75 damage with falloff, knockback. Walls block it. Loud |
| `lure_beacon` | Lure Beacon | Scrap | throw | Pings noise every 3 s for 12 s. Unaware bots within 55 m investigate it |
| `clamp_mine` | Clamp Mine | Standard | place | Arms after 1.2 s. A hostile robot within 2.8 m sets it off (95 damage, 4.5 m). Max 4 active |
| `sentry_pod` | Sentry Pod | Refined | place | Turret, 20 s, 32 m range, shoots hostiles only |

Eleven higher-tier gadgets are defined in `data/gadgets.json` with the same fields and are `loot_only` (found in raids, never sold or crafted): Surge Nanites, Violet Mender and Phoenix Swarm (stronger repair swarms, tiers 3 to 5), Blackout Canister and Siren Beacon (bigger smoke and decoy, tier 3), Dusk Snare and Tempest Snare (longer stuns, tiers 4 and 5), Breach Charge (strips boss armour, tier 5), Warden Sentry (tier 5 turret), and Starfall Core and Oblivion Mine (tier 6).

Thrown gadgets use the `throw` block: range 4-30 m along the aim ray, with gravity 16 and a flight
time that scales with distance. While the key is held, `TrajectoryPreview`
draws the predicted arc and a landing ring sized to the effect radius.
`GadgetThrowable.predict()` is the same integrator the projectile uses,
so the preview matches where it actually lands.

Rival pilots (`rival_robot.gd`) carry one Murk Canister and throw it the
first time they start to flee.

## Files

| File | Role |
|---|---|
| `gadget_db.gd` (`GadgetDB`) | Loads `data/gadgets.json`, typed getters (`param`, `stack`, `cooldown`, `price`, `craft_cost`, `use_kind`...) |
| `gadget_stock.gd` (`GadgetStock`) | Persistent state: stash, belt, load/unload, buy/craft, `on_run_end`, save/load |
| `gadget_belt.gd` (`GadgetBelt`) | Per-run node on the player: input, selection, cooldowns, aim/throw, place point. Signals `used(id, slot)`, `changed` |
| `gadget_effects.gd` (`GadgetEffects`) | Gameplay effects: `apply_self`, `place`, `detonate`, `blast`, `arc_blast`, `stun`, `noise`, `rival_smoke` |
| `gadget_fx.gd` (`GadgetFx`) | Code-built VFX helpers: particles, flash, ring, dome, bolt, scorch, explosion |
| `smoke_cloud.gd` (`GadgetSmoke`) | Smoke volume and the static `blocks(a, b)` sight-line test |
| `proximity_mine.gd`, `sentry_pod.gd`, `lure_beacon.gd`, `nanite_repair.gd` | Placed or lasting effect nodes |
| `gadget_throwable.gd`, `trajectory_preview.gd` | Thrown projectile and aim preview |
| `belt_widget.gd` (`GadgetBeltWidget`) | Self-contained HUD Control (slots, icons, counts, cooldown sweep, hint) |
| `belt_panel.gd` (`GadgetBeltPanel`) | Garage popup: 4 belt slots plus a catalog with Buy / Craft / Load |
| `gadget_icon.gd` (`GadgetIcon`) | Procedural icons shared by the HUD and the panel |
| `gadget_input.gd` (`GadgetInput`) | Runtime input actions |

## Hooks into shared files

Each hook is a single line marked `# gadgets:`.

| File | Hook |
|---|---|
| `scripts/autoload/game_state.gd` | `gadgets` and `gadget_belt` vars, `add_gadget(id, n)`, starter belt in `new_game`, save key `"gadgets"`, load (old saves get the starter belt), `on_run_end` in the run report |
| `scripts/robot/player_robot.gd` | `GadgetBelt.attach(self)` |
| `scripts/ui/hud.gd` | `add_child(GadgetBeltWidget.create(player))` |
| `scripts/garage/garage.gd` | GADGETS button on the top bar |
| `scripts/robot/enemy_robot.gd` | `has_line_of_sight()` and `_can_see()` return false through smoke |
| `scripts/deploy/rival_robot.gd` | Rival pops smoke when it starts fleeing |

The gadgets code does not edit `data/loot.json` or `data/hub/vendors.json`. To let loot drop
gadgets, call `GameState.add_gadget(id, n)`. It returns false for unknown ids.

## Save format

```text
"gadgets": {"owned": {"murk_canister": 2}, "belt": [{"id": "patch_nanites", "count": 2}, {"id": "", "count": 0}, ...]}
```

Loading drops unknown ids and clamps counts to the stack size. If the key is missing, the
starter belt is granted.

## Tests

- `tests/gadgets_test.tscn` (headless, 111 checks) covers data, belt rules, save/load
  including an old save, buy and craft, the garage panel, and every effect (damage,
  wall cover, stun stops firing, smoke blocks detection, mine, sentry, nanites,
  coolant, lure). It also runs a scripted two-run playthrough with simulated keys:
  1-4, hold/release throw, Q, F, death loses the belt, extract keeps the leftovers.
- `tests/gadgets_screenshot.tscn` (needs a renderer) saves shots of smoke, arc, frag,
  sentry, mine, lure, aim preview and the garage panel, plus a 2x2 composite.
