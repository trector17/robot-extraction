extends Node3D
## Standalone or embeddable city comparison. The same DistrictAssets layer
## can be installed on a running Hub. Only the review freezes the streets.

const Art := preload("res://scripts/hub/visual/hub_district_art.gd")

var hub: Hub
var camera: Camera3D
var proposal: Art
var areas: Array = []
var _screens_pending := true


# The frozen map is complete before the first frame. Keep the normal
# Settings subscriptions but skip recollecting already-ranged geometry.
class ReviewDistance extends DrawDistance:
	func _ready() -> void:
		super()
		collect()
		apply()

	func _collect_later() -> void:
		pass


# ArcadeLogic.table() creates a save flag on the first attract-mode
# drawing pass. Keep that deferred draw local, just like the room build.
class ReviewCoinScreen extends "res://scripts/hub/arcade/arcade_screen.gd":
	func _draw_mini_scores(accent: Color) -> void:
		var flags := HubState.flags
		HubState.flags = {}
		super(accent)
		HubState.flags = flags


# Use real room builders but never launch a game, record a run on the board,
# open the creator, load the Ring ladder, bet, or settle a fight.
class ReviewRoom extends HubBaseRoom:
	func _add(item: Node3D, label: String) -> Node3D:
		if label == "RunBoard":
			item.name = label
			add_child(item)
			return item
		return super._add(item, label)


class ReviewHub extends Hub:
	func _ready() -> void:
		_build_environment()
		_build_ground()
		var room := ReviewRoom.new()
		room.name = "BaseRoom"
		add_child(room)
		room.build(self)
		# Build and freeze the decor before the flags are restored. The live
		# controller otherwise creates a home profile on a deferred refresh.
		var decor := room.quarters.decor
		decor.refresh()
		var fixtures := Node3D.new()
		fixtures.name = decor.name
		decor.replace_by(fixtures)
		decor.free()
		hud_root = Control.new()
		hud_root.hide()
		add_child(hud_root)
		pilot = HubPilot.new()
		pilot.position = BAY_SPAWN
		pilot.controls_enabled = false
		add_child(pilot)
		pilot.model_root.hide()
		for key in ["arcade", "arena", "casino", "districts", "pilot_bay", "pipe_network", "plaza_life", "vendors"]:
			var script := load(MODULE_DIR + key + ".gd") as Script
			var part: Node3D = script.new()
			part.name = key.to_pascal_case()
			part.position = MODULE_SHIFT.get(key, Vector3.ZERO)
			add_child(part)
			modules[key] = part
			match key:
				"arena":
					part.hub = self
					part.center = zone_center("arena") + Vector3.FORWARD
					part._build_shell()
					part._build_ring()
					part._build_stands()
					part._build_crowd()
					part._build_screen()
					part._build_gate()
					part._build_ring_gates()
					part._build_announcer()
					part._build_lights()
				"plaza_life":
					part.hub = self
					part.crowd = PlazaCrowd.new()
					part.crowd.hub = self
					part.add_child(part.crowd)
					part.decor = PlazaDecor.new()
					part.add_child(part.decor)
					part.decor.build(self, part.crowd)
					part.props = PlazaProps.new()
					part.add_child(part.props)
					part.props.build(self, part.decor, part.crowd)
					part._build_talkers()
					part.crowd.spawn(part.WALKERS, part.GROUP_CENTERS)
				_:
					part.setup(self)
		modules.pilot_bay.frame.rating_label.hide()
		_trim_shadows()
		for cabinet in modules.arcade.all_cabinets:
			cabinet.viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
			if cabinet.screen.coin_mode:
				var screen := ReviewCoinScreen.new()
				screen.game_id = cabinet.game_id
				screen.coin_mode = true
				cabinet.screen.replace_by(screen)
				screen.game = cabinet.screen.game
				cabinet.screen.free()
				cabinet.screen = screen
		var ranges := ReviewDistance.new()
		ranges.name = "DrawDistance"
		ranges.target = self
		ranges.detail_scale = 0.4
		add_child(ranges)


static func asset_stems() -> Array:
	return Art.Models.ASSETS.duplicate()


# The catalogue shares identical textured material sets during import.
# A review host can skip a second pass over every full-resolution image.
func shares_textures() -> bool:
	return true


