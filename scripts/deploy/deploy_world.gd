class_name DeployWorld
extends Node3D
## One deployment run in a map (Rustfield by default). Puts the deployment
## modules together and runs the zone rules:
##   Weather       sky, day/night, weather patterns, lightning
##   WorldGen      the 480 m map: districts, roads, enterable buildings, cover
##   ExtractPoint  fixed beacons (Outer Yard) and call-in lifts (Red Yard)
##   EnemyDirector rogue bot rosters, the boss, alert waves, AI rival pilots
##   Minimap       corner scanner + full map on M
## Zone rules (data/maps.json):
##   - Red Yard gates are one way (zones.red.one_way, default true): hold
##     Interact at a gate to unseal it, and it seals behind you. Once inside,
##     you extract from the Red Yard. With one_way false, leaving through a
##     gate triggers a gate scan instead (the old rule).
##   - Red Yard extracts must be called in: a flare everyone sees, opens
##     after call_seconds, stays open open_seconds.
##   - Death follows the zone's death rule. In the Red Yard you lose
##     equipped parts too, except the ones covered by Recall Tags.
## Same public API as the old Yard (group "yard", log_msg, spawn_part_pickup,
## end_run, player, run_over) so robots and pickups work unchanged.

signal zone_changed(robot: Robot, from_zone: String, to_zone: String)

const RustfieldColliders := preload("res://scripts/deploy/rustfield_colliders.gd")
const PlayerRobotScript := preload("res://scripts/robot/player_robot.gd")
const PickupScript := preload("res://scripts/yard/pickup.gd")
const LOOT_CONTAINER_PATH := "res://scripts/loot/loot_container.gd"
const LOCKED_CRATE_PATH := "res://scripts/loot/locked_crate.gd"
const LOOT_PATH := "res://scripts/loot/loot.gd"
const END_DELAY := 3.5
const MAX_CONTAINERS := 220
const INTRO_LOG_SECONDS := 7.0

var map_id: String = ""
var player: PlayerRobot
var hud: Hud
var minimap: Minimap
var weather: Weather
var director: EnemyDirector
var events: RaidEvents  # events: live raid events + terminals (scripts/events/)
var nemesis: NemesisRun  # nemesis: persistent rival pilots (scripts/nemesis/)
var raid_clock: RaidClock  # raid clock: Outer Yard extracts close one by one (scripts/deploy/raid_clock.gd)
var sever_reason: String = ""  # raid clock: extra line on the LINK SEVERED banner
var clock_stings: int = 0  # C121: 60 s warning stings played this run
var world_info: Dictionary = {}
var extract_points: Array[ExtractPoint] = []
var rng := RandomNumberGenerator.new()
var run_over: bool = false
var _fame_stats0: Dictionary = {}   # fame: HubState.stats when the link went in
var raid_fame_paid: int = 0         # fame: Fame paid for this run (0 until extract)
var condition: Dictionary = {}      # C61: this run's yard condition (YardConditions)
var bounty_paid: int = 0            # C61: Bounty Season Credits paid on extract
var junk_run: bool = false
var extract_timer: float = 0.0
var hold_seconds: float = 5.0
var player_zone: String = "outer"
var revealed_timer: float = 0.0
var banner_timer: float = 0.0
## Raid-clock news that came in while the extract countdown owned the centre
## of the screen (playtest 2 RAID-2): [text, seconds]. Shown under the
## countdown, then as a full banner if the hold is broken.
var _held_banner: Array = []
## C18: banners that arrive while another one (or the extract countdown)
## holds the centre wait here instead of cutting it short or being dropped.
var _banner_queue: Array = []  # [[text, seconds, priority], ...], next first
var _banner_prio: int = 0       # priority of the banner on screen
const BANNER_QUEUE_MAX := 4
var _last_closed: String = ""   # raid clock: name of the beacon that went dark last
var _roof_timer: float = 0.0
var _hidden_roof: Node3D = null
var _gate_scan_seconds: float = 30.0
## One-way Red Yard (Tyler, 2026-12-12): once in, extract from the Red Yard.
var one_way_red: bool = true
var red_gates: Array[RedGate] = []
var _manifest_timer: float = 0.0  # C64: next gate manifest re-letter
var committed_red: bool = false    # player has entered the Red Yard this run (fully past a gate)
var quit_severed: bool = false     # the run ended because the pilot quit (pause menu / window close)
var quit_window_closed: bool = false  # ...by closing the window (Alt-F4 / X), not the pause menu (RAID-10)
var _red_wall_z: float = INF       # z of the Red Yard gate wall; the Red Yard is z < this
# Drop-zone safe zone (MapDB.safe_zone): no spawns/patrols inside, and for the
# first grace_seconds enemies can't spot the pilot there unless they open fire.
var drop_pos: Vector3 = Vector3.ZERO
var safe_radius: float = 80.0
var safe_timer: float = 0.0
var _gate_warned: bool = false
var _gate_warn_cooldown: float = 0.0
var _gate_hold_armed: bool = false   # Interact was freshly pressed at the gate
var crate_pings: int = 0          # Red Yard crate pings this run
var crates_lifted: int = 0        # crates sent home from a crate-only pad (Tyler 12/16)
var lifted_crates: Array = []      # their names, for the debrief
var spare_tags_used: int = 0      # spare Recall Tags spent on the last death
var treasure: Dictionary = {}     # {rooms, dig_sites} from TreasureSpawner
var wreck_rival_line: String = ""  # C57: "Rustbucket stripped ... off your wreck" for the LAST RUN board
var lost_wreck: Robot = null      # C57: your wreck from an earlier run, if it is still here


