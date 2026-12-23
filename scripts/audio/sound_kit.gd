extends Node
## SoundKit (autoload, C50): everything you hear outside weapon fire.
## - UI: every BaseButton gets hover / click / confirm / back sounds, and a
##   deny buzz when a disabled button is clicked (UI bus). C106: buttons also
##   get UiMotion's hover / press tweens, windows opened through UiMotion
##   whoosh in and out ("ui_open" / "ui_close") and tab switches tick
##   ("ui_tab") and fade the new page in.
## - Gameplay stings: loot pickup by tier, extract call / extracted / link
##   severed, Red Yard gate seal / unseal, ability and gadget use, robot
##   footsteps by leg type, thunder after lightning (SFX bus).
## - Ambient beds per place (yard wind, industrial hum, hub crowd, rain) on
##   the Ambient bus and an adaptive music layer on the Music bus: a calm pad
##   everywhere, plus a tension layer in the Red Yard, the Ring and combat.
## Sounds are synthesised by SoundSynth (no assets) in a worker thread and
## cached as AudioStreamWAV for the run. Runs without a sound device
## (headless tests, CI, dummy driver) never synthesise or play anything; calls are still counted in `plays` and the
## context / music state still updates, so tests can check the wiring.
## Systems find each other through SceneTree.node_added (buttons, worlds,
## gates, extract points, weather, abilities), so gameplay scripts only
## need a line where no signal exists (loot taken, run end, footfalls).

const UI_BUS := "UI"
const SFX_BUS := "SFX"
const MUSIC_BUS := "Music"
const AMB_BUS := "Ambient"
const POOL_2D := 5          # per bus
const POOL_3D := 12
const STEP_RANGE := 24.0    # AI footsteps beyond this are not played
const COMBAT_HOLD := 8.0    # seconds of tension after the last shot / hit
const FADE_PER_S := 0.45    # linear volume change per second (beds, music)
const POLL := 0.3
## Bed level (dB at full) per ambient bed.
const BED_DB := {"wind": -15.0, "hum": -19.0, "crowd": -14.0, "rain": -16.0}
const PAD_DB := -12.0
const TENSION_DB := -10.0
const CONFIRM_WORDS := ["CONFIRM", "BUY", "DEPLOY", "EQUIP", "ACCEPT", "YES", "BUILD", "SELL", "APPLY", "START", "LINK IN", "TAKE", "CLAIM", "SAVE", "REPAIR", "UPGRADE", "PLAY", "BET"]
const BACK_WORDS := ["CANCEL", "CLOSE", "BACK", "NO", "RESUME", "QUIT", "LEAVE", "EXIT"]

## name -> AudioStreamWAV, kept for the whole process.
static var buffers: Dictionary = {}

## True when nothing is synthesised or played (headless / dummy driver).
var silent: bool = false
## Requests per sound name (counted even when silent).
var plays: Dictionary = {}
## "", "hub", "garage", "ring", "yard" or "red".
var context: String = ""
## Ambient bed -> target level 0..1.
var bed_targets: Dictionary = {}
## Music targets 0..1.
var pad_target: float = 0.0
var tension_target: float = 0.0

