extends Node
## C100: the equipped companion follows the pilot round the hub. Spawns
## with the garage build, walks out of the Base behind the pilot along the
## trail (through the door, no blinking), keeps up across the Plaza, blinks
## back when left far behind, watches the Ring's big screen when the pilot
## stops in the arena (and pings on arrival), and has an [E] pet that never
## steals a venue's prompt. Switched off in the garage, it stays home.
##
## Run headless:  godot --headless --path . res://tests/hub_companion_test.tscn
## Uses its own save files, so your real saves are untouched.

const HubScript := preload("res://scripts/hub/hub.gd")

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
		await get_tree().physics_frame
	await get_tree().process_frame
	await get_tree().process_frame


static func _flat_d(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## Walks the pilot along `pts` at `speed` m/s (the test drives it, its own
## physics paused), facing the way it walks. Gives up on a point after 3x
## the expected time so a blocked path fails a check instead of hanging.
func _walk(hub: Hub, pts: Array, speed: float = 4.2) -> void:
	var p := hub.pilot
	p.set_physics_process(false)
	var dt := 1.0 / float(Engine.physics_ticks_per_second)
	for target: Vector3 in pts:
		var budget := int(_flat_d(p.global_position, target) / (speed * dt) * 3.0) + 10
		while _flat_d(p.global_position, target) > 0.05 and budget > 0:
			budget -= 1
			var to := Vector3(target.x - p.global_position.x, 0, target.z - p.global_position.z)
			var step := minf(to.length(), speed * dt)
			p.global_position += to.normalized() * step
			p.velocity = to.normalized() * speed
			p.model_root.rotation.y = atan2(-to.x, -to.z)
			await get_tree().physics_frame
	p.velocity = Vector3.ZERO
	p.set_physics_process(true)


func _run() -> void:
	print("== Hub companion test (C100) ==")
	GameState.save_path = "user://hub_companion_test_game.json"
	GameState.new_game()
	HubState.save_path = "user://hub_companion_test_hub.json"
	HubState.new_game()
	HubState.profile["created"] = true
	var c := CompanionData.ensure_default()
	c["frame"] = "spark_hound"
	c["enabled"] = true

	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(10)
	var mod := hub.module("companion")
	var bot: HubCompanion = mod.get("bot") if mod else null
	check(bot != null and is_instance_valid(bot), "companion module spawns the equipped companion in the hub")
	if bot == null:
		_finish()
		return
	check(bot.display_name == String(CompanionData.get_def("spark_hound")["name"]), "it is the garage build (%s)" % bot.display_name)
	check(bot.visual.get_child_count() >= 3 and bot.head != null, "built from the companion's parts with an optics head")
	check(hub.zone_at(bot.global_position) == "pilot_bay" and _flat_d(bot.global_position, hub.pilot.global_position) < 3.5, "spawns beside the pilot in the Pilot Bay")
	hub.pilot.controls_enabled = false

	# Pet prompt never steals a venue's [E]: stand at the first other spot.
	var other: HubInteractable = null
	for n in get_tree().get_nodes_in_group("hub_interactable"):
		if n != bot.pet_spot and hub.zone_at((n as Node3D).global_position) == "pilot_bay":
			other = n
			break
	if other:
		hub.pilot.global_position = Vector3(other.global_position.x, 0, other.global_position.z)
		bot.blink()
		await _frames(6)
		check(hub.pilot.nearest != null and hub.pilot.nearest != bot.pet_spot, "next to %s the [E] prompt stays theirs" % other.prompt)
		check(not bot.pet_spot.visible, "pet prompt hides while another [E] spot is in reach")
	hub.pilot.global_position = Hub.BAY_SPAWN
	bot.blink()
	await _frames(4)

	# Out of the Pilot Bay's roller door and down the Ring's floor line.
	var path: Array = [Vector3(31, 0, 24), Vector3(24, 0, 19), Vector3(20, 0, 19), Vector3(15, 0, 19), Vector3(15, 0, 5)]
	var b0 := bot.blinks
	await _walk(hub, path)
	await _frames(150)
	check(hub.zone_at(bot.global_position) == "plaza", "followed the pilot out of the Pilot Bay into the Plaza (%s)" % str(bot.global_position))
	check(bot.blinks == b0, "walked out through the roller door (no blink)")
	check(_flat_d(bot.global_position, hub.pilot.global_position) < 3.5, "settles near the pilot (%.1f m)" % _flat_d(bot.global_position, hub.pilot.global_position))
	check(bot.state == "idle", "idles once the pilot stops")

	# Across the Plaza at a run: it keeps up.
	await _walk(hub, [Vector3(15, 0, -19.8), Vector3(6, 0, -19.8)], 7.0)   # in front of the notice wall / events board
	check(_flat_d(bot.global_position, hub.pilot.global_position) < 8.0, "keeps up with a running pilot (%.1f m behind)" % _flat_d(bot.global_position, hub.pilot.global_position))
	await _frames(120)
	check(_flat_d(bot.global_position, hub.pilot.global_position) < 3.5, "catches up after the run")

	# Crowd avoidance math: pushes away inside the radius, nothing outside.
	var push := HubCompanion._repel(Vector3(0.5, 0, 0), Vector3.ZERO, 1.1)
	check(push.x > 0.3 and HubCompanion._repel(Vector3(2, 0, 0), Vector3.ZERO, 1.1) == Vector3.ZERO, "steers away from crowd members it gets close to")

	# Into the arena: a ping on arrival, then it watches the big screen.
	var p0 := bot.pings
	# C-HUB2: the Ring is at the top of Ring Road, 60 m up from the Plaza.
	await _walk(hub, [Vector3(0, 0, -21.2), Vector3(0, 0, -80.0)], 7.0)
	await _walk(hub, [Vector3(0, 0, -83.2), Vector3(0, 0, -87)], 4.2)
	await _frames(30)
	check(hub.zone_at(hub.pilot.global_position) == "arena", "pilot walked into the Ring")
	check(bot.pings > p0, "pings on entering the Ring")
	await _frames(150)
	var arena := hub.module("arena")
	var screen := arena.get("screen_now") as Node3D if arena else null
	check(bot.state == "idle" and bot.has_look, "idles at the Ring")
	if screen:
		check(_flat_d(bot.look_target, screen.global_position + Vector3(7.8, 0, 0)) < 2.0 and bot.look_target.y > 5.0, "looks at the Ring's big screen (%s)" % str(bot.look_target))
	check(absf(angle_difference(bot.rotation.y, bot.look_yaw())) < 0.35, "turned to face the screen")
	check(bot.head.rotation.x > 0.15, "optics tilt up at the screen (%.2f)" % bot.head.rotation.x)

	# Pet: walk up to it.
	var bp := bot.global_position
	hub.pilot.global_position = bp + Vector3(0, 0, 1.0)
	hub.pilot.model_root.rotation.y = 0.0  # facing -Z, at the bot
	await _frames(6)
	check(bot.pet_spot.visible and hub.pilot.nearest == bot.pet_spot, "walking up to it offers [E] Pet")
	check(bot.pet_spot.prompt == "Pet " + bot.display_name, "prompt names it: " + bot.pet_spot.prompt)
	hub.pilot.nearest.trigger()
	await _frames(8)
	check(bot.pets == 1, "petting it counts")
	check(bot.get_node_or_null("SpeechBubble") != null, "it answers with a bubble line")
	check(bot.visual.position.y > 0.05, "it hops (%.2f m)" % bot.visual.position.y)
	await _frames(60)
	check(bot.visual.position.y < 0.05, "and lands again")

	# Left far behind (pipe ride): blinks back.
	var bl := bot.blinks
	hub.pilot.global_position = Vector3(-6, 0, 2)
	await _frames(6)
	check(bot.blinks == bl + 1 and _flat_d(bot.global_position, hub.pilot.global_position) < 3.5, "blinks back beside the pilot after a long jump")

	# Switched off in the garage: no hub companion.
	hub.queue_free()
	await _frames(2)
	c["enabled"] = false
	var hub2: Hub = HubScript.new()
	add_child(hub2)
	await _frames(4)
	check(hub2.module("companion").get("bot") == null and get_tree().get_nodes_in_group("hub_companion").is_empty(), "no companion when it is switched off")
	hub2.queue_free()
	_finish()


func _finish() -> void:
	SafeSave.remove_all(GameState.save_path)
	SafeSave.remove_all(HubState.save_path)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
