## What's new in this build (Dec 23, update 2): lag fixes, part 1

Download **Scrapline-Windows.zip**, extract it, and double-click **Scrapline.exe**. Nothing else to install. If Windows says it protected your PC, click **More info**, then **Run anyway**. Saves stay on your own PC.

This build only makes the game cheaper to run. Nothing new to play, and everything should look the same. We measured the savings on a test machine **without a graphics card**, so they are in work done per frame, not in FPS. We can't promise a frame rate on your PC: please tell us how it feels.

### Try these first
1. Start the game and walk into the **Pilot Bay**, then out to the street. It should load faster and feel smoother.
2. Go on a raid and fight a few bots. The HUD and minimap should feel the same, only lighter.
3. Walk the hub: the Plaza, the Neon Strip, Market Street and the Ring should all look as before.

### Faster hub and Pilot Bay
- Loading the hub took about 11.7 s on our test machine and now takes about 6.6 s on a quiet run (9 s while other jobs ran). The Ring's bookmaker odds are worked out when you walk up to the terminal, so the hub no longer waits for them.
- Walls and building shells now hide what stands behind them, so the game draws far less. Draw calls from inside the Pilot Bay: 965 to 788 in the default view, 3,913 to 1,478 looking out the west door, 4,093 to 794 looking east, and 6,038 to 1,656 looking in from the lane. The Plaza barely changes (4,560 to 4,161).
- Far-away venues (casino, arcade, the Ring) and the Plaza crowd now update every fourth frame when you are more than 40 m or 30 m away.

![Pilot Bay](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-23b/pilot-bay.jpg)
![Plaza](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-23b/hub-plaza.jpg)
![Neon Strip](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-23b/neon-strip.jpg)
![Market Street](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-23b/market-street.jpg)
![The Ring](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-23b/the-ring.jpg)

### Lighter raids
- **Raid HUD and minimap:** they only redraw when something changed. In a test at the raid spawn, the minimap's drawing went from about 1.2 to 1.4 ms per frame to about 0.3 ms, and the HUD scripts from about 1.7 ms to about 0.45 ms per frame. Health, heat, ammo, hit markers, the crosshair and alerts stay instant. Small timing changes you might notice: the boss bar can appear up to 0.1 s after a fight starts, and the cargo text and banner position can lag up to 0.25 s.
- **Bot movement:** each awake bot's standing foot is now a rounded capsule instead of a faceted shape. Moving a bot dropped from about 0.7 to 0.9 ms to about 0.4 ms per call in a Rustfield fight test, and robots still lie flat on hills.

![Raid fight](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-23b/raid-fight-hud.jpg)
![Rocket splash](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-23b/raid-rocket-hud.jpg)

### Known issues
- **The first start after a fresh install can still take 35 to 45 seconds.** The fix for it isn't in this build yet.
- Raids with many bots can still run slowly on some PCs. This build trims the cost of each bot and of the HUD, but it is not the last of the lag work.
- Raids can take a little longer to load because of the merged-mesh work from an earlier build.
