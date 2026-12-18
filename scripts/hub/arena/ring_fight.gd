extends Node3D
## A PILOTED ranked bout in The Ring: real combat, not the sim.
##
## The hub's Ranked Ring terminal pays the entry, matches a rival and, when
## you choose PILOT, saves the bout in HubState.flags.arena.piloting and
## swaps to this scene. You fly your own build (equipped instances, headset
## camera, weapons, core ability) against the rival's build, driven by the
## same AI brain as yard bots. Gadgets stay in the locker: they are
## consumables and the Ring is a sport.
##
## Rules (match the sim): 3 minute bout, floor saws and flame vents switch
## on after 60 s, KO when a chassis or core is destroyed, otherwise the
## judges award it on damage dealt. Parts are never lost in the Ring and
## nothing drops. The outcome goes to flags.arena.pilot_result and the hub's
## arena module settles it (purse, Fame, repair bill, rating) when you are
## back at the terminal.
##
## Implements the small "yard" interface robots and HUD look up
## (run_over, log_msg, spawn_part_pickup) so combat code works unchanged.

const PlayerRobotScript := preload("res://scripts/robot/player_robot.gd")
const EnemyRobotScript := preload("res://scripts/robot/enemy_robot.gd")

const RING_R := 9.0                 # octagon inradius (walls)
const WALL_H := 1.4
const START_X := 6.0
const COUNTDOWN := 3.0
const FIGHT_TIME := 180.0
const HAZARD_AT := 60.0
const END_DELAY := 4.0
const SAWS: Array[Vector2] = [Vector2(4.6, 4.6), Vector2(-4.6, 4.6), Vector2(4.6, -4.6), Vector2(-4.6, -4.6)]
const VENTS: Array[Vector2] = [Vector2(0, 5.8), Vector2(0, -5.8), Vector2(5.8, 0), Vector2(-5.8, 0)]
const SAW_R := 1.3
const VENT_R := 1.4
const SAW_DPS := 14.0               # to locomotion
const VENT_DPS := 8.0               # to chassis, plus heat
const VENT_HEAT := 25.0             # per second
## Ring bouts are a sport, not a raid: both bots get the same armour and
## damage multipliers so a bout lasts long enough to fight (the yard's
## lethality ended most bouts in 3-7 s). Tuned with tests/ring_balance.tscn:
## an aim-bot starter vs all 29 rivals runs 27-180 s, median about 54 s.
const RING_HP_MULT := 6.0
const RING_DMG_MULT := 0.2
const CYAN := Color(0.3, 0.9, 1.0)
const MAGENTA := Color(1.0, 0.2, 0.75)

var hp_mult := RING_HP_MULT        # tools/tests may override before add_child
var dmg_mult := RING_DMG_MULT
var map_id := ""                    # robots read this for pocket loot (none here)
var run_over: bool = false
var player: PlayerRobot
var rival: EnemyRobot
var hud: Hud
var bout: Dictionary = {}           # flags.arena.piloting
var rival_def: Dictionary = {}
var clock: float = -COUNTDOWN       # < 0: countdown
var hazards_on: bool = false
var result: Dictionary = {}
var start_hp: Array = [0.0, 0.0]
var dealt: Array = [0.0, 0.0]        # damage each side inflicted (hit_landed), hazards excluded
var saw_nodes: Array = []
var vent_nodes: Array = []
var ring_ui: Dictionary = {}
var _go_shown: bool = false


