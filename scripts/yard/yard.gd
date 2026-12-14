extends Node3D
## The Outer Yard (Map 1, Rustfield, PvE zone). Builds a small procedural
## scrapyard from primitives, spawns the player and rogue bots, and runs
## the extraction rules:
##   - stand on an EXTRACT beacon for EXTRACT_TIME seconds -> haul is banked
##   - robot destroyed -> "LINK SEVERED", haul is lost, equipped parts return

const PlayerRobotScript := preload("res://scripts/robot/player_robot.gd")
const EnemyRobotScript := preload("res://scripts/robot/enemy_robot.gd")
const PickupScript := preload("res://scripts/yard/pickup.gd")

const MAP_HALF := 90.0
const EXTRACT_TIME := 5.0
const EXTRACT_RADIUS := 4.0
const SPAWN_POINT := Vector3(0, 0.3, 72)
const EXTRACT_POINTS: Array[Vector3] = [Vector3(-62, 0, -66), Vector3(64, 0, -58)]
const END_DELAY := 3.0

var player: PlayerRobot
var hud: Hud
var rng := RandomNumberGenerator.new()
var extract_timer: float = 0.0
var run_over: bool = false
var junk_run: bool = false
var _blocked: Array[Vector3] = []   # points obstacles must avoid


func _ready() -> void:
	add_to_group("yard")
	rng.randomize()
	junk_run = GameState.deploying_junk
	_build_environment()
	_build_ground()
	_build_extracts()
	_spawn_player()
	_spawn_companion()
	_spawn_enemies()
	_spawn_loot_demo()
	_build_obstacles()
	hud = Hud.new()
	add_child(hud)
	hud.bind(player)
	log_msg("Link established. Outer Yard, Rustfield.")
	if junk_run:
		log_msg("Junkyard bot deployed. Nothing to lose but the haul.")


func _process(delta: float) -> void:
	if run_over or player == null:
		return
	hud.enemies_left = _count_alive_enemies()
	var on_pad := false
	for p in EXTRACT_POINTS:
		var d := Vector2(player.global_position.x - p.x, player.global_position.z - p.z).length()
		if d < EXTRACT_RADIUS:
			on_pad = true
	if on_pad:
		extract_timer += delta
		hud.center_text = "EXTRACTING... %.1f" % maxf(0.0, EXTRACT_TIME - extract_timer)
		if extract_timer >= EXTRACT_TIME:
			end_run(true)
	else:
		if extract_timer > 0.0:
			hud.center_text = ""
		extract_timer = 0.0


func _count_alive_enemies() -> int:
	var n := 0
	for e in get_tree().get_nodes_in_group("enemies"):
		if not (e as Robot).dead:
			n += 1
	return n


# ------------------------------------------------------------ run outcome
func end_run(extracted: bool) -> void:
	if run_over:
		return
	run_over = true
	player.controls_enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	FieldSwap.settle(player, extracted)  # mid-run part swaps
	var parts := player.cargo_parts.duplicate()
	var scrap := player.cargo_scrap
	if extracted:
		hud.center_text = "EXTRACTED\n%d parts and %d Scrap banked" % [parts.size(), scrap]
	else:
		hud.center_text = "LINK SEVERED\nHaul lost: %d parts, %d Scrap" % [parts.size(), scrap]
		hud.force_static = 0.85
	CargoOps.on_run_end(player, extracted)  # bag attachments banked; unsecured mods lost on a sever
	LootInteract.on_run_end(player, extracted)  # carried crate: banked or dropped
	GameState.finish_run(extracted, LootInteract.haul_for_finish(player), scrap, junk_run)
	get_tree().create_timer(END_DELAY).timeout.connect(func() -> void:
		GameState.request_scene("garage"))


func _on_player_died(_r: Robot) -> void:
	end_run(false)


# ---------------------------------------------------- called by robots
func log_msg(text: String) -> void:
	if hud:
		hud.log_msg(text)


func spawn_part_pickup(id: String, pos: Vector3, instance: Dictionary = {}) -> void:
	var p: Node3D = PickupScript.new()
	p.setup(id, instance)
	add_child(p)
	p.global_position = Vector3(pos.x, 0.6, pos.z)


# ---------------------------------------------------------------- spawning
func _spawn_player() -> void:
	player = PlayerRobotScript.new()
	player.name = "Player"
	player.setup(GameState.active_loadout(), "player", junk_run)
	player.position = SPAWN_POINT
	player.rotation.y = 0.0  # facing -Z, toward the yard
	add_child(player)
	player.died.connect(_on_player_died)
	_blocked.append(SPAWN_POINT)


