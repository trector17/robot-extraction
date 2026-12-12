# Scrapline prototype (working title)

A first playable slice of the robot extraction game's core loop, built in **Godot 4.8** with placeholder box art.

**The loop:** build a bot in the garage → link in to the Outer Yard → fight rogue bots → strip parts off the wrecks → reach an extract beacon to keep the haul. If your bot is destroyed, the link is severed and you lose the haul.

| Garage | Outer Yard |
|---|---|
| ![Garage](docs/screenshots/garage.png) | ![Outer Yard](docs/screenshots/outer-yard.png) |

The full game design lives in the design doc. This slice covers only build steps 2 to 6 of that doc (part data, combat, enemy AI, the Outer Yard, and saving). The casino, arena, Red Yard (PvP), crates and multiplayer come later.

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

Your progress is saved automatically to Godot's user folder (`user://scrapline_save.json`). Use **Reset save** in the garage to start over.

## 4. Controls

| Action | Input |
|---|---|
| Move | W A S D |
| Aim / look | Mouse |
| Fire left arm / right arm | Left mouse / right mouse button |
| Boost (adds heat) | Shift |
| Pick up a part (tap) / strip a wreck (hold) | E |
| Free the mouse cursor | Esc (click the game to recapture) |

## 5. Test that the loop works

### Automated smoke test (about 15 seconds)

This runs the real game scene with no window and checks 35 things: part data, build budgets, location damage, cutting detaching parts intact, wreck stripping, AI firing back, extraction banking the haul, death losing it, and the junkyard bot. It uses its own save file, so your real save is not touched.

- **In the editor:** open `tests/smoke_test.tscn` and press **F6** (Run Current Scene). Read the results in the **Output** panel at the bottom.
- **From a terminal:**

  ```bash
  # Windows (PowerShell), from the project folder
  & "C:\Tools\Godot\Godot_v4.8-stable_win64_console.exe" --headless --path . res://tests/smoke_test.tscn

  # macOS
  /Applications/Godot.app/Contents/MacOS/Godot --headless --path . res://tests/smoke_test.tscn

  # Linux
  ./Godot_v4.8-stable_linux.x86_64 --headless --path . res://tests/smoke_test.tscn
  ```

  The run passes when the last line reads `== 35 checks, 0 failed ==`. The exit code is 0 on a pass and 1 on any failure. The same test runs on GitHub for every pull request (`.github/workflows/smoke-test.yml`).

### Manual playtest checklist (about 5 minutes)

1. **Garage:** change the **Right arm** dropdown to *Scrap Rifle*. Both arms now show rifles, because you own 2. Change the **Chassis** to *Brawler Hull*. Weight goes up and the numbers stay green.
2. Set the chassis back to *Light Frame* and the right arm back to *Buzz Saw*. Click **LINK IN**.
3. **Combat:** shoot a rogue bot. Its parts darken as they take damage, and the log names the parts you break. Hold fire until the heat bar reaches 100%. You shut down for 3 seconds.
4. **Location damage:** shoot a bot's wheels or legs. It slows down. Get behind a bot and hit the glowing core on its back. It dies fast.
5. **Salvage:** saw off a bot's arm with the Buzz Saw. The arm drops **intact** as a glowing pickup. Press **E** to stow it. Shoot an arm off instead, and it breaks into scrap.
6. **Wrecks:** walk up to a dead bot. Its loose Scrap is collected automatically. **Hold E** to strip its surviving parts one at a time.
7. **Extract:** stand on a green **EXTRACT** beacon for 5 seconds. Back in the garage, **LAST RUN** lists the parts you banked, and they appear in **STASH** and in the dropdowns.
8. **Death:** link in again, pick something up, then let the bots destroy you. You see **LINK SEVERED** with static. In the garage, the haul is gone but your equipped parts are still there.
9. **Junkyard bot:** click **Deploy free Junkyard Bot**. You get a weak rust-brown bot with a 6-part hold. Anything you extract with it goes into your stash.

---

## Deployment: Rustfield (full map)

**LINK IN** now drops you into the full Rustfield deployment (`scripts/deploy/`). The original small Outer Yard is still in the code as `yard_classic` and is what `tests/smoke_test.tscn` runs.

| Spawn | Red Yard gate (dust storm) | Tactical map (M) |
|---|---|---|
| ![Spawn](docs/screenshots/deploy-spawn.png) | ![Gate](docs/screenshots/deploy-gate.png) | ![Map](docs/screenshots/deploy-fullmap.png) |

**What's in a run**

