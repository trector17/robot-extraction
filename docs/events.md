# Raid events and hackable terminals

Live world events and hackable terminals for Rustfield runs. All code is in
`scripts/events/`, all tuning is in `data/events.json`, the test is
`tests/events_test.tscn` and the screenshot scene is `tests/events_screenshot.tscn`.

![Raid events](screenshots/events.png)

## Design

Every run schedules **2 to 4 timed events**. They are announced with a HUD
banner and a log line, listed in the objective panel, and marked on the
minimap and the tactical map (M). Rewards come from the existing loot roller,
enemy roster types and the HubState ledger; this module adds no loot tables
and no enemy types.

| Event | What happens | Success | Failure |
|---|---|---|---|
| **Supply Drop** | A pod falls on a smoke trail with a retro burn and drogue chute, lands, and pops a flare beam. Rogue bots within `converge_radius` come to look and rival pilots in the same zone head for it. Hold **E** for `open_seconds` to open it. | Opened: `rolls` rolls from `table` with the zone's tier cap raised by `tier_bump`, plus a `crate_chance` locked crate. | Unclaimed after `claim_seconds`, or a rival camps it for `rival_claim_seconds` and takes the haul into its cargo (kill the rival to get it back). |
| **Scrap Hauler** | An armored transport (roster `enemy_type`, scaled and armored) drives a road route between two districts with 2-3 roster escorts. It never shoots. Escorts ride in formation and defend it when it is hit. | Destroyed by the player: spills `spill_containers` and a locked crate. | Reaches the end of its route and leaves, or someone else kills it (the cargo still spills). |
| **Magnetic Storm** | A swirling dome over part of a zone for `duration` seconds. Inside: wrecks salvage `salvage_mult` (x2), the minimap scanner is jammed (`scanner_mult`), and lightning strikes near robots every `strike_interval`. | Stripping a surged wreck inside the storm, or being inside it when it ends. | Storm passes without you. |
| **Bounty Mark** | A named elite (from `names`, roster `types`) is marked on the map with a timer. | Player kills it: its parts drop at `condition` (near-mint) and `credits` are paid into HubState **on extract** (forfeited if you die). | Someone else kills it, or the timer runs out. |
| **Lockdown Vault** | A sealed vault building surfaces (Red Yard preferred) with `terminals` vault terminals within `terminal_distance`. Hack them all to lift the blast door; `guards` roster bots deploy. | Inside: `containers` and a locked crate. | Stays active (unresolved) if never opened. |
| **Last Lift** (C63, late run only) | Around the time the raid clock closes the last Outer Yard beacon, an emergency lander drops on an open Outer Yard spot `wall_band` metres south of the Red Yard wall. Inbound `inbound_seconds` (flare smoke, pinned map marker, lift chip), then open `open_seconds`, then gone for good. Landing adds `alert_on_land`, a loot-noise pull and `guards` raiders. | Extracting from it. | It leaves without you. |

**Late run (C63).** On top of the 2-4 early events, `schedule.late` adds
`count` late-run slots (`RaidEventDB.late_schedule`). Events with a
`late_start` window are candidates, weighted by `late_weight`; each runs at
most once late and keeps its cooldown after an early start. A **Scrap Hauler**
started in a late slot carries a salvage transponder: kill it and a
**Wreck Lift** (`bonus_exit`) homes in on the wreck, then holds open. Event
exits (`RaidEvents.open_event_exit`) are ordinary call-in ExtractPoints that
go dark for good when they leave, and are only opened if the raid clock can
still fit the inbound time plus the extract hold.

**Hackable terminals** are placed beside building doors, `per_district` per
district (up to `max`). Hold E (`hold_seconds`, keyboard or gamepad A) to jack
in. While hacking the robot can't move or fire. Rewards by type:

| Terminal | Reward |
|---|---|
| Survey Terminal | Reveals loot within `reveal_radius` on the minimap for `reveal_seconds`. This is the only way containers show on the map (they have no always-on blip); a marker drops off once the container is emptied or removed |
| Override Terminal | Shuts down bots within `radius` for `disable_seconds` |
| Lift Beacon (Red Yard) | Calls the nearest Red Yard lift silently (no flare, `call_seconds`) |
| Cache Lock | Opens a `container` cache next to the terminal |
| Vault Terminal | One lock of a Lockdown Vault |

