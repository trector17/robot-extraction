# Scrapline Foundry

A robot extraction game built in **Godot 4.8**. You play a human pilot who walks a living hub city, then puts on a headset to remote-pilot a robot you built from salvaged parts into a huge, hostile scrapyard. Get back out alive and you keep everything you carried.

## Quick playtest (Windows)

### [⬇ Download the game](https://github.com/trector17/robot-extraction/releases/latest/download/Scrapline-Windows.zip)

1. Click the link above to get **Scrapline-Windows.zip**. You don't need Godot or a GitHub account.
2. Right-click the zip and choose **Extract All**.
3. Double-click **Scrapline.exe** and play.

If Windows says it protected your PC, click **More info**, then **Run anyway**. The game isn't code-signed, so Windows doesn't recognise it yet.

Pick **Career** to start with 750 credits or **Free Play** to experiment with a funded workshop. Your progress saves on your own PC in `%APPDATA%\Scrapline Foundry`.

> Don't use the green **Code → Download ZIP** button to play. That is the source code, not the game.

**The loop:** walk out of the public Pilot Bay → sit in a link pod → build your bot in the mech bay → link in to Rustfield → fight, loot buildings and containers, strip wrecks, haul crates → extract before the raid clock closes the exits (or lose the haul) → unplug and walk the hub: crack crates at the Pilot Bay crate counter, sell parts and valuables at Gearhead's on Vendor Row → spend Credits on parts, Ring fights, the casino and the arcade, and earn Fame, a rank you keep.

| Plaza people | Container Port | The vault |
|---|---|---|
| ![People in the Plaza](docs/release-notes/2026-12-25c/plaza-people.jpg) | ![A container in the Container Port](docs/release-notes/2026-12-25c/container-port.jpg) | ![The vault opening](docs/release-notes/2026-12-25c/vault-open.jpg) |

## What's new in the latest build

Every playtest build has player-facing notes with screenshots in [docs/release-notes/](docs/release-notes/). The most recent (Dec 25, third build):

- **Dec 25, third build: everything since the first Dec 25 build** ([notes](docs/release-notes/2026-12-25c/NOTES.md)): a vault you open with a four-digit code found on a loot slip, hub people and shopkeepers on the new pilot body, real surface textures (lighter shaders on Medium), ten shipping container designs, real car wrecks, tyres and barrels, robots that tilt on hills, fewer signs, and no noodle stand. No frame rates measured on a real graphics card yet.
- **Dec 25: everything so far** ([notes](docs/release-notes/2026-12-25/NOTES.md)): your pilot is built from new pieces (new body, jacket or hoodie, trousers, boots, gloves, swept hair, visor headset, Slim and Broad widths), hub streets and rooms have more detail, Rustfield is weathered (Pike Street, Scrap Hills, river crossings, 45 routes), raid enemies have real heads, and raid fights run smoother.
- **Wire board in the Plaza** ([notes](docs/release-notes/2026-12-24c/NOTES.md)): read today's Scrapline Wire again any time at the board on the Plaza notice wall. A lamp shows unread (amber) or read (green).
- **Pilot body when sitting and talking, and solid Rustfield props** ([notes](docs/release-notes/2026-12-24b/NOTES.md)): your pilot keeps the new body on benches, in the link rig and in conversations, and the forklift, containers and other big props now block you, bots and shots.
- **New pilot body** ([notes](docs/release-notes/2026-12-24/NOTES.md)): your own pilot in the hub now wears the detailed pilot model (skin, jacket and hair colour carry over; most other creator options do not show on it yet).
- **District art** ([notes](docs/release-notes/2026-12-23d/NOTES.md)): 31 new models ship in the game: machinery and fittings across the eight Rustfield districts, and crew and fixtures in the hub. The download is now about 246 MB.
- **Flashlight and raid fixes** ([notes](docs/release-notes/2026-12-23e/NOTES.md)): a flashlight (T) for night raids, roofs and upper floors that stay up, melee that needs range, survey terminals that reveal containers, Return to main menu, and smaller raid text.
- **Art and display** ([notes](docs/release-notes/2026-12-23c/NOTES.md)): five redesigned parts, more Rustfield detail, new pilot, technician and mechanic characters in the Plaza, and display settings (resolution, FXAA or SMAA).
- **Lag fixes** ([notes](docs/release-notes/2026-12-23b/NOTES.md)): faster hub load, the Pilot Bay culls what you can't see, and the raid HUD and minimap only redraw when something changes.
- **New part models** ([notes](docs/release-notes/2026-12-23/NOTES.md)): all 240 catalog parts are real 3D models, plus weapon effects (pierce, chain, shred, EMP), robot fixes and a 50-bot cap on the big maps.