var _world: WeakRef = null
var _combat_until: float = -100.0
var _poll_t: float = 0.0
var _now: float = 0.0
var _hover_t: float = -1.0
var _tick_t: float = -1.0
var _loot_t: float = -1.0
var _loot_tier: int = -1
var _preview_t: float = -1.0
var _gate_t: float = -1.0
var _cue_t: Dictionary = {}          # sound -> last time played (rate limit)
var _pilot_phase: float = 0.0
var _pools: Dictionary = {}        # bus -> Array[AudioStreamPlayer]
var _next: Dictionary = {}         # bus -> int
var _pool3d: Array[AudioStreamPlayer3D] = []
var _next3d: int = 0
var _beds: Dictionary = {}         # bed -> {player, level}
var _pad: AudioStreamPlayer = null
var _tension: AudioStreamPlayer = null
var _pad_level: float = 0.0
var _tension_level: float = 0.0
var _rng := RandomNumberGenerator.new()
var _mutex := Mutex.new()
var _ready_samples: Dictionary = {}  # name -> PackedFloat32Array from a worker
var _requested: Dictionary = {}       # name -> true once queued
var _tasks: Array[int] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	silent = _no_audio()
	_rng.randomize()
	for b in [UI_BUS, SFX_BUS, MUSIC_BUS, AMB_BUS]:
		if AudioServer.get_bus_index(b) < 0:   # Settings normally made them
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, b)
			AudioServer.set_bus_send(AudioServer.bus_count - 1, "Master")
	get_tree().node_added.connect(_on_node_added)
	var st := get_node_or_null("/root/Settings")
	if st and st.has_signal("changed"):
		st.connect("changed", _on_setting_changed)
	if silent:
		return
	for b in [UI_BUS, SFX_BUS]:
		var arr: Array[AudioStreamPlayer] = []
		for i in POOL_2D:
			var p := AudioStreamPlayer.new()
			p.bus = b
			add_child(p)
			arr.append(p)
		_pools[b] = arr
		_next[b] = 0
	for i in POOL_3D:
		var p3 := AudioStreamPlayer3D.new()
		p3.bus = SFX_BUS
		p3.unit_size = 8.0
		p3.max_distance = 70.0
		add_child(p3)
		_pool3d.append(p3)
	_queue(SoundSynth.ONE_SHOTS)
	_queue(SoundSynthExtra.NAMES)


func _exit_tree() -> void:
	for id in _tasks:
		WorkerThreadPool.wait_for_task_completion(id)
	_tasks.clear()
	for c in get_children():
		if c is AudioStreamPlayer:
			(c as AudioStreamPlayer).stop()
		elif c is AudioStreamPlayer3D:
			(c as AudioStreamPlayer3D).stop()


## No sound device (headless, CI, or every driver failed and Godot fell
## back to Dummy): skip synthesis and playback. `-- --soundkit-live` forces
## it on anyway (the C50 render script uses it to check the live path).
static func _no_audio() -> bool:
	if OS.get_cmdline_user_args().has("--soundkit-live"):
		return false
	return DisplayServer.get_name() == "headless" or AudioServer.get_driver_name() == "Dummy"


# ----------------------------------------------------------- synthesis
## Renders the named sounds in one worker task (main thread never stalls).
func _queue(names: Array) -> void:
	var todo: Array[String] = []
	for n in names:
		if not buffers.has(n) and not _requested.has(n):
			_requested[n] = true
			todo.append(String(n))
	if todo.is_empty() or silent:
		return
	_tasks.append(WorkerThreadPool.add_task(func() -> void:
		for n in todo:
			var a := SoundSynth.render(n)
			_mutex.lock()
			_ready_samples[n] = a
			_mutex.unlock()
	, false, "SoundKit synth"))


func _collect() -> void:
	if _ready_samples.is_empty():
		return
	_mutex.lock()
	var got := _ready_samples
	_ready_samples = {}
	_mutex.unlock()
	for n in got:
		buffers[n] = SoundSynth.to_wav(got[n], SoundSynth.rate_of(n), SoundSynth.is_loop(n))
	for i in range(_tasks.size() - 1, -1, -1):
		if WorkerThreadPool.is_task_completed(_tasks[i]):
			WorkerThreadPool.wait_for_task_completion(_tasks[i])
			_tasks.remove_at(i)


# ----------------------------------------------------------- playback
func _count(sound: String) -> void:
	plays[sound] = int(plays.get(sound, 0)) + 1


