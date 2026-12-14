# Rival nemeses

Persistent AI rival pilots for the Red Yard. Code is in `scripts/nemesis/`,
tuning in `data/nemesis.json`, the test is `tests/nemesis_test.tscn` and the
screenshot scene is `tests/nemesis_screenshot.tscn`.

![A nemesis links in](screenshots/nemesis.png)

## Design

Every AI rival pilot that links into a run is a **roster pilot**. The roster
is saved with the raid save, so the same pilots keep turning up.

| Field | What it is |
|---|---|
| callsign | Generated from syllable tables: "First Lastname" (`first_a` + `last_pre` + `last_post`) or "Title Noun" (`titles` + `nouns`). Deterministic per seed, unique in the roster. |
| color, emblem | Portrait colour and emblem, rolled from the pilot seed. Shown on their pennant, name tag and Wanted poster. |
| rank 1-5 | `ranks[]`: health, damage and aim multipliers on top of the map profile, and the bounty. |
| build | Picked per slot from `builds.<slot>[rank-1]` by the pilot seed, so it is stable at a rank and upgrades on rank-up. Duelists use `melee_weapons` for both arms. Rank 1 is already a Standard (tier 2) frame (C33). Bump `builds.build_version` when the pools change: saved pilots with an older `build_v` re-roll their build on their next link-in. |
| toughness | `maps.json` `zones.red.rivals.health_mult` / `damage_mult` multiply every Red Yard rival (C33; `tests/rival_ttk_test` measures starter-rifle time-to-kill). |
| Jackpot | `zones.red.rivals.jackpot`: `chance` a rival carries a rich part (`tiers`, capped by the zone loot cap, `condition` range) plus bonus `scrap`. It wears a gold strongbox glint; its wreck raises a gold beacon until the rich part is stripped. |
| trait | `ambusher`, `scavenger`, `hunter`, `duelist` (see below). |
| stolen | Player part instances they took (uid, condition, stars, refine, affixes, mods, and the slot it came from). Fitted on their robot; up to `max_stolen`, the oldest is fenced (gone) past that. |
| grudge, grudge_kind | `nemesis` (they killed you) or `revenge` (you killed them). Grudge > 0 makes them a nemesis. |
| kills, defeats, encounters | Kill counts both ways and how often they linked in. |

### Traits (small hooks into the existing rival AI)

| Trait | Rival personality | Hooks |
|---|---|---|
| Ambusher | hunter | `camp_extracts`: half the time they have no goal they lie in wait at the nearest Red Yard lift (`camp_seconds`), and they ambush your flare like hunters. Short stalk range. |
| Scavenger | looter | Loots and avoids fights; gate scans reveal you for less time (`reveal_mult` 0.6). Extracts earlier. |
| Hunter | hunter | Longer stalk range; gate scans reveal you for twice as long (`reveal_mult` 2). Most likely to swear revenge. |
| Duelist | hunter | Melee arms (the existing AI closes to melee range for non-ranged builds). |

### The loop

1. **A rival kills you in the Red Yard.** The last rival to hit you within 10 s
   gets the kill. The Red Yard death rule decides your lost parts as before
   (the Recall Tag still saves your best one); the rival takes the best of the
   *lost* parts (highest tier, then condition) as the actual instance. They
   rank up, their grudge rises and LAST RUN says so.