**Hacking minigame (original).** A ring of `segments` cells with `lit` lit
cells and a marker sweeping around it. Press E / A while the marker is over a
lit cell to burn it (green); `hits_needed` burns win. Each hit speeds the
marker up (`speed_step`) and flips its direction. Pressing on a dark or burnt
cell is a miss: it
adds `miss_alert` to the alert level and a TRACE pip; `max_misses` misses or
running out of `time_limit` fails the hack (`fail_alert` more alert, terminal
locked out for `lockout_seconds`). Taking any damage breaks the link. R / B
aborts.

**Run report.** On extract (or death) the LAST RUN report gets one line,
e.g. `Events: 2 of 3 completed (Supply Drop, Bounty Mark). Terminals hacked: 1.
Bounty paid: 180 Cr.` Nothing is added when no event started and no terminal
was hacked.

## Determinism and cost

- The schedule (which events, zones, start times) is `RaidEventDB.schedule(run_seed, map_id)`:
  same seed, same schedule. Each event gets its own RNG seeded from
  `hash([run_seed, id, index])`. Terminal placement is seeded the same way.
- Live state can still shift spots: sites avoid current enemy and player
  positions (`avoid_list()`), so a run that plays differently can put the same
  event a little elsewhere.
- `RaidEvents.force_seed` (static) pins the seed for tests and screenshots.
- CPU: one `_process` on the director ticks active events; terminals blink a
  light; VFX are CPUParticles with small counts. The hauler moves
  kinematically while far from the player, escorts ride along while asleep.
  No per-frame physics queries outside the hacking overlay and interact prompt.

## Map data

Zones, districts, roads, buildings and doors are read from the DeployWorld's
`world_info` (WorldGen output) and `MapDB`, never hard-coded. Event zone
weights for zones a map lacks are skipped, so a new map works as soon as it
has districts; maps without roads fall back to straight hauler routes.

## Interfaces

`RaidEvents` (`scripts/events/raid_events.gd`, child of DeployWorld as `world.events`)

- `setup(world, map_id, seed)`: places terminals, builds the schedule.
- `auto_schedule: bool`, `schedule: Array`, `events: Array`, `terminals: Array`, `terminals_hacked: int`.
- `start_event(id, zone := "", index := -1) -> RaidEvent`: start one now (tests, debug).
- `active_events()`, `completed_events()`, `find_event(id)`.
- `start_hack(terminal) -> bool`, `is_hacking()`, `hacking`, `overlay: HackOverlay`.
- `markers(full) -> Array` of `{pos: Vector2, kind, color, label, pin, from?}`; `draw_minimap(...)`.
- `scanner_mult_at(pos: Vector2) -> float` (storm jamming; read by the minimap).
- `objective_lines() -> Array[String]` (shown in the HUD objective panel).
- `on_run_end(extracted) -> String`: bounty payout, appends the report line.
- Signals: `event_started(event)`, `event_resolved(event, success)`, `hack_finished(terminal, success, reason)`.

`RaidEvent` (`raid_event.gd`, base class for each event)

- Override `begin() -> bool`, `tick(delta)`, `markers()`, `objective()`, `scanner_mult_at(pos)`.
- Call `complete(text)` / `fail(text)`; helpers `spawn_enemy(type, pos, overrides)`,
  `wake(robot)`, `place_name(pos)`, `banner()`, `log_msg()`.
- `state`: `active | completed | failed`; `site` is where it is marked.

`EventInteract` handles hold-E / gamepad interaction for anything in the
`event_interactables` group that implements `ev_can_interact`, `ev_position`,
`ev_range`, `ev_hold_time`, `ev_prompt`, `ev_progress` and `ev_interact`.

`RaidEventDB` (static): `data()`, `event_cfg(id)`, `hack_cfg()`, `terminal_cfg()`,
`schedule(seed, map_id)`, `districts(world_info, zone)`, `open_spots(...)`.

## Shared files touched

Each edit is small and marked `# events:`.

- `scripts/deploy/deploy_world.gd`: creates `events`, adds its objective lines, calls `on_run_end`.
- `scripts/deploy/minimap.gd`: draws event markers on the minimap and tactical map, multiplies
  the scanner range by `scanner_mult_at` (storm jamming).

## Tests

`tests/events_test.tscn` (134 checks, about 60 s): data load, deterministic
scheduling, every event spawning, running and resolving in a real DeployWorld,
hack success, failure (alert rises, lockout) and damage interrupt through
simulated input, terminal rewards, map markers, the run report and HubState
bounty, and a scripted playthrough (hack a terminal with the gamepad, open a
supply drop, extract).
