# Dev tools (F10)

An in-game developer panel for lighting, speed, damage, effects, sounds,
animations and a few world cheats, plus a file bridge that a local web
dashboard uses. Code: `scripts/dev/dev_tools.gd` (autoload `DevTools`,
registered last) and `scripts/dev/dev_hooks.gd` (static `DevHooks`, read by
gameplay code).

## Turning it on

It only ever turns on in a **debug build**: the Godot editor binary (what
`Playtest.bat` runs) or an exe exported with the *debug* template. A release
export, like the public `Scrapline.exe` download, keeps it off unless an empty
`dev_tools.flag` file sits next to the exe (`--dev` is ignored there). The
public zip never contains that file, so players can't reach god mode, credits
or the file bridge; Tyler adds the flag by hand to playtest from the release.

In a debug build it is **off** unless one of these is true:

| Gate | How |
| --- | --- |
| Launched from the Godot editor | F5 / F6 in the editor (an editor build with the editor's debugger attached) |
| `--dev` on the command line | `Godot_v4.8-stable_win64.exe --path . -- --dev`. `Playtest.bat` passes it. |
| Flag file | an empty file named `dev_tools.flag` next to the Godot exe that runs the project (or a debug-exported exe) |
| Tests | `DevTools.force_enable_for_tests("user://some_dir/")` / `DevTools.disable_for_tests()` |

A headless test run of the editor binary (`godot --headless --path . res://tests/x.tscn`)
does **not** turn it on. When it is off there is no processing, no input
handling, no UI and nothing is written; every `DevHooks` call returns 1.0 /
false after one bool check, so a public build behaves exactly as before.
Do not ship a `dev_tools.flag` with a release build.

## The panel

**F10** opens / closes a 420 px drawer on the right (CanvasLayer 128, above the
HUD and the pause menu). The cursor is shown while it is open and the previous
mouse mode comes back when it closes. It only consumes F10 and clicks on
itself, and it keeps working while the game is paused. Bottom row: save the
changed values as a named preset, load a preset (built-ins: Day, Dusk, Night,
Overcast), reset everything.

## Controls

| Key | Type | What it does |
| --- | --- | --- |
| `lighting.sun_energy` | float 0–4 | brightest visible DirectionalLight3D in the scene |
| `lighting.sun_temp` | float 1500–12000 K | sun colour (Kelvin → RGB) |
| `lighting.sun_pitch` / `lighting.sun_yaw` | float deg | sun global rotation |
| `lighting.ambient_energy` | float 0–4 | Environment ambient light energy |
| `lighting.fog`, `lighting.fog_density` | bool, float 0–0.1 | Environment fog |
| `lighting.exposure` | float 0.1–4 | tonemap exposure |
| `lighting.glow`, `lighting.glow_intensity` | bool, float 0–4 | glow |
| `lighting.ssao`, `lighting.ssr` | bool | SSAO / SSR |
| `action.light_day` / `_dusk` / `_night` / `_overcast` | action | built-in lighting presets |
| `speed.time_scale` | float 0.05–4 | Engine.time_scale |
| `speed.player_move` | float 0.1–5 | player bot move speed (Robot.move_speed hook) |
| `speed.enemy_move` | float 0–5 | every non-player-team robot's move speed |
| `action.slowmo_toggle` | action | 0.25x ↔ previous time scale |
| `damage.dealt_mult` | float 0–10 | damage the player's bot deals (Robot.take_hit hook) |
| `damage.taken_mult` | float 0–10 | damage the player's bot takes |
| `damage.god_mode` | bool | the player's bot takes no damage |
| `damage.one_hit_kills` | bool | the player's hits deal 1,000,000 |
| `action.heal` | action | refill every intact part, clear heat and shutdown |
| `action.kill_nearby` | action | kill non-player robots within 60 m |
| `effects.postfx` | bool | glow/SSAO/SSR/SSIL/SDFGI/fog/volumetric fog/adjustments off (restored when on) |
| `effects.postfx_quality` | enum low/medium/high/ultra | PostFX.set_quality (not saved to Settings) |
| `effects.shake`, `effects.shake_scale` | bool, float 0–3 | pilot camera shake (PilotCamera hook) |
| `effects.particles` | bool | hides every GPU/CPU particle node, including ones spawned later |
| `effects.stats_overlay` | bool | top-left FPS, frame ms, draw calls, nodes, memory, enemies, scene, time scale, player HP |
| `sound.vol_<bus>` | float 0–1.5 | bus volume (master, sfx, ui, music, ambient), not saved to Settings |
| `sound.mute_<bus>` | bool | bus mute |
| `sound.cue` | enum | every SoundSynth / SoundSynthExtra one-shot |
| `action.play_cue` | action | plays the chosen cue on the UI bus |
| `anim.speed` | float 0–4 | RobotAnim playback rate (RobotAnim._process hook) |
| `anim.freeze` | bool | freezes RobotAnim (walk cycles, flinch, topple) |
| `action.anim_stagger` | action | staggers the player's bot (rock-back pose) |
| `action.anim_flinch` | action | big hit flinch on every robot rig |
| `world.enemy_ai` | bool | off parks every EnemyRobot's brain (they stand still and stop shooting); rivals keep their own loop |
| `action.add_credits` | action | +1000 Credits through HubState.change (saved like any wallet change) |
| `action.teleport_extract` | action | moves the player's bot to the nearest extract point |
| `action.reset_all` | action | every control back to default, scene lighting restored, time scale 1 |

Lighting values mirror the scene until you touch them; touched values are
re-applied every 0.5 s (weather and day cycles move the sun) and after scene
changes. Reset puts the scene's own values back.

## Code API

```gdscript
DevTools.schema()            # Array of {key,label,group,type,min,max,step,default,options}
DevTools.get_value("speed.time_scale")
DevTools.set_value("speed.time_scale", 0.5)   # "" or an error string
DevTools.run_action("action.heal")            # "" or an error string
DevTools.reset_all()
DevTools.save_preset("Boss test"); DevTools.load_preset("Night")
DevHooks.mult(&"damage.dealt_mult"); DevHooks.flag(&"damage.god_mode")   # 1.0 / false when off
```

Gameplay hooks (one line each): `Robot.take_hit` (`DevHooks.damage`),
`Robot.move_speed` (`DevHooks.speed_mult`), `PilotCamera.update_view`
(`DevHooks.shake_scale`), `RobotAnim._process` (`DevHooks.anim_scale`).

## Dashboard bridge

All files live in `user://dev/`, which is `%APPDATA%\Scrapline Foundry\dev\` on Windows.

- `schema.json` — written on enable: `{"version":1,"controls":[...schema...]}`.
- `live.json` — every 0.5 s of real time (time scale does not slow it), written
  to `live.json.tmp` then renamed:
  `{"version":1,"ts":<unix float>,"pid":<int>,"fps":..,"frame_ms":..,"scene":"res://...tscn","values":{key:value},"stats":{"draw_calls":..,"nodes":..,"memory_mb":..,"enemies":..,"player_hp":..,"player_hp_max":..}}`.
  Stats that do not apply (no player bot) are `null`.
- `inbox.json` — polled every 0.25 s; read, deleted, then applied in order:
  `{"commands":[{"id":"abc","key":"speed.time_scale","value":0.5},{"id":"def","action":"action.heal"},{"id":"g","preset":"Night"}]}`.
  Write it atomically (tmp + rename) from the dashboard.
- `outbox.jsonl` — one line per command: `{"id":"abc","ok":true,"error":null,"ts":<unix float>}`.
  Trimmed to the newest 100 lines once it passes 200.
- `presets.json` — `{"version":1,"presets":{"name":{key:value}}}`.

## Test

`godot --headless --path . res://tests/dev_tools_test.tscn`