## Companion hook: spawns the logic-chip companion beside the player when
## GameState.companion is enabled (junkyard runs too, unless
## config.on_junk_runs is false in data/builder/20_companion.json).
## Does nothing if the companion module is absent.
func _spawn_companion() -> void:
	const COMPANION_DATA := "res://scripts/companion/companion_data.gd"
	if ResourceLoader.exists(COMPANION_DATA):
		load(COMPANION_DATA).spawn_in_yard(self, player, junk_run)


func _spawn_enemies() -> void:
	for type_id in PartDB.enemy_types:
		var base: Dictionary = PartDB.enemy_types[type_id]
		var count := int(base.get("count", 1))
		for i in count:
			# C70: the last bot of some types is a support role (one for one).
			var spawn_id := EnemyRoles.yard_swap(String(type_id), i, count)
			var t: Dictionary = PartDB.enemy_types[spawn_id]
			var pos: Vector3
			if bool(base.get("near_extract", false)):
				var ex: Vector3 = EXTRACT_POINTS[i % EXTRACT_POINTS.size()]
				pos = ex.lerp(Vector3(0, 0, 0), 0.25) + Vector3(rng.randf_range(-4, 4), 0, rng.randf_range(4, 8))
			else:
				pos = _random_open_point(Vector2(-70, 70), Vector2(-55, 40), 26.0)
			var e: EnemyRobot = EnemyRobotScript.new()
			e.display_name = String(t.get("name", type_id))
			e.enemy_type = spawn_id
			e.health_mult = float(t.get("health_mult", 1.0))
			e.damage_mult = float(t.get("damage_mult", 1.0))
			e.aim_error_deg = float(t.get("aim_error", 4.0))
			e.detect_range = float(t.get("detect", 30.0))
			e.setup(t["loadout"], "enemy", false)
			e.position = Vector3(pos.x, 0.3, pos.z)
			e.rotation.y = rng.randf_range(-PI, PI)
			add_child(e)
			e.target = player
			_blocked.append(e.position)


## Loot containers and a guarded crate for the current yard (loot thread).
func _spawn_loot_demo() -> void:
	Loot.current_map = "rustfield"
	Loot.current_zone = "outer"
	LootVault.run_reset()
	var loot_rng := RandomNumberGenerator.new()  # own RNG: keeps obstacle layout unchanged
	loot_rng.seed = rng.seed ^ 0x10075EED
	LootDemoSpawner.spawn(self, loot_rng)


func _random_open_point(xr: Vector2, zr: Vector2, min_from_spawn: float) -> Vector3:
	for attempt in 40:
		var p := Vector3(rng.randf_range(xr.x, xr.y), 0, rng.randf_range(zr.x, zr.y))
		if p.distance_to(SPAWN_POINT) < min_from_spawn:
			continue
		var ok := true
		for b in _blocked:
			if p.distance_to(b) < 6.0:
				ok = false
				break
		if ok:
			return p
	return Vector3(rng.randf_range(xr.x, xr.y), 0, rng.randf_range(zr.x, zr.y))


# ------------------------------------------------------------------ world
func _build_environment() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.25, 0.28, 0.36)
	sky_mat.sky_horizon_color = Color(0.62, 0.48, 0.38)
	sky_mat.ground_bottom_color = Color(0.2, 0.17, 0.14)
	sky_mat.ground_horizon_color = Color(0.7, 0.55, 0.42)
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.35
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.fog_enabled = true
	env.fog_light_color = Color(0.5, 0.42, 0.36)
	env.fog_density = 0.0035
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-48), deg_to_rad(35), 0)
	sun.light_color = Color(1.0, 0.9, 0.78)
	sun.light_energy = 0.9
	sun.shadow_enabled = true
	add_child(sun)


func _static_box(size: Vector3, pos: Vector3, color: Color, rot_y: float = 0.0) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	sb.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	sb.add_child(cs)
	RobotBuilder.add_box(sb, size, Vector3.ZERO, color)
	sb.position = pos
	sb.rotation.y = rot_y
	add_child(sb)
	return sb


