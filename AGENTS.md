# AGENTS.md: how we work on Scrapline Foundry

Read this before changing anything. It is the working process and the standing rules the project owner has set. Any coding agent (Claude Code, Codex, others) should follow it. For a human guide to running the game from source, see [docs/DEVELOPING.md](docs/DEVELOPING.md). For the game itself, see [README.md](README.md).

**Precedence:** an instruction from the project owner in the current task beats this file. Where two rules here conflict, the one marked as newer or more specific wins. Items marked **Open** are undecided: don't decide them yourself, ask.

## 1. The project in one paragraph

A robot extraction game in **Godot 4.8 (standard build, GDScript only)**. A human pilot walks a hub city, remote-pilots a robot built from salvaged parts into a scrapyard raid, fights, loots, and extracts before the raid clock closes the exits, or loses the haul. Loop: build bot, deploy, salvage, extract or lose, upgrade. Design areas: robot builder, loot, deployment (maps, Red Yard PvP zone, rivals), hub (plaza, arena, casino, vendors, pilot bay), mechanics (gadgets, events, progression). Deeper docs live in `docs/`.

## 2. Where work happens

1. **Do game work in a cloud or CI-less checkout of this GitHub repo only.** Never work in a personal folder with a loose copy of the game. Saves stay on the player's machine and are never committed.
2. **One branch per task**, named `claude/<topic>-<id>` or similar, cut from the latest `main`.
3. **Open a draft PR** when you push. Keep each PR to one subject.
4. **Never push to a branch whose PR has already merged.** Commits there never reach `main`. Restart from `main` on a new branch and open a new PR.
5. If a push is rejected because the remote branch has commits you lack, fetch and merge them. Don't force-push.
6. **Don't merge your own PR.** A separate reviewer role reviews and merges (section 4). If your PR is already marked ready, tell the reviewer before you push more commits to it.
7. Don't commit secrets, save files, usernames, absolute personal paths, private links, or billing/usage details. The repo is public.
8. Players test by downloading the release zip (see section 8). They do not run Godot. Don't ask a player to open the editor or import the project.

## 3. How to run the build in parallel (usage rules)

Usage is limited and has been burned before by wide parallel runs. Be economical.

- **Plan and review on a stronger model; build on a cheaper one.** If your environment lets you pick, build on the cheaper model.
- **At most 3 to 4 build tasks at once.** Each task works its items one after another. Use a subagent only for a truly separate, large piece of work, not to split a small change.
- **Give each task a short brief scoped to its own area.** Don't hand it the whole backlog.
- **Run only targeted tests while building** (the suites for what you changed). The reviewer picks the test level for each release (section 4).
- **Report once, when finished** (or when blocked). Don't poll PRs. Wait for an event or the next message.
- **The reviewer stays idle while any build thread is running** (one reviewer per release; section 12). A batch starts only when every build thread has finished (or the project owner says go). One PR being reported ready is not a reason to start.
- **Each piece of work has exactly one owner thread.** When work moves to a new thread, the old owner confirms it has stopped before the new one starts, so two threads never build the same thing.
- **Name PRs and merge commits in plain words.** A PR title says what is in it ("New part models, robot fixes and 50-bot cap"), never a thread id or branch name. When merging, set the merge commit title to that same text so `main` history doesn't read "Merge pull request #N from <branch>". Use a descriptive branch name when the session may push one, and never rename or delete a branch an open PR uses.
- **README follows every graphics build.** Whenever a playtest build changes graphics or visible content, update `README.md` in the same batch: swap pictures that show the old look for the newest release-note screenshots (reference them from `docs/release-notes/<date>/`), refresh the "What's new in the latest build" section and any stale numbers. Keep the Quick Playtest download link and steps.
- Keep a backlog of deferred items. Never silently drop an unfinished item. When you ship one, update the backlog entry.
- When a result says what changed, say it in plain player terms first, then the technical detail.

## 4. Review and merge process

Reviewing happens in batches, not PR by PR. **From the Dec 25 third build on, each release gets its own review thread** (a fresh one, started by the coordinator), which is closed once the build is live. Nothing in this file assumes one permanent reviewer. A new review thread starts from section 12.