func _ready() -> void:
	var hs0 := get_node_or_null("/root/HubState")  # fame: kill counters at link-in
	if hs0:
		_fame_stats0 = (hs0.get("stats") as Dictionary).duplicate()
	add_to_group("yard")
	rng.randomize()
	if has_meta("seed"):   # fixed map for screenshots / repro (showcase --seed=N)
		rng.seed = int(get_meta("seed"))
	var requested: Variant = GameState.call("current_deploy_map") if GameState.has_method("current_deploy_map") else GameState.get("deploy_map")
	map_id = String(requested) if requested is String and String(requested) != "" and not MapDB.get_map(String(requested)).is_empty() else MapDB.default_map()
	junk_run = GameState.deploying_junk
	hold_seconds = MapDB.extract_hold_seconds() * Perks.mult("extract_time")  # progression: Extract Protocol
	_gate_scan_seconds = float(MapDB.zone(map_id, "red").get("gate_scan_seconds", 30)) * Perks.mult("gate_scan")  # progression: Ghost Protocol
	one_way_red = bool(MapDB.zone(map_id, "red").get("one_way", true))
	var cfg := MapDB.get_map(map_id)

	weather = Weather.new()
	weather.name = "Weather"
	add_child(weather)
	weather.setup(map_id, rng)
	# home: the Intel Table's forecast for this run sets the drop-in weather.
	var forecast := HomeBase.forecast_weather(map_id)
	if forecast != "" and weather.pattern_ids().has(forecast):
		weather.force(forecast)
		weather.set_raid_mode(weather.raid_mode)  # re-plan a front from the forecast pattern
	weather.weather_changed.connect(_on_weather_changed)
	weather.lightning_strike.connect(_on_lightning)
	condition = YardConditions.apply(self, map_id)  # C61: per-run yard condition (before loot/bots spawn)

	var spawn := MapDB.v3(cfg.get("spawn", [0, 72]))
	var keep_clear: Array = [{"pos": spawn, "radius": 18.0}]
	for e in MapDB.extracts(map_id):
		keep_clear.append({"pos": MapDB.v3(e["pos"]), "radius": MapDB.extract_radius() + 8.0})
	for zid in cfg.get("zones", {}):  # fixed roster spots (bosses) get open ground
		for entry in (cfg["zones"][zid] as Dictionary).get("roster", []):
			if entry.get("at") is Array:
				keep_clear.append({"pos": MapDB.v3(entry["at"]), "radius": 9.0})
	world_info = WorldGen.build(self, map_id, rng, keep_clear)
	ShadowTrim.trim(self)  # lag report 12/22: no shadows from small props (before bots and containers exist)
	DrawDistance.attach(self)  # C52: chunks, buildings, props and containers fade at the draw distance
	FarSleep.attach(self)  # raid lag: far containers stop drawing and blinking
	if Biome.shows_skyline(map_id):  # biomes: no city skyline in a cave or on the Moon
		Skyline.attach(self)  # C107: distant city skyline past the perimeter wall

	_build_extracts()
	_build_red_gates()
	drop_pos = spawn
	var sz := MapDB.safe_zone(map_id)
	safe_radius = float(sz["radius"])
	safe_timer = float(sz["grace_seconds"])
	_spawn_player(spawn)
	player.weapon_fired.connect(_on_player_fired_in_safe_zone)
	# melee, gadgets and anything else that damages a bot ends the cover too
	player.hit_landed.connect(_on_player_hit_in_safe_zone)
	if one_way_red and not red_gates.is_empty():
		player.collision_mask |= RedGate.SEAL_LAYER
		for g in red_gates:
			g.blocker = player
	_spawn_companion()
	_spawn_loot()
	lost_wreck = WreckRecovery.spawn(self, map_id)  # C57: your lost bot from an earlier run

	director = EnemyDirector.new()
	director.name = "EnemyDirector"
	director.condition = condition  # C61: Heavy Patrols / Bounty Season
	add_child(director)
	director.setup(self, map_id, rng)
	director.wave_spawned.connect(func(_i: int) -> void:
		_banner("REINFORCEMENTS INBOUND", 3.0)
		for r in director.robots():
			_tag_robot(r))
	director.rival_arrived.connect(func(r: RivalRobot) -> void: _tag_robot(r))
	for r in director.robots():
		_tag_robot(r)
	nemesis = NemesisRun.attach(self)  # nemesis: roster pilots, grudges, stolen parts, bounties
	# events: live raid events and hackable terminals (scripts/events/raid_events.gd)
	events = RaidEvents.new()
	events.name = "RaidEvents"
	add_child(events)
	events.setup(self, map_id, rng.randi())

	hud = Hud.new()
	hud.banner_top_lane = true  # Tyler 12/19: raid alerts stay out of the middle of the view
	add_child(hud)
	hud.bind(player)
	_build_raid_clock()  # raid clock: needs the extracts and the HUD
	ExtractFeedback.attach(hud, self)  # C28: hold ring, INTERRUPTED warning, lift chip
	FlashlightChip.attach(hud, Flashlight.attach(player, self))  # flashlight: T toggles a beam, battery chip on the left edge
	CompassStrip.attach(self)  # C105: compass strip + off-screen chevrons (scripts/ui/compass_strip.gd)
	var map_layer := CanvasLayer.new()
	map_layer.layer = 2
	add_child(map_layer)
	minimap = Minimap.new()
	map_layer.add_child(minimap)
	minimap.bind(self)

	_apply_cooling()
	log_msg("Link established. %s, %s." % [MapDB.zone(map_id, "outer").get("name", "Outer Yard"), cfg.get("name", map_id)])
	if hud.minimal:
		# A new pilot's first raid: one plain line instead of the weather, forecast,
		# exit plan, crate lift and Red Yard briefing (they come up when met).
		log_msg("Loot wrecks and containers, then reach a green extract beacon.", INTRO_LOG_SECONDS)
	else:
		log_msg("Weather: %s. %s" % [weather.display_name, weather.description])
		log_msg("Forecast: %s" % weather.forecast_text())
		log_msg(ExitPlan.live_line(extract_points))  # C47: which Outer Yard exits are live this run
		if not YardConditions.is_quiet(condition):  # C61
			log_msg("Yard condition: %s. %s" % [String(condition.get("name", "")), String(condition.get("description", ""))])
		var crate_txt := ExitPlan.crate_line(map_id)  # Tyler 12/16: every raid has a crate lift
		if crate_txt != "":
			log_msg(crate_txt)
		if one_way_red and not red_gates.is_empty():
			log_msg("Red Yard gates are one-way. Plan your exit on the map.", INTRO_LOG_SECONDS)
		else:
			log_msg("Red Yard is north. Expect rival pilots.", INTRO_LOG_SECONDS)
	if lost_wreck != null:  # C57
		log_msg(WreckRecovery.arrival_line(map_id))
	if junk_run:
		log_msg("Junkyard bot deployed. Nothing to lose but the haul. Junk runs earn half XP and half raid Fame, with no Red Yard XP bonus.")
	if not ExtractStreak.ignores(junk_run) and ExtractStreak.current() > 0:  # C58
		log_msg("Extract streak %d: extract for +%d%% XP and Scrap. A severed link resets it." % [ExtractStreak.current(), int(round(ExtractStreak.xp_bonus() * 100.0))])
	RunTracker.attach(self)  # progression: XP and challenge tracking
	MissionRun.attach(self)  # missions: tracked mission objectives + HUD tracker (scripts/missions/)
	RunEndScreen.track(player)  # C27: who hit you last, for the debrief
	HeatHazard.attach(self)  # C42: Smelter Row slag canals heat bots near them
	Biome.attach(self)  # biomes: gravity, tremors / floods / meteors / flares (scripts/deploy/biome.gd)
	HotZone.attach(self)  # C62: high alert pays out (HUD tag, banner)
	RepairLinks.attach(self)  # repair links: field repair stations (scripts/deploy/repair_link.gd)
	# run integrity: saved "in a run" record, so a crash or kill mid-run is
	# settled as a severed link on the next boot (RunGuard, GameState.begin_run).
	var packed := LoadoutBag.load_into(player, junk_run)  # C84: pre-run loadout bag rides in the cargo
	if not packed.is_empty():
		log_msg("Loadout bag: %d packed spare%s in the cargo. Lost if the link is severed." % [packed.size(), "" if packed.size() == 1 else "s"])
	if LoadoutBag.left_home_text() != "":
		log_msg(LoadoutBag.left_home_text())
	GameState.begin_run({"map": map_id, "zone": player_zone,
		"zone_name": String(MapDB.zone(map_id, player_zone).get("name", player_zone)), "junk": junk_run, "packed": packed})
	HandlerRadio.attach(self)  # C107: handler radio barks on key raid events (data/handler_barks.json)
	DeployBriefing.then_drop(self)  # C99 visor briefing, then the C60 drop-in (real game only)

	# Finish gameplay placements and random choices before adding scenery.
	const DistrictPack := preload("res://scripts/deploy/rustfield_districts.gd")
	var models := DistrictPack.requested(map_id, OS.get_cmdline_user_args())
	if not models.is_empty():
		var err := DistrictPack.new().attach(self, world_info, models, keep_clear, player)
		if err != OK:
			push_warning("Using original Rustfield scenery (%s)" % error_string(err))


func set_rustfield_art_visible(enabled: bool) -> void:
	var visuals := get_node_or_null("DistrictAssets") as Node3D
	if visuals:
		visuals.visible = enabled
		RustfieldColliders.set_enabled(visuals, enabled)


# ------------------------------------------------------------------ frame
func _process(delta: float) -> void:
	if run_over or player == null:
		return
	if banner_timer > 0.0:
		banner_timer -= delta
		if banner_timer <= 0.0 and extract_timer <= 0.0:
			hud.center_text = ""
			_banner_prio = 0
	if banner_timer <= 0.0 and extract_timer <= 0.0 and not _banner_queue.is_empty():
		var nxt: Array = _banner_queue.pop_front()
		_banner(String(nxt[0]), float(nxt[1]), int(nxt[2]))
	if revealed_timer > 0.0:
		revealed_timer -= delta
	_update_safe_zone(delta)
	_update_gates(delta)
	_update_zone()
	_update_crate_ping(delta)
	_update_extracts(delta)
	_roof_timer -= delta
	if _roof_timer <= 0.0:
		_roof_timer = 0.25
		_update_roofs()
	hud.enemies_left = director.alive_enemies() if director else 0
	hud.objective_text = _objective_text()


func zone_of(pos: Vector3) -> String:
	return MapDB.zone_at(map_id, pos)


