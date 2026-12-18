extends Node
## C68: nemeses adapt to how you killed them. The killing blow's weapon
## class (melee, ballistic, energy, explosive) and part are recorded on the
## roster pilot and saved; when the pilot links in again it soaks that class,
## shows a counter-mod and a welded scar on the hit part, and radios a bark
## (log line + speech bubble). Melee-killed gunners keep their distance.
## Run headless:  godot --headless --path . res://tests/nemesis_adapt_test.tscn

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
		await get_tree().physics_frame


func _new_world() -> DeployWorld:
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(10)
	return w


func _freeze(w: DeployWorld) -> void:
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for i in w.director.wave_armed.size():
		w.director.wave_armed[i] = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	if w.events:
		w.events.auto_schedule = false


func _log_text(w: DeployWorld) -> String:
	var out: Array[String] = []
	# The full log history: the compact HUD (Tyler 12/16) shows fewer live
	# lines, so a bark can scroll off screen before the check.
	if w.hud:
		for e in w.hud.log_history:
			out.append(String(e["text"]))
	return "\n".join(out)


func _spawn(w: DeployWorld, p: Dictionary, off: Vector3) -> RivalRobot:
	w.nemesis.promised_id = String(p["id"])
	var r: RivalRobot = w.director.spawn_rival(-1, w.player.global_position + off)
	r.process_mode = Node.PROCESS_MODE_DISABLED
	await _frames(3)
	await get_tree().process_frame
	await get_tree().process_frame
	return r


func _gun_slot(r: Robot) -> String:
	for s in ["weapon_l", "weapon_r"]:
		if r.parts.has(s) and String(r.parts[s]["data"].get("kind", "")) == "ranged" and String(r.parts[s]["data"].get("dmg_type", "")) == "kinetic":
			return s
	return ""


