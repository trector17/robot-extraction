extends Node
## Visual playtest harness: renders a scene and saves a PNG so a change to
## models, materials, lighting or VFX can be checked by eye without a human.
## Needs a real renderer (not --headless). In a cloud container without a GPU:
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --resolution 1280x720 res://tests/visual/showcase.tscn -- --scene=robots --out=/tmp/robots.png
## Or run tests/visual/shoot_all.sh <godot> <out_dir> for the whole set.
## User args after `--`:
##   --scene=robots|weapons|legs|deploy|hub|garage|fx   what to render
##   --out=/abs/path.png                       output file
##   --hour=17.5  --weather=clear              deploy look (robots/weapons/legs/fx/deploy)
##   --inspect=true (garage) or --linked=true (deployment after boot)
##   --seed=N                                  fixed deploy map layout (same map every run)
##   --frames=40                               frames to settle before capture
##   --cam=x,y,z  --look=x,y,z                 override the camera
##   --rng=N                                   seed the global RNG (randf/randi) so
##                                             snapshots repeat (tests/visual/snapshot.sh)

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const HubScript := preload("res://scripts/hub/hub.gd")
const GarageScript := preload("res://scripts/garage/garage.gd")

var args := {}
var cam: Camera3D
var movers: Array[Node3D] = []   # --walk=<m/s> drives these forward to show gait animation


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv := a.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1]
	_run.call_deferred()


func _arg(k: String, d: String) -> String:
	return String(args.get(k, d))


func _v3arg(k: String, d: Vector3) -> Vector3:
	if not args.has(k):
		return d
	var p := String(args[k]).split(",")
	return Vector3(float(p[0]), float(p[1]), float(p[2]))