func play(sound: String, bus: String = SFX_BUS, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	_count(sound)
	if silent:
		return
	var s: AudioStreamWAV = buffers.get(sound)
	var pool: Array = _pools.get(bus, _pools.get(SFX_BUS, []))
	if s == null or pool.is_empty():
		return
	var i := int(_next.get(bus, 0))
	_next[bus] = (i + 1) % pool.size()
	var p: AudioStreamPlayer = pool[i]
	p.stream = s
	p.volume_db = volume_db
	p.pitch_scale = maxf(0.05, pitch * (1.0 + _rng.randf_range(-0.03, 0.03)))
	p.play()


func play_at(sound: String, pos: Vector3, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	_count(sound)
	if silent or _pool3d.is_empty():
		return
	var s: AudioStreamWAV = buffers.get(sound)
	if s == null:
		return
	var p := _pool3d[_next3d]
	_next3d = (_next3d + 1) % _pool3d.size()
	p.stream = s
	p.global_position = pos
	p.volume_db = volume_db
	p.pitch_scale = maxf(0.05, pitch * (1.0 + _rng.randf_range(-0.06, 0.06)))
	p.play()


# ----------------------------------------------------------- public API
## kind: hover, click, confirm, back, deny, open, close, tab.
func ui(kind: String) -> void:
	match kind:
		"hover":
			if _now - _hover_t < 0.05:
				return
			_hover_t = _now
			play("ui_hover", UI_BUS, -14.0)
		"confirm":
			play("ui_confirm", UI_BUS, -6.0)
		"back":
			play("ui_back", UI_BUS, -7.0)
		"deny":
			play("ui_deny", UI_BUS, -6.0)
		"open":
			play("ui_open", UI_BUS, -9.0)
		"close":
			play("ui_close", UI_BUS, -10.0)
		"tab":
			play("ui_tab", UI_BUS, -9.0)
		_:
			play("ui_click", UI_BUS, -8.0)


## C106: a soft tick as a slider moves or the cursor crosses an inventory tile.
## ratio 0..1 raises the pitch along a slider; rate limited like hover.
func tick(ratio: float = 0.5) -> void:
	if _now - _tick_t < 0.04:
		return
	_tick_t = _now
	play("ui_hover", UI_BUS, -17.0, 0.85 + 0.6 * clampf(ratio, 0.0, 1.0))


## Loot taken into the bag / a hold. Take All plays one chime: within
## 0.12 s only a higher tier is played.
func loot(tier: int) -> void:
	tier = clampi(tier, 0, PartDB.TIER_NAMES.size() - 1)
	if _now - _loot_t < 0.12 and tier <= _loot_tier:
		return
	_loot_t = _now
	_loot_tier = tier
	play("loot_%d" % tier, SFX_BUS, -7.0 + tier * 0.6)


func extract_called() -> void:
	play("extract_start", SFX_BUS, -5.0)


## End of a run: the lift took you (extracted) or the link was severed.
func run_end(extracted: bool) -> void:
	play("extract_done" if extracted else "link_severed", SFX_BUS, -3.0)
	_combat_until = -100.0


func gate(sealed: bool) -> void:
	if _now - _gate_t < 0.4:   # several gates seal on the same frame
		return
	_gate_t = _now
	play("gate_seal" if sealed else "gate_unseal", SFX_BUS, -2.0)


func ability(robot: Node, gadget: bool = false) -> void:
	var sound := "gadget" if gadget else "ability"
	if robot == null or _gname(robot) == &"PlayerRobot":
		play(sound, SFX_BUS, -5.0)
	elif robot is Node3D and _near_camera((robot as Node3D).global_position, 40.0):
		play_at(sound, (robot as Node3D).global_position, -3.0)


## A foot came down. kind: biped / quad / spider (RobotAnim leg kinds).
## The player's own steps play in the headset; nearby bots positionally.
func footstep(robot: Node3D, kind: String, stride: float) -> void:
	_count("footfall")
	# Robot footfalls only in raids and the Ring. In the hub / garage every
	# idle and walking bot (plaza crowd, lineup wall, previews) stepped at
	# once and it read as a swooshing wash (Tyler 12/17).
	if not context in ["yard", "red", "ring", ""]:   # "" = no world (tests)
		_count("footfall_offworld")
		return
	var sound := "step_" + (kind if kind in ["biped", "quad", "spider"] else "biped")
	var pitch := 1.0 if kind != "spider" else _rng.randf_range(0.9, 1.15)
	if robot == null or _gname(robot) == &"PlayerRobot":
		_count("footfall_headset")
		play(sound, SFX_BUS, -13.0 + 4.0 * clampf(stride, 0.0, 1.0), pitch)
	elif _near_camera(robot.global_position, STEP_RANGE):
		_count("footfall_positional")
		play_at(sound, robot.global_position, -6.0, pitch)


## Thunder for a lightning strike at `pos`: delayed and darker with distance.
func thunder(pos: Vector3) -> void:
	var cam := get_viewport().get_camera_3d() if get_viewport() else null
	var d := cam.global_position.distance_to(pos) if cam else 40.0
	var sound := "thunder_near" if d < 35.0 else "thunder_far"
	var vol := clampf(-1.0 - d * 0.06, -14.0, -1.0)
	var delay := clampf(d / 120.0, 0.05, 2.5)
	if silent:
		_count(sound)
		return
	get_tree().create_timer(delay, true).timeout.connect(play.bind(sound, SFX_BUS, vol, _rng.randf_range(0.85, 1.1)))


## Anything that means a fight is on (player fired or was hit).
func combat_ping() -> void:
	_combat_until = _now + COMBAT_HOLD


func in_combat() -> bool:
	return _now < _combat_until

# ----------------------------------------------------------- second pass
## Hub, casino, arena, loot handling, movement, workshop and arcade sounds
## (SoundSynthExtra). Every cue is rate-limited per sound so a payout that
## moves ten chip stacks on one frame plays once, not ten times.
const CUE_GAP := 0.05
const CUE_RANGE := 30.0


func _cue_ok(sound: String, gap: float) -> bool:
	if _now - float(_cue_t.get(sound, -100.0)) < gap:
		_count(sound + "_skipped")
		return false
	_cue_t[sound] = _now
	return true


## Headset / non-positional cue on the SFX bus.
func cue(sound: String, volume_db: float = 0.0, pitch: float = 1.0, gap: float = CUE_GAP) -> void:
	if _cue_ok(sound, gap):
		play(sound, SFX_BUS, volume_db, pitch)


## Positional cue at a Node3D or a Vector3, skipped beyond `range_m` from
## the camera (other tables across the casino stay quiet).
func cue_at(sound: String, where: Variant, volume_db: float = 0.0, range_m: float = CUE_RANGE, gap: float = CUE_GAP, pitch: float = 1.0) -> void:
	var pos: Vector3
	if where is Node3D:
		if not is_instance_valid(where) or not (where as Node3D).is_inside_tree():
			return
		pos = (where as Node3D).global_position
	elif where is Vector3:
		pos = where
	else:
		return
	if not silent and not _near_camera(pos, range_m):
		return
	if _cue_ok(sound, gap):
		play_at(sound, pos, volume_db, pitch)


## Same as cue_at, for static helpers that only have a node: finds the
## autoload through the node's tree (no-op outside a tree).
static func cue_from(node: Node, sound: String, volume_db: float = 0.0, range_m: float = CUE_RANGE) -> void:
	if node == null or not node.is_inside_tree():
		return
	var sk := node.get_tree().root.get_node_or_null("SoundKit")
	if sk:
		sk.call("cue_at", sound, node, volume_db, range_m)


## Result of a gamble for the player: net Chips won (>0), lost (<0), push (0).
func gamble_result(net: int, big: bool = false) -> void:
	if net > 0:
		cue("win_big" if big else "win_small", -4.0 if big else -6.0, 1.0, 0.5)
		if big:
			cue("coin_shower", -8.0, 1.0, 0.5)
	elif net < 0:
		cue("lose", -9.0, 1.0, 0.5)


## The hub pilot walked: call every frame with the walk animation clock;
## a step plays each time a foot comes down (half a swing cycle).
func pilot_walk(anim_t: float, speed01: float) -> void:
	if speed01 < 0.15:
		_pilot_phase = floorf(anim_t * 9.0 / PI)
		return
	var ph := floorf(anim_t * 9.0 / PI)   # PilotModel swings sin(t * 9)
	if ph != _pilot_phase:
		_pilot_phase = ph
		_count("pilot_footfall")
		if _cue_ok("pilot_step", 0.12):
			play("pilot_step", SFX_BUS, -17.0 + 5.0 * speed01, _rng.randf_range(0.92, 1.08))


# ----------------------------------------------------------- discovery
static func _gname(n: Object) -> StringName:
	var s: Variant = n.get_script() if n else null
	return (s as Script).get_global_name() if s is Script else &""


func _on_node_added(n: Node) -> void:
	if n is BaseButton:
		_hook_button(n as BaseButton)
		return
	if n is TabContainer:
		_hook_tabs(n as TabContainer)
		return
	var s: Variant = n.get_script()
	if not s is Script:
		return
	match (s as Script).get_global_name():
		&"PlayerRobot":
			n.connect("weapon_fired", _on_player_fired)
			n.connect("damaged", _on_player_damaged)
			if n.has_signal("dashed"):
				n.connect("dashed", _on_player_dashed)
		&"CoreAbility":
			n.connect("used", _on_ability_used.bind(n))
		&"GadgetBelt":
			n.connect("used", _on_gadget_used)
		&"RedGate":
			n.connect("sealed", _on_gate.bind(true))
			n.connect("unsealed", _on_gate.bind(false))
		&"ExtractPoint":
			n.connect("called", _on_extract_called)
		&"Weather":
			n.connect("lightning_strike", thunder)
		&"DeployWorld", &"Hub":
			_world = weakref(n)
		_:
			var path := (s as Script).resource_path
			if path.ends_with("/garage/garage.gd") or path.ends_with("/arena/ring_fight.gd") or path.ends_with("/yard/yard.gd"):
				_world = weakref(n)


func _hook_button(b: BaseButton) -> void:
	b.pressed.connect(_on_button_pressed.bind(b))
	b.mouse_entered.connect(_on_button_hover.bind(b))
	b.gui_input.connect(_on_button_input.bind(b))
	UiMotion.hook_button(b)


## C106: a clicked tab ticks; whichever way the tab changes, its page fades in.
func _hook_tabs(tc: TabContainer) -> void:
	tc.tab_clicked.connect(func(_i: int) -> void: ui("tab"))
	tc.tab_changed.connect(func(i: int) -> void:
		if is_instance_valid(tc):
			UiMotion.reveal(tc.get_tab_control(i)))


func _on_button_pressed(b: BaseButton) -> void:
	var text := ""
	if b is Button:
		text = (b as Button).text.strip_edges().to_upper()
	ui(button_kind(text))


## Which UI sound a button with this (upper-case) label makes.
static func button_kind(text: String) -> String:
	for w in BACK_WORDS:
		if text == w or text.begins_with(w + " ") or text.ends_with(" " + w):
			return "back"
	for w in CONFIRM_WORDS:
		if text.begins_with(w):
			return "confirm"
	return "click"


func _on_button_hover(b: BaseButton) -> void:
	if not b.disabled and b.is_visible_in_tree():
		ui("hover")


func _on_button_input(ev: InputEvent, b: BaseButton) -> void:
	if b.disabled and ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed \
			and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		ui("deny")


func _on_player_fired(_slot: String, _from: Vector3, _to: Vector3) -> void:
	combat_ping()


func _on_player_dashed(_dir: Vector3) -> void:
	cue("dash", -4.0)


func _on_player_damaged(_slot: String, _attacker: Variant) -> void:
	combat_ping()


func _on_ability_used(_id: String, ab: Node) -> void:
	var r: Variant = ab.get("robot")
	ability(r as Node if r is Node else null)


func _on_gadget_used(_id: String, _slot: int) -> void:
	ability(null, true)


func _on_gate(_g: Node, sealed: bool) -> void:
	gate(sealed)


func _on_extract_called(_p: Node, caller: Node) -> void:
	if caller == null or _gname(caller) == &"PlayerRobot":
		extract_called()


func _on_setting_changed(key: String) -> void:
	# Moving a volume slider previews its bus.
	if silent or not key.begins_with("vol_") or _now - _preview_t < 0.15:
		return
	_preview_t = _now
	match key:
		"vol_ui", "vol_master":
			play("ui_click", UI_BUS, -6.0)
		"vol_sfx":
			play("step_biped", SFX_BUS, -6.0)


func _near_camera(pos: Vector3, r: float) -> bool:
	var cam := get_viewport().get_camera_3d() if get_viewport() else null
	return cam != null and cam.global_position.distance_to(pos) <= r


# ----------------------------------------------------------- context
func _process(delta: float) -> void:
	_now += delta
	_collect()
	_poll_t -= delta
	if _poll_t <= 0.0:
		_poll_t = POLL
		update_context()
	if not silent:
		_mix(delta)


## Works out where we are and sets the ambient / music targets.
func update_context() -> void:
	var w: Node = _world.get_ref() as Node if _world else null
	if w != null and not w.is_inside_tree():
		w = null
	bed_targets = {}
	pad_target = 0.0
	tension_target = 0.0
	context = ""
	if w == null:
		return
	var g := _gname(w)
	var path := (w.get_script() as Script).resource_path
	if g == &"Hub":
		context = "hub"
		bed_targets = {"crowd": 1.0, "hum": 0.3}
		pad_target = 1.0
		# Indoors (Pilot Bay, Base, hangar) there is no crowd: the crowd bed
		# read as a constant swoosh there (Tyler 12/17). Hum only.
		var pl: Variant = w.get("pilot")
		if pl is Node3D and w.has_method("zone_at"):
			var zone := String(w.call("zone_at", (pl as Node3D).global_position))
			if zone in ["pilot_bay", "base", "hangar"]:
				context = "hub_indoor"
				bed_targets = {"hum": 0.6}
	elif path.ends_with("garage.gd"):
		context = "garage"
		bed_targets = {"hum": 0.7}
		pad_target = 0.8
	elif path.ends_with("ring_fight.gd"):
		context = "ring"
		bed_targets = {"crowd": 1.0}
		pad_target = 0.7
		tension_target = 1.0
	else:
		var zone: Variant = w.get("player_zone")
		var red: bool = zone is String and zone == "red"
		context = "red" if red else "yard"
		var wind := 0.5
		var rain := 0.0
		var wx: Variant = w.get("weather")
		if wx is Node and is_instance_valid(wx):
			var cur := String((wx as Node).get("current"))
			if cur in ["thunderstorm", "dust_storm"]:
				wind = 1.0
			var vis: Variant = (wx as Node).get("current_visual")
			if vis is Dictionary:
				rain = clampf(float((vis as Dictionary).get("rain", 0.0)), 0.0, 1.0)
		bed_targets = {"wind": wind * (0.6 if red else 1.0), "hum": 1.0 if red else 0.25}
		if rain > 0.05:
			bed_targets["rain"] = rain
		var mid: Variant = w.get("map_id")   # biomes: cave machinery / lunar suit hum instead of wind
		var bb := Biome.bed_targets(String(mid), red) if mid is String else {}
		if not bb.is_empty():
			bed_targets = bb
		pad_target = 1.0
		tension_target = 0.7 if red else 0.0
		if in_combat():
			tension_target = 1.0
		if w.get("run_over") == true:
			tension_target = 0.0
			pad_target = 0.6
	var need: Array = bed_targets.keys()
	if pad_target > 0.0:
		need.append_array(["music_pad", "music_tension"])
	_queue(need)


func _mix(delta: float) -> void:
	var step := FADE_PER_S * delta
	for bed in BED_DB:
		var tgt := float(bed_targets.get(bed, 0.0))
		var e: Dictionary = _beds.get(bed, {})
		if e.is_empty():
			if tgt <= 0.0 or not buffers.has(bed):
				continue
			var p := AudioStreamPlayer.new()
			p.bus = AMB_BUS
			p.stream = buffers[bed]
			add_child(p)
			e = {"player": p, "level": 0.0}
			_beds[bed] = e
		var lv := move_toward(float(e["level"]), tgt, step)
		e["level"] = lv
		var pl: AudioStreamPlayer = e["player"]
		pl.volume_db = float(BED_DB[bed]) + linear_to_db(maxf(lv, 0.0001))
		if lv <= 0.0 and pl.playing:
			pl.stop()
		elif lv > 0.0 and not pl.playing:
			pl.play(_rng.randf() * pl.stream.get_length())
	# Music: both layers share one 16 s loop and start together, so the
	# tension layer always lands on the pad's chords.
	if _pad == null:
		if pad_target <= 0.0 or not buffers.has("music_pad") or not buffers.has("music_tension"):
			return
		_pad = AudioStreamPlayer.new()
		_pad.bus = MUSIC_BUS
		_pad.stream = buffers["music_pad"]
		add_child(_pad)
		_tension = AudioStreamPlayer.new()
		_tension.bus = MUSIC_BUS
		_tension.stream = buffers["music_tension"]
		add_child(_tension)
	_pad_level = move_toward(_pad_level, pad_target, step * 0.6)
	_tension_level = move_toward(_tension_level, minf(tension_target, maxf(pad_target, 0.0001)), step * (1.5 if tension_target > _tension_level else 0.5))
	_pad.volume_db = PAD_DB + linear_to_db(maxf(_pad_level, 0.0001))
	_tension.volume_db = TENSION_DB + linear_to_db(maxf(_tension_level, 0.0001))
	if _pad_level <= 0.0:
		if _pad.playing:
			_pad.stop()
			_tension.stop()
	elif not _pad.playing:
		_pad.play()
		_tension.play()