func _update_zone() -> void:
	var z := _gated_zone(player.global_position)
	if z == player_zone:
		return
	var from := player_zone
	player_zone = z
	zone_changed.emit(player, from, z)
	GameState.set_run_zone(z, String(MapDB.zone(map_id, z).get("name", z)), z == "red" and one_way_red and not red_gates.is_empty(), player.global_position)
	if z == "red":
		if one_way_red and not red_gates.is_empty():
			committed_red = true
			for g in red_gates:
				g.seal()
			_banner("RED YARD · NO WAY BACK\nCall in a lift to extract", 4.0, 2)
			log_msg("The gate sealed behind you. The only way out is a Red Yard lift: stand on one to call it in.")
			log_msg("Death here costs only the haul: junkyard bot parts are never lost." if junk_run else "Death here costs your equipped parts (%s)." % _tag_line())
		else:
			_banner("ENTERING RED YARD\nRival pilots hostile · %s" % ("haul at risk" if junk_run else "equipped parts at risk"), 3.5, 2)
			log_msg("Red Yard: extracts must be called in. %s" % ("Death costs only the haul (junkyard bot)." if junk_run else "Death costs your equipped parts (%s)." % _tag_line()))
	elif from == "red" and not one_way_red:
		revealed_timer = _gate_scan_seconds
		_banner("GATE SCAN\nPosition revealed for %ds" % int(_gate_scan_seconds), 3.0)
		log_msg("Gate scan! The Red Yard knows where you are for %d seconds." % int(_gate_scan_seconds))
		if director:
			director.reveal_player(_gate_scan_seconds)


## One-way gates: hold Interact at a gate (Outer Yard side) to unseal it.
## One press, one target: the gate stands aside while a pickup, wreck,
## container or crate is in reach, and only counts a hold that started with a
## fresh press at the gate (so holding E on a search never rolls into it).
## Menus (inventory, pause) block it through input_active().
func _update_gates(delta: float) -> void:
	if red_gates.is_empty():
		return
	_manifest_timer -= delta  # C64: gate manifest boards (rivals inside, events, at stake)
	if _manifest_timer <= 0.0:
		_manifest_timer = GateManifest.REFRESH
		var mt := GateManifest.for_world(self)
		for g in red_gates:
			g.set_manifest(mt)
	_gate_warn_cooldown = maxf(0.0, _gate_warn_cooldown - delta)
	var near: RedGate = null
	var in_mouth: RedGate = null
	for g in red_gates:
		# Gate-mouth limbo (playtest 2 RAID-3): never seal an uncommitted
		# pilot in. While they're past the wall but short of the commit line,
		# the gate stays open so backing out still works.
		if g.is_open and not committed_red and _in_gate_mouth(g, player.global_position):
			g.open_timer = maxf(g.open_timer, 0.5)
			in_mouth = g
		g.tick(delta)
		if player_zone == "outer" and not committed_red and g.in_approach(player.global_position):
			near = g
	if in_mouth != null and player.prompt_text == "":
		player.prompt_text = "Gate held open · drive on to enter the Red Yard (no way back), or back out"
	if near == null:
		for g in red_gates:
			g.hold_progress = 0.0
		_gate_hold_armed = false
		_gate_warned = false
		return
	var stake := HaulValue.gate_line(map_id, player, junk_run)  # C29: what a Red Yard death costs now
	near.set_stake(stake)
	if not _gate_warned and _gate_warn_cooldown <= 0.0 \
			and _banner("ONE-WAY GATE\nExtract from Red Yard · %s\n%s" % [RunGuard.risk_line(map_id, "red", junk_run), stake], 4.5, 2):
		_gate_warned = true
		_gate_warn_cooldown = 20.0
		log_msg("Red Yard gate: one way in. Lifts inside must be called in (60 s) and every pilot sees the flare. %s." % RunGuard.risk_line(map_id, "red", junk_run))
	if near.is_open:
		_gate_hold_armed = false
		if player.prompt_text == "":
			player.prompt_text = "Gate OPEN %ds · drive through (no way back)" % ceili(near.open_timer)
		return
	var busy := player.has_interact_target() or not player.input_active() or not player.can_act()
	if busy:
		near.hold_progress = 0.0
		_gate_hold_armed = false
		return
	if Input.is_action_just_pressed("interact"):
		_gate_hold_armed = true
	if _gate_hold_armed and Input.is_action_pressed("interact"):
		near.hold_progress += delta
		player.prompt_text = "Unsealing gate... %d%%  (one way: no return to the Outer Yard · %s)" % [int(near.hold_progress / near.hold_seconds * 100.0), RunGuard.risk_line(map_id, "red", junk_run)]
		if near.hold_progress >= near.hold_seconds:
			near.unseal()
			_gate_hold_armed = false
			log_msg("Gate unsealed for %ds. Once you're through it seals behind you." % int(near.open_seconds))
	else:
		_gate_hold_armed = false
		near.hold_progress = 0.0
		player.prompt_text = "Hold [E] to unseal the Red Yard gate · ONE WAY: you must extract inside\n%s · %s" % [RunGuard.risk_line(map_id, "red", junk_run), stake]


func _build_red_gates() -> void:
	var red := MapDB.zone(map_id, "red")
	if not one_way_red or red.is_empty() or not red.has("bounds"):
		return
	var wall_z := float((red["bounds"]["z"] as Array)[1])
	_red_wall_z = wall_z
	var width := float(red.get("gate_width", 10))
	for g in red.get("gates", []):
		var gate := RedGate.new()
		gate.risk_text = RunGuard.risk_line(map_id, "red", junk_run)
		gate.stake_text = HaulValue.gate_line(map_id, null, junk_run)  # C29: fitted at stake; haul joins as it grows
		gate.manifest_text = GateManifest.text([], [], gate.stake_text)  # C64: live from the first tick
		gate.setup(float(g[0]), wall_z, width, float(red.get("gate_unlock_hold", 1.5)), float(red.get("gate_open_seconds", 8)))
		add_child(gate)
		red_gates.append(gate)


func _update_extracts(delta: float) -> void:
	var on_open := false
	for p in extract_points:
		p.tick(delta)
		if p.kind == "crate":  # Tyler 12/16: crate lift, never a pilot exit (also lifts dropped crates)
			ExitPlan.crate_pad_tick(self, p, delta, p.contains(player.global_position) and not (committed_red and p.zone != "red"))
			continue
		if not p.contains(player.global_position):
			continue
		if committed_red and p.zone != "red":
			# Committed to the Red Yard: Outer Yard beacons don't take you.
			if player.prompt_text == "":
				player.prompt_text = "Link committed to the Red Yard · extract from a Red Yard lift"
			continue
		if p.is_closed():  # playtest 2 RAID-11: a dark beacon says so
			if player.prompt_text == "":
				player.prompt_text = dark_beacon_prompt(p)
			continue
		if p.kind != "":  # C47: hack / toll / crate-only exit
			on_open = ExitPlan.on_pad(self, p, delta) or on_open
			continue
		if p.state == "idle" and p.too_late():  # raid clock: it would arrive after 0:00
			player.prompt_text = "Too late to call a lift: it needs %s, the raid ends in %s" % [RaidClock.fmt(p.call_seconds + hold_seconds + RaidClock.LIFT_MARGIN), RaidClock.fmt(raid_clock.remaining)]
		elif p.state == "idle":
			p.call_in(player)
		elif p.is_open():
			on_open = true
	if on_open:
		extract_timer += delta
		hud.center_text = "EXTRACTING · %ds" % ceili(maxf(0.0, hold_seconds - extract_timer))
		if not _held_banner.is_empty():
			hud.center_text += "\n" + String(_held_banner[0]).get_slice("\n", 0)
		if extract_timer >= hold_seconds:
			end_run(true)
	elif extract_timer > 0.0:
		extract_timer = 0.0
		hud.center_text = ""
		if not _held_banner.is_empty():
			var held := _held_banner
			_held_banner = []
			_banner(String(held[0]), float(held[1]))


## The death banner's ", 1x Old Battery, 1x Brass Fittings": valuables,
## crates and gadgets picked up this run (playtest 2 NEWBIE-11), at most
## EXTRAS_SHOWN names, then "+N more".
const EXTRAS_SHOWN := 3


