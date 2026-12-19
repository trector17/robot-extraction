# Scrapline Ops - live production dashboard + swarm command center

A local web dashboard that watches every agent worktree, the shared game build,
test runs and the running game, and lets you launch whitelisted Godot jobs.
Python 3 standard library only, works offline, binds to `127.0.0.1` only.

## Start it

* Double-click **`Ops-Dashboard.bat`** (checkout root, next to `Playtest.bat`).
  It uses `C:\Python314\python.exe` (else `py -3`, else `python`), starts the
  server on port 8765 and opens http://127.0.0.1:8765/ . Close the window to stop.
* Or by hand: `python tools/ops/ops_server.py [--port 8765] [--root ROOT]
  [--godot PATH] [--user-dir DIR] [--open]`.
* `ROOT` is auto-detected: the folder that holds `Source/` and `worktrees/`
  (the parent of the checkout that contains this script, or `worktrees/..`).
* Optional settings: copy `ops_config.example.json` to `ops_config.json`
  (git-ignored). Godot defaults to `%USERPROFILE%\Desktop\Godot_v4.8-stable_win64.exe`
  or the path in `Source/godot-path.txt`; the game user dir defaults to
  `%APPDATA%\Scrapline Foundry`.

* **Plain clone works too** (e.g. GitHub Desktop's `robot-extraction` folder with no
  `Source/` + `worktrees/` layout): the clone itself is treated as the main checkout.

### Cloud agents (GitHub lanes)
Most agent threads now work in the cloud on GitHub branches and open PRs, so the
dashboard also polls the repo named by the main checkout's `origin` remote
(override with `"github_repo": "owner/repo"`; turn off with `"github": false`).
Every 90 s it reads open/recent PRs, repo events and main's commits, using ETags.
Unauthenticated is fine for the public repo (60 calls/hour); set `GITHUB_TOKEN`
(or `GH_TOKEN`, or `"github_token"` in `ops_config.json`) for 5,000/hour.

Ops data lives in `ROOT/ops/` (outside git): `activity.jsonl`, `tasks.json`,
`events.jsonl`, `jobs.json`, `test_results.json`, `jobs/<id>.log`.

## Panels

| Panel | Shows |
|---|---|
| **Header** | clock, active/total agents, running jobs, last pck export (age + size), `export.lock` state + holder, game fps, connection state |
| **Cloud agents (GitHub)** | one card per open PR, PR merged in the last 24 h, and branch pushed in the last 24 h without a PR: ACTIVE (updated/pushed in the last 10 min), IDLE, MERGED; PR link, draft flag, branch, author, last push. Header chip shows active cloud agents; GitHub pushes/PR opens and merges/reviews/comments go into the Activity feed as `github` |
| **Swarm lanes** | one card per git worktree (from `git worktree list`): status badge, branch, last commit time + message, commits ahead/behind `main`, merged?, dirty file count, latest agent log line, most recently modified files. ACTIVE = a commit or file change in the last 10 min; MERGED = nothing ahead of main and clean; STALE = nothing for 24 h; else IDLE |
| **Activity** | merged timeline (filterable): commits on all branches (last 4 days), file change bursts per worktree (mtime scan), pck re-exports and new `.bak` files, `export.lock` acquire/release, dashboard job events, worktrees added/removed, and everything agents post with `ops_log.py` / `ops_task.py` |
| **Task board** | Todo / Doing / Blocked / Done from `ROOT/ops/tasks.json`; hover a card for start/block/done buttons; add tasks from the header row |
| **Command center** | pick a target checkout (main or any worktree) and run: one test scene, all tests (`tests/*_test.tscn`, import first, 180 s per suite), import, or export pck. Queue with limits (1 export, 2 Godot test/import jobs, 1 job per checkout), status/duration/progress, cancel, live log tail |
| **Test results** | latest pass/fail per suite per checkout (from dashboard runs), "fails" filter |
| **Live game** | reads `dev/live.json` + `dev/schema.json` from the game user dir: fps sparkline, frame ms, scene, draw calls / nodes / memory / enemies / HP; tuning controls auto-generated from the schema (sliders, toggles, enums, action buttons, presets) which write `dev/inbox.json`; recent `dev/outbox.jsonl` results. Shows "Game not running in dev mode (start with --dev)" when live.json is older than 3 s |
| **Assets** | file counts by type in main (scripts, scenes, tests, data, art, audio, ...), files touched in the last 24 h across all checkouts (NEW = untracked/added in git) |
| **main - last 10 / pck history** | main's last commits; size of `Scrapline.pck` and every `.bak*` over time |

## Agents: how to report work (copy-paste)

