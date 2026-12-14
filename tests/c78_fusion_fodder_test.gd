extends Node
## C78 (H22): easier fusion fodder. Any unequipped, unlocked part of the same
## slot, same stars and same-or-higher base tier feeds a fuse: 1 point for
## the first star, ½ for later stars (1 if it shares the part's family).
## Exact copies are still 1 point and are used first; equipped, locked,
## lower-tier, other-slot, junk and chip parts never count. The Fuse tab
## lists a lone part that is ready and says what it will destroy.
##
## Run headless:  godot --headless --path . res://tests/c78_fusion_fodder_test.tscn

const WorkshopPanel := preload("res://scripts/garage/workshop_panel.gd")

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


## Upgradable part ids of `slot` and `tier`, sorted; optionally with/without a family.
func _ids(slot: String, tier: int) -> Array[String]:
	var out: Array[String] = []
	var ids: Array = PartDB.parts.keys()
	ids.sort()
	for id in ids:
		var p: Dictionary = PartDB.parts[id]
		if int(p.get("tier", 0)) == tier and String(p.get("slot", "")) == slot and not bool(p.get("junk", false)) and not PartDB.is_boss_only(String(id)):
			out.append(String(id))
	return out


func _fam(id: String) -> String:
	return String(PartDB.get_part(id).get("family", ""))


## Two different ids of `slot`/`tier` with no shared family.
func _pair(slot: String, tier: int) -> Array[String]:
	var ids := _ids(slot, tier)
	for a in ids:
		for b in ids:
			if a != b and (_fam(a) == "" or _fam(a) != _fam(b)):
				return [a, b]
	return []


func _fresh() -> void:
	GameState.new_game()
	for inst in GameState.inventory.duplicate():
		if not GameState.is_equipped(String(inst["uid"])):
			GameState.remove_part(String(inst["uid"]))
	GameState.scrap = 50000
	HubState.credits = 50000


func _run() -> void:
	print("== C78 easier fusion fodder ==")
	GameState.save_path = "user://c78_test_save.json"
	HubState.save_path = "user://c78_test_hub.json"
	LootVault.save_path = "user://c78_test_loot.json"
	HubState.new_game()
	LootVault.new_game()
	_test_data()
	_test_values()
	_test_fuse_first_star()
	_test_later_stars()
	_test_exact_first()
	await _test_panel()
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_data() -> void:
	print("-- tuning lives in data/workshop.json")
	var cfg: Dictionary = Workshop.data().get("fuse_fodder", {})
	check(cfg.has("exact_value") and cfg.has("slot_value_by_stars") and cfg.has("family_value"), "fuse_fodder table present")
	check(is_equal_approx(Workshop.fuse_points_needed(), 2.0), "a fuse needs 2 points")
	check(Workshop.points_text(0.5) == "½" and Workshop.points_text(1.5) == "1½" and Workshop.points_text(2.0) == "2", "points read as ½ / 1½ / 2")


func _test_values() -> void:
	print("-- what counts as fodder")
	_fresh()
	var pr := _pair("weapon", 2)
	check(pr.size() == 2, "found two Standard weapons: %s" % [pr])
	var t := GameState.add_part(pr[0])
	var other := GameState.add_part(pr[1])
	var copy := GameState.add_part(pr[0])
	check(is_equal_approx(Workshop.fodder_value(t, copy), 1.0), "exact copy = 1 point")
	check(is_equal_approx(Workshop.fodder_value(t, other), 1.0), "same slot, same tier, first star = 1 point")
	var hi := _ids("weapon", 3)[0]
	var higher := GameState.add_part(hi)
	check(is_equal_approx(Workshop.fodder_value(t, higher), 1.0), "higher-tier same-slot part counts")
	var lower := GameState.add_part(_ids("weapon", 1)[0])
	check(Workshop.fodder_value(t, lower) == 0.0, "lower-tier part doesn't count")
	var leg := GameState.add_part(_ids("legs", 2)[0])
	check(Workshop.fodder_value(t, leg) == 0.0, "other-slot part doesn't count")
	var starred := GameState.add_part(pr[1])
	GameState.get_instance(starred)["stars"] = 1
	check(Workshop.fodder_value(t, starred) == 0.0, "different star level doesn't count")
	GameState.toggle_lock(other)
	check(GameState.is_locked(other) and Workshop.fodder_value(t, other) == 0.0 and not Workshop.fuse_fodder(t).has(other), "locked part is never fodder")
	var eq_uid := String(GameState.equipped.get("weapon_l", ""))
	if eq_uid != "":
		check(Workshop.fodder_value(t, eq_uid) == 0.0, "equipped part is never fodder")
	var chip := String(GameState.equipped.get("chip", ""))
	if chip != "":
		check(Workshop.fodder_value(t, chip) == 0.0, "chips never count")