![People in the Plaza](docs/release-notes/2026-12-25c/plaza-people.jpg)

![A Vendor Row shopkeeper](docs/release-notes/2026-12-25c/shopkeeper.jpg)

![The Container Port yard](docs/release-notes/2026-12-25c/container-yard.jpg)

## First steps

Register a pilot and use **E** at a free link pod. In the mech bay, choose **Inspect** and drag to turn the robot or scroll to zoom. Deploy to Rustfield, use **V** for drone view and open **M** to cycle through available exits with **B**.

---

## Controls

**In the hub (as the pilot)**

| Action | Input |
|---|---|
| Walk / run | W A S D / Shift |
| Look | Mouse |
| Use (doors, vendors, tables, link pods) | E |
| Close a window / free the mouse | Esc |

**In a deployment (as the robot)**

You see through the robot's optics (headset view) by default. Press **V** (or **Y** on a gamepad) for the third-person drone feed.

| Action | Keyboard / mouse | Gamepad |
|---|---|---|
| Move | W A S D | Left stick |
| Aim / look | Mouse | Right stick (light aim friction near enemies) |
| Fire left / right arm | Left / right mouse | LT / RT |
| Heavy melee (fist, club, hammer) | Hold fire to charge, release to swing | Same |
| Boost (hold, adds heat) | Shift | LB |
| Boost dash (22 heat, 1.2 s cooldown). The first 0.12 s grazes: hits pass through, refund heat and charge Overdrive | Space | X |
| Guard with a melee arm (blocks 60% melee, 25% kinetic from the front; a hit right after raising it is parried and staggers the attacker) | Ctrl (hold) | LT + RT (hold both) |
| Vent heat (no firing, +25% damage taken while venting) | R | B |
| Switch headset / drone camera | V | Y |
| Pick up a part | E (tap) | A |
| Loot a wreck (opens the loot window) | E (tap) | A |
| Loot window: take an item | Items start as grey "?" boxes and are searched one at a time; once one is revealed, double-click it (straight into your bag if there's room) | A, then A on a bag cell |
| Loot window: drop a bag item | Select it, then DROP or G, or drag it out of the window (drag it onto the container to stash it) | — |
| Inventory / loot window: move an item | Press and drag it (a plain click only selects) | A pick up, A put down |
| Search a container (opens the loot window) | E (tap) | A |
| Lift a locked crate | E (hold) | A (hold) |
| Drop a carried crate | G | R3 (right stick click) |
| Run log history (hold) | L | L3 (left stick click) |
| Flashlight on / off (battery drains while lit, refills while off; a lit beam is seen from farther in the dark) | T | hold View + R3 |
| Show the raid clock and exits for 10 s | Left Alt | L3 (with the run log) |
| Zoom in / out (needs a working gun arm with an Optic mod) | Wheel up / down | — |
| Inventory (cargo grid, mods) | Tab or I | D-pad down |
| Tactical map | M | D-pad up |
| Mission tracker: full checklist (missions tracked in the mech bay MISSIONS screen) | J | open the tactical map (D-pad up) |
| Use gadget in belt slot 1-4 (hold to aim a throw, release to throw) | 1 / 2 / 3 / 4 | Hold View + D-pad up / right / down / left |
| Select next gadget / previous | Q | D-pad right / D-pad left |
| Use the selected gadget (hold to aim, release to throw) | F | RB |
| Core ability (Overdrive; Phase Step goes where you're moving) | C | View / Back (tap) |
| Free the mouse cursor | Esc (click the game to recapture) | Start |

**Gamepad.** Every pad button has one job. View is also a modifier: hold it and press a D-pad direction to use gadget slot 1-4 (up, right, down, left), or tap it for the core ability (on a pad the ability fires when you let go of View). Inside the inventory and the loot window the pad drives a grid cursor: D-pad or left stick moves it, **A** picks up and puts down, **X** quick-moves (send across, wear a part, mount a mod), **Y** rotates the held item or opens a chassis hold, **LB / RB** jump between grids, **View** takes all (loot window) or drops the item (inventory), and **B** cancels, then closes. The mech bay and the pause menu follow the D-pad / left stick too (A select, B back, X on a stash part opens the workshop, LB / RB switch settings tabs). Pad buttons can be rebound under Settings > Controls > Gamepad. The full pad layout is in `data/mechanics/controls.json` (`pad_layout`).

The controls line at the bottom right of the raid HUD is built from your current bindings (Settings > Controls) and switches to pad button names when you use a gamepad. It lists what you can do right now (loot a wreck, drop a crate, use a gadget, fire your ready core ability) and hides while a window, the map or the pause menu is open.

**Found a bug?** Press **F8** on any screen (gamepad: hold View/Back and press Start). The game saves a bug report folder to `user://bug_reports/<date_time>/` with a screenshot, the build stamp, where you were, the last 200 log lines, recent errors, your settings and a copy of your saves, and shows the folder path. **Shift+F8** opens the folder. Nothing is uploaded: zip the folder and attach it. The build stamp (version, commit, build date, economy profile) is in the bottom-right of the pause menu; Esc > Settings > Gameplay > Show build stamp also puts it faintly in the corner in-game.

Tuning for camera, sensitivity, dash and per-locomotion momentum is in `data/mechanics/controls.json`. Weapon behaviour numbers are in `data/mechanics/weapons.json`, and enemy AI numbers are in `data/mechanics/ai.json`.

## Your first hour

1. **Register.** A new pilot enters the Pilot Registry: pick your callsign and look. You then stand in the public **Pilot Bay**, the starter hangar south-east of the Plaza. New pilots don't have a Base of their own yet. The bay PA tells you to sit in a link pod, and the **FIRST SHIFT** board above the pods (press **E** on the floor plate under it to read it close) walks you through the loop: link in, loot, extract, crack a crate at the counter, sell at Gearhead's, reach level 5 and buy a home lot. A cyan holo-marker stands over the place to go next, and in a run the step shows on the HUD. Once you finish, the board keeps a **NEXT UNLOCK** line.
2. **Build.** Walk to the row of **link pods** along the south wall and press **E** on a free one (pods marked IN USE are taken by other pilots). You sit down, the visor drops, and the **mech bay** opens. Click a slot, pick a part from the stash, and watch the weight, power and heat budgets. The AI chip slot and your companion bot's logic chips are in here too. The Pilot Bay's shared frame fits parts up to **Standard** tier. A higher-tier part shows its lock: click it twice to **jury-rig** it one tier up, with its affixes off and its condition capped.
3. **Link in.** Pick a map with the **MAP** button (Rustfield to start; Smelter Row opens after 2 extracts), check the pre-deploy strip above **LINK IN**, then click **LINK IN**. You drop into the south end of the map. Press **M** for the map.
4. **Raid the Outer Yard.** Drive into a town and enter a building (its roof hides). **Tap E** on bags, boxes, lockers and safes to open them; what's inside is searched item by item in the loot window. Fight rogue bot squads, and saw parts off to get them intact. Strip the wrecks. You can wear parts you find straight away from the inventory (**Tab**).
5. **Watch the raid clock.** A raid lasts **30 minutes** (press **Left Alt** to see the timer for 10 seconds). The three Outer Yard beacons go dark one by one at 20, 15 and 10 minutes left, in a random order each run, each with a 60 s warning. After the last one closes, only Red Yard lifts can get you out. At 0:00 the link is severed.
6. **Extract.** Stand on an open green Outer Yard beacon for 5 seconds. You wake up in the mech bay, and **LAST RUN** lists what you banked, the XP you earned and any **Fame**.
7. **Unplug.** Click **Unplug: back to the Pilot Bay**. Take locked crates to the **crate counter** on the Pilot Bay's north wall: the clerk cracks any tier for a fee, and much less if you carry a cracking tool that fits. Then follow the coloured floor lines from the **Plaza directory** board outside the roller door.
8. **Sell and spend.** **Gearhead's** on **Vendor Row** buys parts, valuables and collection sets at full price, one copy at a time, so you choose exactly what goes. (The **Salvage Bay** in the mech bay is a remote fence that pays 60%.) Buy parts at Gearhead's, Red Yard supplies at the Quartermaster, enter a **Ranked Ring** fight, bet Chips at the casino, or play the arcade.
9. **Go big.** Link in again and head north through a gate into the **Red Yard**. It has elite bots, AI rival pilots, a boss and the best crates. The gates are **one way**: once you are 3 m past the shutter you are committed and must leave by a Red Yard lift, which you call in and hold for 60 seconds. If you die there, you lose your equipped parts too, except the parts you tag with **Recall Tags** (pick them in the mech bay).
10. **Broke?** **Deploy free Junkyard Bot** in the mech bay always works. It costs nothing, never loses anything, and keeps whatever it extracts.
11. **Move out.** At pilot level 5, buy a home lot (2,500 Credits + 200 Scrap) at the **HOME PIPE** kiosk by the Base window on the Plaza. Your own **Base** comes with a link rig, a Robot Assembly that fits Refined parts (later marks fit Legendary and Mystic), a mirror, and room to build more stations, such as a Workbench that cracks crates free with your own tools.

**Go back for your wreck.** When the link is severed (death, the raid clock, quitting or a crash), your bot's wreck stays where it fell, with most of the parts the zone rule took and about half the haul and Scrap. It's marked on the mech bay map card and on the in-run map (M), with a recovery beacon beside it. Link into that map within 2 runs to strip it again; scavengers take a part each run you leave it. Recall-tagged parts came home, so they aren't in it, and junkyard bot runs leave no wreck. Tuning: `data/mechanics/wreck_recovery.json`.

**Quitting mid-run counts as a severed link.** Quitting to desktop, closing the window or a crash during a run applies that zone's death rule: in the Outer Yard you lose the haul, in the Red Yard you also lose your equipped parts. The pause menu warns you first.

## What's in the demo

### The overworld hub

Choose a profile at the title screen to enter the hub. You play a human pilot who walks the shared **Plaza** and the venues around it. New pilots work out of the public **Pilot Bay**: press **E** on a free link pod to open the mech bay and deploy. **Unplug** in the mech bay takes the headset off and walks you back out: to the Pilot Bay, or to your Base once you own one. At pilot level 5 you can buy a private **Base** (a home lot) and deploy from your own link rig instead.

Finding your way: the **Plaza directory** board on the Base's east wall, right outside the Pilot Bay roller door, lists every venue. Coloured lines painted on the floor run from the roller door to each entrance: red to The Ring, pink to the casino, amber to Vendor Row, green to the arcade. Cyan arrows lead back to the Pilot Bay.

| Pilot Bay | Plaza | Lucky Bolt Casino |
|---|---|---|
| ![Pilot Bay](docs/release-notes/2026-12-23b/pilot-bay.jpg) | ![Plaza](docs/release-notes/2026-12-25c/plaza-people.jpg) | ![Casino](docs/release-notes/2026-12-23b/neon-strip.jpg) |
| ![The Ring](docs/release-notes/2026-12-23b/the-ring.jpg) | ![Market Street](docs/release-notes/2026-12-23b/market-street.jpg) | ![Relay bench](docs/release-notes/2026-12-23d/pilot-bay.jpg) |

| Place | What you can do |
|---|---|
| Pilot Bay (south-east) | Where new pilots spawn. 8 public link pods (build and deploy), the shared assembly frame (parts up to Standard tier), the crate counter (cracks every crate tier for a Credits fee, much less with your own tool), the home lot board |
| Plaza | Directory board and floor guide lines, statue of the Brass Tusk, billboard and news ticker, a crowd of pilots, 5 named NPCs with tips, the HOME PIPE kiosk (home lots from level 5) |
| The Ring (north) | Ranked Ring fights (25 Cr entry, wins pay Credits and Fame): choose SIM BOUT or PILOT (you fly it) before the rival is drawn from your rating band. Your Fame rank sets your division. Watch live with 3 cameras, replay shelf, bet Chips on exhibition fights at the bookie's booth. Parts are never lost in the Ring |
| Lucky Bolt Casino (west) | Cashier (Credits to Chips), 2 blackjack tables, roulette, 4 slot machines, bar. Session timer and net win/loss shown inside |
| Vendor Row (east) | Gearhead's Salvage (buy parts; sell parts, valuables and collection sets at full price), Scrap Exchange, Job Board, Quartermaster (Red Yard supplies, crates and keys by Fame rank), Threadbare Tailor (fitting room: try cosmetics on a copy of your pilot on a turntable, then buy and wear), Rust Ramen |
| Neon Nook Arcade (east) | 3 original minigames (Scrap Stacker, Rivet Rush, Core Breach), tickets and prize counter, claw machine |
| Base (home lot, level 5+) | Your own link rig, robot hangar with the Robot Assembly (higher marks fit higher tiers), mirror (change your look), Wanted board, Neural Link terminal, run board, and stations you build: Workbench (crack crates free with your own tools), Bunk, Recycler, Repair Dock and more |

Hub controls: **WASD** walk, **Shift** run, **mouse** look, **E** use, **Esc** close a window or free the mouse.

All gambling uses Chips bought with in-game Credits. A new pilot on the Real economy profile starts with 750 Credits. Hub progress (look, Credits, Chips, Fame, home base) saves to `user://scrapline_hub.json`, separate from the raid save.

### Graphics and display

Settings (Esc) has four graphics presets: **Low, Medium (the default), High and Ultra**. Heavy effects such as bounce light, volumetric fog and the best shadows are Ultra only, and the game quietly lowers the preset if the frame rate stays low and you did not pick it. You can also pick a **resolution** and **FXAA or SMAA** edge smoothing. Part models, the Plaza crowd and the Rustfield yard are covered in the [latest release notes](docs/release-notes/2026-12-23c/NOTES.md).

### Robot builder (the garage)

The garage is a full mech bay: 240 parts across 6 slots, each a real 3D model, (chassis, locomotion, two arms, core and an AI chip), unique parts with condition, fusion stars and refine levels, 8 part families with 2, 3 and 4-piece set bonuses, a workshop (repair, fuse, refine, break down, fabricate, research) and a companion bot you program with IF/THEN logic chips. Design and interfaces: [docs/robot-builder.md](docs/robot-builder.md).

### Deployment: Rustfield

**LINK IN** now drops you into the full Rustfield deployment (`scripts/deploy/`). The original small Outer Yard is still in the code as `yard_classic` and is what `tests/smoke_test.tscn` runs.

| Rustfield yard | Vault Works (Red Yard) | Raid HUD and minimap (M opens the tactical map) |
|---|---|---|
| ![Container Port](docs/release-notes/2026-12-25c/container-port.jpg) | ![Vault Works](docs/release-notes/2026-12-25c/vault-open.jpg) | ![Raid HUD](docs/release-notes/2026-12-22/raid-hud.jpg) |

**What's in a run**

- **A 480 x 480 m map** with 8 districts (Rust Town, Container Port, Scrap Hills, Old Foundry, Pike Street, and in the Red Yard: Vault Works, Redline Row, Crusher Heap), roads, cranes, smokestacks and 44 buildings you can drive into. A building's roof hides while you're inside.
- **Two zones.** The south is the Outer Yard (PvE). The north third is the **Red Yard** (PvP zone), walled off with 3 gates. Its gates are **one way**: hold **E** at a gate to unseal it (a sign and a banner warn you first), and it seals behind you. Once inside, the only way out is a Red Yard lift.
- **Up to 50 rogue bots at a time** (a cap on the big maps) in squads that patrol between districts. Red Yard bots are elites, and a **Vault Warden boss** guards Vault Works. Bots far from you sleep to save CPU.
- **AI rival pilots** stand in for other players in the Red Yard until online play exists. They link in over time, loot wrecks and containers, call in extracts, ambush your extract, and fight rogue bots and each other. Their wreck holds their parts and everything they carried. Even rank-1 rivals run Standard-tier builds, and some are Jackpot carriers (gold glint) whose wreck holds a Refined-or-better part under a gold beacon.
- **Alert level.** Gunfire, kills and extract flares raise it. At 40%, 70% and 95% reinforcement waves arrive.
- **Raid clock.** Every raid lasts 30 minutes. The three Outer Yard beacons close for good at 20, 15 and 10 minutes left, in a random order each run, each with a 60 s warning (banner, amber beam, flashing HUD pip). With all three dark, only Red Yard lifts can extract: go through a gate. At 2:00 the link starts failing, and at 0:00 it is severed (the zone's death rule applies). Tune it under `raid_clock` in `data/maps.json`.
- **Extraction.** Open Outer Yard beacons take a 5 s hold. Red Yard lifts must be **called in**: stand on one to fire a flare that everyone sees, it opens after 60 s, and stays open for 30 s. A lift call that can't arrive before 0:00 is refused.
- **Death rules by zone.** In the Outer Yard you lose the haul and keep your equipped parts (worn). In the Red Yard you also lose your equipped parts, except the ones carrying a **Recall Tag** (you choose them in the mech bay). Junkyard bots never lose anything. Quitting, closing the game or crashing mid-run counts as a severed link and applies the same rule.
- **Weather and day/night.** Clear, overcast, rain (cools your bot faster), fog, dust storms (scanner degraded) and thunderstorms with lightning that damages anything it hits. Weather cuts how far bots can see you.
- **Minimap** in the bottom-left corner (rotates with you, shows bots within scanner range) and a **tactical map on M**.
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
| ![Events](docs/screenshots/events.jpg) | ![Hacking](docs/screenshots/hacking.jpg) |

### Rival nemeses

Red Yard rival pilots are now **persistent characters** with generated callsigns (like "Tamsin Ashollow" or "Captain Bellows"), an emblem colour, a rank (1 to 5), a build that upgrades with rank, and a trait that tunes their AI: **Ambusher** (camps extract lifts), **Scavenger** (loots, avoids fights), **Hunter** (tracks you through gate scans) and **Duelist** (closes in with melee arms).

- **Get killed by a rival in the Red Yard** and they become your **nemesis**: they rank up and take your best lost part, the actual part with its condition and upgrades. You see it fitted on their robot next time.
- **Nemeses come back** in later Red Yard runs with priority (higher chance per grudge, earlier link-in) and are announced: "Tamsin Ashollow has linked in. They're carrying your Ion Laser." Their name tag shows NEMESIS, a red ring marks them, and they taunt you in the log.
- **Kill them** and their wreck holds your stolen parts. Strip them and extract to get them back, plus a **Credits bounty that scales with rank**, paid only if you extract. The nemesis drops a rank and loses the grudge. After 3 defeats they retire.
- **Kill any rival** and there's a chance they come back with a **revenge** grudge (Hunters are the most likely).
- The **Wanted board** on the back wall of your Base (once you own a home) shows posters of your top nemeses: portrait, callsign, rank, trait, what they stole and their bounty. LAST RUN adds a "Nemesis" line when one is involved.

Design and interfaces: [docs/nemesis.md](docs/nemesis.md); tuning in `data/nemesis.json`.

![A nemesis links in carrying your parts](docs/screenshots/nemesis.jpg)

### Grid inventory and attachments

Press **Tab** in a run (or **INVENTORY** in the mech bay) for an extraction-style inventory: your robot with every equipped part and its mod sockets on the left, a grid on the right. In a run the grid is your cargo bag, sized from the chassis cargo stat; parts, valuables and mods each take cells, and you can rearrange, rotate and drop them. In the bay the grid is your stash, and you can equip parts straight from it. 18 attachments (muzzles, optics, feeds, edges, grips, plating, drives, regulators) mount on parts and change their stats. Mods found in a run are only secured when you extract. Details: [docs/inventory.md](docs/inventory.md).

| In a run | In the mech bay |
|---|---|
| ![Run](docs/screenshots/inventory-run.jpg) | ![Garage](docs/screenshots/inventory-garage.jpg) |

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

The table shows the starter set; eleven stronger gadgets (tiers 3 to 6) only turn up as loot, listed in [docs/gadgets.md](docs/gadgets.md). Set the belt in the mech bay with **GADGETS** on the top bar. You can buy gadgets with Credits or craft them with Scrap, then load them into the 4 slots. A new pilot starts with 2 Patch Nanites, 2 Shrapnel Pucks and a Murk Canister. Rival pilots carry one smoke canister and throw it when they run. Tune everything in `data/gadgets.json`. Design and interfaces: [docs/gadgets.md](docs/gadgets.md).

![Gadgets](docs/screenshots/gadgets.jpg)

### Core abilities (Overdrive)

Every core part grants one active ability. Press **C** (gamepad: tap **View/Back**) in a run. The core's tooltip in the mech bay shows which one you get, and a widget left of the heat bar shows the cooldown. Cheap cores get weaker versions (60% for a Junk Cell up to 130% for a Mystic core).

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

![Core abilities](docs/screenshots/abilities.jpg)

### Loot

- **Seven rarity tiers** (Junk grey, Scrap white, Standard green, Refined blue, Elite purple, Legendary orange, Mystic red) with rarity-coloured pickups. Higher tiers roll **affixes** that modify a part's stats, and each part instance keeps its own condition and affixes.
- **Searchable containers** across the map: duffel bags, field packs, cardboard boxes, supply crates, toolboxes, lockers, server racks, wall safes and scrap heaps. Tap E to open one (it raises the alert level); the loot window then searches its contents one item at a time, rarer items taking longer. Nothing ever spills on the ground: what doesn't fit in your bag stays inside to take later.
- **Locked crates** come in five rarities: Rust (green), Steel (blue), Cipher (purple), Encrypted (orange) and Null (red). They sit in guarded spots. Carrying one slows you down and takes up an arm. Drop it with **G** to fight. Extract with it, then have it cracked at the **Pilot Bay crate counter** (any tier, for a fee; the fee drops a lot if you carry the tool for that tier) or, once you own a home, at your **Workbench** for free with your own tool of the same tier (Pry Bar for Rust, Arc Cutter for Steel, Cipher Spike for Cipher, Codebreaker for Encrypted, Null Key for Null; a tool never opens a crate of another tier).
- **Wreck pockets:** destroyed bots can carry bonus parts and valuables on top of their own parts.
- **Selling.** **Gearhead's** on Vendor Row is the full-price buyer: parts (one copy at a time, priced by condition, refine, stars and affixes), valuables and collection sets. The **Salvage Bay** in the mech bay is a remote fence that pays 60% of that. It also shows your crate vault (and where each crate can be cracked), crafts and sells cracking tools, and sells vault slots. Break parts down for Scrap at the Workshop or Recycler (one price everywhere).

### Pilot progression

Your pilot levels up across runs. Open the **Pilot screen** with the **PILOT** button in the mech bay's top bar, or, once you own a home, from the **Neural Link terminal** in your Base (east wall by the door).

![Pilot screen](docs/screenshots/pilot.jpg)

- **Pilot XP, levels 1-30.** XP comes from kills (rogue bot 25, Red Yard elite 60, rival pilot 250, Vault Warden 400), containers searched (12-35 by kind), parts in your cargo (20 + 10 per tier), locked crates extracted (120 per tier), time linked, and +150 for extracting. Visiting the Red Yard multiplies the run by 1.5. You bank the full amount on extract and 35% when the link is severed. Reaching level 30 takes roughly 140k XP.
- **Run debrief.** Back in the mech bay a breakdown tallies every XP line, names any finished jobs, and fills the XP bar. A toast pops on each level-up.
- **Neural Link perk tree.** 1 point per level, 21 perks in 3 branches of 7 (Frame & Survival, Weapons & Heat, Scavenging & Stealth). Most have 2-3 ranks, need a parent perk, and each branch has a capstone that needs 6 points in the branch (Last Stand, Cold Start, Ghost Protocol). Below each capstone sits a **keystone** (Bulwark Core, Overdrive Link, Pack Rat): a strong bonus with a drawback, and you can link only one at a time. Perks change real numbers: damage taken, part health, dash cooldown, run wear, extract channel time, heat dissipation and generation, weapon damage, intact-salvage chance, strip/search/lift speed, search noise, cargo, scanner range, wreck Scrap, gate scan time. Click a node to see now/next values; double-click or **UNLOCK** to buy. **Respec** refunds every point for Credits (150 + 20 per point).
- **Job Board.** One board on Vendor Row pins 4 jobs a day (3 run jobs, 1 hub job) from one pool (`data/jobs.json`, the old challenges and contracts merged). It only rolls jobs your pilot level and unlocked maps allow, so a new pilot never gets a Red Yard boss. Click a note to track it (2 at most): tracked jobs show with progress on the in-run HUD and the Pilot screen, keep their progress across days, and can be dropped by clicking the note twice. Targets fit one or two runs. A finished note glows: tear it off for its XP, Credits and Fame. Old saves migrate (accepted contracts and unpaid challenges carry over).

Tune everything in `data/progression.json`. Details: [docs/progression.md](docs/progression.md).

### Fame rank

Fame is a rank you keep, never a currency you spend. You earn it by extracting (Outer Yard 2, Red Yard 6, plus bonuses for harder maps, the boss, rivals and kills, up to 30 a run, nothing on a severed link), in the Ring, and from one signed arcade poster a day. Each rank opens more of the hub:

| Rank | Fame | Ring division | Opens |
|---|---|---|---|
| Newcomer | 0 | Scrap League | Gearhead's sells up to Refined |
| Regular | 25 | Tin League | Steel Crates at the Quartermaster |
| Contender | 75 | Iron League | Legendary at Gearhead's, +1 Null Shard a day |
| Headliner | 175 | Steel League | Ring champions will fight you, Cipher Crates, +1 Brass Key a day |
| Legend | 350 | Brass League | Mystic at Gearhead's, +1 Recall Tag a day |

Your rank shows under your callsign on the HUD, on your locker plate and on Sarge's board at the Quartermaster. Tuning: `data/hub/fame_ranks.json`.

### One economy

Credits, Chips and Fame live in one ledger (`HubState`) shared by the Salvage Bay, vendors, arena and casino. Scrap comes from raids and pays for crafting and repairs. All gambling uses Chips bought with in-game Credits. There is no real money anywhere.

## Tests

Every system has a headless test scene that prints PASS or FAIL for each check and exits with a non-zero code on any failure. Every merge is checked by running `tests/run_all.sh` locally before it lands. The GitHub "Smoke test" workflow runs only on demand (Actions → Smoke test → Run workflow), because the project keeps GitHub from running anything automatically (see [AGENTS.md](AGENTS.md)).

```bash
# Run everything (about 200 suites, 10 minutes or more; run it in the background)
tests/run_all.sh /path/to/godot

# Or one suite at a time
godot --headless --path . res://tests/flow_test.tscn    # end-to-end: hub → link pod → mech bay → Rustfield → mech bay → hub
```

| Suite | Covers |
|---|---|
| `flow_test` | The integrated demo loop through the real main scene |
| `smoke_test` | Core combat, salvage, extraction and death rules (classic yard) |
| `hub_test` | Hub city, Pilot Bay, home base, vendors, Fame ranks, arena, casino, arcade, Job Board notes, wayfinding |
| `builder_test`, `garage_test`, `companion_test` | Part catalog, mech bay UI, workshop, companion logic chips |
| `deploy_test`, `world_gen_test`, `director_test`, `weather_test`, `minimap_test` | Rustfield map, zones, enemies and rivals, weather, minimap |
| `loot_test`, `loot_world_test`, `salvage_test` | Drop tables, containers, crates, Salvage Bay |
| `events_test` | Raid events, terminals, hacking minigame, run report |
| `progression_test` | Pilot XP curve, XP from a real Rustfield run, death fraction, perk rules and every perk's effect, Job Board tracking in a run, saves, Pilot screen from hub and mech bay |
| `inventory_test` | Grid bag, footprints, attachments, stash saves, cargo grid in a run, both inventory screens |
| `nemesis_test` | Callsigns (deterministic, unique), roster save/load (and old saves), trait AI hooks, a real Red Yard run: rival kills you and steals the actual part, nemesis returns announced with it fitted, kill them and recover it, bounty paid only on extract, revenge, retirement, Wanted board in the Base |
| `gadgets_test` | Gadget data, belt save/load (and old saves), every gadget effect, garage panel, a scripted run with keys (lost on death, kept on extract) |
| `abilities_test` | Core ability data and core mapping (with fallbacks), every ability's effect on real robots, cooldowns and heat gate, AI use (elites, boss, rivals), garage tooltip, a scripted run with the C key (112 checks) |
| `heat_test` | Heat balance: weapon heat by tier, cooling knee, chassis heat capacity, the mech bay forecast against a real robot holding both triggers, overheat-time targets, bay and tooltip heat text |
| `snapshot_diff_test` | The visual snapshot pixel diff, thresholds and report |

**Visual regression snapshots** (local only, needs a renderer): `tests/visual/snapshot.sh compare` renders 13 fixed scenes (fixed seeds and cameras) and compares them with `tests/visual/baseline/`, writing a report with per-image pixel differences and diff images. See [docs/visual-snapshots.md](docs/visual-snapshots.md).

## How it's built

```
scripts/main.gd          Scene router: hub, garage (mech bay), yard (Rustfield), yard_classic
scripts/autoload/        PartDB (parts), GameState (stash, loadout, Scrap, runs),
                         HubState (pilot, Credits/Chips/Fame ledger), LootVault (vault, tools, valuables)
scripts/hub/             Overworld: Plaza, Pilot Bay, Base, arena, casino, vendors, arcade, NPCs, Fame ranks, wayfinding
scripts/home/            Home base (lot, stations, hangar) and the public Pilot Bay props
scripts/garage/, builder/, companion/   Mech bay UI, build math, workshop, companion logic chips
scripts/deploy/          Rustfield: world gen, weather, enemy director, AI rivals, minimap, extracts
scripts/loot/            Drop tables, containers, locked crates, Salvage Bay
scripts/events/          Raid events director, event types, hackable terminals, hacking overlay
scripts/inventory/       Grid inventory (cargo bag, stash), attachments, inventory screen
scripts/gadgets/         Gadget belt: data, belt rules, effects and VFX, HUD widget, garage panel
scripts/abilities/       Core abilities (Overdrive): data, effects and VFX, AI use, HUD widget
scripts/nemesis/         Rival nemeses: persistent rival roster, per-run hooks (steals, bounties), Wanted board
scripts/progression/     Pilot XP and levels, perk tree (Perks helper), Job Board, run tracker, Pilot screen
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
- Visual regression snapshots: [docs/visual-snapshots.md](docs/visual-snapshots.md)
- All tuning data lives in `data/` (`parts.json`, `builder/`, `maps.json`, `loot.json`, `progression.json`, `gadgets.json`, `abilities.json`, `events.json`, `nemesis.json`, `hub/`)

## Changing the game

To edit the game or run it from source, see [docs/DEVELOPING.md](docs/DEVELOPING.md). Agents and contributors: read [AGENTS.md](AGENTS.md) first for the working process and standing rules.
