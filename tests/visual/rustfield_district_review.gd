extends Node3D
## A single generated Rustfield with eight simultaneous work sites. Deliberately
## independent of the viewer, player, save, HUD and raid reward machinery.

const Districts := preload("res://scripts/deploy/rustfield_districts.gd")
const ASSETS := Districts.ASSETS
const MAP_SEED := 20417
const MAP := "rustfield"

# Skyline reads map_id to place the distant city outside the playable map.
var map_id: String = MAP
var camera: Camera3D
var weather: Weather
var areas: Array = []
var districts := Districts.new()
var palette: String:
	get:
		return districts.palette.active
var info: Dictionary
var keep := []


func _ready() -> void:
	if get_tree().current_scene == self:
		_run.call_deferred()


func build_map(value: int) -> void:
	seed(value)
	var rng := RandomNumberGenerator.new()
	rng.seed = value
	weather = Weather.new()
	add_child(weather)
	weather.setup(MAP, rng)
	weather.auto_cycle = false
	weather.advance_time = false
	keep = keep_clear()
	info = WorldGen.build(self, MAP, rng, keep)
	ShadowTrim.trim(self)
	DrawDistance.attach(self)
	Skyline.attach(self)
	set_night(false)
	weather.process_mode = PROCESS_MODE_DISABLED


static func keep_clear() -> Array:
	var cfg := MapDB.get_map(MAP)
	var spots := [{"pos": MapDB.v3(cfg.spawn), "radius": 18.0}]
	for e in MapDB.extracts(MAP):
		spots.append({"pos": MapDB.v3(e.pos), "radius": MapDB.extract_radius() + 8.0})
	for zone in cfg.zones.values():
		for entry in zone.get("roster", []):
			if entry.get("at") is Array:
				spots.append({"pos": MapDB.v3(entry.at), "radius": 9.0})
	return spots


func setup(models: String, value: int = MAP_SEED) -> Error:
	build_map(value)
	var err := districts.attach(self, info, models, keep)
	if err != OK:
		return err
	prepare_views()
	camera = Camera3D.new()
	camera.far = Settings.draw_distance_m()
	add_child(camera)
	camera.current = true
	set_view(areas[0].id, 0)
	return OK


func palette_ids() -> PackedStringArray:
	return Districts.Palette.ids()


func set_palette(id: String) -> bool:
	return districts.palette.apply(districts.root, id)


func set_proposed(enabled: bool) -> void:
	districts.set_visible(enabled)


func set_night(enabled: bool) -> void:
	weather.hour = 22.0 if enabled else 15.25
	weather.force("clear")


func set_view(id: String, index: int) -> bool:
	for area in areas:
		if area.id == id and index >= 0 and index < area.views.size():
			var view: Dictionary = area.views[index]
			camera.global_transform = view.transform
			camera.fov = view.fov
			return true
	return false


func _view(frame: Transform3D, label: String, eye: Vector3, at: Vector3, fov: float) -> Dictionary:
	var local := Transform3D(Basis.looking_at(at - eye), eye)
	return {"name": label, "transform": global_transform * frame * local, "fov": fov, "focus": global_transform * frame * at}


func prepare_views() -> void:
	areas.clear()
	for key in Districts.Sites.AREAS:
		if not districts.sites.has(key):
			continue
		var definition: Array = Districts.Sites.AREAS[key]
		var frame: Transform3D = districts.sites[key].frame
		var height: float = districts.art.parts[definition[2]].box.size.y
		var aim := Vector3(0, height * 0.47, 0.0)
		var views := []
		match key:
			"container_port":
				aim = Vector3(-0.20, 1.12, 0)
				views = [_view(frame, "Loading bay", Vector3(0.47, 2.43, 8.93), aim, 43),
					_view(frame, "On the forks", Vector3(2.68, 1.74, 7.43), Vector3(0.74, 1.24, 1.58), 36),
					_view(frame, "Cargo doors", Vector3(-1.45, 1.65, 6.14), Vector3(-3.53, 1.32, 1.22), 42)]
			"old_foundry":
				aim = Vector3(-0.26, 1.23, 0.46)
				views = [_view(frame, "Service yard", Vector3(-0.68, 2.58, 8.74), aim, 39),
					_view(frame, "Stripped tug", Vector3(1.32, 1.962, 6.225), Vector3(1.51, 1.133, 1.37), 38)]
				if districts.sites.has("annex"):
					var annex: Transform3D = districts.sites.annex.frame
					views.append(_view(annex, "Pump house", Vector3(0.12, 2.04, 5.69), Vector3(-0.46, 1.98, 0.18), 70))
				else:
					views.append(_view(frame, "Valves", Vector3(-1.99, 1.92, 3.74), Vector3(-2.83, 1.24, -1.05), 40))
			_:
				var sign_x := -1.0 if key in ["pike_street", "redline_row", "crusher_heap"] else 1.0
				var height_angle := 40.0 if key == "vault_works" else 36.0
				views = [_view(frame, "Approach", Vector3(2.80 * sign_x, 2.24, 8.77), aim, height_angle),
					_view(frame, "Work area", Vector3(-2.55 * sign_x, 1.85, 7.30), aim, height_angle + 1.0),
					_view(frame, "Equipment", Vector3(1.7 * sign_x, 1.73, 4.67), aim + Vector3(0, 0, 0.74), 35.0)]
		areas.append({"id": key, "name": definition[0], "views": views, "focus": global_transform * frame * aim})


func _run() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		var kv := arg.trim_prefix("--").split("=", true, 1)
		if kv.size() == 2:
			args[kv[0]] = kv[1]
	var folder := String(args.get("dir", ""))
	var area_id := String(args.get("area", "all"))
	var take := String(args.get("view", "all"))
	var variant := String(args.get("variant", "both"))
	if not folder.is_absolute_path() or variant not in ["before", "after", "both"] or take not in ["0", "1", "2", "all"]:
		printerr("Supply --models, --dir, --area=id, --view=0|1|2|all and --variant=both|before|after.")
		get_tree().quit(1)
		return
	var err := setup(String(args.get("models", "")), int(args.get("seed", MAP_SEED)))
	if err != OK or DirAccess.make_dir_recursive_absolute(folder) != OK or DisplayServer.get_name() == "headless":
		printerr("District review requires a full art pack and off-screen renderer. Headless checks use rustfield_district_test.tscn.")
		get_tree().quit(1)
		return
	set_night("--night" in OS.get_cmdline_user_args())
	var count := 0
	for area in areas:
		if area_id not in ["all", area.id]:
			continue
		for i in area.views.size():
			if take not in ["all", str(i)]:
				continue
			set_view(area.id, i)
			for state in ["before", "after"]:
				if variant not in ["both", state]:
					continue
				set_proposed(state == "after")
				await get_tree().process_frame
				await get_tree().process_frame
				await RenderingServer.frame_post_draw
				var path := folder.path_join("%s_%d_%s.png" % [area.id, i, state])
				if get_viewport().get_texture().get_image().save_png(path) != OK:
					get_tree().quit(1)
					return
				count += 1
	get_tree().quit(0 if count else 1)