func _build_ground() -> void:
	_static_box(Vector3(MAP_HALF * 2 + 20, 1, MAP_HALF * 2 + 20), Vector3(0, -0.5, 0), Color(0.3, 0.26, 0.21))
	# Darker dirt patches for visual reference while moving.
	for i in 60:
		var patch := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		var s := rng.randf_range(3, 12)
		pm.size = Vector2(s, s * rng.randf_range(0.5, 1.5))
		patch.mesh = pm
		patch.material_override = RobotBuilder.make_mat(Color(0.22, 0.19, 0.15).lerp(Color(0.36, 0.3, 0.22), rng.randf()))
		patch.position = Vector3(rng.randf_range(-MAP_HALF, MAP_HALF), 0.01, rng.randf_range(-MAP_HALF, MAP_HALF))
		patch.rotation.y = rng.randf_range(0, TAU)
		add_child(patch)
	# Perimeter fence
	var wall_c := Color(0.35, 0.3, 0.27)
	_static_box(Vector3(MAP_HALF * 2, 6, 1), Vector3(0, 3, -MAP_HALF), wall_c)
	_static_box(Vector3(MAP_HALF * 2, 6, 1), Vector3(0, 3, MAP_HALF), wall_c)
	_static_box(Vector3(1, 6, MAP_HALF * 2), Vector3(-MAP_HALF, 3, 0), wall_c)
	_static_box(Vector3(1, 6, MAP_HALF * 2), Vector3(MAP_HALF, 3, 0), wall_c)


func _build_obstacles() -> void:
	var rusty: Array[Color] = [Color(0.5, 0.3, 0.18), Color(0.38, 0.35, 0.3), Color(0.55, 0.45, 0.3), Color(0.3, 0.32, 0.34)]
	var container_cols: Array[Color] = [Color(0.6, 0.2, 0.15), Color(0.2, 0.35, 0.5), Color(0.25, 0.45, 0.25), Color(0.65, 0.5, 0.15)]
	var placed := 0
	var tries := 0
	while placed < 45 and tries < 400:
		tries += 1
		var p := Vector3(rng.randf_range(-MAP_HALF + 6, MAP_HALF - 6), 0, rng.randf_range(-MAP_HALF + 6, MAP_HALF - 6))
		var ok := true
		for b in _blocked:
			if Vector2(p.x - b.x, p.z - b.z).length() < 8.0:
				ok = false
				break
		for ex in EXTRACT_POINTS:
			if Vector2(p.x - ex.x, p.z - ex.z).length() < 9.0:
				ok = false
		if not ok:
			continue
		placed += 1
		_blocked.append(p)
		var kind := rng.randi() % 3
		var rot := rng.randf_range(0, TAU)
		if kind == 0:
			# Shipping container
			_static_box(Vector3(6, 2.6, 2.4), p + Vector3(0, 1.3, 0), container_cols[rng.randi() % container_cols.size()], rot)
		elif kind == 1:
			# Scrap pile: a few stacked junk blocks
			var h := 0.0
			for j in rng.randi_range(2, 4):
				var s := Vector3(rng.randf_range(1.5, 3.5), rng.randf_range(0.8, 1.6), rng.randf_range(1.5, 3.5))
				_static_box(s, p + Vector3(rng.randf_range(-0.5, 0.5), h + s.y * 0.5, rng.randf_range(-0.5, 0.5)), rusty[rng.randi() % rusty.size()], rng.randf_range(0, TAU))
				h += s.y * 0.8
		else:
			# Low cover wall
			_static_box(Vector3(5, 1.4, 0.8), p + Vector3(0, 0.7, 0), rusty[rng.randi() % rusty.size()], rot)


func _build_extracts() -> void:
	for p in EXTRACT_POINTS:
		var pad := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = EXTRACT_RADIUS
		cm.bottom_radius = EXTRACT_RADIUS
		cm.height = 0.1
		pad.mesh = cm
		pad.material_override = RobotBuilder.make_mat(Color(0.2, 1.0, 0.4), true, 1.0)
		pad.position = p + Vector3(0, 0.05, 0)
		add_child(pad)
		var beam := MeshInstance3D.new()
		var bm := CylinderMesh.new()
		bm.top_radius = 0.5
		bm.bottom_radius = 0.5
		bm.height = 60
		beam.mesh = bm
		var bmat := RobotBuilder.make_mat(Color(0.3, 1.0, 0.5, 0.35), true, 2.5)
		bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		beam.material_override = bmat
		beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		beam.position = p + Vector3(0, 30, 0)
		add_child(beam)
		var light := OmniLight3D.new()
		light.light_color = Color(0.3, 1.0, 0.5)
		light.omni_range = 10
		light.light_energy = 2.0
		light.position = p + Vector3(0, 2, 0)
		add_child(light)
		var label := Label3D.new()
		label.text = "EXTRACT"
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.font_size = 96
		label.pixel_size = 0.02
		label.outline_size = 12
		label.modulate = Color(0.4, 1.0, 0.5)
		label.position = p + Vector3(0, 6, 0)
		add_child(label)
