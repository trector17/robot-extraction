# Playtesting without the zip dance

For **Scrapline Foundry**, extract the supplied Windows archive and open `Scrapline.exe`, or open the included `project.godot` in Godot 4.8 and press F5. Choose **Career** for the real economy or **Free Play** for the playtest bankroll. Foundry keeps its own saves in `%APPDATA%\Scrapline Foundry`.

The following instructions cover repository builds. Published releases may differ from Foundry.

| | **Option A: Download the build** | **Option B: Pull and run in Godot** |
|---|---|---|
| Best for | Just playing the latest version | Poking around in the editor, testing a branch |
| Needs Godot? | No | Yes (Godot 4.8) |
| Setup | None | 10 minutes, once |
| Each session | Download one file, double-click | Click **Pull**, double-click `Playtest.bat` |

---

## Option A: Download the ready-made build (no setup)

Once a day (09:00 UTC, 4 AM Indianapolis time) GitHub Actions builds a Windows `.exe` from `main` and posts it as a release, if `main` changed since the last build. The link never changes. To get a build sooner, run it by hand (see **Build now** below). Builds are daily, not per push, so the private repo stays inside GitHub Pro's 3,000 free Actions minutes a month.

1. Open the release page (you need to be signed in to GitHub, because the repo is private):
   - **Stable build (`main`):** <https://github.com/trector17/robot-extraction/releases/tag/playtest-latest>
   - **Newest features (`demo`, manual builds only):** <https://github.com/trector17/robot-extraction/releases/tag/playtest-demo>
2. Under **Assets**, click **`Scrapline.exe`** to download it.
3. Double-click `Scrapline.exe`.
   - If Windows shows **"Windows protected your PC"**, click **More info → Run anyway**. This appears because the build is not code-signed. It is expected.
4. **Check it worked:** the game opens in the hub Base. The release title shows which commit you are playing, for example `Playtest build: main (d519f2e)`.

Original prototype saves live in `%APPDATA%\Godot\app_userdata\Scrapline Prototype\`, so downloading a new build keeps your progress.

**Build now / build a different branch:** on GitHub go to **Actions → Playtest build (Windows) → Run workflow**, choose the branch, and click **Run workflow**. In about 3 minutes the release updates: `main` → `playtest-latest`, `demo` → `playtest-demo`, any other branch → `playtest-branch-<branch>-<hash>`.

---

## Option B: Pull straight from GitHub into Godot

### One-time setup (about 10 minutes)

**1. Install GitHub Desktop**

1. Download it from <https://desktop.github.com/> and run the installer. It installs itself, with no options to pick.
2. When it opens, click **Sign in to GitHub.com** and approve in your browser.
3. **Check it worked:** GitHub Desktop shows your account name under **File → Options → Accounts**.

**2. Clone the repo**

1. In GitHub Desktop: **File → Clone repository → GitHub.com** tab.
2. Pick **trector17/robot-extraction**.
3. Set **Local path** to somewhere easy, for example `C:\Users\<you>\Documents\GitHub\robot-extraction`.
4. Click **Clone**.
5. **Check it worked:** the folder exists and contains `project.godot`, `Playtest.bat` and `Open-Editor.bat`.

**3. Tell the launcher where Godot is (only if needed)**

`Playtest.bat` looks for `Godot_v4.8-stable_win64.exe` on your Desktop. If that's where yours is, skip this step.

If Godot is somewhere else, create a text file named `godot-path.txt` in the repo folder containing the full path on one line, for example:

```
D:\Tools\Godot\Godot_v4.8-stable_win64.exe
```

This file is git-ignored, so it stays on your machine.

**4. Open the project in Godot once**

1. Double-click **`Open-Editor.bat`** in the repo folder.
2. The first import takes a little while. Godot then opens the editor on the project.
3. **Check it worked:** the editor's title bar says **Scrapline Prototype**, and pressing **F5** starts the game.

Optional: right-click `Playtest.bat` → **Send to → Desktop (create shortcut)** for a one-click desktop icon.

### Every playtest session after that

1. Open **GitHub Desktop**, click **Fetch origin**, then **Pull origin** if it appears.
2. Double-click **`Playtest.bat`** to run the game, or **`Open-Editor.bat`** to open the editor.

That's it. No downloading, unzipping or importing.

`Playtest.bat` also runs `git pull` for you if you have Git for Windows installed (`git` on PATH), so step 1 becomes optional. GitHub Desktop does not put `git` on PATH, so with only GitHub Desktop installed, keep clicking **Pull origin**.

### Testing someone's branch

In GitHub Desktop, click **Current branch** at the top and pick the branch (for example `demo`). Then double-click `Playtest.bat`. Switch back to `main` the same way.

---

## Free Play (playtest bankroll)

While `data/playtest.json` has `"enabled": true`, the game tops you up every time the hub or the mech bay opens: 1,000,000 Credits and Scrap, 100,000 Chips, 500 Fame, 50 charges of every crate tool and a fully expanded vault. Spend Credits, Scrap and Chips freely; they refill. Fame is never spent: 500 Fame is Legend rank, so every Fame-rank gate (Gearhead's Legendary/Mystic stock, Quartermaster lines, Ring champions, rank cosmetics) is already open. To see the rank gating, play the Real economy profile below. Balances above the floor are never reduced. Tests never get the bankroll.

## Career (real economy profile)

To feel the game as a real player would, switch to the **Real economy** profile. It is a separate pilot with its own save files (`user://profiles/real/`), the normal 750 Cr start, no bankroll, maps that unlock by extractions, and the normal pilot-level gates on the home base. Your playtest pilot and its save are untouched, and you can switch back and forth.