func _run() -> void:
	print("== Nemesis adapt test (C68) ==")
	NemesisRoster.force_salt = 909
	GameState.save_path = "user://nemesis_adapt_test_save.json"
	HubState.save_path = "user://nemesis_adapt_test_hub.json"
	LootVault.save_path = "user://nemesis_adapt_test_loot.json"
	GameState.new_game()
	HubState.new_game()
	GameState.deploying_junk = false
	NemesisRun.force_seed = 77

	# 1. Roster: recording, caps, save/load, old entries
	var p := NemesisRoster.new_pilot("hunter")
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	NemesisRoster.on_killed_by_player(p, rng, {"kind": "energy", "slot": "weapon_l"})
	check(String(p["killed_by"]) == "energy" and p["learned"] == ["energy"], "a kill records how: energy")
	check((p["scars"] as Array).size() == 1 and String(p["scars"][0]["slot"]) == "weapon_l", "and where: a scar on the left arm")
	var q := NemesisRoster.new_pilot("ambusher")
	for k in ["melee", "explosive", "ballistic", "ballistic"]:
		NemesisAdapt.record(q, {"kind": k, "slot": "chassis"})
	check(q["learned"] == ["explosive", "ballistic"], "learned counters cap at 2, newest kept (%s)" % str(q["learned"]))
	NemesisAdapt.record(q, {"kind": "bogus", "slot": "chassis"})
	check((q["scars"] as Array).size() == 4, "scars cap at 4 and bad kinds are ignored")
	GameState.save_game()
	NemesisRoster.reset()
	GameState.load_game()
	var lp := NemesisRoster.get_pilot(String(p["id"]))
	check(String(lp.get("killed_by", "")) == "energy" and (lp.get("scars", []) as Array).size() == 1, "kill memory survives save and load")
	NemesisRoster.from_dict({"pilots": [{"callsign": "Old Save"}]})
	var old: Dictionary = NemesisRoster.pilots[0]
	check(String(old["killed_by"]) == "" and (old["learned"] as Array).is_empty() and (old["scars"] as Array).is_empty(), "pilots saved before C68 load with no adaptations")
	check(NemesisAdapt.bark(old) == "" and NemesisAdapt.resists_for(old).is_empty(), "no kill memory: no bark, no resists")

	# 2. Real flow: shoot a nemesis down with a gun in DeployWorld
	GameState.new_game()
	HubState.new_game()
	var w := await _new_world()
	_freeze(w)
	var pl: Robot = w.player
	var gun := _gun_slot(pl)
	check(gun != "", "the starter kit has a kinetic gun (%s)" % gun)
	# classify
	pl.hit_weapon_slot = gun
	check(NemesisAdapt.classify(pl, "kinetic") == "ballistic", "a gun hit is ballistic")
	pl.hit_weapon_slot = ""
	check(NemesisAdapt.classify(pl, "kinetic") == "explosive", "a shell or splash hit (no weapon slot) is explosive")
	check(NemesisAdapt.classify(pl, "energy") == "energy" and NemesisAdapt.classify(pl, "burn") == "energy", "energy and burn are energy")
	check(NemesisAdapt.classify(pl, "cutting") == "melee", "cutting is melee")

	var n := NemesisRoster.new_pilot("hunter")
	n["grudge"] = 1
	n["grudge_kind"] = "nemesis"
	var r := await _spawn(w, n, Vector3(0, 0, -8))
	check(r.nemesis_id == String(n["id"]), "the nemesis links in (%s)" % r.display_name)
	check(r.adapt_resist.is_empty() and NemesisAdapt.bark(n) == "", "first meeting: nothing learned yet")
	var fist_m := NemesisRoster.build_for({"seed": 3, "rank": 2, "trait": "duelist"})
	var punch := RivalRobot.new()
	punch.setup(fist_m, "rival_x")
	punch.hit_weapon_slot = "weapon_l"
	check(NemesisAdapt.classify(punch, "kinetic") == "melee", "a %s hit is melee" % fist_m["weapon_l"])
	punch.free()

	pl.hit_weapon_slot = gun
	r.take_hit("chassis", 1.0, "kinetic", pl)
	r.take_hit("core", 99999.0, "kinetic", pl)
	pl.hit_weapon_slot = ""
	await _frames(2)
	check(r.dead, "the nemesis is destroyed by gunfire")
	check(String(n["killed_by"]) == "ballistic" and (n["learned"] as Array).has("ballistic"), "the pilot remembers the gun (killed_by %s)" % n["killed_by"])
	check((n["scars"] as Array).size() == 1 and String(n["scars"][0]["slot"]) == "core", "the killing blow left a scar on the core")
	w.end_run(true)
	await _frames(3)
	w.queue_free()
	await _frames(5)
	GameState.load_game()
	n = NemesisRoster.get_pilot(String(n["id"]))
	check(String(n.get("killed_by", "")) == "ballistic", "the memory is saved with the run")

	# 3. It returns adapted
	n["grudge"] = 1
	n["grudge_kind"] = "revenge"
	w = await _new_world()
	_freeze(w)
	pl = w.player
	r = await _spawn(w, n, Vector3(0, 0, -8))
	check(r.nemesis_id == String(n["id"]), "the pilot returns")
	check(is_equal_approx(float(r.adapt_resist.get("ballistic", 1.0)), 0.7), "it resists ballistic hits (x%.2f)" % float(r.adapt_resist.get("ballistic", 1.0)))
	check(r.name_tag.text.contains("PLATED vs GUNS"), "the name tag says PLATED vs GUNS")
	var chassis: Node3D = r.pivots.get("chassis")
	var mod := chassis.get_node_or_null("NemesisAdapt_ballistic") if chassis else null
	check(mod != null and mod.find_children("NemesisPlate*", "", true, false).size() >= 2, "armour plating is bolted on the hull")
	var core: Node3D = r.pivots.get("core")
	var scar := core.get_node_or_null("NemesisScar_0") if core else null
	check(scar != null and scar.find_children("NemesisPatch*", "", true, false).size() == 1 and scar.find_children("NemesisWeld*", "", true, false).size() == 4, "a welded patch covers the old core wound")
	var lt := _log_text(w)
	check(lt.contains("[RADIO]") and lt.contains(String(n["callsign"])) and (lt.contains("plate") or lt.contains("armour")), "radio bark about the gun: %s" % NemesisAdapt.bark(n))
	var bub := r.get_node_or_null("SpeechBubble") as Label3D
	check(bub != null and bub.text.begins_with("\"") and not bub.text.contains(String(n["callsign"]) + ":"), "the bark shows in a speech bubble over the rival")
	# Damage soak: same hit, with and without the adaptation.
	var hp0 := float(r.parts["chassis"]["hp"])
	pl.hit_weapon_slot = gun
	r.take_hit("chassis", 10.0, "kinetic", pl)
	var soaked := hp0 - float(r.parts["chassis"]["hp"])
	var keep: Dictionary = r.adapt_resist
	r.adapt_resist = {}
	hp0 = float(r.parts["chassis"]["hp"])
	r.take_hit("chassis", 10.0, "kinetic", pl)
	var full := hp0 - float(r.parts["chassis"]["hp"])
	r.adapt_resist = keep
	pl.hit_weapon_slot = ""
	check(full > 0.0 and absf(soaked / full - 0.7) < 0.02, "plating soaks 30%% of a gun hit (%.1f vs %.1f)" % [soaked, full])
	hp0 = float(r.parts["chassis"]["hp"])
	r.take_hit("chassis", 10.0, "energy", pl)
	var en := hp0 - float(r.parts["chassis"]["hp"])
	check(absf(en - full / 1.2) < 0.3, "energy hits are not resisted (%.1f, unadapted %.1f)" % [en, full / 1.2])
	var lt2 := _log_text(w)
	var resist_line := NemesisAdapt.resist_bark(n, "ballistic")
	check(resist_line != "" and lt2.contains(resist_line), "the first soaked hit gets a short bark: %s" % resist_line)
	pl.hit_weapon_slot = gun
	r.take_hit("chassis", 1.0, "kinetic", pl)
	pl.hit_weapon_slot = ""
	check(_log_text(w).count("[RADIO]") == lt2.count("[RADIO]"), "only once per encounter, not every hit")

	# 4. Melee-killed gunner keeps its distance; adaptations stack visually
	var g := NemesisRoster.new_pilot("hunter")
	NemesisAdapt.record(g, {"kind": "melee", "slot": "weapon_r"})
	NemesisAdapt.record(g, {"kind": "energy", "slot": "chassis"})
	g["grudge"] = 1
	g["grudge_kind"] = "revenge"
	var r2 := await _spawn(w, g, Vector3(8, 0, -8))
	var ranged := r2._is_ranged_build()
	check(r2.keep_distance >= 20.0 and (not ranged or r2._preferred_range() >= 20.0), "melee-killed: holds range %.0f m (ranged build %s)" % [r2._preferred_range(), ranged])
	var ch2: Node3D = r2.pivots.get("chassis")
	check(ch2.get_node_or_null("NemesisAdapt_melee") != null and ch2.get_node_or_null("NemesisAdapt_energy") != null, "spike collar and heat tiles both fitted")
	check(r2.name_tag.text.contains("KEEPS DISTANCE") and r2.name_tag.text.contains("HEAT-SHIELDED"), "name tag lists both adaptations")
	var wr: Node3D = r2.pivots.get("weapon_r")
	check(wr != null and wr.get_node_or_null("NemesisScar_0") != null and ch2.get_node_or_null("NemesisScar_1") != null, "scars on the right arm and the hull")
	var arm_face: Node3D = wr.get_node_or_null("NemesisScar_0/Face") if wr else null
	var arm_n := (wr.global_transform.basis.inverse() * arm_face.global_transform.basis * Vector3(0, 0, -1)).normalized() if arm_face else Vector3.ZERO
	check(arm_n.y > 0.9, "the arm scar's detailed face points up, out of the arm (normal %s)" % arm_n)
	w.queue_free()
	await _frames(5)
	_finish()


func _finish() -> void:
	NemesisRun.force_seed = -1
	NemesisRoster.force_salt = -1
	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
