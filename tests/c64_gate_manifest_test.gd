extends Node
## C64: Red Yard gate manifest board (rivals inside, active events, what a
## death past the gate costs via HaulValue.gate_line, junk-aware) and the
## playtest fix: rivals never link in right inside a gate mouth.
##
## Run headless:  godot --headless --path . res://tests/c64_gate_manifest_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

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


func _run() -> void:
	GameState.save_path = "user://c64_test_save.json"
	HubState.save_path = "user://c64_test_hub.json"
	LootVault.save_path = "user://c64_test_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	_test_text()
	GameState.extracts = 999
	GameState.deploy_map = "rustfield"
	var d: Node3D = DeployWorldScript.new()
	d.set_meta("seed", 64)
	add_child(d)
	await _frames(3)
	await _test_board(d)
	_test_spawns(d)
	d.queue_free()
	await _frames(2)
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(p)
	print("\n%d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_text() -> void:
	var t := GateManifest.text([], [], "At stake: ~10 Cr (haul ~10 + fitted 0)")
	check(t.begins_with("RED YARD MANIFEST"), "manifest has a header")
	check("RIVALS INSIDE: NONE YET" in t and "EVENTS: NONE ACTIVE" in t, "empty yard reads as none")
	check("AT STAKE: ~10 CR\n(HAUL ~10 + FITTED 0)" in t, "stake line lettered from gate_line")
	var rivals := [
		{"name": "Kestrel", "personality": "hunter", "jackpot": false},
		{"name": "Magpie", "personality": "looter", "jackpot": true},
	]
	var evs := [{"name": "Supply Drop", "zone": "red"}, {"name": "Mag Storm", "zone": "outer"}]
	t = GateManifest.text(rivals, evs, "")
	check("RIVALS INSIDE: 2" in t and "KESTREL (hunter)" in t and "MAGPIE (looter, JACKPOT)" in t, "rivals listed with type and jackpot tag")
	check("SUPPLY DROP (inside)" in t and "MAG STORM (Outer Yard)" in t, "events listed with where they are")
	var many: Array = []
	for i in 6:
		many.append({"name": "R%d" % i, "personality": "", "jackpot": false})
	t = GateManifest.text(many, [], "")
	check("RIVALS INSIDE: 6" in t and "+2 more" in t and not "R5" in t, "long rival lists are capped")


func _test_board(d: Node3D) -> void:
	var gates: Array = d.get("red_gates")
	check(gates.size() == 3, "rustfield has three Red Yard gates")
	if gates.is_empty():
		return
	var g: RedGate = gates[0]
	var label := g.get_node_or_null("ManifestBoard/ManifestText") as Label3D
	check(label != null, "each gate has a manifest board")
	if label == null:
		return
	check(label.has_meta("sign_board") and not label.double_sided and label.billboard == BaseMaterial3D.BILLBOARD_DISABLED, "manifest lettered with SignKit")
	var p: PlayerRobot = d.get("player")
	var stake_fmt := HaulValue.gate_line("rustfield", p, false).replace(" (", "\n(").to_upper()
	await _frames(3)
	check(stake_fmt in label.text, "board shows HaulValue.gate_line: " + stake_fmt.replace("\n", " "))
	check("RIVALS INSIDE: NONE YET" in label.text, "no rivals at the start")
	var director: EnemyDirector = d.get("director")
	director.rivals_enabled = false
	var r := director.spawn_rival(0)
	var ev: RaidEvents = d.get("events")
	var started := ev.start_event("supply_drop", "red")
	d.set("_manifest_timer", 0.0)
	await _frames(3)
	check(("RIVALS INSIDE: " in label.text) and r.display_name.to_upper() in label.text, "a rival inside shows by name: " + r.display_name)
	if started:
		check(started.display_name.to_upper() + " (inside)" in label.text, "active event listed")
	for other in gates:
		check((other as RedGate).manifest_text == label.text, "every gate shows the same manifest")
	# Junk-aware: a junkyard bot's stake drops the fitted parts.
	d.set("junk_run", true)
	d.set("_manifest_timer", 0.0)
	await _frames(3)
	check(HaulValue.gate_line("rustfield", p, true).replace(" (", "\n(").to_upper() in label.text, "junk run uses gate_line(junk=true)")
	d.set("junk_run", false)
	r.dead = true
	d.set("_manifest_timer", 0.0)
	await _frames(3)
	check(not r.display_name.to_upper() in label.text, "a dead rival drops off the board")
	var fit := SignKit.text_size(label)
	check(fit.x <= RedGate.MANIFEST_SCREEN.x and fit.y <= RedGate.MANIFEST_SCREEN.y, "manifest text fits its screen (%.2f x %.2f)" % [fit.x, fit.y])


func _test_spawns(d: Node3D) -> void:
	var director: EnemyDirector = d.get("director")
	var p: PlayerRobot = d.get("player")
	var clear := float(director.rival_cfg.get("gate_clearance", 0))
	check(clear >= 30.0, "gate_clearance tuned in data (%d m)" % int(clear))
	var gates: Array = MapDB.zone("rustfield", "red").get("gates", [])
	var worst := INF
	var in_red := true
	# Player just inside each gate, and out in the Outer Yard.
	var stands: Array = [Vector3(0, 0.3, 40)]
	for g in gates:
		stands.append(MapDB.v3(g) + Vector3(0, 0.3, -8))
	for s in stands:
		p.global_position = s
		for i in 15:
			var pos: Vector3 = director.call("_rival_spawn_pos")
			in_red = in_red and MapDB.zone_at("rustfield", pos) == "red"
			for g in gates:
				var gv := MapDB.v3(g)
				worst = minf(worst, Vector2(pos.x - gv.x, pos.z - gv.z).length())
	check(in_red, "rivals spawn inside the Red Yard")
	check(worst >= clear - 3.0, "rivals never spawn near a gate mouth (closest %.1f m, clearance %d m)" % [worst, int(clear)])