func _ready() -> void:
	add_to_group("yard")
	var s: Dictionary = HubState.flags.get("arena", {})
	bout = s.get("piloting", {})
	rival_def = _find_rival(String(bout.get("rival_id", "")))
	GameState.deploying_junk = false
	_build_environment()
	_build_ring()
	_spawn_fighters()
	hud = Hud.new()
	add_child(hud)
	hud.bind(player)
	hud.objective_text = "RANKED RING  ·  %s\nKO the rival or out-damage them in 3:00. Parts are never lost." % String(bout.get("title", "")).replace("RANKED  -  ", "")
	_build_ring_ui()
	if hud.cargo_label:
		hud.cargo_label.visible = false  # nothing to carry in the Ring
	var hint := hud.find_child("ControlsHint", true, false) as ControlHints
	if hint:
		hint.context = "ring"  # C19: no yard-only keys, Esc forfeits
	log_msg("Link established. The Ring, ranked bout vs %s." % rival.display_name)
	_set_frozen(true)


## Pool entry for a rival id (same roster as the hub arena).
func _find_rival(id: String) -> Dictionary:
	for r in ArenaRivals.generate_pool(int(bout.get("pool_seed", 4242))):
		if String(r["id"]) == id:
			return r
	return {}


# ---------------------------------------------------------------- spawning
func _spawn_fighters() -> void:
	player = PlayerRobotScript.new()
	player.name = "Player"
	player.health_mult = hp_mult
	player.damage_mult = dmg_mult
	player.setup(GameState.loadout.duplicate(), "player", false)
	player.position = Vector3(-START_X, 0.3, 0)
	player.rotation.y = -PI / 2  # face +X, toward the rival
	add_child(player)
	player.display_name = String(HubState.profile.get("callsign", "You"))
	var belt := player.get_node_or_null("GadgetBelt")
	if belt:
		belt.queue_free()  # gadgets stay in the locker
	# Deferred: `died` fires inside take_hit before hit_landed is emitted, so
	# finishing at once would drop the killing blow from "damage dealt".
	player.died.connect(func(_r: Robot) -> void: _finish.call_deferred("KO", 1))

	rival = EnemyRobotScript.new()
	rival.name = "Rival"
	rival.display_name = String(rival_def.get("name", bout.get("names", ["", "Rival"])[1]))
	rival.role = "brawler" if _melee_build(rival_def.get("loadout", {})) else "trooper"
	var elo := float(bout.get("rival_elo", rival_def.get("elo", 1000)))
	# better-rated rivals are sharper shots
	rival.aim_error_deg = clampf(6.0 - (elo - 1000.0) / 220.0, 1.2, 8.0)
	rival.detect_range = 60.0
	rival.health_mult = hp_mult
	rival.damage_mult = dmg_mult
	rival.setup(rival_def.get("loadout", PartDB.starter_loadout).duplicate(), "enemy", false, rival_def.get("insts", {}))
	rival.position = Vector3(START_X, 0.3, 0)
	rival.rotation.y = PI / 2
	add_child(rival)
	rival.target = player
	rival.player_target = player
	rival.died.connect(func(_r: Robot) -> void: _finish.call_deferred("KO", 0))
	if rival.name_tag:
		rival.name_tag.visible = false  # the HUD names the rival; the 3D tag filled the screen up close
	start_hp = [_hp_total(player), _hp_total(rival)]
	player.hit_landed.connect(func(target: Robot, _slot: String, amount: float, _broke: bool) -> void:
		if target == rival and not run_over:
			dealt[0] += amount)
	rival.hit_landed.connect(func(target: Robot, _slot: String, amount: float, _broke: bool) -> void:
		if target == player and not run_over:
			dealt[1] += amount)


static func _melee_build(lo: Dictionary) -> bool:
	for slot in ["weapon_l", "weapon_r"]:
		if String(PartDB.get_part(String(lo.get(slot, ""))).get("kind", "")) == "melee":
			return true
	return false


func _set_frozen(on: bool) -> void:
	player.controls_enabled = not on
	rival.set_physics_process(not on)