func _run() -> void:
	if args.has("rng"):
		seed(int(_arg("rng", "1")))
	GameState.save_path = "user://showcase_save.json"
	GameState.new_game()
	var scene := _arg("scene", "robots")
	var frames := int(_arg("frames", "40"))
	match scene:
		"robots":
			_stage()
			_lineup(_robot_lineup())
			_camera(Vector3(0, 3.2, 11.5), Vector3(0, 1.3, 0))
		"weapons":
			_stage()
			_weapon_rack()
			if args.has("only"):
				_camera(Vector3(0, 3.4, 4.6), Vector3(0, 0.3, -1.6))
			else:
				_camera(Vector3(0, 6.5, 8.5), Vector3(0, 0.6, -3.2))
		"bodies":
			# Robot Builder: one robot per body style (stock head), labelled with its tradeoff.
			_stage()
			var lo := []
			var seen := {}
			for id in PartDB.ids_of_type("chassis"):
				var p: Dictionary = PartDB.get_part(id)
				if bool(p.get("companion_only", false)) or seen.has(String(p.get("style", id))):
					continue
				seen[String(p.get("style", id))] = true
				lo.append({"chassis": id, "legs": "walker_legs", "weapon_r": "scrap_rifle", "weapon_l": "buzz_saw", "core": "battery_core"})
			_grid(lo, "chassis", 6)
			_camera(Vector3(0, 9.0, 15.5), Vector3(0, 0.6, -3.6))
		"heads":
			_stage()
			var lo2 := []
			for id in PartDB.ids_of_type("head"):
				lo2.append({"chassis": "brawler_hull", "head": id, "legs": "scout_wheels", "core": "battery_core"})
			_grid(lo2, "head", 6)
			_camera(Vector3(0, 8.5, 14.0), Vector3(0, 1.0, -3.6))
		"legs":
			_stage()
			_lineup(_legs_lineup())
			_camera(Vector3(-2, 3.0, 12), Vector3(0, 1.0, 0))
		"closeup":
			_stage()
			_lineup([{"chassis": _arg("chassis", "brawler_hull"), "legs": _arg("legs", "walker_legs"),
				"weapon_l": _arg("weapon_l", "slug_cannon"), "weapon_r": _arg("weapon_r", "power_fist"),
				"core": _arg("core", "reactor_core")}])
			_camera(Vector3(-2.6, 2.6, 4.2), Vector3(0, 1.5, 0))
		"containers":
			_stage()
			_containers(args.has("open"))
			if args.has("page"):
				_camera(Vector3(0, 3.0, 5.2), Vector3(0, 0.6, -1.3))
			else:
				_camera(Vector3(0, 3.6, 7.5), Vector3(0, 0.5, -1.6))
		"treasure":
			_stage()
			_treasure(args.has("open"))
			_camera(Vector3(0, 3.0, 7.2), Vector3(0, 0.4, -0.8))
		"crates":
			_stage()
			_crates()
			_camera(Vector3(0, 3.2, 9.8), Vector3(0, 1.0, 0))
		"pickups":
			_stage()
			# One part per rarity tier (0 Junk .. 5 Mystic), weapons first, then
			# the default sample for any tier with nothing defined.
			var ids: Array = []
			for t in 6:
				var best := ""
				for pid in PartDB.parts:
					var pd: Dictionary = PartDB.parts[pid]
					if int(pd.get("tier", 0)) != t or ids.has(pid):
						continue
					if best == "" or (String(pd.get("slot", "")) == "weapon" and String(PartDB.parts[best].get("slot", "")) != "weapon"):
						best = pid
				if best != "":
					ids.append(best)
			for extra in ["walker_legs", "reactor_core"]:
				if ids.size() < 8 and not ids.has(extra):
					ids.append(extra)
			for i in ids.size():
				var pk: Node3D = load("res://scripts/yard/pickup.gd").new()
				pk.setup(ids[i])
				add_child(pk)
				pk.position = Vector3((i % 4 - 1.5) * 2.8, 0, -(i / 4) * 3.2)
			_camera(Vector3(0, 3.4, 7.6), Vector3(0, 0.6, -1.6))
		"fx":
			_stage()
			await _fx_scene()
		"deploy":
			await _deploy_scene()
		"hub":
			HubState.profile["created"] = true   # skip the pilot registry popup
			var h: Node = HubScript.new()
			add_child(h)
			await get_tree().process_frame
			var pil: Node3D = h.get("pilot")
			if pil and args.has("pilot"):
				pil.global_position = _v3arg("pilot", Vector3.ZERO)
				if args.has("yaw"):
					pil.set("yaw", float(_arg("yaw", "3.14")))
		"garage":
			var g: Node = GarageScript.new()
			add_child(g)
			if args.has("inspect"):
				g.set_inspection(true)
	if args.has("cam") and cam:
		cam.global_position = _v3arg("cam", Vector3.ZERO)
		cam.look_at(_v3arg("look", Vector3.ZERO))
	for f in frames:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var out := _arg("out", "/tmp/showcase_%s.png" % scene)
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out, " ", img.get_size())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameState.save_path))
	get_tree().quit(0)


func _process(delta: float) -> void:
	if not args.has("walk"):
		return
	var v := float(args["walk"])
	for m in movers:
		m.global_position += -m.global_transform.basis.z * v * delta
	if cam and not movers.is_empty() and args.has("follow"):
		cam.global_position += -movers[0].global_transform.basis.z * v * delta


# ------------------------------------------------------------------ staging
## Deployment lighting (Weather) over a concrete pad, so models are judged in
## the light they will be seen in.
func _stage() -> void:
	var w := Weather.new()
	w.name = "Weather"
	add_child(w)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	w.setup("rustfield", rng)
	w.auto_cycle = false
	w.advance_time = false
	w.hour = float(_arg("hour", "15.0"))
	w.force(_arg("weather", "clear"))
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(80, 80)
	ground.mesh = pm
	var gm: Material = RobotBuilder.make_mat(Color(0.42, 0.4, 0.37))
	if ClassDB.class_exists("SurfaceMats") or ResourceLoader.exists("res://scripts/visual/surface_mats.gd"):
		var sm: Variant = load("res://scripts/visual/surface_mats.gd")
		if sm and sm.has_method("ground"):
			gm = sm.ground(Color(0.42, 0.4, 0.37))
	ground.material_override = gm
	add_child(ground)


func _camera(pos: Vector3, look: Vector3) -> void:
	cam = Camera3D.new()
	cam.fov = 50
	add_child(cam)
	cam.global_position = pos
	cam.look_at(look)
	cam.make_current()