func _test_fuse_first_star() -> void:
	print("-- first star from two different same-slot parts")
	_fresh()
	var ids := _ids("chassis", 2)
	check(ids.size() >= 3, "three Standard chassis exist")
	var t := GameState.add_part(ids[0])
	var a := GameState.add_part(ids[1])
	var b := GameState.add_part(ids[2])
	var plan := Workshop.fuse_plan(t)
	check(bool(plan["ready"]) and (plan["uids"] as Array).size() == 2, "lone part with 2 same-slot parts is ready")
	var scrap0 := GameState.scrap
	check(Workshop.fuse(t) == "", "fuse succeeds")
	check(int(GameState.get_instance(t)["stars"]) == 1, "target gains a star")
	check(GameState.get_instance(a).is_empty() and GameState.get_instance(b).is_empty(), "both fodder parts destroyed")
	check(GameState.scrap < scrap0, "fuse still costs Scrap")
	# Fodder doesn't pass on affixes from another part.
	_fresh()
	t = GameState.add_part(ids[0])
	a = GameState.add_part(ids[1])
	GameState.get_instance(a)["refine"] = 2
	GameState.add_part(ids[2])
	GameState.add_part(ids[2])
	Workshop.fuse(t)
	check(int(GameState.get_instance(t)["refine"]) == 0 and not GameState.get_instance(a).is_empty(), "refined other-part fodder is spared and passes no refine")
	# One spare isn't enough.
	_fresh()
	t = GameState.add_part(ids[0])
	GameState.add_part(ids[1])
	var err := Workshop.fuse(t)
	check(err.contains("Need 1 more fodder") and int(GameState.get_instance(t)["stars"]) == 0, "short on fodder: clear refusal: %s" % err)


func _test_later_stars() -> void:
	print("-- later stars: other parts count ½")
	_fresh()
	var pr := _pair("legs", 2)
	var t := GameState.add_part(pr[0])
	GameState.get_instance(t)["stars"] = 1
	var fod: Array[String] = []
	for i in 3:
		var u := GameState.add_part(pr[1])
		GameState.get_instance(u)["stars"] = 1
		fod.append(u)
	check(is_equal_approx(Workshop.fodder_value(t, fod[0]), 0.5), "1★ → 2★: other part = ½ point")
	var plan := Workshop.fuse_plan(t)
	check(not bool(plan["ready"]) and is_equal_approx(float(plan["points"]), 1.5), "three halves = 1½, not enough")
	var u4 := GameState.add_part(pr[1])
	GameState.get_instance(u4)["stars"] = 1
	plan = Workshop.fuse_plan(t)
	check(bool(plan["ready"]) and (plan["uids"] as Array).size() == 4, "four halves fuse")
	check(Workshop.fuse(t) == "" and int(GameState.get_instance(t)["stars"]) == 2, "1★ → 2★ with other-part fodder")
	# Same family counts in full.
	var fam_pair: Array[String] = []
	for id in PartDB.parts:
		var f := _fam(String(id))
		if f == "" or not Workshop.is_upgradable({"id": id}):
			continue
		for id2 in PartDB.parts:
			if id2 != id and _fam(String(id2)) == f and String(PartDB.parts[id2]["slot"]) == String(PartDB.parts[id]["slot"]) and int(PartDB.parts[id2]["tier"]) >= int(PartDB.parts[id]["tier"]) and not bool(PartDB.parts[id2].get("junk", false)):
				fam_pair = [String(id), String(id2)]
				break
		if not fam_pair.is_empty():
			break
	if not fam_pair.is_empty():
		_fresh()
		t = GameState.add_part(fam_pair[0])
		GameState.get_instance(t)["stars"] = 1
		var fu := GameState.add_part(fam_pair[1])
		GameState.get_instance(fu)["stars"] = 1
		check(is_equal_approx(Workshop.fodder_value(t, fu), 1.0), "same family (%s) = 1 point at any star" % _fam(fam_pair[0]))