# ---------------------------------------------------------------- the bout
func _process(delta: float) -> void:
	if run_over:
		return
	var prev_clock := clock
	clock += delta
	if clock < 0.0 and ceil(-clock) != ceil(-prev_clock):
		SoundKit.cue("countdown", -6.0, 1.0, 0.3)   # 3.. 2.. 1..
	if clock < 0.0:
		hud.center_text = "%s  vs  %s\n%d" % [player.display_name.to_upper(), rival.display_name.to_upper(), int(ceil(-clock))]
	elif not _go_shown:
		_go_shown = true
		_set_frozen(false)
		rival.alert(false)
		hud.center_text = "FIGHT!"
		SoundKit.cue("ring_bell", -4.0, 1.0, 0.5)
		SoundKit.cue("fight_go", -8.0, 1.0, 0.5)
		get_tree().create_timer(1.0).timeout.connect(func() -> void:
			if not run_over and hud.center_text == "FIGHT!":
				hud.center_text = "")
	if clock >= HAZARD_AT and not hazards_on:
		hazards_on = true
		log_msg("HAZARDS LIVE: floor saws and flame vents are on.")
		hud.center_text = "HAZARDS LIVE"
		SoundKit.cue("crowd_oh", -6.0, 1.0, 0.5)
		get_tree().create_timer(1.5).timeout.connect(func() -> void:
			if not run_over and hud.center_text == "HAZARDS LIVE":
				hud.center_text = "")
	if hazards_on:
		_hazards(delta)
	_keep_in_ring(player)
	_keep_in_ring(rival)
	_update_ring_ui()
	if clock >= FIGHT_TIME:
		var d := dealt_by()
		_finish("Decision", 0 if d[0] >= d[1] else 1)


## Damage each side has inflicted so far: [player, rival]. Counted from
## landed hits, so hazards credit nobody and healing can't erase it (the
## judges score this, like ArenaSim's dealt).
func dealt_by() -> Array:
	return [dealt[0], dealt[1]]


## HP each side has lost so far (hazards included, net of repairs mid-bout):
## [player, rival]. The repair bill uses this.
func taken_by() -> Array:
	return [maxf(0.0, start_hp[0] - _hp_total(player)), maxf(0.0, start_hp[1] - _hp_total(rival))]


static func _hp_total(r: Robot) -> float:
	var t := 0.0
	for slot in r.parts:
		t += float(r.parts[slot]["hp"])
	return t


func _hazards(delta: float) -> void:
	var vents_live := int(clock * 10.0) % 50 < 20  # 2 s on, 3 s off
	for v in vent_nodes:
		(v as Node3D).visible = vents_live
	for r in [player, rival]:
		var rr: Robot = r
		if rr.dead:
			continue
		var p := Vector2(rr.global_position.x, rr.global_position.z)
		for s in SAWS:
			if p.distance_to(s) < SAW_R:
				rr.take_hit("legs" if rr.parts.has("legs") else "chassis", SAW_DPS * delta, "cutting", null)
		if vents_live:
			for v in VENTS:
				if p.distance_to(v) < VENT_R:
					rr.take_hit("chassis", VENT_DPS * delta, "energy", null)
					rr.add_heat(VENT_HEAT * delta)
	for s in saw_nodes:
		(s as Node3D).rotate_y(delta * 14.0)


## Walls stop robots, but a dash or knockback can tunnel at low frame rates.
func _keep_in_ring(r: Robot) -> void:
	var p := Vector2(r.global_position.x, r.global_position.z)
	var lim := RING_R - 0.6
	if p.length() > lim:
		p = p.normalized() * lim
		r.global_position = Vector3(p.x, r.global_position.y, p.y)