static func lost_extras_text() -> String:
	var names: Array[String] = LootVault.run_haul_names()
	if names.is_empty():
		return ""
	var shown := names.slice(0, EXTRAS_SHOWN)
	var more := names.size() - shown.size()
	return ", " + ", ".join(shown) + ((" +%d more" % more) if more > 0 else "")


## Prompt for a pilot standing on a beacon the raid clock closed
## (playtest 2 RAID-11): it won't lift anyone, so point at what still flies.
func dark_beacon_prompt(p: ExtractPoint) -> String:
	var open_outer := 0
	for q in extract_points:
		if q.zone != "red" and not q.is_closed() and q.kind != "crate":  # crate lifts carry crates, not pilots
			open_outer += 1
	var tail := "find another exit (M: map)"
	if open_outer > 0:
		tail = "%d Outer Yard exit%s still open (M: map)" % [open_outer, "" if open_outer == 1 else "s"]
	elif p.zone != "red" and _has_red_lifts():
		tail = "only Red Yard lifts fly now"
	return "%s is dark for this raid · %s" % [p.display_name, tail]


func _has_red_lifts() -> bool:
	for q in extract_points:
		if q.zone == "red" and q.mode == "call_in" and not q.is_closed():
			return true
	return false


func _update_roofs() -> void:
	# Roofs and upper storeys stay drawn when you walk in: hiding them showed the
	# sky through the ceiling (Tyler 12/23). The camera collides with them instead
	# (PilotCamera.CAM_BLOCK_LAYER), so the view stays inside.
	LevelFeatures.update_levels(world_info, player.global_position)
	if _hidden_roof and is_instance_valid(_hidden_roof):
		_hidden_roof.visible = true
	_hidden_roof = null


func _objective_text() -> String:
	var lines: Array[String] = []
	if committed_red and player_zone == "red":
		lines.append("Red Yard · NO WAY BACK")
	if revealed_timer > 0.0:
		lines.append("Revealed · %ds" % ceili(revealed_timer))
	if safe_timer > 0.0 and player_protected() and player_zone != "red":
		lines.append("Drop cover · %ds" % ceili(safe_timer))
	var best: ExtractPoint = null
	var best_d := INF
	# A new pilot's first raid points at the nearest plain beacon, not a toll or hack exit.
	var plain_only: bool = hud != null and hud.minimal
	for pass_i in 2:
		for p in extract_points:
			if p.zone != player_zone or p.is_closed() or p.kind == "crate":  # raid clock: dark beacons don't count; crate lifts aren't exits
				continue
			if plain_only and String(p.kind) != "":
				continue
			var d := p.global_position.distance_to(player.global_position)
			if d < best_d:
				best_d = d
				best = p
		if best != null or not plain_only:
			break
		plain_only = false   # no plain beacon in this zone: any exit will do
	if minimap and Minimap.eligible(minimap.pinned, player_zone):
		var pin := minimap.pinned
		var distance := player.global_position.distance_to(pin.global_position)
		lines.append("Pin · %s · %dm" % [pin.status_text(), int(distance)])
	elif best:
		lines.append("%s · %dm" % [best.status_text(), int(best_d)])
	elif raid_clock and player_zone != "red":
		lines.append("Outer exits closed · Use a Red Yard gate")
	return "\n".join(lines)


## C121: "17:30 local" (in-world time of day, not the raid timer).
static func time_of_day_label(hour: float) -> String:
	var h := fposmod(hour, 24.0)
	return "%02d:%02d local" % [int(h), int(fmod(h, 1.0) * 60.0)]


## Shows a centre banner. C18: banners never cut each other short or get
## dropped. One that arrives while another is up waits in a queue ordered
## by priority (1 news, 2 rules and the raid clock, 3 the whole Outer Yard
## going dark, 4 the answer to the player's own lift call); a higher
## priority banner takes the centre at once and the one it displaced waits
## again. Returns true when shown or queued, false when there is no HUD or
## the extract countdown owns the centre: the banner is then queued for
## after the hold (callers like _clock_banner may hold it themselves).
func _banner(text: String, seconds: float, priority: int = 1) -> bool:
	if hud == null:
		return false
	var showing := banner_timer > 0.0 and hud.center_text != ""
	var same := showing and hud.center_text == text
	if extract_timer > 0.0 or (showing and not same and priority <= _banner_prio):
		_queue_banner(text, seconds, priority, false)
		return extract_timer <= 0.0
	if showing and not same:
		_queue_banner(hud.center_text, maxf(banner_timer, 1.5), _banner_prio, true)
	banner_timer = maxf(banner_timer, seconds) if same else seconds
	_banner_prio = maxi(_banner_prio, priority) if same else priority
	hud.center_text = text
	return true


func _queue_banner(text: String, seconds: float, priority: int, front: bool) -> void:
	for q in _banner_queue:
		if String(q[0]) == text:
			return
	var at := _banner_queue.size()
	for i in _banner_queue.size():
		var qp := int(_banner_queue[i][2])
		if qp < priority or (front and qp == priority):
			at = i
			break
	_banner_queue.insert(at, [text, seconds, priority])
	if _banner_queue.size() > BANNER_QUEUE_MAX:
		_banner_queue.pop_back()


## Raid-clock banners must never be lost (playtest 2 RAID-2): mid-extract,
## the headline rides under the countdown and the full banner waits until
## the hold ends without an extract.
func _clock_banner(text: String, seconds: float, priority: int = 2) -> void:
	if not _banner(text, seconds, priority) and hud != null and extract_timer > 0.0:
		_held_banner = [text, seconds]
		_banner_queue = _banner_queue.filter(func(q: Array) -> bool: return String(q[0]) != text)


