# Scrapline demo (working title)

A playable demo of the robot extraction game, built in **Godot 4.8** with placeholder box art. You play a human pilot who walks a living hub city, then puts on a headset to remote-pilot a robot you built from salvaged parts into a huge, hostile scrapyard. Get back out alive and you keep everything you carried.

**The loop:** walk the hub → sit in your link rig → build your bot in the mech bay → link in to Rustfield → fight, loot buildings and containers, strip wrecks, haul crates → extract (or lose the haul) → crack crates and sell loot in the Salvage Bay → spend Credits in the hub on parts, arena fights, the casino and the arcade.

| Hub plaza | Mech bay | Rustfield |
|---|---|---|
| ![Plaza](docs/screenshots/hub-plaza.png) | ![Garage](docs/screenshots/garage.png) | ![Rustfield](docs/screenshots/deploy-gate.png) |

## Quick playtest

- **Just play:** download `Scrapline.exe` from the [playtest-latest release](https://github.com/trector17/robot-extraction/releases/tag/playtest-latest) (or [playtest-demo](https://github.com/trector17/robot-extraction/releases/tag/playtest-demo) for the newest features) and double-click it. No Godot needed. A new build is published on every push to `main` and `demo`.
- **Run from source on Windows:** clone with GitHub Desktop once, then click **Pull** and double-click `Playtest.bat` (or `Open-Editor.bat`).

Full steps: [docs/PLAYTESTING.md](docs/PLAYTESTING.md).

---

## 1. Install Godot 4.8

1. Go to <https://godotengine.org/download> and pick your OS.
2. Download the **standard** build (**not** the ".NET" one). This project uses GDScript only.
3. Install it:
   - **Windows:** unzip it anywhere, for example `C:\Tools\Godot\`. Run `Godot_v4.8-stable_win64.exe`. There is no installer.
   - **macOS:** open the `.dmg` file and drag Godot into Applications. The first time, right-click Godot and choose **Open** to get past Gatekeeper.
   - **Linux:** unzip the file, run `chmod +x Godot_v4.8-stable_linux.x86_64`, then run it.
4. **Check it worked:** the Godot Project Manager window opens and shows `v4.8.stable` in its title bar or bottom corner.

> Other 4.x versions from 4.4 up will probably work, but 4.8 is the version this was tested on. If Godot asks to convert or upgrade the project, say yes.

## 2. Get the project

```bash
git clone https://github.com/trector17/robot-extraction.git
```

Or, on GitHub, click **Code → Download ZIP** and unzip it.

## 3. Open and run it

1. In the Project Manager, click **Import**, browse to the `robot-extraction` folder, and select `project.godot`.
2. Click **Import & Edit**. The first import takes a few seconds.
3. Press **F5** (or the ▶ Play button at the top right) to run the game.

Your progress saves automatically to Godot's user folder: raid progress to `user://scrapline_save.json`. Hub progress saves separately to `user://scrapline_hub.json`, and the vault and tools to their own file. Use **Reset save** in the garage to start a new pilot.

## 4. Controls

**In the hub (as the pilot)**

| Action | Input |
|---|---|
| Walk / run | W A S D / Shift |
| Look | Mouse |
| Use (doors, vendors, tables, the link rig) | E |
| Close a window / free the mouse | Esc |

**In a deployment (as the robot)**

You see through the robot's optics (headset view) by default. Press **V** (or **Y** on a gamepad) for the third-person drone feed.

| Action | Keyboard / mouse | Gamepad |
|---|---|---|
| Move | W A S D | Left stick |
| Aim / look | Mouse | Right stick (light aim friction near enemies) |
| Fire left / right arm | Left / right mouse | LT / RT |
| Heavy melee (fist, club, hammer) | Hold fire to charge, release to swing | Same |
| Boost (hold, adds heat) | Shift | LB or L3 |
| Boost dash (22 heat, 1.2 s cooldown) | Space | X or RB |
| Vent heat (no firing, +25% damage taken while venting) | R | B |
| Switch headset / drone camera | V | Y or D-pad up |
| Pick up a part | E (tap) | A |
| Strip a wreck, search a container, lift a crate | E (hold) | A (hold) |
| Drop a carried crate | G | |
| Inventory (cargo grid, mods) | Tab or I | D-pad down |
| Tactical map | M | |
| Use gadget in belt slot 1-4 (hold to aim a throw, release to throw) | 1 / 2 / 3 / 4 | |
| Select next gadget / previous | Q | D-pad right / D-pad left |
| Use the selected gadget (hold to aim, release to throw) | F | R3 (right stick click) |
| Core ability (Overdrive; Phase Step goes where you're moving) | C | View / Back |
| Free the mouse cursor | Esc (click the game to recapture) | Start |

Tuning for camera, sensitivity, dash and per-locomotion momentum is in `data/mechanics/controls.json`. Weapon behaviour numbers are in `data/mechanics/weapons.json`, and enemy AI numbers are in `data/mechanics/ai.json`.

## 5. Your first 20 minutes

1. **Hub.** The game opens in your **Base**. Use the mirror to change your pilot's look, then walk out the door into the **Plaza**. Talk to the named NPCs for tips.
2. **Look around.** Vendor Row and the Neon Nook Arcade are to the east, the Lucky Bolt Casino to the west, and The Ring arena to the north. You start with 750 Credits.
3. **Build.** Go back to your Base and press **E** at the **LINK RIG**. This opens the mech bay. Click a slot, pick a part from the stash, and watch the weight, power and heat budgets. The AI chip slot and your companion bot's logic chips are in here too.
4. **Link in.** Click **LINK IN**. You drop into the south end of Rustfield. Press **M** for the map.
5. **Raid the Outer Yard.** Drive into a town and enter a building (its roof hides). **Hold E** on bags, boxes, lockers and safes to search them. Fight rogue bot squads, and saw parts off to get them intact. Strip the wrecks.
6. **Extract.** Stand on a green Outer Yard beacon for 5 seconds. You wake up in the mech bay, and **LAST RUN** lists what you banked.
7. **Salvage Bay.** Open **SALVAGE BAY** from the mech bay's top bar. Crack locked crates with your Pry Bar, sell valuables, and break down or sell spare parts.
8. **Spend it.** Click **Unplug** to walk back to the hub. Buy parts on Vendor Row, enter your build in a Ranked Ring fight, bet Chips at the casino, or play the arcade.
9. **Go big.** Link in again and head north through a gate into the **Red Yard**. It has elite bots, AI rival pilots, a boss, and the best crates. Red Yard lifts must be called in and held for 60 seconds. If you die there, you lose your equipped parts too (one Recall Tag saves your best part).
10. **Broke?** **Deploy free Junkyard Bot** in the mech bay always works. It costs nothing and keeps anything it extracts.

## 6. What's in the demo

### The overworld hub

The game now boots into the hub. You play a human pilot who walks a private **Base** and the shared **Plaza** outside its door. Sit in the **link rig** in your Base (press E) to open the garage console and deploy; **Unplug** in the garage walks you back out.

| Base | Plaza |
|---|---|
| ![Base](docs/screenshots/hub-base.png) | ![Plaza](docs/screenshots/hub-plaza.png) |
| ![Casino](docs/screenshots/hub-casino.png) | ![Arena](docs/screenshots/hub-arena.png) |
| ![Vendor Row](docs/screenshots/hub-vendors.png) | ![Arcade](docs/screenshots/hub-arcade.png) |

| Place | What you can do |
|---|---|
| Base | Link rig (build and deploy), your robot on a display stand, run board, mirror (change your look) |
| Plaza | Statue of the Brass Tusk, billboard and news ticker, crowd of 38 pilots, 5 named NPCs with tips |
| The Ring (north) | Enter your build in Ranked Ring fights (25 Cr entry), watch live with 3 cameras, replay booth, bet Chips on exhibition fights at the betting window |
| Lucky Bolt Casino (west) | Cashier (Credits to Chips), 2 blackjack tables, roulette, 4 slot machines, bar. Session timer and net win/loss shown inside |
| Vendor Row (east) | Sell and buy parts, Scrap Exchange, contract board (3 daily jobs), tailor (unlock pilot cosmetics), ramen stall |
| Neon Nook Arcade (east) | 3 original minigames (Scrap Stacker, Rivet Rush, Core Breach), tickets and prize counter, claw machine |

Hub controls: **WASD** walk, **Shift** run, **mouse** look, **E** use, **Esc** close a window or free the mouse.

All gambling uses Chips bought with in-game Credits. A new pilot starts with 750 Credits. Hub progress (look, Credits, Chips, Fame) saves to `user://scrapline_hub.json`, separate from the raid save.

### Robot builder (the garage)

The garage is a full mech bay: 89 parts across 6 slots (chassis, locomotion, two arms, core and an AI chip), unique parts with condition, fusion stars and refine levels, 6 part families with 3-piece set bonuses, a workshop (repair, fuse, refine, break down, fabricate, research) and a companion bot you program with IF/THEN logic chips. Design and interfaces: [docs/robot-builder.md](docs/robot-builder.md).

### Deployment: Rustfield

**LINK IN** now drops you into the full Rustfield deployment (`scripts/deploy/`). The original small Outer Yard is still in the code as `yard_classic` and is what `tests/smoke_test.tscn` runs.

| Spawn | Red Yard gate (dust storm) | Tactical map (M) |
|---|---|---|
| ![Spawn](docs/screenshots/deploy-spawn.png) | ![Gate](docs/screenshots/deploy-gate.png) | ![Map](docs/screenshots/deploy-fullmap.png) |

**What's in a run**

- **A 480 x 480 m map** with 8 districts (Rust Town, Container Port, Scrap Hills, Old Foundry, Pike Street, and in the Red Yard: Vault Works, Redline Row, Crusher Heap), roads, cranes, smokestacks and 44 buildings you can drive into. A building's roof hides while you're inside.
- **Two zones.** The south is the Outer Yard (PvE). The north third is the **Red Yard** (PvP zone), walled off with 3 gates. Its gates are **one way**: hold **E** at a gate to unseal it (a sign and a banner warn you first), and it seals behind you. Once inside, the only way out is a Red Yard lift.
- **53 rogue bots** in squads that patrol between districts. Red Yard bots are elites, and a **Vault Warden boss** guards Vault Works. Bots far from you sleep to save CPU.
- **AI rival pilots** stand in for other players in the Red Yard until online play exists. They link in over time, loot wrecks and containers, call in extracts, ambush your extract, and fight rogue bots and each other. Killing one is a jackpot: its wreck holds its parts and everything it carried.
- **Alert level.** Gunfire, kills and extract flares raise it. At 40%, 70% and 95% reinforcement waves arrive.
- **Extraction.** Outer Yard beacons are always open (hold 5 s). Red Yard lifts must be **called in**: stand on one to fire a flare that everyone sees, it opens after 60 s, and stays open for 30 s.
- **Death rules by zone.** In the Outer Yard you lose the haul and keep your equipped parts. In the Red Yard you also lose your equipped parts, except one **Recall Tag** (given to your highest-tier part for now). Junkyard bots never lose anything.
- **Weather and day/night.** Clear, overcast, rain (cools your bot faster), fog, dust storms (scanner degraded) and thunderstorms with lightning that damages anything it hits. Weather cuts how far bots can see you.
- **Minimap** in the corner (rotates with you, shows bots within scanner range) and a **tactical map on M**.
- About 220 searchable containers and guarded locked crates are spread across the map (see Loot below).

**Tune it** in `data/maps.json`: map size, districts, building and cover counts, enemy rosters per zone, rival pilots, alert waves, extracts, weather and death rules. Module interfaces are in `docs/deployment-interfaces.md`.

### Raid events and terminals

Every Rustfield run schedules **2 to 4 live events** from the run seed, announced on a banner and marked on the minimap and tactical map:

- **Supply Drop**: a pod falls on a smoke trail and lands with a flare. Bots and rival pilots converge. Hold **E** to open it for better-tier loot.
- **Scrap Hauler**: an armored convoy drives a road route between districts with escorts. Destroy it to spill containers and a locked crate before it leaves the map.
- **Magnetic Storm**: a storm zone where wrecks give double salvage, the minimap is jammed and lightning strikes.
- **Bounty Mark**: a named elite. Kill it for near-mint parts and bonus Credits paid when you extract.
- **Lockdown Vault**: hack its terminals to open a vault full of loot, then deal with the guards.

**Hackable terminals** stand beside building doors in every district. Hold **E** (or gamepad **A**) to jack in, then press E / A when the sweeping marker crosses a lit cell: three hits win. A miss raises the alert, three misses lock the terminal out, and taking damage breaks the link. Rewards: reveal nearby loot on the minimap, shut down nearby bots, call a Red Yard lift without a flare, or open a cache. The LAST RUN report lists the events you completed. Design and interfaces: [docs/events.md](docs/events.md); tuning in `data/events.json`.

| Supply drop, hauler convoy and hacking | Hacking overlay |
|---|---|
| ![Events](docs/screenshots/events.png) | ![Hacking](docs/screenshots/hacking.png) |

### Rival nemeses

Red Yard rival pilots are now **persistent characters** with generated callsigns (like "Tamsin Ashollow" or "Captain Bellows"), an emblem colour, a rank (1 to 5), a build that upgrades with rank, and a trait that tunes their AI: **Ambusher** (camps extract lifts), **Scavenger** (loots, avoids fights), **Hunter** (tracks you through gate scans) and **Duelist** (closes in with melee arms).

- **Get killed by a rival in the Red Yard** and they become your **nemesis**: they rank up and take your best lost part, the actual part with its condition and upgrades. You see it fitted on their robot next time.
- **Nemeses come back** in later Red Yard runs with priority (higher chance per grudge, earlier link-in) and are announced: "Tamsin Ashollow has linked in. They're carrying your Ion Laser." Their name tag shows NEMESIS, a red ring marks them, and they taunt you in the log.
- **Kill them** and their wreck holds your stolen parts. Strip them and extract to get them back, plus a **Credits bounty that scales with rank**, paid only if you extract. The nemesis drops a rank and loses the grudge. After 3 defeats they retire.
- **Kill any rival** and there's a chance they come back with a **revenge** grudge (Hunters are the most likely).
- The **Wanted board** on the back wall of your Base shows posters of your top nemeses: portrait, callsign, rank, trait, what they stole and their bounty. LAST RUN adds a "Nemesis" line when one is involved.

Design and interfaces: [docs/nemesis.md](docs/nemesis.md); tuning in `data/nemesis.json`.

![A nemesis links in carrying your parts](docs/screenshots/nemesis.png)

### Grid inventory and attachments

Press **Tab** in a run (or **INVENTORY** in the mech bay) for an extraction-style inventory: your robot with every equipped part and its mod sockets on the left, a grid on the right. In a run the grid is your cargo bag, sized from the chassis cargo stat; parts, valuables and mods each take cells, and you can rearrange, rotate and drop them. In the bay the grid is your stash, and you can equip parts straight from it. 18 attachments (muzzles, optics, feeds, edges, grips, plating, drives, regulators) mount on parts and change their stats. Mods found in a run are only secured when you extract. Details: [docs/inventory.md](docs/inventory.md).

| In a run | In the mech bay |
|---|---|
| ![Run](docs/screenshots/inventory-run.png) | ![Garage](docs/screenshots/inventory-garage.png) |

### Gadget belt

Take up to 4 stacks of consumable gadgets into a run. Each use spends one. If the link is severed you lose the whole belt with the haul; anything left when you extract stays on the belt. Junkyard bots deploy without the belt, so a junk run never costs you gadgets. Thrown gadgets show a trajectory arc and landing ring while you hold the key, and fly when you release it.

| Gadget | Use | Effect |
|---|---|---|
| Patch Nanites | Instant | Repairs your most damaged part over 4 s |
| Cryo Flask | Instant | Dumps all heat, ends an overheat shutdown |
| Murk Canister | Thrown | Smoke cloud that bots can't see through (13 s) |
| Arc Snare | Thrown | Stuns bots in the radius: they can't move or fire |
| Shrapnel Puck | Thrown | Explosive damage and knockback (walls give cover) |
| Lure Beacon | Thrown | Fake contact noise that pulls patrols over to look |
| Clamp Mine | Placed | Arms after 1.2 s and blows when a hostile robot steps close |
| Sentry Pod | Placed | Small turret that shoots hostiles for 20 s |

Set the belt in the mech bay with **GADGETS** on the top bar. You can buy gadgets with Credits or craft them with Scrap, then load them into the 4 slots. A new pilot starts with 2 Patch Nanites, 2 Shrapnel Pucks and a Murk Canister. Rival pilots carry one smoke canister and throw it when they run. Tune everything in `data/gadgets.json`. Design and interfaces: [docs/gadgets.md](docs/gadgets.md).

![Gadgets](docs/screenshots/gadgets.png)

### Core abilities (Overdrive)

Every core part grants one active ability. Press **C** (gamepad: **View/Back**) in a run. The core's tooltip in the mech bay shows which one you get, and a widget left of the heat bar shows the cooldown. Cheap cores get weaker versions (60% for a Junk Cell up to 130% for a relic core).

| Ability | Cores | Effect |
|---|---|---|
| Bulwark | Battery, Glacier | Front dome that soaks 140 damage for 5 s |
| Overclock | Overclock, Redline | 6 s of faster fire and movement, but heat counts double |
| Phase Step | Ion Lattice | Blink about 11 m toward where you're moving. Walls stop it |
| Shock Pulse | Dynamo Cell, Stormheart | Knocks back and staggers robots within 9 m |
| Echo Ping | Reactor | Shows every bot within 80 m through walls and on the minimap for 8 s, but they hear it |
| Mend Field | The Sunken Star | Repair ring that heals you and your companion |
| Scrap Magnet | Junk Cell, Scrapheap Generator | Pulls loose parts to you and wreck scrap into your cargo |
| Heat Purge | Furnace Heart | Dumps all heat (even when overheated) as a burning cone |

Red Yard elites put up a Bulwark when hurt, the Vault Warden pulses you when you get close, and rival pilots blink away when they run. New cores get an ability from their family, risk or tier. Tune everything in `data/abilities.json`. Details: [docs/abilities.md](docs/abilities.md).

![Core abilities](docs/screenshots/abilities.png)

### Loot

- **Six rarity tiers** (Junk, Scrap, Standard, Refined, Prototype, Relic) with rarity-coloured pickups. Higher tiers roll **affixes** that modify a part's stats, and each part instance keeps its own condition and affixes.
- **Searchable containers** across the map: duffel bags, field packs, cardboard boxes, supply crates, toolboxes, lockers, server racks, wall safes and scrap heaps. Searching takes time and raises the alert level.
- **Locked crates** come in five rarities: Rust (green), Steel (blue), Cipher (purple), Encrypted (orange) and Null (red). They sit in guarded spots. Carrying one slows you down and takes up an arm. Drop it with **G** to fight. Extract with it, then open it at base with a cracking tool of equal or higher tier (Pry Bar, Arc Cutter, Cipher Spike, Codebreaker, Null Key).
- **Wreck pockets:** destroyed bots can carry bonus parts and valuables on top of their own parts.
- **Salvage Bay** (in the mech bay): a vault for crates, crate opening with a reveal, selling valuables and spare parts for Credits, breaking parts down for Scrap, crafting and buying cracking tools, and buying vault slots.

### Pilot progression

Your pilot levels up across runs. Open the **Pilot screen** from the **Neural Link terminal** in your Base (east wall by the door) or the **PILOT** button in the mech bay's top bar.

![Pilot screen](docs/screenshots/pilot.png)

- **Pilot XP, levels 1-30.** XP comes from kills (rogue bot 25, Red Yard elite 60, rival pilot 250, Vault Warden 400), containers searched (12-35 by kind), parts in your cargo (20 + 10 per tier), locked crates extracted (120 per tier), time linked, and +150 for extracting. Visiting the Red Yard multiplies the run by 1.5. You bank the full amount on extract and 35% when the link is severed. Reaching level 30 takes roughly 140k XP.
- **Run debrief.** Back in the mech bay a breakdown tallies every XP line, any challenges paid, and fills the XP bar. A toast pops on each level-up.
- **Neural Link perk tree.** 1 point per level, 18 perks in 3 branches (Frame & Survival, Weapons & Heat, Scavenging & Stealth). Most have 2-3 ranks, need a parent perk, and each branch ends in a capstone that needs 6 points in the branch (Last Stand, Cold Start, Ghost Protocol). Perks change real numbers: damage taken, part health, dash cooldown, run wear, extract channel time, heat dissipation and generation, weapon damage, intact-salvage chance, strip/search/lift speed, search noise, cargo, scanner range, wreck Scrap, gate scan time. Click a node to see now/next values; double-click or **UNLOCK** to buy. **Respec** refunds every point for Credits (150 + 20 per point).
- **Daily challenges.** 3 run challenges a day from a pool of 12, picked by date. They track live (a log line and banner when one completes) and pay XP and Credits when the run ends. They are separate from the Vendor Row contract board.

Tune everything in `data/progression.json`. Details: [docs/progression.md](docs/progression.md).

### One economy

Credits, Chips and Fame live in one ledger (`HubState`) shared by the Salvage Bay, vendors, arena and casino. Scrap comes from raids and pays for crafting and repairs. All gambling uses Chips bought with in-game Credits. There is no real money anywhere.

## 7. Tests

Every system has a headless test scene that prints PASS or FAIL for each check and exits with a non-zero code on any failure. CI runs all of them on every push to `demo` and on every pull request.

```bash
# Run everything (about 5 minutes)
tests/run_all.sh /path/to/godot

# Or one suite at a time
godot --headless --path . res://tests/flow_test.tscn    # end-to-end: hub → rig → garage → Rustfield → garage → hub
```

| Suite | Covers |
|---|---|
| `flow_test` | The integrated demo loop through the real main scene |
| `smoke_test` | Core combat, salvage, extraction and death rules (classic yard) |
| `hub_test` | Hub city, vendors, arena, casino, arcade, contracts (405 checks) |
| `builder_test`, `garage_test`, `companion_test` | Part catalog, mech bay UI, workshop, companion logic chips |
| `deploy_test`, `world_gen_test`, `director_test`, `weather_test`, `minimap_test` | Rustfield map, zones, enemies and rivals, weather, minimap |
| `loot_test`, `loot_world_test`, `salvage_test` | Drop tables, containers, crates, Salvage Bay |
| `events_test` | Raid events, terminals, hacking minigame, run report |
| `progression_test` | Pilot XP curve, XP from a real Rustfield run, death fraction, perk rules and every perk's effect, daily challenges, saves, Pilot screen from hub and mech bay |
| `inventory_test` | Grid bag, footprints, attachments, stash saves, cargo grid in a run, both inventory screens |
| `nemesis_test` | Callsigns (deterministic, unique), roster save/load (and old saves), trait AI hooks, a real Red Yard run: rival kills you and steals the actual part, nemesis returns announced with it fitted, kill them and recover it, bounty paid only on extract, revenge, retirement, Wanted board in the Base |
| `gadgets_test` | Gadget data, belt save/load (and old saves), every gadget effect, garage panel, a scripted run with keys (lost on death, kept on extract) |
| `abilities_test` | Core ability data and core mapping (with fallbacks), every ability's effect on real robots, cooldowns and heat gate, AI use (elites, boss, rivals), garage tooltip, a scripted run with the C key (112 checks) |

## How it's built

```
scripts/main.gd          Scene router: hub, garage (mech bay), yard (Rustfield), yard_classic
scripts/autoload/        PartDB (parts), GameState (stash, loadout, Scrap, runs),
                         HubState (pilot, Credits/Chips/Fame ledger), LootVault (vault, tools, valuables)
scripts/hub/             Overworld: Base, Plaza, arena, casino, vendors, arcade, NPCs
scripts/garage/, builder/, companion/   Mech bay UI, build math, workshop, companion logic chips
scripts/deploy/          Rustfield: world gen, weather, enemy director, AI rivals, minimap, extracts
scripts/loot/            Drop tables, containers, locked crates, Salvage Bay
scripts/events/          Raid events director, event types, hackable terminals, hacking overlay
scripts/inventory/       Grid inventory (cargo bag, stash), attachments, inventory screen
scripts/gadgets/         Gadget belt: data, belt rules, effects and VFX, HUD widget, garage panel
scripts/abilities/       Core abilities (Overdrive): data, effects and VFX, AI use, HUD widget
scripts/nemesis/         Rival nemeses: persistent rival roster, per-run hooks (steals, bounties), Wanted board
scripts/progression/     Pilot XP and levels, perk tree (Perks helper), daily challenges, run tracker, Pilot screen
scripts/robot/           Shared robot: per-part damage, heat, weapons, wrecks, player and AI
scripts/yard/, ui/       Classic small yard (used by smoke_test) and the in-run HUD
data/                    All tuning numbers
tests/                   One headless test scene per system, plus run_all.sh
```

Scenes are built from code, so the editor shows an empty `main.tscn`. Press **F5** to play.

## Design docs

- Robot builder interfaces: [docs/robot-builder.md](docs/robot-builder.md)
- Deployment interfaces: [docs/deployment-interfaces.md](docs/deployment-interfaces.md)
- Grid inventory and attachments: [docs/inventory.md](docs/inventory.md)
- Raid events and terminals: [docs/events.md](docs/events.md)
- Pilot progression: [docs/progression.md](docs/progression.md)
- Gadget belt: [docs/gadgets.md](docs/gadgets.md)
- Core abilities: [docs/abilities.md](docs/abilities.md)
- Rival nemeses: [docs/nemesis.md](docs/nemesis.md)
- All tuning data lives in `data/` (`parts.json`, `builder/`, `maps.json`, `loot.json`, `progression.json`, `gadgets.json`, `abilities.json`, `events.json`, `nemesis.json`, `hub/`)