func _robot_lineup() -> Array:
	return [
		{"chassis": "junk_frame", "legs": "junk_wheels", "weapon_r": "rivet_gun", "weapon_l": "pipe_club", "core": "junk_cell"},
		{"chassis": "light_frame", "legs": "scout_wheels", "weapon_r": "scrap_rifle", "weapon_l": "buzz_saw", "core": "battery_core"},
		{"chassis": "brawler_hull", "legs": "walker_legs", "weapon_r": "ion_laser", "weapon_l": "power_fist", "core": "reactor_core"},
		{"chassis": "siege_body", "legs": "heavy_treads", "weapon_r": "slug_cannon", "weapon_l": "bunkerbuster", "core": "overclock_core"},
		{"chassis": "conductor_frame", "legs": "huntsman_stalker", "weapon_r": "arc_caster", "weapon_l": "shock_prod", "core": "stormheart"},
		{"chassis": "hollow_monolith", "legs": "drift_lifter", "weapon_r": "last_argument", "weapon_l": "grandmother_engine", "core": "sunken_star"},
	]


## Rows of robots with a label naming the part in `label_slot` and its mods.
func _grid(loadouts: Array, label_slot: String, cols: int) -> void:
	for i in loadouts.size():
		var root := Node3D.new()
		add_child(root)
		var r := i / cols
		var c := i % cols
		var in_row := mini(cols, loadouts.size() - r * cols)
		root.position = Vector3((c - (in_row - 1) * 0.5) * 3.3, 0, -r * 6.5)
		root.rotation.y = PI + 0.45
		RobotBuilder.build(root, loadouts[i], "player")
		var p := PartDB.get_part(String(loadouts[i][label_slot]))
		var label := Label3D.new()
		label.text = "%s\n%s" % [String(p.get("name", "")), BuildStats.describe_mods(p.get("mods", {}))]
		label.font_size = 40
		label.pixel_size = 0.0045
		label.outline_size = 10
		label.width = 520
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.position = Vector3(0, -0.15, 1.6)
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		add_child(label)
		label.global_position = root.global_position + Vector3(0, 0.75, 1.7)


func _legs_lineup() -> Array:
	var out := []
	for l in ["scout_wheels", "walker_legs", "heavy_treads", "skimmer_skirt", "tick_rig", "ox_quad", "kick_jets"]:
		out.append({"chassis": "light_frame", "legs": l, "core": "battery_core"})
	return out


func _lineup(loadouts: Array) -> void:
	var n := loadouts.size()
	var spacing := 3.3
	for i in n:
		var root := Node3D.new()
		add_child(root)
		root.position = Vector3((i - (n - 1) * 0.5) * spacing, 0, 0)
		root.rotation.y = PI + 0.5   # face the camera, three-quarter view
		var team := "enemy" if i % 3 == 2 and args.has("mixed") else "player"
		RobotBuilder.build(root, loadouts[i], team)
		movers.append(root)


func _weapon_rack() -> void:
	var models := {}
	for id in PartDB.parts:
		var p: Dictionary = PartDB.parts[id]
		if String(p.get("slot", "")) == "weapon" and not models.has(String(p.get("model", "gun"))):
			models[String(p.get("model", "gun"))] = id
	var keys := models.keys()
	if args.has("only"):   # --only=rifle,smg,... for close-up pages
		keys = Array(_arg("only", "").split(",")).filter(func(k): return models.has(k))
	var cols := int(_arg("cols", "8"))
	for i in keys.size():
		var root := Node3D.new()
		add_child(root)
		var r := i / cols
		var c := i % cols
		root.position = Vector3((c - (cols - 1) * 0.5) * 1.9, -0.3, -r * 3.0)
		root.rotation.y = -PI * 0.5 - 0.35
		RobotBuilder.build(root, {"weapon_r": models[keys[i]]}, "player")
		var label := Label3D.new()
		label.text = String(keys[i])
		label.font_size = 48
		label.pixel_size = 0.004
		label.position = Vector3(0.9, 0.55, 0.5)
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		root.add_child(label)