# ------------------------------------------------------------ run outcome
func end_run(extracted: bool) -> void:
	if run_over:
		return
	run_over = true
	ToastGate.hold(self)  # no toasts over the run-end screens
	var xpd := RunTracker.run_ended(self, extracted)  # progression: bank pilot XP before the haul is cleared
	var streak: Dictionary = xpd.get("streak", {})  # C58: extract streak result
	player.controls_enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var hoist: LinkSequence = LinkSequence.hoist_out(self) if extracted else null  # C60: the lift hauls it away
	if extracted and hoist == null:
		_beam_out()  # the bot is lifted out: no more hits, no "CHASSIS DESTROYED" after EXTRACTED
	FieldSwap.settle(player, extracted)  # mid-run part swaps: bank worn finds, never bank your own parts twice
	var parts := player.cargo_parts.duplicate()
	var scrap := player.cargo_scrap
	var streak_scrap := ExtractStreak.scrap_extra(scrap, streak) if extracted else 0  # C58
	scrap += streak_scrap
	var zone := run_zone(player.global_position)  # gate mouth = Outer Yard (matches HUD, quit confirm, crash record)
	var zname := String(MapDB.zone(map_id, zone).get("name", zone))
	var lost: Array = []
	if not extracted and not junk_run:
		lost = _death_losses(zone)
	if extracted:
		hud.center_text = "EXTRACTED\n%d parts and %d Scrap banked" % [parts.size(), scrap]
	else:
		var extra := ""
		if not lost.is_empty():
			extra = "\n%s: %d equipped part%s lost" % [zname, lost.size(), "" if lost.size() == 1 else "s"]
			var saved := RunGuard.saved_names(player.loadout, lost)
			if not saved.is_empty():
				extra += "\nRecall Tag saved: %s" % ", ".join(saved)
				log_msg("Recall Tag%s saved: %s." % ["" if saved.size() == 1 else "s", ", ".join(saved)])
		hud.center_text = "LINK SEVERED%s\nHaul lost: %d parts, %d Scrap%s%s" % [sever_reason, parts.size(), scrap, lost_extras_text(), extra]
		hud.force_static = 0.85
	CargoOps.on_run_end(player, extracted)  # bag attachments banked; unsecured mods lost on a sever
	SoundKit.run_end(extracted)  # C50: extracted / link severed sting
	if extracted:
		_record_extract_stats(zone)
	var carried_crate := RunEndScreen.carried_crate_name(player)  # C27: snapshot before it is dropped
	LootInteract.on_run_end(player, extracted)  # carried crate: banked to the Vault or dropped
	if nemesis:  # nemesis: a rival kill steals the best lost part (before finish_run removes it)
		nemesis.before_finish(extracted, lost, zone)
	var haul := LootInteract.haul_for_finish(player)
	var debrief := RunEndScreen.collect(self, extracted, haul, scrap, lost, zone, zname, carried_crate)  # C27: read before it is banked
	debrief["streak"] = streak  # C58
	debrief["streak_scrap"] = streak_scrap
	var wreck := _capture_wreck(extracted, lost, haul, scrap, zone, zname)  # C57: before finish_run removes the lost parts
	GameState.finish_run(extracted, haul, scrap, junk_run, lost, zname)
	MissionRun.run_ended(self, extracted)  # missions: extract steps, lost items on a sever, rewards paid
	var wreck_line := WreckRecovery.after_run(wreck, rng)  # C57: age other wrecks, store this one
	if wreck_rival_line != "":
		wreck_line = " " + wreck_rival_line + wreck_line
	if wreck_line != "":
		GameState.last_report += wreck_line
		GameState.save_game()
	if not wreck.is_empty():
		hud.center_text += "\nWreck marked in %s: %s. Go back within %d runs." % [
			String(MapDB.get_map(map_id).get("name", map_id)), WreckRecovery.contents_text(wreck), WreckRecovery.runs_left(wreck)]
	var lifted_txt := RunEndScreen.lifted_line(debrief)  # Tyler 12/16: on the LAST RUN board too
	if lifted_txt != "":
		GameState.last_report += " " + lifted_txt + "."
		GameState.save_game()
	if events:  # events: bounty payout + "Events" line on the LAST RUN report
		events.on_run_end(extracted)
	if nemesis:  # nemesis: rank-ups, bounty on extract, "Nemesis" line on LAST RUN
		nemesis.after_finish(extracted)
	if extracted:  # fame: raids are a real Fame source (paid on extract only)
		_pay_raid_fame(zone)
		_pay_bounty()  # C61: Bounty Season
	var sline := ExtractStreak.result_line(streak)  # C58: streak on the LAST RUN board
	if sline != "":
		GameState.last_report += " " + sline + ("" if streak_scrap <= 0 else " (+%d Scrap)" % streak_scrap) + "."
		GameState.save_game()
	if quit_severed:  # run integrity: say why on the LAST RUN board
		GameState.last_report = ("[Game closed mid-run] " if quit_window_closed else "[Quit mid-run] ") + GameState.last_report
		GameState.save_game()
	elif not extracted and timer_expired():  # C121 (playtest 2, RAID-8): and for a timeout
		GameState.last_report = "[Raid timer expired] " + GameState.last_report
		_mark_debrief_timeout()
		GameState.save_game()
	if not extracted and not quit_severed:  # C27: LAST RUN names the killer too
		var kline := RunEndScreen.report_line(debrief)
		if kline != "":
			GameState.last_report += " " + kline
			GameState.save_game()
	if not quit_severed:  # C60: the mech bay wake-up and haul cart
		LinkSequence.note_run_end(extracted, haul, scrap, carried_crate)
	# C27: one debrief screen over the yard; it holds until a key press.
	var open_debrief := func() -> void:
		if hud:
			hud.visible = false  # the debrief replaces the HUD and its banner
		if minimap:
			minimap.visible = false
		RunEndScreen.open_over(self, debrief)
	if hoist:  # C60: the debrief opens once the lift has the bot out of sight (or on skip)
		hoist.finished.connect(open_debrief, CONNECT_DEFERRED)
	else:
		get_tree().create_timer(RunEndScreen.OPEN_DELAY).timeout.connect(open_debrief)


## Raid Fame (FameRank.raid_fame): extract by zone + map, plus bosses,
## rivals and bots this pilot destroyed this run (HubState.stats deltas
## since the link went in). Adds a "Fame" line to the LAST RUN board.
## C61: Bounty Season pays Credits per rogue bot / rival destroyed this run.
func _pay_bounty() -> void:
	var hs := get_node_or_null("/root/HubState")
	if hs == null or not (condition.has("bounty_bot") or condition.has("bounty_rival")):
		return
	var st: Dictionary = hs.get("stats")
	var bots := int(st.get("bots_destroyed", 0)) - int(_fame_stats0.get("bots_destroyed", 0))
	var rivals := int(st.get("rival_kills", 0)) - int(_fame_stats0.get("rival_kills", 0))
	bounty_paid = YardConditions.bounty(condition, bots, rivals)
	if bounty_paid <= 0:
		return
	hs.call("change", "credits", bounty_paid, "bounty_season")
	var line := "Bounty Season: +%d Credits (%d bots, %d rivals)" % [bounty_paid, bots, rivals]
	log_msg(line)
	hud.center_text += "\n" + line
	GameState.last_report += " " + line + "."
	GameState.save_game()


func _exit_tree() -> void:
	Loot.scrap_mult = 1.0  # C61: Scrap Rush ends with the yard


func _pay_raid_fame(zone: String) -> void:
	var hs := get_node_or_null("/root/HubState")
	if hs == null:
		return
	var st: Dictionary = hs.get("stats")
	var kills := {
		"boss": int(st.get("boss_kills", 0)) - int(_fame_stats0.get("boss_kills", 0)),
		"rival": int(st.get("rival_kills", 0)) - int(_fame_stats0.get("rival_kills", 0)),
		"bots": int(st.get("bots_destroyed", 0)) - int(_fame_stats0.get("bots_destroyed", 0)),
	}
	var res := FameRank.raid_fame(map_id, zone, kills, junk_run)
	raid_fame_paid = int(res["total"])
	if raid_fame_paid <= 0:
		return
	var rank0 := FameRank.rank()
	hs.call("change", "fame", raid_fame_paid, "fame_raid")
	var line := FameRank.raid_fame_line(res)
	if FameRank.rank() > rank0:
		line += ". FAME RANK UP: %s" % FameRank.rank_name().to_upper()
	log_msg(line)
	hud.center_text += "\n" + line
	GameState.last_report += " " + line + "."
	GameState.save_game()


## Successful extract: the bot leaves the fight at once (Robot.link_out:
## invulnerable, no hitboxes, out of sight lines), then the lift beam takes
## it: a flash, and the bot is gone from the yard.
func _beam_out() -> void:
	player.link_out()
	var pos := player.global_position
	VfxKit.flash_quad(self, pos + Vector3(0, 1.5, 0), Color(0.4, 1.0, 0.6), 5.0, 0.5)
	get_tree().create_timer(0.35).timeout.connect(func() -> void:
		if is_instance_valid(player):
			player.visible = false)


## Contract counters (HubState.stats) for a successful extraction.
func _record_extract_stats(zone: String) -> void:
	var hs := get_node_or_null("/root/HubState")
	if hs == null:
		return
	hs.call("bump_stat", "extracts_" + map_id)
	if zone == "red":
		hs.call("bump_stat", "red_extracts")
	# crates_hauled is bumped by LootVault.bank_run, only for crates that fit the vault.


func _on_player_died(_r: Robot) -> void:
	end_run(false)


## Run integrity: quitting mid-run (pause menu, after its confirm) severs the
## link under the zone's death rule, exactly like dying where you stand.
## window_closed: the window was closed (Alt-F4, the X button) rather than
## quit from the pause menu; same rule, the LAST RUN board says which.
func sever_on_quit(window_closed: bool = false) -> void:
	if run_over:
		return
	quit_severed = true
	quit_window_closed = window_closed
	log_msg("Link severed: %s." % ("game window closed" if window_closed else "pilot disconnected"))
	end_run(false)


## Closing the window (Alt-F4, the X button) mid-run counts as quitting.
## Godot quits right after this notification reaches every node, and
## end_run saves synchronously, so the result is on disk before exit.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and not run_over and player != null:
		sever_on_quit(true)