func _test_exact_first() -> void:
	print("-- exact copies are used before other parts")
	_fresh()
	var pr := _pair("weapon", 2)
	var t := GameState.add_part(pr[0])
	var other := GameState.add_part(pr[1])
	var c1 := GameState.add_part(pr[0])
	var c2 := GameState.add_part(pr[0])
	var plan := Workshop.fuse_plan(t)
	check((plan["uids"] as Array).has(c1) and (plan["uids"] as Array).has(c2) and not (plan["uids"] as Array).has(other), "two copies used, other part spared")
	Workshop.fuse(t)
	check(not GameState.get_instance(other).is_empty(), "other part survives")
	# Mixed: one copy + one other part.
	_fresh()
	t = GameState.add_part(pr[0])
	c1 = GameState.add_part(pr[0])
	other = GameState.add_part(pr[1])
	var cheap := GameState.add_part(_ids("weapon", 3)[0])
	plan = Workshop.fuse_plan(t)
	check((plan["uids"] as Array).size() == 2 and (plan["uids"] as Array)[0] == c1, "copy first, then cheapest other part")
	check(not (plan["uids"] as Array).has(cheap) or Workshop.breakdown_value(cheap) <= Workshop.breakdown_value(other), "the cheaper fodder is picked")


func _test_panel() -> void:
	print("-- Fuse tab lists a lone ready part and names its fodder")
	_fresh()
	var ids := _ids("chassis", 2)
	var t := GameState.add_part(ids[0])
	GameState.add_part(ids[1])
	GameState.add_part(ids[2])
	var ws: TabContainer = WorkshopPanel.new()
	ws.size = Vector2(1100, 700)
	add_child(ws)
	var msgs: Array = []
	ws.connect("action_done", func(m: String, ok: bool) -> void: msgs.append([m, ok]))
	ws.call("show_tab", "fuse")
	await _frames(2)
	var groups: Array = ws.call("_fuse_groups")
	var g: Dictionary = {}
	for x in groups:
		if String(x["uid"]) == t or String(x["id"]) == ids[0]:
			g = x
	check(not g.is_empty() and bool(g["ready"]), "lone chassis is listed as ready")
	check(ws.find_child("FodderRule", true, false) != null, "the fodder rule is explained on the tab")
	var found_text := false
	for l in ws.find_children("*", "Label", true, false):
		if (l as Label).text.contains("uses") and (l as Label).text.contains(PartDB.part_name(ids[1])):
			found_text = true
	check(found_text, "row names the part it will use up")
	var btn: Button = null
	for b in ws.find_children("*", "Button", true, false):
		if (b as Button).text.begins_with("Fuse  ·") and not (b as Button).disabled and (b as Button).tooltip_text.contains("Destroys"):
			btn = b
	check(btn != null, "an enabled Fuse button whose tooltip lists what it destroys")
	check(ws.get_tab_title(1).contains("("), "Fuse tab title counts ready fuses: %s" % ws.get_tab_title(1))
	if btn:
		btn.emit_signal("pressed")
	check(msgs.size() >= 1 and bool(msgs[0][1]) and String(msgs[0][0]).contains("used"), "pressing it fuses and says what was used: %s" % (msgs[0][0] if msgs.size() > 0 else "none"))
	ws.queue_free()