const CONTAINER_LOOKS := {
	"bag": [[0.8, 0.35, 0.45], [0.25, 0.3, 0.2]], "duffel": [[0.6, 0.7, 0.35], [0.3, 0.25, 0.18]],
	"box": [[0.7, 0.55, 0.7], [0.65, 0.5, 0.3]], "crate": [[1.1, 0.8, 0.8], [0.45, 0.35, 0.2]],
	"toolbox": [[0.7, 0.35, 0.35], [0.75, 0.15, 0.1]], "locker": [[0.6, 1.9, 0.5], [0.35, 0.42, 0.45]],
	"server_rack": [[0.7, 2.0, 0.9], [0.12, 0.12, 0.14]], "safe": [[0.8, 0.8, 0.7], [0.2, 0.22, 0.22]],
	"scrap_heap": [[1.4, 0.6, 1.2], [0.4, 0.33, 0.28]], "weapon_locker": [[0.9, 1.9, 0.5], [0.3, 0.34, 0.24]],
	"parts_bin": [[1.0, 0.6, 0.7], [0.2, 0.38, 0.55]], "cash_register": [[0.6, 0.45, 0.5], [0.55, 0.52, 0.45]],
	"courier_case": [[0.6, 0.25, 0.45], [0.7, 0.55, 0.12]], "red_cache": [[1.2, 0.7, 0.8], [0.45, 0.1, 0.08]],
	"slag_cart": [[1.3, 0.8, 0.9], [0.3, 0.2, 0.16]], "foundry_strongbox": [[0.9, 0.9, 0.8], [0.42, 0.24, 0.12]],
}


func _containers(open: bool) -> void:
	var keys := CONTAINER_LOOKS.keys()
	var only := _arg("kind", "")
	if only != "":
		keys = [only]
	var page := int(_arg("page", "-1"))   # 0 or 1: eight kinds per page, closer camera
	if page >= 0:
		keys = keys.slice(page * 8, page * 8 + 8)
	var cols := 4 if page >= 0 else 6
	for i in keys.size():
		var k: String = keys[i]
		var look: Array = CONTAINER_LOOKS[k]
		var sz := Vector3(look[0][0], look[0][1], look[0][2])
		var col := Color(look[1][0], look[1][1], look[1][2])
		var root := Node3D.new()
		add_child(root)
		var r := i / cols
		var c := i % cols
		root.position = Vector3((c - (cols - 1) * 0.5) * 1.9, 0, -r * 2.6) if only == "" else Vector3.ZERO
		root.rotation.y = 0.35
		var built := ContainerModels.build(root, k, sz, col, 1234 + i)
		if open and built["lid"]:
			(built["lid"] as Node3D).rotation = built["lid_open"]
			(built["lid"] as Node3D).position += built.get("lid_slide", Vector3.ZERO)
		var label := Label3D.new()
		label.text = k
		label.font_size = 40
		label.pixel_size = 0.004
		label.position = Vector3(0, sz.y + 0.35, 0)
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.outline_size = 8
		root.add_child(label)


## Locked-room strongroom chests for room tiers 1-5, plus buried caches.
func _treasure(open: bool) -> void:
	var gs := GDScript.new()
	gs.source_code = "extends Node3D\nvar cap_override := 1\n"
	gs.reload()
	for t in range(1, 6):
		var holder := Node3D.new()
		holder.set_script(gs)
		holder.set("cap_override", t)
		add_child(holder)
		holder.position = Vector3((t - 3) * 1.9, 0, 0)
		holder.rotation.y = 0.3
		var v := Node3D.new()
		holder.add_child(v)
		var built := ContainerModels.build(v, "strongroom_chest", Vector3(1.3, 0.9, 0.8), Color(0.35, 0.36, 0.38), 50 + t)
		if open and t % 2 == 0 and built["lid"]:
			(built["lid"] as Node3D).rotation = built["lid_open"]
	for i in 2:
		var v2 := Node3D.new()
		add_child(v2)
		v2.position = Vector3(-1.5 + i * 3.0, 0, -2.4)
		var b2 := ContainerModels.build(v2, "buried_cache", Vector3(0.7, 0.45, 0.6), Color(0.3, 0.34, 0.2), 77 + i)
		if i == 1 and b2["lid"]:
			(b2["lid"] as Node3D).rotation = b2["lid_open"]


func _crates() -> void:
	for t in range(1, 6):
		var c := LockedCrate.create(t)
		add_child(c)
		c.position = Vector3((t - 3) * 2.5, 0, 0)
		c.rotation.y = 0.3