## The zone the run rules use for pos (death rule, saved run record, HUD,
## quit confirm). With one-way gates, the Red Yard only counts once the pilot
## is fully past the shutter (RunGuard.COMMIT_DEPTH), so the gate mouth is
## still the Outer Yard; once committed, it is always the Red Yard. No side
## effects: safe to call from end_run.
func run_zone(pos: Vector3) -> String:
	var z := zone_of(pos)
	if not one_way_red or red_gates.is_empty():
		return z
	if committed_red:
		return "red"
	if z == "red" and pos.z > _red_wall_z - RunGuard.COMMIT_DEPTH:
		return "outer"
	return z


## True when pos is past gate g's wall line but short of the commit line
## (RunGuard.COMMIT_DEPTH): still Outer Yard by the run rules.
func _in_gate_mouth(g: RedGate, pos: Vector3) -> bool:
	return absf(pos.x - g.gate_x) < g.width * 0.5 + 2.0 \
		and pos.z <= g.wall_z and pos.z > g.wall_z - RunGuard.COMMIT_DEPTH


## run_zone, plus: a committed pilot who slipped back over the gate line is
## pushed back into the Red Yard. Called once a frame by _update_zone.
func _gated_zone(pos: Vector3) -> String:
	if committed_red and one_way_red and not red_gates.is_empty() \
			and zone_of(pos) != "red" and pos.z > _red_wall_z - 0.5:
		player.global_position.z = minf(player.global_position.z, _red_wall_z - RunGuard.COMMIT_DEPTH)
		player.velocity = Vector3.ZERO
	return run_zone(pos)


# ---------------------------------------------------- called by robots
func log_msg(text: String, lifetime: float = 0.0) -> void:
	if hud:
		hud.log_msg(text, "", lifetime)


func spawn_part_pickup(id: String, pos: Vector3, instance: Dictionary = {}) -> void:
	var p: Node3D = PickupScript.new()
	p.setup(id, instance)
	add_child(p)
	p.global_position = Vector3(pos.x, pos.y + 0.6, pos.z)


func add_alert(amount: float, reason: String = "") -> void:
	if director:
		director.add_alert(amount, reason)


## LootInteract.give_drops calls this for each item taken. A treasure map
## for this map marks its dig site straight away.
func on_item_found(item_id: String) -> void:
	var it := Loot.item_info(item_id)
	if String(it.get("type", "")) != "treasure_map" or String(it.get("map", "")) != map_id:
		return
	var mapped := get_tree().get_nodes_in_group(DigSite.GROUP).filter(func(n: Node) -> bool: return (n as DigSite).is_mapped() and not (n as DigSite).is_dug).size()
	if mapped >= int(Digging.config().get("max_mapped_sites", 3)):
		log_msg("%s: too many open dig sites already. Dig one up, or bring the map next run." % Loot.item_name(item_id))
		return
	var s := TreasureSpawner.spawn_mapped_site(self, world_info, map_id, item_id, rng)
	if s:
		(treasure.get_or_add("dig_sites", []) as Array).append(s)
		log_msg("%s: a dig site is marked on your map (M). You'll need a digging arm." % Loot.item_name(item_id))


## Called by the Loot module (LootInteract) through call_group("yard", ...)
## when a container is searched. noise is 0..1 from data/loot.json (a bag
## is ~0.05, a safe 0.4). Rogue bots within the noise radius come to look,
## close ones with line of sight engage, and the zone alert rises a little.
func on_loot_noise(pos: Vector3, noise: float) -> void:
	var acfg: Dictionary = MapDB.get_map(map_id).get("alert", {})
	var radius := float(acfg.get("noise_radius_base", 10.0)) + float(acfg.get("noise_radius_per_unit", 125.0)) * noise
	for e in get_tree().get_nodes_in_group("enemies"):
		var en := e as EnemyRobot
		if en == null or en.dead or not is_instance_valid(en):
			continue
		var d := en.global_position.distance_to(pos)
		if d > radius:
			continue
		if d < radius * 0.4 and en.target == player and en.has_line_of_sight():
			en.alert(false)
		elif en.has_method("investigate"):
			en.investigate(pos, 6.0 + 20.0 * noise)
	add_alert(float(acfg.get("search", 2.0)) * (0.5 + noise * 5.0), "loot_noise")


# ---------------------------------------------------------------- building
func _build_extracts() -> void:
	for cfg in ExitPlan.live_extracts(map_id, get_meta("exits") if has_meta("exits") else null):  # C47: this run's live exits
		var p := ExtractPoint.new()
		p.setup(cfg, MapDB.extract_radius())
		if p.mode == "call_in":  # C61: Lift Strike
			p.call_seconds = YardConditions.call_seconds(condition, p.call_seconds)
		add_child(p)
		extract_points.append(p)
		p.called.connect(_on_extract_called)
		p.opened.connect(func(pt: ExtractPoint) -> void:
			if pt.zone == player_zone:
				log_msg("%s is OPEN for %ds." % [pt.display_name, int(pt.open_seconds)]))


func _on_extract_called(point: ExtractPoint, caller: Robot) -> void:
	if caller == player:
		log_msg("Extraction called at %s. Opens in %ds. Every pilot in the Red Yard saw the flare." % [point.display_name, int(point.call_seconds)])
		var sub := "Hold out %ds" % int(point.call_seconds)
		if raid_clock != null and raid_clock.remaining < 600.0:
			# Playtest 2 RAID-1: the lift ETA next to the link deadline.
			sub += " · link fails in %s" % RaidClock.fmt(raid_clock.remaining)
		_banner("EXTRACTION CALLED\n" + sub, 3.0, 4)


# ------------------------------------------------------------- raid clock
## Raid clock (Tyler, 2026-12-13): Outer Yard beacons go dark one by one,
## then only Red Yard lifts are left; at 0:00 the link is severed.
func _build_raid_clock() -> void:
	var cfg := MapDB.raid_clock(map_id)
	if cfg.is_empty():
		return
	raid_clock = RaidClock.new()
	raid_clock.name = "RaidClock"
	add_child(raid_clock)
	raid_clock.hold_seconds = hold_seconds
	raid_clock.world = self
	raid_clock.setup(cfg, extract_points, rng)
	raid_clock.attach_widget(hud)
	raid_clock.warning.connect(_on_extract_closing)
	raid_clock.extract_closed.connect(_on_extract_closed)
	raid_clock.outer_offline.connect(_on_outer_offline)
	raid_clock.final_warning.connect(func(secs: float) -> void:
		var lc := raid_clock.last_call_in()
		if lc > 0.0:
			_clock_banner("LINK FAILING · %s left\nLast lift call in %s" % [RaidClock.fmt(secs), RaidClock.fmt(lc)], 4.0)
			log_msg("Uplink failing: %s left. A lift needs %s to arrive and extract you: call one within %s." % [RaidClock.fmt(secs), RaidClock.fmt(raid_clock.lift_need()), RaidClock.fmt(lc)])
		else:
			_clock_banner("LINK FAILING\n%s left in the raid" % RaidClock.fmt(secs), 4.0)
			log_msg("Uplink failing: %s left. Get to an open lift or lose everything." % RaidClock.fmt(secs)))
	raid_clock.low_time.connect(func(secs: float) -> void:
		_clock_banner("%d SECONDS LEFT\nLink drops at 0:00 · Left Alt shows the clock" % int(round(secs)), 3.5)
		log_msg("Link failing: %s left in the raid." % RaidClock.fmt(secs)))
	# playtest 2 (RAID-1): a lift called too late can't arrive, so warn and refuse.
	raid_clock.last_call_warning.connect(func(secs: float) -> void:
		_clock_banner("LAST LIFT CALL\n%s to call a Red Yard lift" % RaidClock.fmt(secs), 4.0)
		log_msg("Last call: lifts called after %s can't arrive before the link drops." % RaidClock.fmt(raid_clock.lift_need())))
	raid_clock.lifts_grounded.connect(func() -> void:
		_clock_banner("TOO LATE FOR A LIFT\nOnly a lift already called can get you out", 4.0)
		log_msg("Too late to call a lift. Only lifts already on their way or open can extract you."))
	raid_clock.expired.connect(_on_raid_expired)
	var offline_at := raid_clock.outer_offline_at()
	if offline_at > 0.0:
		log_msg("At RAID %s, only Red Yard lifts remain." % RaidClock.fmt(offline_at), INTRO_LOG_SECONDS)


