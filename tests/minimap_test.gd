extends Node
## Minimap test: world->minimap mapping, binding to a fake world, the M
## toggle for the full map, and freeing group members mid-run.
##
## Run headless:  godot --headless --path . res://tests/minimap_test.tscn

const Fakes := preload("res://tests/minimap_fakes.gd")

var failures: int = 0
var checks: int = 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _ahead(yaw: float, dist: float) -> Vector2:
	# PlayerRobot moves "forward" along Basis(UP, yaw) * (0, 0, -1).
	var f := Basis(Vector3.UP, yaw) * Vector3(0, 0, -dist)
	return Vector2(f.x, f.z)


func _run() -> void:
	print("== Minimap test ==")
	# 1. Mapping helper.
	for yaw in [0.0, 0.7, PI * 0.5, -2.3, PI]:
		var m := Minimap.world_to_minimap(_ahead(yaw, 50.0), yaw, 1.0)
		check(m.distance_to(Vector2(0, -50)) < 0.01, "50 m ahead maps straight up at yaw %.2f (%s)" % [yaw, m])
	var right := Basis(Vector3.UP, 0.7) * Vector3(20, 0, 0)
	var mr := Minimap.world_to_minimap(Vector2(right.x, right.z), 0.7, 2.0)
	check(mr.distance_to(Vector2(40, 0)) < 0.01, "20 m to the right maps right, scaled (%s)" % mr)
	var mp := Minimap.world_point_to_minimap(Vector3(10, 0, -40), Vector3(10, 0, 10), 0.0, 1.0)
	check(mp.distance_to(Vector2(0, -50)) < 0.01, "absolute-position helper at yaw 0")

	# 2. Fake world.
	var world := Fakes.FakeWorld.new()
	world.world_info = Fakes.sample_info()
	var player := Fakes.FakePlayer.new()
	player.position = Vector3(0, 0, 60)
	world.player = player
	world.add_child(player)
	add_child(world)

	var nodes: Array = []
	for i in 6:
		var e := Fakes.FakeBot.new()
		e.position = Vector3(-30 + i * 12, 0, 30)
		e.add_to_group("enemies")
		e.add_to_group("robots")
		world.add_child(e)
		nodes.append(e)
	var wreck := Fakes.FakeBot.new()
	wreck.dead = true
	wreck.salvage = [{"slot": "core", "id": "x"}]
	wreck.position = Vector3(5, 0, 50)
	wreck.add_to_group("wrecks")
	wreck.add_to_group("enemies")
	world.add_child(wreck)
	nodes.append(wreck)
	var states := ["open", "calling", "idle"]
	for i in 3:
		var x := Fakes.FakeExtract.new()
		x.state = states[i]
		x.display_name = "Ex %d" % i
		x.position = Vector3(-150 + i * 150, 0, -100)
		x.add_to_group("extracts")
		world.add_child(x)
		nodes.append(x)
	var plain := Node3D.new()   # no properties at all
	plain.add_to_group("rivals")
	plain.add_to_group("loot_containers")
	plain.add_to_group("pickups")
	world.add_child(plain)
	nodes.append(plain)

	var layer := CanvasLayer.new()
	add_child(layer)
	var mm := Minimap.new()
	layer.add_child(mm)
	mm.bind(world)
	var pins: Array[ExtractPoint] = [ExtractPoint.new(), ExtractPoint.new(), ExtractPoint.new(), ExtractPoint.new()]
	pins[0].zone = "red"
	pins[1].state = "closed"
	pins[2].state = "locked"
	mm.cycle_exit(pins, "outer")
	check(mm.pinned == pins[2], "pin skips closed and out-of-zone exits, keeps locked options")
	mm.cycle_exit(pins, "outer")
	check(mm.pinned == pins[3], "pin advances to the next live exit")
	pins[3].state = "closed"
	check(not Minimap.eligible(mm.pinned, "outer"), "a closed beacon is ineligible")
	mm.cycle_exit(pins, "outer")
	check(mm.pinned == null, "cycling past last exit returns to nearest")
	for point in pins:
		point.free()
	check(InputMap.has_action("toggle_map"), "toggle_map action exists")
	check(mm.mouse_filter == Control.MOUSE_FILTER_IGNORE, "minimap ignores the mouse")
	check(mm._tex != null and mm._tex.get_width() > 100, "static layer texture built (%d px)" % (mm._tex.get_width() if mm._tex else 0))
	await _frames(5)
	var corner: Control = mm.get_node("Corner")
	var full: Control = mm.get_node("FullMap")
	check(corner.visible and not full.visible, "corner map shown, full map hidden")
	check(absf(corner.size.x - Minimap.CORNER_SIZE) < 1.0, "corner map is %d px" % int(corner.size.x))
	var vh := get_viewport().get_visible_rect().size.y
	check(absf(corner.get_global_rect().position.x - 16.0) < 1.0 and absf(corner.get_global_rect().end.y - (vh - 16.0)) < 1.0,
		"corner map anchored bottom-left (%s)" % corner.get_global_rect())
	var blips: Array = mm._blips(false)
	var kinds := {}
	for b in blips:
		kinds[b["kind"]] = int(kinds.get(b["kind"], 0)) + 1
	check(int(kinds.get("enemy", 0)) == 6, "6 enemies within scanner range (%s)" % [kinds])
	check(int(kinds.get("wreck", 0)) == 1, "wreck with salvage shown")
	check(not kinds.has("container"), "containers are not blipped on the map until surveyed (Tyler 12/23)")
	check(int(kinds.get("rival", 0)) == 0, "rival out of range hidden")
	check(mm._extracts().size() == 3, "3 extracts listed")

	# Out of scanner range enemy is hidden.
	(nodes[0] as Node3D).position = Vector3(0, 0, -200)
	var n_enemy := 0
	for b in mm._blips(false):
		if b["kind"] == "enemy":
			n_enemy += 1
	check(n_enemy == 5, "enemy beyond scanner range hidden")

	# 3. Toggle full map via the action.
	Input.action_press("toggle_map")
	await _frames(2)
	Input.action_release("toggle_map")
	await _frames(2)
	check(full.visible and mm.full_open, "M opens the full map")
	player.yaw = 1.2
	await _frames(5)

	# 4. Free nodes mid-run, add weather/director, null player.
	for n in nodes:
		n.queue_free()
	await _frames(3)
	var wthr := Fakes.FakeWeather.new()
	wthr.scanner_mult = 0.5
	world.add_child(wthr)
	world.weather = wthr
	var dir := Fakes.FakeDirector.new()
	dir.alert = 55.0
	world.add_child(dir)
	world.director = dir
	await _frames(5)
	wthr.free()
	dir.free()
	await _frames(3)
	world.world_info = {}
	mm.bind(world)
	player.queue_free()
	await _frames(5)
	check(mm._blips(true).size() == 0, "no blips after group members freed")

	Input.action_press("toggle_map")
	await _frames(2)
	Input.action_release("toggle_map")
	await _frames(2)
	check(not full.visible, "M closes the full map")
	world.queue_free()
	await _frames(5)
	check(true, "survived freed world without crashing")

	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