# ------------------------------------------------------------------ live scenes
func _deploy_scene() -> void:
	var d: Node = DeployWorldScript.new()
	if args.has("seed"):
		d.set_meta("seed", int(_arg("seed", "1")))
	add_child(d)
	await get_tree().process_frame
	await get_tree().process_frame
	if args.has("linked"):
		d.hud.boot_t = 0.0
	var w: Weather = d.get("weather")
	if w:
		w.auto_cycle = false
		w.advance_time = false
		if args.has("hour"):
			w.hour = float(_arg("hour", "15"))
		if args.has("weather"):
			w.force(_arg("weather", "clear"))
	if args.has("obst"):
		# Frame the Nth small cover prop (cars, barrels, tyres, pallets...).
		var obs: Array = (d.get("world_info") as Dictionary).get("obstacles", []).filter(
			func(o): return float(o["radius"]) >= 1.8 and float(o["radius"]) <= 2.7)
		if not obs.is_empty():
			var o: Dictionary = obs[int(_arg("obst", "0")) % obs.size()]
			var op: Vector3 = o["pos"]
			_camera(op + Vector3(4.5, 3.2, 5.5), op + Vector3(0, 0.6, 0))
			for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
				(n as CanvasLayer).visible = false
			return
	if args.has("bldg"):
		# Frame building N from outside its front wall, HUD hidden.
		var bs := get_tree().get_nodes_in_group("buildings")
		if not bs.is_empty():
			var b: Node3D = bs[int(_arg("bldg", "0")) % bs.size()]
			var dist := float(_arg("dist", "16"))
			var side := float(_arg("side", "0.45"))
			var tr := b.global_transform
			_camera(tr * Vector3(dist * side, 4.5, dist), tr * Vector3(0, 3.0, 0))
			for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
				(n as CanvasLayer).visible = false
			return
	var p: Node3D = d.get("player")
	if p:
		# Chase view from behind the player (the drone camera position).
		_camera(p.global_position + p.global_transform.basis.z * 7.0 + Vector3(0, 3.5, 0),
			p.global_position + Vector3(0, 1.4, 0) - p.global_transform.basis.z * 8.0)


func _fx_scene() -> void:
	# Two bots trade fire; capture mid-volley.
	var targets := []
	for i in 2:
		var root := Node3D.new()
		add_child(root)
		root.position = Vector3(-4 + i * 8, 0, 0)
		root.rotation.y = -PI * 0.5 if i == 0 else PI * 0.5
		var info := RobotBuilder.build(root, {"chassis": "brawler_hull", "legs": "walker_legs",
			"weapon_r": "slug_cannon" if i == 0 else "ion_laser", "weapon_l": "brass_hornet", "core": "reactor_core"},
			"player" if i == 0 else "enemy")
		targets.append(info)
	_camera(Vector3(0, 3, 9), Vector3(0, 1.4, 0))
	# Slow time so the software renderer catches effects mid-flight.
	Engine.time_scale = float(_arg("timescale", "0.08"))
	var muzzles: Dictionary = targets[0]["muzzles"]
	var CombatFx: Variant = load("res://scripts/combat/combat_fx.gd")
	for slot in muzzles:
		CombatFx.muzzle_flash(muzzles[slot], "kinetic")
	var m2: Dictionary = targets[1]["muzzles"]
	for slot in m2:
		CombatFx.muzzle_flash(m2[slot], "energy")
	WorldFx.sparks(self, Vector3(2.6, 1.6, 0.3), Vector3(-1, 0.3, 0), "kinetic", 1.6)
	WorldFx.sparks(self, Vector3(-2.4, 1.4, 0.2), Vector3(1, 0.3, 0), "energy", 1.2)
	WorldFx.explosion(self, Vector3(0.5, 1.0, -5.0), null)
	WorldFx.part_burst(self, Vector3(-3.0, 2.2, -2.0), Color(0.6, 0.6, 0.65))
	# The software renderer is too slow to catch a 0.07 s flash, so hold
	# long-lived copies of the muzzle flashes in frame for the screenshot.
	for slot in muzzles:
		CombatFx._flash_mesh(muzzles[slot], Color(1, 0.8, 0.35), "kinetic", 30.0)
	for slot in m2:
		CombatFx._flash_mesh(m2[slot], CombatFx.color_for("energy"), "energy", 30.0)