## winner: 0 you, 1 the rival.
func _finish(method: String, winner: int) -> void:
	if run_over:
		return
	run_over = true
	player.controls_enabled = false
	rival.set_physics_process(false)
	player.release_all_weapons()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# nothing is salvaged in the Ring
	for r in [player, rival]:
		(r as Robot).salvage.clear()
		(r as Robot).remove_from_group("wrecks")
	if rival.name_tag:
		rival.name_tag.text = rival.display_name + ("  (KO)" if winner == 0 and method == "KO" else "")
	var d := dealt_by()
	var tk := taken_by()
	var dur := clampf(clock, 0.0, FIGHT_TIME)
	result = {
		"won": winner == 0, "method": method, "duration": snappedf(dur, 0.1),
		"taken": [snappedf(float(tk[0]), 0.1), snappedf(float(tk[1]), 0.1)],
		"dealt": [snappedf(float(d[0]), 0.1), snappedf(float(d[1]), 0.1)],
		"start_hp": [snappedf(float(start_hp[0]), 0.1), snappedf(float(start_hp[1]), 0.1)],
		"rival_id": String(bout.get("rival_id", "")),
	}
	var names := [player.display_name, rival.display_name]
	var line := "%s wins by %s at %s" % [names[winner], method, ArenaSim.clock(dur)]
	result["line"] = line
	hud.center_text = ("VICTORY!\n" if winner == 0 else "DEFEAT\n") + line
	SoundKit.cue("ring_bell", -4.0, 1.0, 0.5)
	SoundKit.cue("crowd_cheer" if winner == 0 else "crowd_oh", -4.0, 1.0, 0.5)
	if winner != 0:
		hud.force_static = 0.6
	log_msg(line + ". Parts are never lost in the Ring.")
	var s: Dictionary = HubState.flags.get("arena", {})
	s["pilot_result"] = result
	HubState.flags["arena"] = s
	HubState.save_game()
	get_tree().create_timer(END_DELAY).timeout.connect(func() -> void:
		GameState.request_scene("hub"))


## Give the bout up (pause menu "Forfeit bout", or "Forfeit and quit"): a
## loss, saved at once. RunGuard.live_world finds the Ring by this method.
func concede() -> void:
	_finish("forfeit", 1)


# ------------------------------------------------- yard interface (robots)
func log_msg(text: String) -> void:
	text = text.replace(" Wreck can be stripped.", "")  # nothing is salvaged in the Ring
	if hud:
		hud.log_msg(text)


func spawn_part_pickup(_id: String, _pos: Vector3, _instance: Dictionary = {}) -> void:
	pass  # parts are never lost (or won) in the Ring


# ------------------------------------------------------------------- scene
func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.02, 0.02, 0.04)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.35, 0.38, 0.5)
	env.ambient_light_energy = 0.6
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	PostFX.apply(env, "interior")
	for i in 4:
		var a := TAU * (float(i) + 0.5) / 4.0
		var spot := SpotLight3D.new()
		spot.position = Vector3(cos(a) * 11.0, 9.0, sin(a) * 11.0)
		add_child(spot)
		spot.look_at(Vector3.ZERO)
		spot.spot_angle = 38.0
		spot.spot_range = 22.0
		spot.light_energy = 6.0
		spot.light_color = Color(1.0, 0.95, 0.88)
		spot.shadow_enabled = i % 2 == 0
	var fill := OmniLight3D.new()
	fill.position = Vector3(0, 6, 0)
	fill.omni_range = 16.0
	fill.light_energy = 0.8
	fill.light_color = Color(0.8, 0.5, 1.0)
	add_child(fill)


func _mat(c: Color, emit: float = 0.0, rough: float = 0.7) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emit
	return m


func _box(size: Vector3, pos: Vector3, mat: Material, rot_y: float = 0.0, solid: bool = true) -> Node3D:
	var root: Node3D
	if solid:
		var sb := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		cs.shape = bs
		sb.add_child(cs)
		root = sb
	else:
		root = Node3D.new()
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	root.add_child(mi)
	root.position = pos
	root.rotation.y = rot_y
	add_child(root)
	return root