func setup(models: String) -> Error:
	if hub:
		return ERR_ALREADY_IN_USE
	hub = ReviewHub.new()
	hub.name = "Hub"
	hub.process_mode = Node.PROCESS_MODE_DISABLED
	# Some builders initialize empty per-station dictionaries. Keep these
	# entirely local to this offline construction pass.
	var flags := HubState.flags
	# The regular job board persists a new roll and the first starter job.
	# Give it a fixed, already-issued display batch before any vendor builds.
	var board := {"date": JobBoard.today(), "starters_done": JobBoard.starter_order(),
		"offers": JobBoard.roll("district_review", 1, func(_map: String) -> bool: return true)}
	HubState.flags = {"jobs": board}
	add_child(hub)
	HubState.flags = flags
	camera = Camera3D.new()
	camera.near = 0.025
	camera.far = 300
	add_child(camera)
	camera.make_current()
	_shots()
	set_view(areas[0].id, 0)
	proposal = Art.new()
	hub.add_child(proposal)
	var result := proposal.install(hub, models, true)
	set_night(true)
	return result


func set_proposed(enabled: bool) -> void:
	proposal.set_proposed(enabled)


func set_night(night: bool) -> void:
	var world := hub.find_children("*", "WorldEnvironment", true, false)[0] as WorldEnvironment
	var env := world.environment
	env.ambient_light_color = Color(0.5, 0.5, 0.7) if night else Color(0.74, 0.8, 0.92)
	env.ambient_light_energy = 1.1 if night else 1.24
	env.fog_light_color = Color(0.12, 0.1, 0.18) if night else Color(0.62, 0.73, 0.82)
	# Match world settings on both sides of the comparison. The original
	# night preset's screen glow clips the shop lettering in daylight.
	env.glow_normalized = true
	env.glow_bloom = 0.025 if night else 0.01
	env.glow_intensity = 0.62 if night else 0.45
	env.glow_hdr_threshold = 1.12 if night else 1.30
	env.tonemap_exposure = 1.14 if night else 1.02
	env.fog_density = 0.008 if night else 0.0035
	env.background_mode = Environment.BG_SKY if night else Environment.BG_COLOR
	env.background_color = Color(0.64, 0.76, 0.89)
	hub._moon.moon.light_color = Color(0.6, 0.65, 0.9) if night else Color(1.0, 0.89, 0.74)
	hub._moon.moon.light_energy = 0.8 if night else 1.75
	_camera_state()


func _camera_state() -> void:
	# The zone label can refer to a facade viewed from a different street.
	# Always use the actual lens position, including paused cuts and scrubs.
	var zone := hub.zone_at(hub.to_local(camera.global_position))
	hub._moon.moon.visible = not HubMoon.is_indoor(zone)
	if not _screens_pending:
		return
	# One real draw per frozen arcade canvas. Warm the room when approached
	# or first seen down a street, including the machines used for Before.
	var cabinets: Array = hub.modules.arcade.all_cabinets
	for cabinet in cabinets:
		if camera.global_position.distance_to(cabinet.global_position) < 20.0 \
				or camera.is_position_in_frustum(cabinet.to_global(cabinet.SCREEN_POS)):
			for item in cabinets:
				item.screen.queue_redraw()
				item.viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
			_screens_pending = false
			break


func seek(seconds: float) -> void:
	_camera_state()
	proposal.seek(seconds)


func set_view(zone: String, index: int) -> bool:
	for entry in areas:
		if entry.id == zone and index >= 0 and index < entry.views.size():
			var shot: Dictionary = entry.views[index]
			camera.global_transform = shot.transform
			camera.fov = shot.fov
			_camera_state()
			return true
	return false


func _view(label: String, eye: Vector3, target: Vector3, fov: float) -> Dictionary:
	return {"name": label, "focus": hub.to_global(target),
		"transform": hub.global_transform * Hub.view(eye, target), "fov": fov}


func _area(key: String, focus: Vector3, views: Array) -> void:
	areas.append({"id": key, "name": Hub.ZONE_NAMES[key], "focus": hub.to_global(focus), "views": views})