- **A 480 x 480 m map** with 8 districts (Rust Town, Container Port, Scrap Hills, Old Foundry, Pike Street, and in the Red Yard: Vault Works, Redline Row, Crusher Heap), roads, cranes, smokestacks and 44 buildings you can drive into. A building's roof hides while you're inside.
- **Two zones.** The south is the Outer Yard (PvE). The north third is the **Red Yard** (PvP zone), walled off with 3 gates. Leaving the Red Yard through a gate triggers a **gate scan**: everything in the Red Yard learns where you are for 30 seconds.
- **53 rogue bots** in squads that patrol between districts. Red Yard bots are elites, and a **Vault Warden boss** guards Vault Works. Bots far from you sleep to save CPU.
- **AI rival pilots** stand in for other players in the Red Yard until online play exists. They link in over time, loot wrecks and containers, call in extracts, ambush your extract, and fight rogue bots and each other. Killing one is a jackpot: its wreck holds its parts and everything it carried.
- **Alert level.** Gunfire, kills and extract flares raise it. At 40%, 70% and 95% reinforcement waves arrive.
- **Extraction.** Outer Yard beacons are always open (hold 5 s). Red Yard lifts must be **called in**: stand on one to fire a flare that everyone sees, it opens after 60 s, and stays open for 30 s.
- **Death rules by zone.** In the Outer Yard you lose the haul and keep your equipped parts. In the Red Yard you also lose your equipped parts, except one **Recall Tag** (given to your highest-tier part for now). Junkyard bots never lose anything.
- **Weather and day/night.** Clear, overcast, rain (cools your bot faster), fog, dust storms (scanner degraded) and thunderstorms with lightning that damages anything it hits. Weather cuts how far bots can see you.
- **Minimap** in the corner (rotates with you, shows bots within scanner range) and a **tactical map on M**.
- Searchable containers and locked crates appear automatically once the Loot module (`scripts/loot/`) is merged; the map already returns ~300 spots for them.

**Tune it** in `data/maps.json`: map size, districts, building and cover counts, enemy rosters per zone, rival pilots, alert waves, extracts, weather and death rules. Module interfaces are in `docs/deployment-interfaces.md`.

**Test it**

```bash
godot --headless --path . res://tests/deploy_test.tscn     # full run: zones, gate scan, extracts, death rules (26 checks)
godot --headless --path . res://tests/world_gen_test.tscn  # map generator (29)
godot --headless --path . res://tests/director_test.tscn   # enemies, rivals, alert waves (42)
godot --headless --path . res://tests/weather_test.tscn    # weather and day/night (41)
godot --headless --path . res://tests/minimap_test.tscn    # minimap and full map (22)
```

Each ends with `== N checks, 0 failed ==`.

**Manual playtest (about 10 minutes):** link in and press **M** to see the map. Drive north along a road into a town and enter a building. Head through a Red Yard gate (banner warns you), then drive back out and watch for the gate scan. Go back in, stand on a red lift to call it, survive 60 s while bots and rivals converge, and extract. Then die in the Red Yard on purpose and check the garage report lists the lost parts.

---

## The overworld hub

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

**Hub test** (about 60 seconds, 405 checks): `godot --headless --path . res://tests/hub_test.tscn`. It ends with `== N checks, 0 failed ==`.

## How it's built

```
data/parts.json              All parts, enemy types, starter and junkyard loadouts (tune here)
scripts/autoload/part_db.gd  Loads parts.json; part lookups and descriptions
scripts/autoload/game_state.gd  Stash, loadout, Scrap, save/load, build budgets, run results
scripts/main.gd              Swaps between the garage and the yard
scripts/garage/garage.gd     Garage UI and 3D preview
scripts/robot/robot_builder.gd  Builds the box-art robot and per-part hitboxes from a loadout
scripts/robot/robot.gd       Shared robot: part health, damage types, heat, weapons, wrecks
scripts/robot/player_robot.gd   Player input, third-person camera, cargo, strip and pick up
scripts/robot/enemy_robot.gd Rogue bot AI (patrol, engage, strafe, aim at parts)
scripts/yard/yard.gd         Outer Yard layout, spawns, extraction, link severed
scripts/ui/hud.gd            Part damage map, heat, cargo, prompts, static overlay
tests/smoke_test.gd          Automated core loop test
```

**Design rules implemented** (from the design doc):

- **Slots:** chassis, locomotion, 2 weapon hardpoints, and core. The AI chip slot is deferred.
- **Budgets:** being over the weight limit cuts speed by 15% for every 10% over, but never blocks deploy. A build that draws more power than its core outputs can't deploy. Heat from shots and boosts drains through the core's cooling, and reaching 100% shuts the bot down for 3 seconds.
- **Location damage:** every part has its own HP. A destroyed arm drops its weapon, destroyed locomotion slows the bot to 35%, and destroying the core or chassis kills it. Shots that hit an already destroyed part land on the chassis.
- **Damage types:** kinetic does 1.2× to the chassis, energy does 1.3× to the core, and cutting does 1.5× to arms and locomotion.
- **Salvage:** a part destroyed by cutting drops intact. Anything else breaks into Scrap. Wrecks hold all surviving, non-junk parts.
- **Death in the Outer Yard:** you lose the carried haul (parts and Scrap) and keep your equipped parts.
- **Junkyard bot:** junk-tagged parts that are never lost, stripped or banked, and a 6-part cargo hold.

**Tuning:** every number lives in `data/parts.json`, including the enemy health and damage multipliers and the number of each enemy type. The extract time, strip time and yard size are constants at the top of `yard.gd` and `player_robot.gd`.

**Simplified for this slice:** stripping takes 2.5 s instead of the design doc's 5 s. The junkyard bot carries both junk weapons instead of choosing one at deploy. Part condition and repairs, Scrap spending, the alert level, and field-bolting stripped parts are not in yet.

## Suggested next steps

1. Playtest and tune the combat feel (build step 3 in the design doc is "iterate until fighting feels good").
2. Add part condition and repairs, plus breaking down spare parts for Scrap, so Scrap has a use.
3. Move enemy behaviour into the shared if/then rule engine from the design doc.
4. Add the alert level and reinforcement waves.