## C121: true when this run was severed by the raid clock running out.
func timer_expired() -> bool:
	return sever_reason.contains("RAID TIMER")


## C121: the XP debrief (Progression.last_debrief) names the timeout too, so
## the mech bay's RUN DEBRIEF says why the link was severed.
func _mark_debrief_timeout() -> void:
	if not Progression.last_debrief.is_empty():
		Progression.last_debrief["reason"] = "Raid timer expired"
		Progression._save()


## C121: short audio sting for the 60 s beacon warnings (banners are easy to
## miss mid-fight). Plays through the HUD's procedural Sfx when present.
func _play_clock_sting() -> void:
	clock_stings += 1
	var fx: Variant = hud.get("fx") if hud else null
	if fx is Node and is_instance_valid(fx):
		var sfx: Variant = (fx as Node).get("sfx")
		if sfx is Node and is_instance_valid(sfx) and (sfx as Node).has_method("play_2d"):
			(sfx as Node).call("play_2d", "clock_sting", -4.0)


func _on_extract_closing(point: ExtractPoint, secs: float) -> void:
	log_msg("%s goes dark in %s." % [point.display_name, RaidClock.fmt(secs)])
	if player_zone != "red":
		_play_clock_sting()
		_clock_banner("%s CLOSING\n%s to extract there" % [point.display_name.to_upper(), RaidClock.fmt(secs)], 3.5)


func _on_extract_closed(point: ExtractPoint, left_open: int) -> void:
	_last_closed = point.display_name
	if left_open > 0:
		log_msg("%s is DARK. %d Outer Yard exit%s left." % [point.display_name, left_open, "" if left_open == 1 else "s"])
		if player_zone != "red":
			_clock_banner("%s CLOSED\n%d Outer Yard exit%s left" % [point.display_name.to_upper(), left_open, "" if left_open == 1 else "s"], 3.5)


func _on_outer_offline() -> void:
	var left := RaidClock.fmt(raid_clock.remaining)
	var last := raid_clock.last_call_in()
	var tail := ""
	var sub := "%s left" % left
	if raid_clock._lifts.is_empty():
		tail = ""
		sub = "%s left" % left
	elif last > 0.0:
		tail = " Last lift call in %s." % RaidClock.fmt(last)
		sub = "Red Yard lifts only · last call in %s" % RaidClock.fmt(last)
	else:
		tail = " Too late to call a lift."
		sub = "Too late to call a lift"
	log_msg("Every Outer Yard beacon is dark, %s left.%s" % [left, tail])
	if player_zone != "red":
		# Name the beacon that just went dark: it gets no CLOSED banner of its own.
		var named := "%s closed\n" % _last_closed if _last_closed != "" else ""
		_clock_banner("OUTER YARD EXITS OFFLINE\n%s%s" % [named, sub], 5.0, 3)
		# The offline banner names the last closure: older CLOSING/CLOSED banners still waiting are stale (C18).
		_banner_queue = _banner_queue.filter(func(q: Array) -> bool: return not String(q[0]).contains(" CLOS"))


func _on_raid_expired() -> void:
	if run_over:
		return
	sever_reason = " · RAID TIMER EXPIRED"
	log_msg("Raid timer expired. Uplink lost.")
	end_run(false)


## True while enemies must not spot the pilot: grace time left and inside
## the drop-zone safe radius.
func player_protected() -> bool:
	return safe_timer > 0.0 and player != null and Vector2(player.global_position.x - drop_pos.x, player.global_position.z - drop_pos.z).length() < safe_radius


func in_safe_zone(p: Vector3) -> bool:
	return Vector2(p.x - drop_pos.x, p.z - drop_pos.z).length() < safe_radius


func _update_safe_zone(delta: float) -> void:
	if safe_timer > 0.0:
		safe_timer = maxf(0.0, safe_timer - delta)
		if safe_timer == 0.0:
			log_msg("Drop-zone cover has expired. Bots can spot you anywhere now.")
	player.set_meta("spawn_protected", player_protected())


func _on_player_fired_in_safe_zone(_slot: String, _from: Vector3, _to: Vector3) -> void:
	if safe_timer > 0.0:
		safe_timer = 0.0
		log_msg("You opened fire: drop-zone cover is off.")


func _on_player_hit_in_safe_zone(_target: Robot, _slot: String, _amount: float, _broke: bool) -> void:
	if safe_timer > 0.0:
		safe_timer = 0.0
		log_msg("You struck first: drop-zone cover is off.")


func _spawn_player(spawn: Vector3) -> void:
	player = PlayerRobotScript.new()
	player.name = "Player"
	player.health_mult = Perks.mult("part_health")  # progression: Field Patch
	player.setup(GameState.active_loadout(), "player", junk_run)
	player.position = spawn + Vector3(0, 0.3, 0)
	player.rotation.y = 0.0
	add_child(player)
	player.add_to_group("robots")
	player.died.connect(_on_player_died)
	EngineHum.attach(player)  # C107: drive engine hum that follows speed


## Robot Builder's logic-chip companion (no-op if the module is absent).
func _spawn_companion() -> void:
	const COMPANION_DATA := "res://scripts/companion/companion_data.gd"
	if ResourceLoader.exists(COMPANION_DATA):
		load(COMPANION_DATA).spawn_in_yard(self, player, junk_run)


func _tag_robot(r: Node) -> void:
	if r and is_instance_valid(r):
		r.add_to_group("robots")
		_apply_cooling_to(r as Robot)


## Searchable containers and locked crates come from the Loot module when it
## is present (scripts/loot/). Without it the map still plays, just without
## containers.
func _spawn_loot() -> void:
	if not ResourceLoader.exists(LOOT_CONTAINER_PATH):
		return
	if ResourceLoader.exists(LOOT_PATH):
		var loot: Script = load(LOOT_PATH)
		loot.set("current_map", map_id)
	var lc: Script = load(LOOT_CONTAINER_PATH)
	# Every outdoor spot first, then indoor ones thinned to stay under budget.
	var outdoor: Array = []
	var indoor: Array = []
	for sp in world_info.get("container_spots", []):
		if bool(sp.get("indoor", false)):
			indoor.append(sp)
		else:
			outdoor.append(sp)
	var spots: Array = outdoor + indoor
	# Tyler 12/18 #3: every container keeps its distance from the others and
	# an open spot the biggest robot can stand in to reach it
	# (scripts/loot/container_reach.gd). Locked crates claim their space first.
	var t0 := Time.get_ticks_msec()
	var reach := ContainerReach.for_world(self, world_info)
	var crate_at: Array = []
	for c in world_info.get("crate_spots", []):
		crate_at.append(reach.settle_crate(c["pos"], bool(c.get("indoor", false))))
	var placed := 0
	# 12-18 big maps: the budget grows with the map's area (0.75x density past 240 m)
	var area_k := pow(float(MapDB.get_map(map_id).get("half_size", 240)) / 240.0, 2.0)
	var max_containers := int(MAX_CONTAINERS * maxf(1.0, area_k * 0.75))
	for s in spots:
		if placed >= max_containers:
			break
		if bool(s.get("indoor", false)) and rng.randf() > 0.7:
			continue
		var kind := String(s["kind"])
		if ResourceLoader.exists(LOOT_PATH):  # loot: map/zone container variants
			kind = String(load(LOOT_PATH).call("variant_kind", kind, map_id, String(s["zone"]), rng))
		var at: Variant = reach.settle_container(s["pos"], kind, bool(s.get("indoor", false)))
		if at == null:
			continue
		var node: Node3D = lc.call("create", kind, map_id, String(s["zone"]), rng.randi())
		if node == null:
			continue
		add_child(node)
		node.global_position = at
		node.rotation.y = rng.randf_range(0, TAU)
		if not bool(s.get("indoor", false)):   # lies on a slope, not out over it
			node.basis = Basis(Quaternion(Vector3.UP, WorldGen.slope_normal(world_info, at, 0.6))) * node.basis
		placed += 1
	world_info["container_reach"] = {"moved": reach.moved, "dropped": reach.dropped, "ms": Time.get_ticks_msec() - t0}
	if ResourceLoader.exists(LOCKED_CRATE_PATH):
		var crate_script: Script = load(LOCKED_CRATE_PATH)
		for ci in (world_info.get("crate_spots", []) as Array).size():
			var c: Dictionary = world_info["crate_spots"][ci]
			if crate_at[ci] == null:
				continue
			var ccfg: Dictionary = MapDB.zone(map_id, String(c.get("zone", "outer"))).get("crate_tiers", {"1": 65, "2": 35} if String(c.get("zone", "")) == "red" else {"1": 100})
			var tier := _pick_crate_tier(ccfg)
			var crate: Node3D = crate_script.call("create", tier)
			if crate:
				add_child(crate)
				crate.global_position = crate_at[ci]
	# Locked rooms and buried treasure (loot thread, scripts/loot/treasure_spawner.gd).
	treasure = TreasureSpawner.spawn(self, world_info, map_id, rng)