1. Build tasks finish. The reviewer waits until **every task in the batch has finished**.
2. The reviewer reads each PR's diff for approach and bugs, then merges all of them onto **one integration branch**. When two PRs touch the same files, merge them in dependency order (for example, the PR that renumbers tiers before the PR that adds content to the new tiers). Open PRs stacked on another PR's branch merge after the one they stack on.
3. **Pick the test level for the release** and say in the release summary which tests ran:
   1. *Small, contained change in one area* (for example the player's pilot in the hub): run only the related tests, plus a quick check that the hub and a raid load (`hub_test`, `deploy_test`).
   2. *Combat, economy, save data, shared code, or several PRs combined:* run the **full suite once** on the integration branch, **split into three shards on three machines or threads** (`bash tests/run_all.sh <godot> 1/3`, `2/3`, `3/3`; section 12). Bisect only if something fails.
   3. *Safety net:* run the full suite at least every fifth release (the Dec 25 combined release ran the full suite).
   4. *Docs and pictures only:* no game tests.
   A change to melee, weapons or parts can shift the Ring ratings: always run `tests/arena_calibrate.tscn` for those (section 6).
4. Merge the integration PR to `main`. GitHub marks the included PRs merged. Draft PRs must be marked ready before the API will merge them.
5. If the repo has an automated code-review bot, wait for its review to finish before merging, then verify each finding by hand and send the real ones to the PR's owner. Passing tests alone has missed real bugs before.
6. After a batch lands, publish a **player-facing "what changed" page** (areas touched, what to try first, known issues) with about 8 to 12 in-game screenshots, plus updated release notes (section 8).
7. A docs-only PR needs no batch. The reviewer may merge it at any time.

## 5. Automation and CI

- **No GitHub Actions minutes remain, and the project owner does not want GitHub to take any automatic action.** Do not add workflows that run on push, PR, or schedule. Do not add Windows runners (they cost double). Existing workflows (`smoke-test.yml`, `playtest-build.yml`) are **manual dispatch only**. Leave them that way.
- Review, testing, and merging are done by agents, with headless Godot, not by GitHub CI. A PR will show no CI checks. That is expected. A CI job that fails in about a second with no steps means a billing block, not a code failure.
- Cloud sessions typically cannot create or edit GitHub releases or re-run workflows (the API answers 403). Don't spend time working around it. See section 8.

## 6. Testing rules

- **Always run Godot headless** (`--headless`). Never open a visible or focus-stealing window, because players and maintainers are often playing on the same machine.
- Setup in a fresh cloud box: download `Godot_v4.8-stable_linux.x86_64.zip` from `github.com/godotengine/godot-builds` releases, then run `godot --headless --path . --import` once. Run `--import` again after any checkout that adds a `class_name`, or tests fail with parse errors.
- The full suite is `bash tests/run_all.sh <path-to-godot>`. It runs every `tests/*_test.tscn` (about 230 suites, 10 or more minutes, 180 s timeout per suite). Run it in the background, or in three shards (`bash tests/run_all.sh <godot> 1/3`, section 12).
- Build **targeted tests** for your change and run only those. For a failing suite, re-run only that suite while you fix it. Don't re-run a suite that already passed if no file changed.
- **Wipe stale test state before a full local run** and before judging a failure: Godot's `app_userdata/<project>/` folder (settings, save, hub and arena rating JSON). Leftover state has caused false failures.
- Script `*.uid` files are committed next to their scripts, so commit the `.uid` of every new `.gd` or shader. `--import` can also leave *untracked* `*.uid` files (for example under `tools/`) that block merges: run `git clean -f -- '*.uid'` (untracked only) before merging locally.
- **Load flakes are known**: `c84`, `garage`, `hud_layering`, `raid_container_reach`, `raid_water_shot`, `deploy_test`, `companion_test`, and `hub_test` "a pilot figure walks to the chair" have each failed only under load and passed alone. Re-run a failure alone before treating it as real. A flake that shows up repeatedly needs a root-cause fix in its own PR, not a retry.
- A common flake cause: tests that `await physics_frame` and then check state set in `_process`. `process_frame` fires before `_process`, so await two `process_frame`s.
- **After adding or rebalancing parts**, recalibrate the shipped arena ratings: run `tests/arena_calibrate.tscn` headless (a few minutes) and commit `data/hub/arena_ratings.json`. Otherwise `hub_test` fails on stale ratings.
- To bisect while a suite runs, use a git worktree with its own `XDG_DATA_HOME`.

## 7. Screenshots

- **Do not attach screenshots to routine updates or PRs unless asked.** Exceptions: the batch "what changed" page and the release notes (sections 4 and 8).
- Render off-screen in the cloud, never on a visible display:
  `VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --resolution 1280x720 res://tests/<x>_shots.tscn -- --dir=OUT`
- Ready-made scenes: `tests/visual/showcase.tscn` (`--scene=hub|robots|deploy`, `--pilot=x,y,z`), `tests/visual/parts_sheet.tscn` (`--slot=` or `--ids=a,b`), `tests/visual/sign_shots.tscn`, and the `tests/*_shots.tscn` scenes. `tests/visual/shoot_all.sh` renders a set. Effects shorter than about 0.5 s are too fast for the software renderer to catch.
- Convert to JPEG (about 960 px, q80) before committing.

## 8. Releases and playtest builds

- Players get the game from the latest GitHub release: `releases/latest/download/Scrapline-Windows.zip` (a single `Scrapline.exe`). The README quick-playtest section links it. Keep Godot steps in `docs/DEVELOPING.md`, not the README.
- **Every time the playtest zip is rebuilt, the release page must say what's new and what to expect, with example in-game screenshots.** Use player terms. No usernames, local paths, or private links.
- Commit the notes and the screenshots to `docs/release-notes/<date>/NOTES.md` plus JPEGs, via a PR. Images then resolve at `raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/<date>/<file>.jpg`.
- Build the zip locally, name it `Scrapline-Windows.zip`, and make sure the build contains no saves, secrets, or usernames. Windows export needs the Godot 4.8 export templates, and `export_presets.cfg` defines the "Windows Desktop" preset.
- If your session cannot edit releases, hand the notes and zip to whoever can publish them (a session with release access, or the maintainer), say so plainly in your report, and don't claim it is published.

## 9. Design rules the owner has set

These are decisions, not suggestions. Don't undo them. Change one only if the owner asks.

**Game structure**
- Raids: a PvE outer zone plus a harder PvP **Red Yard** with high-tier loot. **Entering the Red Yard is one way.** You must extract from it (call-in lift). Shared rule code: `scripts/deploy/run_guard.gd`.
- **Raid clock:** outer extracts close one by one, then only Red Yard lifts remain, then the link is severed at 0:00 (zone death rule). Quitting mid-run counts as a severed link.
- Raids must not cycle through every weather. A raid is mostly steady, sometimes one front, rarely changeable. Day/night is slow: a raid ends at golden hour or dusk, never in full dark.
- Keep enemy density low near spawn. There is a safe ring with a no-line-of-sight grace period.
- Crate-only extraction pads lift **only the crate** to base storage and never extract the pilot. Every raid has a crate lift. Carrying a crate must not disable either arm.
- Maps must not read as big squares. They need terrain (cliffs, canals, hills, set pieces) and levels (stairs, hangars). Place random props only after checking walkability.
- Robot arena: open robot combat with any weapon type, async builds, with betting. **In-game currency only.** **Open:** the owner has not signed off on any real-money gambling. Don't add it.
- Junkyard bots are free, weak loadouts for broke players. They can strip fallen bots and keep the parts on extract.
- Destroyed parts drop worn on wrecks. Wrecks accept stashed cargo. Empty containers and wrecks are removed.
- A saved loadout hides its parts from inventory only if its slot has a built storage bay.

**Loot and economy**
- **Rarity = part tier**, one axis: 0 Junk grey, 1 Scrap white, 2 Standard green, 3 Refined blue, 4 Elite purple, 5 Legendary orange, 6 Mystic red. Use `Loot.tier_color` and `PartDB.TIER_NAMES`. Never hard-code colors or names. Loot tables name tiers, not parts. Affixes start at Refined.
- **Rarity must change an item's look**, not just its background color. Higher rarity means a progressively more unique, higher-quality model. **No two parts of the same slot and rarity may look the same**, and Legendary and Mystic need genuinely new designs, never a reshade. `tests/part_looks_test.tscn` enforces it. Add a `look` field if a new part needs a distinct silhouette. Don't repurpose `type`, `model`, or `style` for visuals.
- **Crate rarity is separate** from part tier: 5 crate tiers (Rust green, Steel blue, Cipher purple, Encrypted orange, Null red). Use `LockedCrate.crate_color(t)`.
- **Keys and crate tools open only their own tier** (exact match). Higher ones are never spent on lower doors.
- Inventory is a list of **part instances**. Use `GameState.add_part`, `remove_part`, `instances_of`. Never index `GameState.inventory[id]`.
- Chassis sets cargo capacity. A looted chassis in inventory is a nested container you can open.
- Two economy profiles: **Free Play** (playtest bankroll, `data/playtest.json`) and **Career** (real economy, starts at 750 Credits). Tune the career curve with the sim tools, not by hand-waving.
- Fame is a kept rank that unlocks things. Selling and cracking crates happen in the hub.

**Look and feel**
- **Part models:** the 240 catalog parts are GLB models in `art/robots/catalog/<slot>/` (234 parts) and `art/robots/starter/` (6 starter parts), each as `<id>.glb`, `<id>_lod1.glb` and `<id>_lod2.glb`, on by default via `scripts/robot/part_models.gd`. The code-built parts are the fallback (`--code-parts`, `SCRAPLINE_CODE_PARTS=1`). A new part needs its three GLBs; `tests/part_models_test.tscn` checks every id. Rig data (`rig_role` in glTF extras) drives legs, wheels, treads, weapon slides, jaws and saw chains. Details: `docs/part-models-trial.md`.
- **District models:** 31 hand-built GLB models (Rustfield machinery in `art/rustfield/`, hub fixtures and crew in `art/hub/`, each with `_lod1` and `_lod2`) load by default through `scripts/visual/district_model.gd`. If a model or one of its textures is missing, the old scenery stays in place. Keep the `.import` files with them and follow the steps in `docs/DEVELOPING.md` ("District models") when replacing one; `tests/hub_bundled_art_test.tscn` and `tests/rustfield_bundled_art_test.tscn` check them.
- **Every asset gets real detail** (hinges, latches, labels, wear, distinct silhouettes), not plain boxes. Every surface and part uses **varied materials** from the shared families, not one grime texture. Use `SurfaceMats.family(...)`, `SurfaceMats.detail_family`, `RobotBuilder.make_mat`. New map code must pick a family. Opt a mesh out of the auto surface pass with meta `no_auto_surface`.
- **No dark smudges.** Never lay soft dark noise over a flat colour: it reads as dirt on everything. Surfaces use the baked textures in `art/surfaces/`, and wear goes on edges, joints and screws. How to use or add one: `docs/surface-textures.md`.
- Reuse the shared visual helpers instead of re-rolling: `PostFX`, `SurfaceMats`, `MeshKit.bevel_box`, `VfxKit`, `RobotAnim`, `PartLooks`, `TierStyle`.
- **Signs:** build board lettering with `SignKit.on_board(...)` in `scripts/visual/sign_kit.gd`. Text must fit and face the board, single-sided, never billboarded. Signs must never be blocked by posts, pipes or lamps. `tests/sign_test.tscn` checks it. Names on round tanks are painted on with `SignKit.on_drum(...)`, not hung on a board. Keep walkways clear of decor.
- **Few signs, little text (owner, Dec 24): don't assume the player is stupid.** One name sign per place you can enter. No titles over games, machines, props or people, no taglines, no second sign with the same name, no names on scenery you can't enter; the `[E]` prompt names a thing when you walk up. Lettering on a machine must fit its panel. Floor lettering is centred on what it names (a door, for example) and no other floor art crosses it. Nothing stands in the middle of the market street. `tests/less_text_test.tscn` checks it.
- Heads are a fully separate part. Chassis models never include a head.
- **Hub is in-world, not popup UI.** Prefer camera pans, physical chips and clickable 3D props. Exception: vendors use a trader-style screen (goods grid plus stash grid, buy/sell/buyback). Hub is a district map. Vendor Row is separate freestanding shops.
- **Raid UI stays out of the screen center.** Alerts, banners, and the low-time warning go to an edge or a small top lane, never over the middle during a fight. New raid UI follows this. Floating world text (exit and crate lift signs, hack progress) must not grow as you walk up to it: attach `RaidLabel.attach(label)` (`scripts/visual/raid_label.gd`) to any new billboarded `Label3D` in a raid, and show progress such as hacking in the top-right stack (`ExtractFeedback`), not as big text in the world.
- **Flashlight** (T, or View + R3 on a pad; `scripts/robot/flashlight.gd`, tuning `data/mechanics/flashlight.json`): a head-mounted beam for dusk, night and the Underworks. It has a battery (drains lit, refills off, locks out when dry) and a stealth cost (enemies see a lit beam in the dark from farther, via `ModFx.detect_mult`). Its HUD chip sits on the left edge and stays hidden on a new pilot's first raid until used.
- **No text over anything you can loot (owner, Dec 24; replaces "wreck tags are always on").** Containers, crates, sealed rooms, dig sites, supply drops, dropped parts and wrecks carry no floating label. Up close, the prompt names it: "Press [E] to search <name>", with what matters on a short second line (affixes, a Jackpot part, runs left on your own wreck; `PlayerRobot.pickup_prompt` and `wreck_prompt`). Tier colours, beacons and small printed lettering on the model are fine.
- **Enemy overhead tags and markers show only during Echo Ping** (tags on live bounty targets and haulers are always on). Per-frame visuals on enemies must not depend on `_process` of a sleeping bot.
- The player's companion is untouchable and never targeted.
- Optic zoom goes up to 4x. The raid clock box shows on demand and auto-shows for the last 30 seconds.
- **Graphics presets:** Low, Medium (new players' default), High, Ultra. Screen-space bounce light (SSIL) and outdoor volumetric fog are Ultra only; reflections (SSR) start at High. Put new heavy effects on the right rung of `PostFX` (`scripts/visual/post_fx.gd`), never on Medium. The `QualityGovernor` only ever lowers the preset when the frame rate stays low, only for a level the player did not pick, and says so quietly at the bottom edge. The hub must stay as bright and readable on every preset.
- **Shadows are a budget:** `ShadowTrim` turns off shadows for text, sprites and tiny meshes after a scene is built (opt out with meta `keep_shadow`). The hub moon's shadows reach 40 m and the moon is off inside roofed rooms (`HubMoon`); a new roofed hub room goes in `HubMoon.INDOOR_ZONES`.

**Onboarding (in progress)**
- A new player must not face every system at once. Introduce mechanics gradually: staged mech bay tabs, a short first training with a per-tab intro, a staged first-raid HUD, and a simple hub arrival. Treat any new always-on UI as something that needs a stage in that ramp.

## 10. Code conventions

- Data first: tuning lives in `data/**/*.json` (loot, maps, economy, heat, home base, hub). Prefer a data change to a code change. Loot and builder JSON files merge by section, so add a new file rather than edit a shared one.
- New autoloads and `class_name` scripts need `--import` before tests see them.
- Hub modules auto-load from `scripts/hub/modules/`. Tables and machines must settle or refund chips in `_exit_tree`.
- Changing a save format: bump its save version and migrate old saves.
- **Raid CPU budget:** a raid map holds ~650 containers, ~830 floating labels and ~70 bots and drones, so a script that loops over one of those groups every physics tick or frame costs milliseconds (the Dec 24 fight profile found 1.6 ms for the container scan and 1.4 ms for the label scaler). Keep a near list or park far nodes instead, and swap or spawn robots a few per frame, never a whole wave in one frame. Profile with `tests/lag_probes/fight.tscn` (see `docs/raid-performance.md`).
- Every feature ships with a test (`tests/<name>_test.tscn`) and, if it has visuals, a shots scene. Update the relevant doc in `docs/` when you change a system's contract.
- Deployment interfaces: `docs/deployment-interfaces.md`. Dev tools (F10 panel, ops dashboard): `docs/DEV_TOOLS.md`. Playtest profiles: `docs/PLAYTESTING.md`.

## 11. Doing it well

- **Say what you did, and what you didn't.** If a test fails, report the output. If you skipped a step, say so. Don't call something done unless you verified it.
- When a request can be read two ways, start on the likelier reading and state which you chose.
- Prefer steps that can be undone. Ask before anything that can't: changes to production, bulk deletes, anything sent outside the repo.
- Unsure about a design question that changes the game's direction? Ask the owner once, with a recommendation, and keep working on the recommended option meanwhile.
- When you learn a rule that a future agent would otherwise have to ask again, add it to this file in your PR.

## 12. Starting a review thread (checklist for a fresh reviewer)

A review thread owns one release: read the PRs, merge them on one integration branch, run the tests, build the zip and notes, hand off, and close.

1. **Setup.** Godot 4.8 as in section 6, then `--import`. Fetch each PR head by name (`git fetch origin pull/N/head:refs/heads/gN`); a stacked PR includes the one under it. Merge in dependency order onto a branch cut from the latest `main`, keeping both sides of a conflict. After a hand-resolved conflict, grep for helpers the other side removed (a lost function once broke every hub test).
2. **Read the diffs** (several read-only subagents are fine, told not to run Godot while a suite runs). Look for: raid CPU budget loops, heavy effects on Medium, new always-on UI, the loot rules in section 9, missing `.uid` files, and tests that were weakened.
3. **Test.** Pick the level (section 4). For the full suite, wipe `app_userdata`, then run the three shards in parallel on three machines or threads, each with its own `XDG_DATA_HOME`: `bash tests/run_all.sh <godot> 1/3`, `2/3`, `3/3`. The shard script deals the slow suites out first so the three finish at about the same time. Re-run any failure alone, with a fresh `XDG_DATA_HOME` and a long timeout (about 600 s), before judging it.
4. **Known flaky suites** (each passed alone on plain code): `c84_loadout_bag`, `garage` and `raid_container_reach` (the last two need 270 to 360 s alone, longer than the 180 s suite timeout), `hud_layering` (about 1 run in 3), `raid_water_shot`, `pilot_cam_refit`, `deploy_test` (safe-zone spawn check, about 1 in 3), `companion_test`, and `director_test` ("rival stripped the wreck", rare). A flake that keeps coming back needs a root-cause PR.
5. **Merge.** Push the integration branch, open a draft PR with a plain title, mark it ready (`gh api -X POST repos/<owner>/<repo>/pulls/N/ccr/ready_for_review`), and merge with `commit_title` set to the same plain text. Included PRs may not close by themselves (a squash never closes them): check they are in `main`, then close them by hand with a comment.
6. **Screenshots** (section 7): 8 to 12 off-screen JPEGs at about 960 px, with no pilot callsign, usernames or paths.
7. **Notes and README.** Notes go in `docs/release-notes/<date>/NOTES.md` with the JPEGs, in player terms: what to review, what's new, what to expect, known issues, tests that ran. Say plainly what was not measured (frame rates on a real graphics card have not been). Update `README.md` as in section 3.
8. **Zip.** Check out `main`, `--import`, write `data/build_info.json` (`{"commit","date","branch":"main","run":0}`), export with `godot --headless --export-release "Windows Desktop" <dir>/Scrapline.exe`, delete the build info file, then zip `Scrapline.*` as `Scrapline-Windows.zip`. The export filter already leaves out unused pilot piece copies, review folders, READMEs and manifests.
9. **Hand-off.** A cloud session cannot create or edit GitHub releases (section 5). Put the zip and the notes in the shared project files folder and tell the coordinator the paths, a suggested tag (`scrapline-<date>`), the tests that ran, the flakes, and anything left out. The coordinator has a session with release access publish it. Don't say it is published until that session confirms.
10. **Record and close.** Save to project memory what a later reviewer would otherwise have to ask again, then close the thread.
