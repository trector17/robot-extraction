# Balancing enemies, loot and hazards on the deep maps

Tools (headless, a few minutes each):

- `tests/enemy_balance_sim.tscn` prints, per map and zone, what the roster really spawns as and how a build of the map's recommended rating fares (K = (player HP / enemy DPS) / (enemy HP / player DPS), bosses count their shield and re-shields). `-- --maps=the_underworks,moon_breakers --n=16`
- `tests/loot_yield_sim.tscn` builds the real world and rolls every container it placed: part tier mix and Credits per container and per raid. `-- --maps=the_crucible,the_underworks --rolls=30 --worlds=4`

K targets at the map's recommended rating (outer / Red Yard): grunt about 3.5 / 3 (each type 1.5 or more), elite about 1.3 / 1.0, boss about 0.1 (needs better gear or good play; at rating +7 it is still under 0.2). K 1 is an even perfect-aim duel, so a careless player loses the grunt fights and a careful one wins with some damage taken.

Levers, in order of preference:

1. `data/mechanics/enemy_scaling.json` `stats.map_class[map][zone][class]` (health, damage multipliers). The biome maps cap gear at tier 6 while recommending rating 22 / 25, so they carry a trim.
2. A roster entry's `health_mult` / `damage_mult` in `data/maps.json` for one outlier type (brutes, torches, Red Yard warders and juggernauts).
3. Loot: `data/loot/68_deep_maps.json` (map-specific strongboxes and variants) and `zones.<map>.<zone>.tier_up` in `data/loot.json`. Only these two maps use `c_deep_strongbox`, so older maps' loot is untouched.
4. Hazards: `Biome.CONDITIONS` in `scripts/deploy/biome.gd` (`damage`, `radius`, `warn`, `aim_reach`, flare `heat_per_second` and `heat_floor`; overridable per map under `biome_cfg.conditions`). The first rock or meteor of an event is aimed at the pilot (`aim_reach` x `radius`), so standing still through the warning costs about 14% of a tier 3 build; walking off the marker costs nothing.

Missions: `Missions.validate()` rejects an Outer Yard step after a Red Yard step in one mission (entry is one way) and any Red Yard step, or an unqualified `style:` / `landmark~` spec, in a chain's opening mission.

Re-run both sims after changing part stats or tier caps. Part stat changes also need `tests/arena_calibrate.tscn` and a committed `data/hub/arena_ratings.json`.