func _pick_crate_tier(weights: Dictionary) -> int:
	var total := 0.0
	for k in weights:
		total += float(weights[k])
	var r := rng.randf() * total
	for k in weights:
		r -= float(weights[k])
		if r <= 0.0:
			return clampi(int(k), 1, Loot.crate_tier_max())
	return 1


# ----------------------------------------------------- Red Yard crate pings
## A locked crate carried inside the Red Yard broadcasts a location ping
## every crate_ping_seconds (data/maps.json, per zone): rivals and Red Yard
## bots learn where the carrier is for crate_ping_reveal seconds.
var _crate_ping_timer: float = -1.0


func _update_crate_ping(delta: float) -> void:
	var zcfg := MapDB.zone(map_id, player_zone)
	var interval := float(zcfg.get("crate_ping_seconds", 0.0))
	var carrying: Variant = player.get("carried_crate")
	if interval <= 0.0 or carrying == null or not is_instance_valid(carrying):
		_crate_ping_timer = -1.0
		return
	if _crate_ping_timer < 0.0:
		_crate_ping_timer = minf(interval, 10.0)  # first ping comes quickly
		log_msg("This crate broadcasts a locator ping every %ds in %s. Move fast." % [int(interval), Grammar.the_(String(zcfg.get("name", "Red Yard")))])
	_crate_ping_timer -= delta
	if _crate_ping_timer <= 0.0:
		_crate_ping_timer = interval
		crate_ping()


## Tyler 12/16: a crate-only pad lifts the carried crate to base storage
## right now (saved, safe if the pilot dies later). The pilot stays in the
## raid: no end_run, no link-out, the raid clock keeps running, and every
## other piece of cargo is still at risk. The pad seals again until the
## next crate comes along. Returns false if there was no crate to lift.
func lift_crate(p: ExtractPoint, which: LockedCrate = null) -> bool:
	if run_over or player == null:
		return false
	var crate: Variant = which if which != null else player.get("carried_crate")
	if crate == null or not is_instance_valid(crate):
		return false
	var lc := crate as LockedCrate
	if player.carried_crate == lc:
		player.carried_crate = null
	lc.carried = true  # nobody can pick it up while it rides the beam
	var parked := LootVault.lift_crate(lc.tier)
	crates_lifted += 1
	lifted_crates.append(lc.display_name)
	_crate_ping_timer = -1.0
	if p != null:
		p.crate_hold = 0.0
		p.relock()
	# The crate rides the beam up on its own and is gone.
	lc.remove_from_group(LockedCrate.GROUP)
	var from := lc.global_position
	if lc.get_parent():
		lc.get_parent().remove_child(lc)
	add_child(lc)
	lc.global_position = from
	var tw := lc.create_tween()
	tw.tween_property(lc, "global_position", from + Vector3(0, 45, 0), 2.5).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tw.tween_callback(lc.queue_free)
	var where := "overflow (vault full)" if parked else "base storage"
	log_msg("%s lifted to %s. You're still in the raid." % [lc.display_name, where])
	_banner("CRATE LIFTED\n%s is safe in %s. You're still in the raid." % [lc.display_name, where], 3.0)
	return true


func crate_ping() -> void:
	var reveal := float(MapDB.zone(map_id, player_zone).get("crate_ping_reveal", 6.0))
	crate_pings += 1
	revealed_timer = maxf(revealed_timer, reveal)
	_banner("CRATE PING\nPosition revealed for %ds" % int(reveal), 2.0)
	if director:
		director.reveal_player(reveal)


# ------------------------------------------------------- C57 wreck recovery
## Syncs the recovered wreck from an earlier run (what's left stays for
## later), then, on a severed link, builds this run's wreck record: lost
## equipped parts (Recall-tagged ones came home, a nemesis keeps what it
## stole) and some of the haul. Junkyard bot runs leave no wreck.
func _capture_wreck(extracted: bool, lost: Array, haul: Array, scrap: int, zone: String, zname: String) -> Dictionary:
	wreck_rival_line = WreckRecovery.rival_line(get_tree(), map_id)  # before sync_live may delete the record
	WreckRecovery.sync_live(get_tree(), map_id)
	if extracted or junk_run or player == null:
		return {}
	var stolen_uid := ""
	if nemesis and nemesis.kill is Dictionary and not (nemesis.kill as Dictionary).is_empty():
		stolen_uid = String(((nemesis.kill as Dictionary).get("stolen", {}) as Dictionary).get("uid", ""))
	var insts := WreckRecovery.lost_instances(lost, player.part_instances, stolen_uid)
	return WreckRecovery.build_record(map_id, zone, zname, player.global_position, player.rotation.y,
		player.loadout, insts, haul, scrap, rng)


# --------------------------------------------------------- Recall Tag items
## "1 Recall Tag keeps Left Arm" / "2 Recall Tags keep your best parts".
func _tag_line() -> String:
	var tags := int(MapDB.death_rules(map_id, "red").get("recall_tags", 0)) + RunGuard.spare_tags()
	if tags <= 0:
		return "no Recall Tags"
	return "%d Recall Tag%s %s" % [tags, "" if tags == 1 else "s", RunGuard.tag_keeps(tags)]


## Equipped parts lost to the zone's death rule (see RunGuard.death_losses:
## spare Recall Tags protect extra parts and only the used ones are spent).
func _death_losses(zone: String) -> Array:
	var res := RunGuard.death_losses(map_id, zone, player.loadout)
	var used := int(res["spare_used"])
	if used > 0:
		spare_tags_used = used
		log_msg("%d spare Recall Tag%s kept extra parts linked." % [used, "" if used == 1 else "s"])
	return res["lost"]


# ----------------------------------------------------------------- weather
func _on_weather_changed(_id: String, display_name: String, description: String) -> void:
	_apply_cooling()
	log_msg("Weather: %s. %s" % [display_name, description])


func _apply_cooling() -> void:
	if weather == null:
		return
	for r in get_tree().get_nodes_in_group("robots"):
		_apply_cooling_to(r as Robot)


func _apply_cooling_to(robot: Robot) -> void:
	if weather == null or robot == null or robot.stats.is_empty():
		return
	if not robot.has_meta("base_cooling"):
		robot.set_meta("base_cooling", float(robot.stats.get("cooling", 10.0)))
	robot.stats["cooling"] = float(robot.get_meta("base_cooling")) * weather.cooling_mult


func _on_lightning(pos: Vector3) -> void:
	var wcfg: Dictionary = MapDB.get_map(map_id).get("weather", {})
	var radius := float(wcfg.get("lightning_radius_hit", 5))
	var dmg := float(wcfg.get("lightning_damage", 45))
	for r in get_tree().get_nodes_in_group("robots"):
		var robot := r as Robot
		if robot == null or robot.dead:
			continue
		var d := Vector2(robot.global_position.x - pos.x, robot.global_position.z - pos.z).length()
		if d < radius:
			if robot == player:
				player.set_meta(RunEndScreen.CAUSE_META, "Lightning strike")  # C27: named on the debrief
			robot.take_hit("chassis", dmg * (1.0 - d / radius * 0.5), "energy", null)
			if robot == player:
				log_msg("Lightning strike! Chassis fried.")
