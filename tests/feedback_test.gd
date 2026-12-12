extends Node
## Feedback layer test: hit markers, damage numbers, damage direction
## indicators, kill marker + hit-stop restore, world FX and SFX buffers.
##
## Run headless:  godot --headless --path . res://tests/feedback_test.tscn

const YardScript := preload("res://scripts/yard/yard.gd")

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


func _run() -> void:
	print("== Scrapline feedback test ==")
	GameState.save_path = "user://feedback_test_save.json"
	GameState.new_game()
	GameState.deploying_junk = false

	# SFX buffers
	Sfx.ensure_buffers()
	var all_ok := Sfx.buffers.size() >= 10
	for k in ["gunshot", "laser", "cannon", "clank", "saw", "crunch", "explosion", "tick", "thud", "alarm"]:
		var b: AudioStreamWAV = Sfx.buffers.get(k)
		if b == null or b.data.size() < 200:
			all_ok = false
			printerr("    missing/empty buffer: ", k)
	check(all_ok, "procedural SFX buffers generated and non-empty (%d sounds)" % Sfx.buffers.size())

	var yard: Node3D = YardScript.new()
	add_child(yard)
	await _frames(10)
	var player: PlayerRobot = yard.player
	var hud: Hud = yard.hud
	player.controls_enabled = false
	check(hud.fx != null and hud.reticle != null, "HUD created FxDirector and reticle")
	check(hud.boot_t > 0.0, "boot sequence running at run start")
	var enemies := get_tree().get_nodes_in_group("enemies")
	check(hud.fx.tracked_count() >= enemies.size() + 1, "FxDirector tracks player + all enemies (%d)" % hud.fx.tracked_count())
	var hint := hud.get_node_or_null("ControlsHint") as Label
	check(hint != null and hint.text.contains("R vent") and hint.text.contains("Space dash"), "controls hint updated")

	# Freeze AI, isolate one foe.
	var foe: EnemyRobot = null
	for e in enemies:
		(e as Node).set_physics_process(false)
		if foe == null and (e as EnemyRobot).display_name == "Scav Drone":
			foe = e
		else:
			(e as Node3D).global_position += Vector3(0, -50, 0)
	check(foe != null, "found a target bot")
	player.global_position = foe.global_position + Vector3(0, 0, 5)
	# Make the foe tough so stray rifle crits can't kill it before the
	# scripted kill below.
	for slot in foe.parts:
		foe.parts[slot]["hp"] = 5000.0
		foe.parts[slot]["max_hp"] = 5000.0
	await _frames(3)

	# 1. Hit marker + damage number through the real fire path.
	var numbers_before := get_tree().get_nodes_in_group("damage_numbers").size()
	var marker_seen := false
	var sparks_seen := false
	for i in 6:
		player.cooldowns["weapon_l"] = 0.0
		player.heat = 0.0
		player.fire_weapon("weapon_l", (foe.pivots["chassis"] as Node3D).global_position)
		await get_tree().process_frame
		marker_seen = marker_seen or hud.hit_marker_visible()
		sparks_seen = sparks_seen or get_tree().get_nodes_in_group("fx_sparks").size() > 0
		await _frames(1)
	check(marker_seen, "hit marker became visible after a landed shot")
	var nums := get_tree().get_nodes_in_group("damage_numbers")
	check(nums.size() > numbers_before and nums[0] is Label3D, "floating damage number Label3D spawned (%d)" % nums.size())
	check(sparks_seen, "impact sparks spawned at the hit point")
	var plays: Dictionary = hud.fx.sfx.plays
	check(plays.has("gunshot") and plays.has("tick"), "gunshot + hit tick sounds triggered %s" % [plays.keys()])

	# Aggregation: two hits on one target inside the merge window share a label.
	for n in get_tree().get_nodes_in_group("damage_numbers"):
		n.free()
	await get_tree().process_frame
	foe.take_hit("chassis", 3.0, "kinetic", player)
	await get_tree().process_frame
	foe.take_hit("chassis", 4.0, "kinetic", player)
	await get_tree().process_frame
	nums = get_tree().get_nodes_in_group("damage_numbers")
	check(nums.size() == 1 and int((nums[0] as DamageNumber).total) >= 7, "rapid hits merge into one damage number")

	# 2. Damage direction indicator when the player is hit.
	player.take_hit("chassis", 2.0, "kinetic", foe)
	await get_tree().process_frame
	check(hud.damage_indicator_count() > 0, "damage direction indicator active after taking a hit")
	check(float(hud.part_rows["chassis"]["flash"]) > 0.0, "PART DAMAGE MAP row flashes on damage")

	# Low integrity warning
	player.parts["core"]["hp"] = float(player.parts["core"]["max_hp"]) * 0.2
	await get_tree().process_frame
	await get_tree().process_frame
	check(hud.integrity_critical and hud.warn_label.visible, "INTEGRITY CRITICAL shown under 30% core")
	player.parts["core"]["hp"] = float(player.parts["core"]["max_hp"])

	# 3. Kill: kill marker + hit-stop that restores time scale.
	foe.take_hit("core", 9999.0, "energy", player)
	check(foe.dead, "target killed")
	check(Engine.time_scale < 1.0, "hit-stop dipped Engine.time_scale (%.2f)" % Engine.time_scale)
	await get_tree().process_frame
	check(hud.kill_marker_visible(), "KILL marker shown")
	check(get_tree().get_nodes_in_group("fx_explosions").size() > 0, "death explosion spawned")
	check(get_tree().get_nodes_in_group("fx_smoke").size() > 0, "smoke trail attached")
	check(hud.fx.sfx.plays.has("explosion") and hud.fx.sfx.plays.has("thud") and hud.fx.sfx.plays.has("crunch"), "explosion, crunch and damage thud sounds triggered")
	await get_tree().create_timer(0.25, true, false, true).timeout
	check(is_equal_approx(Engine.time_scale, 1.0), "Engine.time_scale restored to 1.0 (%.2f)" % Engine.time_scale)

	# Hit-stop restores even if the scene is freed mid-stop.
	hud.fx.hit_stop(500)
	check(Engine.time_scale < 1.0, "second hit-stop active")
	yard.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	check(is_equal_approx(Engine.time_scale, 1.0), "time scale restored when the yard is freed mid hit-stop")

	# Let the audio server release playbacks of freed players before quitting.
	await get_tree().create_timer(0.3).timeout
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameState.save_path))
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
