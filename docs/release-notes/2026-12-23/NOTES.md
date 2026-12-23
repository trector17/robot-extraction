## What's new in this build (Dec 23)

Download **Scrapline-Windows.zip**, extract it, and double-click **Scrapline.exe**. Nothing else to install. If Windows says it protected your PC, click **More info**, then **Run anyway**. Saves stay on your own PC. The download is bigger this time (about 146 MB, up from about 50 MB) because of the new robot models.

**Heads up: the lag fixes are not in this build yet.** Raids with many bots and the pilot bay can still run slowly, and the first start after a fresh install can take 35 to 45 seconds. We are working on both and they will arrive in their own builds.

### Try these first
1. Open the **Mech Bay** and look at your robot: every chassis, head, leg set, arm and weapon has a new model.
2. Go on a raid and fire a **Flock Rocket Pod** or an **Arc Caster**, then try **pierce, chain, shred and EMP** weapons (see below).
3. Drive over a hill: your robot now tilts with the slope instead of floating.
4. Check **Esc > Settings > Gameplay** for the new **Pod visor briefing** switch.

### New part models
All 240 parts have new, more detailed models, and they show up everywhere: on your robot, on enemies, in the Mech Bay, on pickups, in inventory icons and on shop shelves. Wheels, tracks, legs, hover bases, thrusters and saws are animated, and weapons kick back when they fire. Paint, damage and rarity looks all still work. Far-away bots use lighter models and swap to the detailed ones as you get close.

![New robot models](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-23/new-robot-models.jpg)
![New locomotion models](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-23/new-locomotion-models.jpg)
![New weapon models](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-23/new-weapon-models.jpg)

What to expect: the models are heavier than the old ones. On a test laptop the frame rate was about the same with either set, and a close fight with 8 bots ran at only 16 to 18 FPS, so slower PCs may feel it. If it is a problem for you, tell us your PC.

### Weapon effects that actually work
Four weapon specials were listed on parts but did nothing. Now they do:
- **Pierce** (Needle Rail, Duskbore Cannon, The Last Argument): the shot goes through a bot and hits the next one, weaker each time.
- **Chain** (Arc Caster, Ninefold Halo and friends): a hit arcs on to other nearby enemies. It still arcs when the hit kills its target.
- **Shred** (Seam Cutter, Grandmother Engine and other saws): each hit strips armour, so the bot takes more damage for a few seconds. A dash graze or parry does not add shred.
- **EMP** (Shock Prod and friends): jams the target's weapons for a moment and spikes its heat, then it is immune for a short time.

![Arc Caster in a raid](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-23/arc-caster-chain.jpg)
![Rocket in flight](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-23/rocket-in-flight.jpg)
![Rocket splash](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-23/rocket-splash.jpg)

What to expect: the Ring ratings were recalibrated for the new effects, so arena odds may look a little different.

### Robot fixes
- **Robots no longer float on hills.** They tilt with the slope, and part hitboxes tilt with them.
- **The camera no longer slides away** after you swap a part in the field.
- **Wrecks stand on the ground**, not in mid-air, and stacked wreck labels no longer sit on top of each other.

### New maps and missions
The Underworks and Selene Breakers are tuned: enemies are a little easier, containers pay out better, and rockfall and meteors now hit hard if you ignore their warning markers (walk away and they cost nothing). The Deep Foreman mission now asks for the beacon and the Foreman in a clearer order; if you were part-way through it, your progress is carried over.

### Fewer bots at once, with respawns
Rustfield, Smelter Row, Static Docks and The Crucible now keep about 50 bots active at a time instead of the full crowd. As you defeat them, new ones arrive 40 to 80 seconds later, out of sight. Bosses, mission targets and extraction guards stay where they are.

### Smaller extras
- A **yard condition chip** (for example "YARD: Scrap Rush") shows at the top right of the raid screen. It is hidden on a quiet yard and on your first raid.
- **Scavenger rivals** in the Red Yard can strip your lost robot's wreck mid-run. The end-of-run board says who took what.
- A **Pod visor briefing** switch in Settings turns the briefing card before each drop-in off.
- Soft **tick sounds** on sliders and inventory tiles.

![Raid HUD in the rain](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-23/raid-hud-rain.jpg)

### Known issues
- Raids with many bots and the pilot bay are still slow on some PCs. The fixes are coming.
- Raids can take a little longer to load (carried over from the last build).
