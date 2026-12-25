# Developing: run from source

Working on the project as an agent or contributor? Read [AGENTS.md](../AGENTS.md) first for the working process and standing rules.

Only needed to change the game. To play it, [download the release](https://github.com/trector17/robot-extraction/releases/latest/download/Scrapline-Windows.zip).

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

Your progress saves automatically to Godot's user folder: raid progress to `user://scrapline_save.json`. Hub progress saves separately to `user://scrapline_hub.json`, and the vault and tools to their own file. Use **Reset save** in Settings > Gameplay > Save (Esc menu, in the hub or mech bay) to start a new pilot.

**Two economy profiles.** **Free Play** uses the **Playtest bankroll** profile and tops your Credits, Scrap, Chips and Fame back up every time you open the hub or mech bay, so testers can try everything (`data/playtest.json`). **Career** uses the **Real economy** profile and starts a fresh pilot on 750 Credits with its own save files under `user://profiles/real/`. Switch in **Esc > Settings > Gameplay > Economy profile** (hub or mech bay only), or run `Playtest-Real.bat`. Details: [docs/PLAYTESTING.md](PLAYTESTING.md).

### Testing the graphics controls

Open **Esc > Settings > Graphics** and scroll to **Display**. Native follows the current window or fullscreen display. A fixed selection (900p, 1080p, 1440p or 4K) fits a window to the usable desktop. In either fullscreen mode it caps the 3D image height, keeping the monitor's aspect ratio and the HUD at native resolution. A target larger than the window uses the available pixels.

The display row shows the actual output and 3D dimensions. **3D render scale** multiplies the selected target. On a 4K monitor, 1080p at 75% renders the world at 1440 × 810 with a 3840 × 2160 HUD. Presets can change this percentage and keep the resolution selection.

**Edge smoothing** offers Off, FXAA and SMAA alongside MSAA. Selecting SMAA sets a custom quality level. Medium still starts with FXAA. Check Ultra's texture filtering on steel or ground at a shallow angle after loading an area. In Ultra, the sun and moon blend shadow cascades to smooth transitions as the camera moves.

For automated coverage use `tests/display_settings_test.tscn`. The `--menu` option in `tests/c51_gfx_shots.tscn` captures the quality and display sections separately.

### District models

The hub and Rustfield load their artwork automatically from `art/hub` and `art/rustfield`. Each model has three GLBs (`name`, `name_lod1`, `name_lod2`) and references shared PNGs in the adjacent `Textures` folder. Keep the Godot `.import` files with them. They disable automatic mesh LOD generation because the models have authored distance levels.

The **Windows Desktop** preset exports all resources into the executable. Godot maps the GLB and PNG paths to imported scenes and textures there. No separate model folder is needed. For a local art review, the optional `--hub-art=` and `--rustfield-art=` arguments after `--` accept an absolute directory of trusted GLBs. An empty value restores the original scenery for that location.

The hub keeps the original prop if any level or required texture is missing. Rustfield installs its scenery as a set after the raid layout is complete. An incomplete set leaves the original map intact. The foundry annex only appears where there is room.

**Rustfield props are solid.** The GLBs carry no physics. Cheap box colliders for every Rustfield model except the weeds are baked into `data/deploy/rustfield_colliders.json` and added per site by `scripts/deploy/rustfield_colliders.gd` (one static body, boxes only, same layer as the world's walls). After replacing or adding a Rustfield model, re-bake and commit the JSON, then run the solid test:

```sh
godot --headless --path . -s res://tools/rustfield_colliders.gd
godot --headless --path . res://tests/rustfield_solid_test.tscn
```

When replacing a model, check each GLB's distinct PNG count against the three values in `ASSETS` in `district_models.gd` or `rustfield_art.gd`. Godot can otherwise import a scene with a missing texture and drop the dependency. Run both startup and fallback checks with Godot 4.8.

```sh
godot --headless --path . --import
godot --headless --path . res://tests/hub_bundled_art_test.tscn
godot --headless --path . res://tests/rustfield_bundled_art_test.tscn
```

### Models made by script

Car wrecks, wheels, tyres, drums and cardboard boxes in `art/props` are generated by the `build_*.py` scripts in `tools/blender`. They need the `bpy` package and the Python version its wheel is built for (3.13 for Blender 5) (`pip install bpy numpy pillow`), not a Blender installation. See [world-props.md](world-props.md).

## With GitHub Desktop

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

In GitHub Desktop, click **Current branch** at the top and pick the branch (for example a feature branch you want to try). Then double-click `Playtest.bat`. Switch back to `main` the same way.

## Troubleshooting

| Problem | Fix |
|---|---|
| `Could not find Godot at ...` | Create `godot-path.txt` as in step 3 of the setup. |
| `git pull failed` | Open GitHub Desktop. It will show local changes or a sign-in prompt. Discard or commit the changes, then pull. |
| Game shows errors about a missing class after a pull | Run `Open-Editor.bat` once, then close the editor. This finishes the re-import. |

## Automated builds

The playtest build workflow is **manual only** (no daily schedule: the project keeps GitHub from running anything automatically, see [AGENTS.md](../AGENTS.md)). These builds are separate from the released game.

**Build now / build a different branch:** on GitHub go to **Actions → Playtest build (Windows) → Run workflow**, choose the branch, and click **Run workflow**. In about 3 minutes the release updates: `main` → `playtest-latest`, `demo` → `playtest-demo`, any other branch → `playtest-branch-<branch>-<hash>`.

## How it works (for maintainers)

- `export_presets.cfg` defines a **Windows Desktop** preset: x86_64, `.pck` embedded in the exe, `tests/` and `docs/` excluded, `data/**/*.json` included (non-resource files are not exported by default).
- `.github/workflows/playtest-build.yml` downloads Godot 4.8 and only the Windows export templates from `github.com/godotengine/godot-builds` (cached between runs), runs on manual dispatch only, exports `Scrapline.exe`, moves the tag (`playtest-latest` for `main`, `playtest-demo` for `demo`, `playtest-branch-<branch>-<hash>` for manual runs) and replaces the release asset.
- To export locally: install the 4.8 export templates in Godot (**Editor → Manage Export Templates**), then **Project → Export → Windows Desktop → Export Project**.