Run from inside your worktree (the agent name defaults to the worktree folder).
Until `tools/ops` is merged into main, call it via
`"<ROOT>\worktrees\devtools-ops\tools\ops\..."` instead of `tools\ops\...`.

```
python tools/ops/ops_log.py --kind start    "Starting: HUD heat bar rework"
python tools/ops/ops_log.py --kind progress "heat bar drawn, wiring tooltip" --task hud-heat
python tools/ops/ops_log.py --kind asset    "art/ui/heat_icon.png 64x64 generated"
python tools/ops/ops_log.py --kind error    "ui_test fails: missing node HeatBar"
python tools/ops/ops_log.py --kind done     "HUD heat bar ready to merge (abc1234)"

python tools/ops/ops_task.py add   --title "HUD heat bar" --id hud-heat
python tools/ops/ops_task.py start --id hud-heat
python tools/ops/ops_task.py block --id hud-heat --note "needs gfx palette"
python tools/ops/ops_task.py done  --id hud-heat --note "commit abc1234"
python tools/ops/ops_task.py list
```

Add `--agent NAME` to override the name, `--root ROOT` (or env `OPS_ROOT`) if
running from elsewhere. Appends are file-locked, so many agents can log at once.
Log kinds: start, progress, done, error, asset, note.

## Live game contract (in-game DevTools autoload)

* `dev/schema.json` `{"version":1,"controls":[{key,label,group,type:"float"|"bool"|"enum"|"action",min,max,step,default,options}]}`;
  an optional top-level `"presets":["Night",...]` adds preset buttons.
* `dev/live.json` written every 0.5 s: `{"version":1,"ts","pid","fps","frame_ms","scene","values":{},"stats":{draw_calls,nodes,memory_mb,enemies,player_hp,player_hp_max}}`.
* The dashboard writes `dev/inbox.json` `{"commands":[{"id","key","value"}|{"id","action"}|{"id","preset"}]}`,
  merging with any commands the game has not consumed yet (a newer value for the
  same key replaces the pending one). Values are validated against the schema
  (floats clamped to min/max, enums checked). The game appends `{"id","ok","error","ts"}` to `dev/outbox.jsonl`.

## HTTP API

GET `/api/state` (everything), `/api/stream` (Server-Sent Events: `state` every 2 s,
`live` every 1 s), `/api/lanes`, `/api/activity?limit=&type=commit,agent`,
`/api/tasks`, `/api/assets`, `/api/jobs`, `/api/jobs/<id>/log?offset=`, `/api/tests`,
`/api/tests/scenes?target=`, `/api/live`, `/api/config`, `/api/health`.
POST (JSON) `/api/jobs` `{kind:test|test_all|import|export,target,scene?}`,
`/api/jobs/<id>/cancel`, `/api/live/command`, `/api/tasks` `{action,id,agent,title,note}`,
`/api/log` `{agent,kind,msg}`.

## Export job

Refused if `ROOT/export.lock` exists. Otherwise it creates the lock (holder
`ops-dashboard pid=... job=...`), runs
`godot --headless --path <checkout> --export-pack "Windows Desktop" <tmp>\Scrapline.pck`,
copies the current `Scrapline.pck` to `Scrapline.pck.bak-ops-<timestamp>`,
installs the new pck, and removes the lock in `finally` (only if it is still its
own lock). If the game is running and holds the pck open, the replace fails and
the job reports it.

## Security notes

* Listens on `127.0.0.1` only (refuses non-loopback hosts); requests with a
  foreign `Host` header are rejected (DNS rebinding), POSTs need
  `Content-Type: application/json` and a localhost `Origin` (blocks drive-by CSRF
  from web pages).
* No arbitrary commands: jobs are a fixed whitelist (`test`, `test_all`, `import`,
  `export`), the target must be a known git worktree and the scene must match
  `name_test.tscn` and exist. Godot is always run with `--headless` and no
  console window; arguments are passed as a list (no shell).
* Live commands are validated against the game's own schema.
* No auth: anyone who can run code as you on this PC can use it - same trust as
  the files themselves.

## Tests

`python tools/ops/test_ops.py` builds a temporary fake ROOT (git repo +
worktree, pck/backups/lock, fake Godot, fake game user dir) and checks the
scanners, concurrent log appends, the task CLI, the job whitelist, test/export
jobs, export-lock refusal, cancel/concurrency, inbox merge/validation and an
HTTP smoke test.

## Known limits

* Test pass/fail = Godot exit code (suites must `quit(1)` on failure).
* File activity is mtime polling every 10 s (no OS watcher); git is polled every 15 s.
* Job results are only for jobs run from the dashboard; agents' own test runs show
  up only if they log them.