- **In game:** Esc > Settings > Gameplay > Economy profile. Pick "Real economy" (in the hub or mech bay; not mid-run). The game reloads into the hub on that profile and remembers the choice.
- **Launcher:** double-click `Playtest-Real.bat` (or run `Playtest.bat real`). That session uses Real economy without changing your saved choice.
- **Exported exe:** add `-- --profile=real` to the shortcut's target.

The pause menu shows which profile you are on ("LINK PAUSED · REAL ECONOMY"). Settings and robot paint are shared between profiles.

`tests/career_sim.tscn` plays a Real economy pilot from level 1 to 12 through the real game code and writes a report (see the file header).

## Troubleshooting

| Problem | Fix |
|---|---|
| `Could not find Godot at ...` | Create `godot-path.txt` as in step 3 of the setup. |
| `git pull failed` | Open GitHub Desktop. It will show local changes or a sign-in prompt. Discard or commit the changes, then pull. |
| Game shows errors about a missing class after a pull | Run `Open-Editor.bat` once, then close the editor. This finishes the re-import. |
| Release page shows 404 | Make sure you are signed in to GitHub. If it's still missing, the first build may not have run yet: check the **Actions** tab. |
| Release is old | Check **Actions → Playtest build (Windows)** for a failed run. |

## How it works (for maintainers)

- `export_presets.cfg` defines a **Windows Desktop** preset: x86_64, `.pck` embedded in the exe, `tests/` and `docs/` excluded, `data/**/*.json` included (non-resource files are not exported by default).
- `.github/workflows/playtest-build.yml` downloads Godot 4.8 and only the Windows export templates from `github.com/godotengine/godot-builds` (cached between runs), runs daily on `main` (skipped when `playtest-latest` is already at main's head) and on manual dispatch, exports `Scrapline.exe`, moves the tag (`playtest-latest` for `main`, `playtest-demo` for `demo`, `playtest-branch-<branch>-<hash>` for manual runs) and replaces the release asset.
- To export locally: install the 4.8 export templates in Godot (**Editor → Manage Export Templates**), then **Project → Export → Windows Desktop → Export Project**.