# The first two lenses in each area are a connected camera move.
func _shots() -> void:
	_area("plaza", Vector3(-16, 3.21, -8), [
		_view("West clock", Vector3(-10, 3, -5), Vector3(-16, 3.6, -8), 34),
		_view("Dial", Vector3(-12.30, 3.62, -7.72), Vector3(-16, 3.215, -8), 35),
	])
	_area("base", Vector3(10.35, 1.99, 35.65), [
		_view("Workshop", Vector3(9.20, 1.76, 31.55), Vector3(10.24, 1.92, 35.62), 34),
		_view("Parts", Vector3(10.62, 1.86, 32.45), Vector3(10.35, 1.98, 35.65), 35),
	])
	_area("hangar", Vector3(-22, 4.57, 30.6), [
		_view("Bridge crane", Vector3(-25, 2.52, 27.86), Vector3(-22, 4.36, 30.6), 54),
		_view("Trolley", Vector3(-21.35, 3.3, 27.65), Vector3(-22, 5.12, 30.6), 49),
	])
	_area("pilot_bay", Vector3(43.65, 1.24, 27.76), [
		_view("Relay bench", Vector3(42.38, 1.63, 32.12), Vector3(44.1, 0.99, 27.53), 35),
		_view("Radio check", Vector3(43.12, 1.46, 30.11), Vector3(43.21, 1.43, 27.95), 31),
		_view("Inspection", Vector3(36.42, 1.67, 17.32), Vector3(39.7, 1.08, 15.56), 38),
		_view("Pod 05", Vector3(33.34, 2.17, 30.97), Vector3(35.7, 0.98, 35.42), 36),
		_view("Link visor", Vector3(35.524, 1.678, 34.734), Vector3(35.9, 1.568, 35.804), 34),
		_view("Off shift", Vector3(36.97, 1.58, 23.82), Vector3(38.4, 1.13, 27), 36),
	])
	_area("ring_road", Vector3(12.6, 1.62, -57.3), [
		_view("Screen Square", Vector3(5.9, 1.75, -55.0), Vector3(13.4, 2.55, -55.2), 46),
		_view("Stage left", Vector3(9.08, 1.5, -58.45), Vector3(12.6, 1.65, -57.3), 39),
		_view("Skewer Stand", Vector3(10.47, 1.48, -56.04), Vector3(9.6, 1.32, -60.05), 47),
	])
	_area("arena", Vector3(7.1, 3.15, -83.56), [
		_view("Fight night", Vector3(2.2, 2.05, -73.85), Vector3(4.3, 3.5, -83.68), 46),
		_view("Championship", Vector3(5.45, 2.54, -78.25), Vector3(7.1, 3.18, -83.58), 43),
	])
	_area("neon_strip", Vector3(-44, 1.46, -17.3), [
		_view("Spark skewers", Vector3(-46.28, 1.65, -12.34), Vector3(-44, 1.33, -17.3), 37),
		_view("Grill", Vector3(-44.51, 1.53, -14.64), Vector3(-44, 1.44, -17.4), 32),
	])
	_area("casino", Vector3(-73.9, 2.85, -12), [
		_view("Lucky Bolt", Vector3(-65.48, 1.87, -14.63), Vector3(-73.9, 3.67, -12), 50),
		_view("Carpet", Vector3(-68.1, 1.51, -11.6), Vector3(-73.9, 2.49, -12), 52),
	])
	_area("market", Vector3(37.5, 1.62, -3.97), [
		_view("Grease truck", Vector3(36.26, 1.51, -9.42), Vector3(37.91, 1.32, -3.45), 33),
		_view("Hot bolts", Vector3(36.13, 1.46, -7.14), Vector3(37.17, 1.53, -3.97), 38),
	])
	_area("vendors", Vector3(92.425, 1.35, -13.93), [
		_view("Quartermaster", Vector3(93.59, 1.66, -18.75), Vector3(93.95, 1.75, -14.14), 43),
		_view("Supplies", Vector3(92.84, 1.32, -16.31), Vector3(92.36, 1.305, -13.93), 33),
	])
	_area("arcade", Vector3(91, 1.44, -2.78), [
		_view("Regulars", Vector3(88.48, 1.62, 0.36), Vector3(91, 1.23, -2.73), 40),
		_view("Controls", Vector3(89.32, 1.57, -1.76), Vector3(91, 1.43, -2.74), 37),
	])


func _ready() -> void:
	if get_tree().current_scene == self:
		GameState.save_path = "user://district_review_unused.json"
		_run.call_deferred()


func _run() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		args[arg.get_slice("=", 0)] = arg.substr(arg.find("=") + 1)
	var zone := String(args.get("--zone", "plaza"))
	var view := int(args.get("--view", "0"))
	if setup(String(args.get("--models", ""))) != OK or not set_view(zone, view):
		push_error("Check model directory, hub zone and view index.")
		get_tree().quit(1)
		return
	set_night(not args.has("--day"))
	set_proposed(not args.has("--before"))
	seek(float(args.get("--time", "0")))
	print("Hub %s / %d, %d animated placements" % [zone, view, proposal._motion.size()])
	if DisplayServer.get_name() != "headless" and args.has("--dir"):
		var dir := String(args["--dir"])
		if not dir.is_absolute_path() or DirAccess.make_dir_recursive_absolute(dir) != OK:
			get_tree().quit(1)
			return
		for i in 5:
			await RenderingServer.frame_post_draw
		var file := "%s_%d_%s.png" % [zone, view, "after" if proposal.visible else "before"]
		var error := get_viewport().get_texture().get_image().save_png(dir.path_join(file))
		if error != OK:
			get_tree().quit(1)
			return
	get_tree().quit()