func _build_ring() -> void:
	# floor: wide pad (collision) with an octagon canvas on top
	_box(Vector3(60, 1, 60), Vector3(0, -0.5, 0), _mat(Color(0.05, 0.05, 0.07)))
	var canvas := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = RING_R / cos(PI / 8.0)
	cyl.bottom_radius = cyl.top_radius
	cyl.height = 0.06
	cyl.radial_segments = 8
	canvas.mesh = cyl
	canvas.material_override = _mat(Color(0.16, 0.15, 0.2), 0.0, 0.9)
	canvas.position = Vector3(0, 0.03, 0)
	canvas.rotation.y = PI / 8.0
	add_child(canvas)
	var ring_line := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = 2.2
	tor.outer_radius = 2.35
	ring_line.mesh = tor
	ring_line.material_override = _mat(MAGENTA, 2.5)
	ring_line.position = Vector3(0, 0.07, 0)
	add_child(ring_line)
	# octagon barrier: 8 wall segments with neon caps
	var side := 2.0 * RING_R * tan(PI / 8.0)
	var wall_mat := _mat(Color(0.12, 0.12, 0.16), 0.0, 0.5)
	for i in 8:
		var a := TAU * float(i) / 8.0
		var n := Vector3(cos(a), 0, sin(a))
		_box(Vector3(0.4, WALL_H, side + 0.2), n * (RING_R + 0.2) + Vector3(0, WALL_H * 0.5, 0), wall_mat, -a)
		_box(Vector3(0.12, 0.12, side), n * (RING_R + 0.02) + Vector3(0, WALL_H + 0.02, 0), _mat(CYAN if i % 2 == 0 else MAGENTA, 3.0), -a, false)
		# a high fence so nothing leaves the ring
		var fence := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(0.3, 6.0, side + 0.4)
		cs.shape = bs
		fence.add_child(cs)
		fence.position = n * (RING_R + 0.35) + Vector3(0, 3.0, 0)
		fence.rotation.y = -a
		add_child(fence)
	# stands and a crowd of silhouettes beyond the barrier
	var crowd_rng := RandomNumberGenerator.new()
	crowd_rng.seed = 77
	for tier in 3:
		var r := RING_R + 3.0 + tier * 1.6
		for i in 8:
			var a := TAU * float(i) / 8.0
			var n := Vector3(cos(a), 0, sin(a))
			var w := 2.0 * r * tan(PI / 8.0)
			_box(Vector3(1.6, 0.6 + tier * 0.9, w), n * r + Vector3(0, (0.6 + tier * 0.9) * 0.5, 0), _mat(Color(0.08, 0.08, 0.11)), -a)
			for k in 4:
				var off := (float(k) - 1.5) / 4.0 * w
				var tangent := Vector3(-n.z, 0, n.x)
				var body := _box(Vector3(0.45, 0.9, 0.35), n * r + tangent * off + Vector3(0, 0.6 + tier * 0.9 + 0.45, 0),
					_mat(Color.from_hsv(crowd_rng.randf(), 0.5, 0.35)), -a, false)
				body.set_meta("crowd", true)
	# floor saws (slots) and flame vents (grates + flames shown when live)
	for s in SAWS:
		var slot := _box(Vector3(2.6, 0.05, 0.3), Vector3(s.x, 0.07, s.y), _mat(Color(0.9, 0.7, 0.1), 1.5), PI / 4.0, false)
		slot.set_meta("hazard", "saw")
		var blade := MeshInstance3D.new()
		var bc := CylinderMesh.new()
		bc.top_radius = SAW_R * 0.85
		bc.bottom_radius = SAW_R * 0.85
		bc.height = 0.04
		bc.radial_segments = 24
		blade.mesh = bc
		blade.material_override = _mat(Color(0.75, 0.75, 0.8), 0.0, 0.25)
		blade.position = Vector3(s.x, 0.12, s.y)
		add_child(blade)
		saw_nodes.append(blade)
	for v in VENTS:
		_box(Vector3(1.6, 0.04, 1.6), Vector3(v.x, 0.07, v.y), _mat(Color(0.25, 0.1, 0.05), 0.8), 0.0, false)
		var flame := MeshInstance3D.new()
		var fc := CylinderMesh.new()
		fc.top_radius = 0.2
		fc.bottom_radius = VENT_R * 0.8
		fc.height = 2.2
		flame.mesh = fc
		var fm := _mat(Color(1.0, 0.45, 0.1), 4.0)
		fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fm.albedo_color.a = 0.55
		flame.material_override = fm
		flame.position = Vector3(v.x, 1.15, v.y)
		flame.visible = false
		add_child(flame)
		vent_nodes.append(flame)
	var sign_l := Label3D.new()
	sign_l.text = "THE RING"
	sign_l.font_size = 220
	sign_l.pixel_size = 0.01
	sign_l.modulate = MAGENTA
	sign_l.outline_size = 18
	sign_l.position = Vector3(0, 7.5, -(RING_R + 6.0))
	add_child(sign_l)


