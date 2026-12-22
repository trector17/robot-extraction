# Playtesting

Playtest with the released game. There is nothing to install.

1. [Download Scrapline-Windows.zip](https://github.com/trector17/robot-extraction/releases/latest/download/Scrapline-Windows.zip).
2. Right-click the zip and choose **Extract All**.
3. Double-click **Scrapline.exe**. If Windows shows **"Windows protected your PC"**, click **More info → Run anyway**. The build is not code-signed, so this is expected.

Saves live in `%APPDATA%\Scrapline Foundry`, so downloading a newer version keeps your progress.

## Parts Lab preview

If you received the separate Parts Lab build, extract the ZIP and open
**Scrapline.exe** on Windows or **Scrapline.x86_64** on Linux. Choose a
build, fit parts and press **T** to drive it. **Backspace** returns from
the range. **Full Game** opens the normal profile menu. Restart to return
to the lab.

The lab download keeps its own saves in `Scrapline Foundry - Catalog`.
The builds you assemble in the lab are temporary. See the
[Parts Lab guide and screenshots](release-notes/2026-12-22-catalog/NOTES.md)
for camera controls, weapon tests and helper previews.

## Free Play (playtest bankroll)

While `data/playtest.json` has `"enabled": true`, the game tops you up every time the hub or the mech bay opens: 1,000,000 Credits and Scrap, 100,000 Chips, 500 Fame, 50 charges of every crate tool and a fully expanded vault. Spend Credits, Scrap and Chips freely; they refill. Fame is never spent: 500 Fame is Legend rank, so every Fame-rank gate (Gearhead's Legendary/Mystic stock, Quartermaster lines, Ring champions, rank cosmetics) is already open. To see the rank gating, play the Real economy profile below. Balances above the floor are never reduced. Tests never get the bankroll.

## Career (real economy profile)

To feel the game as a real player would, switch to the **Real economy** profile. It is a separate pilot with its own save files (`user://profiles/real/`), the normal 750 Cr start, no bankroll, maps that unlock by extractions, and the normal pilot-level gates on the home base. Your playtest pilot and its save are untouched, and you can switch back and forth.

- **In game:** Esc > Settings > Gameplay > Economy profile. Pick "Real economy" (in the hub or mech bay; not mid-run). The game reloads into the hub on that profile and remembers the choice.
- **Launcher:** double-click `Playtest-Real.bat` (or run `Playtest.bat real`). That session uses Real economy without changing your saved choice.
- **Exported exe:** add `-- --profile=real` to the shortcut's target.

The pause menu shows which profile you are on ("LINK PAUSED · REAL ECONOMY"). Settings and robot paint are shared between profiles.

`tests/career_sim.tscn` plays a Real economy pilot from level 1 to 12 through the real game code and writes a report (see the file header).