2. **They come back.** Each rival link-in first rolls the nemeses, highest
   grudge first, with `nemesis_base_chance + chance_per_grudge * grudge`
   (capped). If a nemesis is on the roster, the first rival links in at
   `early_arrival_seconds`. Otherwise an existing pilot is reused
   (`reuse_chance`) or a new one is generated (up to `roster_max`). A pilot
   links in at most once per run. Nemeses are announced in the log ("X has
   linked in. They're carrying your Y.") with a taunt and a banner, wear a
   NEMESIS name tag and a red ground ring.
3. **You kill them.** Their wreck holds every stolen instance (a stolen part
   blown off in the fight becomes a pocket entry, so it can't be lost to the
   fight). The bounty (`ranks[].bounty`) is paid into the HubState ledger
   (`nemesis_bounty`) **only if you extract**. The nemesis drops a rank, loses
   the grudge and the stolen list, and retires after `retire_after_defeats`
   defeats. If someone else kills them, the stolen parts are still in the
   wreck for anyone to strip.
4. **Revenge.** Any rival you kill (that doesn't retire) may come back with a
   revenge grudge: `base_chance + per_rank * (rank-1) + trait revenge_bias`.

### Wanted board

A cork board on the back wall of your Base (hub module
`scripts/hub/modules/wanted_board.gd`, logic in
`scripts/nemesis/wanted_board.gd`). Up to 3 posters, biggest grudge first,
padded with known rivals. Each poster: a box-built pilot portrait in their
colours, callsign, rank and title, trait, what they stole (or why they hate
you) and the bounty. Press E at it for a one-line summary.

## Interfaces

- `NemesisRoster` (static, `scripts/nemesis/nemesis_roster.gd`):
  `pilots`, `to_dict()/from_dict()/reset()` (called by GameState under the
  `"nemesis"` save key), `callsign_for_seed(seed)`, `new_pilot(trait)`,
  `build_for(p)`, `loadout_for(p) -> {loadout, instances, cargo}`,
  `pick_for_spawn(rng, exclude)`, `on_killed_player(p, stolen_inst)`,
  `on_killed_by_player(p, rng) -> {bounty, retired, revenge, was_nemesis, rank}`,
  `wanted(n)`, `bounty_for(p)`, `revenge_chance(p)`, `spawn_chance(p)`.
- `NemesisRun` (Node child of DeployWorld, `scripts/nemesis/nemesis_run.gd`):
  `attach(world)`, `dress_rival(world, rival, rng)` (EnemyDirector),
  `before_finish(extracted, lost, zone)` / `after_finish(extracted)`
  (DeployWorld.end_run), `apply_trait(rival, pilot)`, `camp_extract(rival)`,
  `pending_bounty`. `NemesisRun.force_seed` makes revenge rolls deterministic.

### Shared-file hooks (all marked `# nemesis:`)

| File | Hook |
|---|---|
| `scripts/autoload/game_state.gd` | save/load the roster under `"nemesis"`; reset on new game |
| `scripts/deploy/deploy_world.gd` | attach `NemesisRun`; call it before and after `GameState.finish_run` |
| `scripts/deploy/enemy_director.gd` | `spawn_rival` asks `NemesisRun.dress_rival` for the loadout; Ambushers join extract ambushes |
| `scripts/deploy/rival_robot.gd` | `nemesis_id`, `reveal_mult`, `camp_extracts`, `camp_seconds` vars; reveal scales by `reveal_mult`; Ambusher camp hook in `_goal_think`; C68 `take_hit` / `_preferred_range` overrides (adaptation) |

Without a `NemesisRun` in the world (e.g. a bare EnemyDirector in
`director_test`) rivals use the map profiles exactly as before.

## Adaptation (C68)

`scripts/nemesis/nemesis_adapt.gd`. When the player kills a pilot, the
killing blow's weapon class is recorded (`killed_by`, `learned`, `scars`):
melee (melee arms, cutting), ballistic (gun hits), energy (energy, burn) or
explosive (kinetic hits with no weapon slot: shells, splash, grenades). When
the pilot links in again it soaks each learned class
(`adapt.kinds.<kind>.resist`, at most `max_learned` classes), a melee-killed
gunner holds `keep_distance` metres, a counter-mod is bolted on the hull
(armour plating, heat tiles, blast skirts, spike collar), every old killing
blow is a welded scar patch on the part it hit (at most `max_scars`), the
name tag lists the adaptation, and the pilot radios a bark about it (log
line + speech bubble). The first soaked hit each encounter gets a short
bark (`resist_barks`). Test: `tests/nemesis_adapt_test.tscn`.

## Determinism

Callsigns, colours, emblems, traits of new pilots and builds come from the
pilot seed, which comes from the roster counter (`salt` + index), so the same
save grows the same pilots. Spawn picks use the director's RNG; revenge rolls
use `NemesisRun.rng` (`force_seed` for tests).