# ------------------------------------------------------------ ring overlay
func _build_ring_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	var box := VBoxContainer.new()
	box.anchor_left = 0.5
	box.anchor_right = 0.5
	box.offset_left = -160
	box.offset_right = 160
	box.offset_top = 8
	box.alignment = BoxContainer.ALIGNMENT_BEGIN
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(box)
	var timer := Label.new()
	timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer.add_theme_font_size_override("font_size", 30)
	timer.add_theme_color_override("font_color", Color(1, 0.95, 0.6))
	timer.add_theme_constant_override("outline_size", 6)
	timer.add_theme_color_override("font_outline_color", Color.BLACK)
	box.add_child(timer)
	var name_l := Label.new()
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_l.text = "%s   ·   SIM RATING %d" % [rival.display_name.to_upper(), int(bout.get("rival_elo", rival_def.get("elo", 1000)))]
	name_l.add_theme_font_size_override("font_size", 18)
	name_l.add_theme_color_override("font_color", Color(1.0, 0.5, 0.4))
	name_l.add_theme_constant_override("outline_size", 5)
	name_l.add_theme_color_override("font_outline_color", Color.BLACK)
	box.add_child(name_l)
	var dmg := Label.new()
	dmg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dmg.add_theme_font_size_override("font_size", 14)
	dmg.add_theme_constant_override("outline_size", 4)
	dmg.add_theme_color_override("font_outline_color", Color.BLACK)
	box.add_child(dmg)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(grid)
	var bars := {}
	for slot in PartDB.SLOTS:
		if not rival.parts.has(slot):
			continue
		var l := Label.new()
		l.text = ArenaPlayback.SLOT_SHORT.get(slot, slot)
		l.custom_minimum_size = Vector2(70, 0)
		l.add_theme_font_size_override("font_size", 13)
		grid.add_child(l)
		var pb := ProgressBar.new()
		pb.custom_minimum_size = Vector2(240, 10)
		pb.show_percentage = false
		pb.max_value = 100.0
		pb.value = 100.0
		grid.add_child(pb)
		bars[slot] = pb
	ring_ui = {"timer": timer, "bars": bars, "dmg": dmg}


func _update_ring_ui() -> void:
	if ring_ui.is_empty():
		return
	var left := FIGHT_TIME - maxf(0.0, clock)
	(ring_ui["timer"] as Label).text = ArenaSim.clock(left) + ("   HAZARDS LIVE" if hazards_on else "")
	for slot in ring_ui["bars"]:
		var p: Dictionary = rival.parts[slot]
		var ratio := clampf(float(p["hp"]) / maxf(1.0, float(p["max_hp"])), 0.0, 1.0)
		var pb: ProgressBar = ring_ui["bars"][slot]
		pb.value = ratio * 100.0
		pb.modulate = Color(1.0, 0.25, 0.2).lerp(Color(0.3, 1.0, 0.4), ratio)
	var d := dealt_by()
	(ring_ui["dmg"] as Label).text = "Damage dealt  %d  :  %d" % [int(d[0]), int(d[1])]
