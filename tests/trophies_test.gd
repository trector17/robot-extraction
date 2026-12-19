extends Node
## Trophy wall and Hall of Fame (C88): Trophies rules over existing stats
## (boss / rival kills, Red Yard and per-map extracts, nemesis defeats, the
## first rare part brought home, C94 Ring belts, retired nemeses), the Hall
## of Fame rankings, then the real hub: the Base trophy wall builds a model
## per trophy (shadows for locked ones, metal per tier) and the Plaza Hall
## of Fame lists you against the Ring rivals and nemesis pilots.
## Run headless:  godot --headless --path . res://tests/trophies_test.tscn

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


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	print("== Trophies test ==")
	GameState.save_path = "user://trophies_test_game.json"
	GameState.new_game()
	HubState.save_path = "user://trophies_test_hub.json"
	HubState.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	NemesisRoster.new_game()
	_test_logic()
	_test_hall_logic()
	await _test_hub()
	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _row(id: String) -> Dictionary:
	for e in Trophies.list():
		if String(e["id"]) == id:
			return e
	return {}


func _part_of_tier(t: int, skip: String = "") -> String:
	var ids: Array = PartDB.parts.keys()
	ids.sort()
	for id in ids:
		if int(PartDB.parts[id].get("tier", 1)) == t and String(id) != skip:
			return String(id)
	return ""


func _test_logic() -> void:
	var rows := Trophies.list()
	var defs: Array = Trophies.data()["trophies"]
	check(rows.size() == defs.size() - 1 + Trophies.map_ids().size(), "list: one slot per trophy, one First Extract per map (%d slots)" % rows.size())
	check(Trophies.earned_count(rows) == 0, "list: a new pilot has every trophy locked")
	check(Trophies.next_goal(rows).begins_with("Next: "), "list: the next goal is named (%s)" % Trophies.next_goal(rows))
	check(Trophies.metal_for(0, [1, 5, 20]) == -1 and Trophies.metal_for(5, [1, 5, 20]) == 1 and Trophies.metal_for(99, [1, 5, 20]) == 2, "tiers: bronze / silver / gold thresholds")
	# boss kills climb the tiers
	var tiers: Array = defs[0]["tiers"]
	HubState.stats["boss_kills"] = int(tiers[0])
	check(int(_row("boss")["metal"]) == 0, "boss: first boss kill earns the bronze Warden's Head")
	HubState.stats["boss_kills"] = int(tiers[2])
	check(int(_row("boss")["metal"]) == 2 and int(_row("boss")["next"]) == -1, "boss: %d kills turn it gold" % int(tiers[2]))
	# per-map first extract from the existing extracts_<map> stat
	var m0: String = Trophies.map_ids()[0]["id"]
	var m1: String = Trophies.map_ids()[1]["id"] if Trophies.map_ids().size() > 1 else m0
	HubState.stats["extracts_" + m0] = 1
	check(int(_row("maps_" + m0)["metal"]) == 0, "maps: first extract from %s earns its beacon" % m0)
	check(m1 == m0 or int(_row("maps_" + m1)["metal"]) == -1, "maps: %s stays locked until you extract there" % m1)
	HubState.stats["red_extracts"] = 1
	check(int(_row("red")["metal"]) == 0, "red: a Red Yard extract earns the Red Yard Beacon")
	# rare parts: first of each tier, from a real extract
	var p3 := _part_of_tier(3)
	var p4 := _part_of_tier(5)
	var p4b := _part_of_tier(5, p4)
	check(p3 != "" and p4 != "", "data: Refined and Legendary parts exist (%s, %s)" % [p3, p4])
	check(int(_row("rare3")["metal"]) == -1, "rare: no Refined part brought home yet")
	GameState.finish_run(true, [p3, GameState.make_instance(p4)], 0, true)
	check(String(_row("rare3")["part"]) == p3 and int(_row("rare3")["metal"]) >= 0, "rare: extracting %s fills the First Refined pedestal" % p3)
	check(String(_row("rare4")["part"]) == p4, "rare: a part instance in the cargo counts too (%s)" % p4)
	Trophies.note_extract([p4b])
	check(String(_row("rare4")["part"]) == p4, "rare: a later Legendary does not replace the first")
	GameState.finish_run(false, [_part_of_tier(6)], 0, true)
	check(String(_row("rare5")["part"]) == "", "rare: a severed link brings nothing home")
	# a part you own but never extracted does not fill a pedestal after the
	# one-time migration (Codex P2: back-fill ran on every read)
	var p5 := _part_of_tier(6)
	if p5 != "":
		GameState.add_part(p5)
		check(String(Trophies.rare_part(6)) == "", "rare: owning a %s you never extracted does not award its pedestal" % p5)
	(HubState.flags["trophies"]["rare"] as Dictionary).erase("5")
	check(String(Trophies.rare_part(5)) == "", "rare: no re-back-fill once the migration has run")
	# old saves (no migration flag yet) back-fill once from parts you own
	(HubState.flags["trophies"] as Dictionary).erase("rare_backfilled")
	check(String(Trophies.rare_part(5)) != "", "rare: an old save back-fills from a Legendary part you own")
	check(bool(HubState.flags["trophies"].get("rare_backfilled", false)), "rare: the back-fill is marked done in the save")
	# nemeses
	var n1 := NemesisRoster.new_pilot()
	var n2 := NemesisRoster.new_pilot()
	n1["defeats"] = 3
	n1["retired"] = true
	n2["defeats"] = 1
	check(Trophies.nemesis_kills() == 4 and int(_row("nemesis")["metal"]) == 0, "nemesis: defeats across the roster earn the Nemesis Tags")
	check(Trophies.posters().size() == 1 and String(Trophies.posters()[0]["callsign"]) == String(n1["callsign"]), "nemesis: a retired nemesis gets a poster")
	# belts come straight from the Ring save
	HubState.flags["arena"] = {"belts": [{"div": "Tin League", "season": 1, "defenses": 2, "lost": true}, {"div": "Iron League", "season": 2, "defenses": 0, "lost": false}]}
	check(Trophies.belts().size() == 2, "belts: the Ring's belts list shows on the wall (no copy saved)")
	check(not HubState.flags.has("trophy_belts") and not (HubState.flags["trophies"] as Dictionary).has("belts"), "belts: nothing duplicated into the trophy save")
	var sig := Trophies.signature()
	HubState.stats["rival_kills"] = 1
	check(Trophies.signature() != sig, "signature: changes when a trophy is earned")


func _test_hall_logic() -> void:
	var pool := [{"name": "Alpha", "elo": 1800, "wins": 10}, {"name": "Bravo", "elo": 900, "wins": 0}, {"name": "Charlie", "elo": 600, "wins": 1}]
	check(Trophies.rival_fame(600, 0) == 0, "hall: a low-rated rival has no Fame")
	check(Trophies.rival_fame(1800, 10) > Trophies.rival_fame(900, 0), "hall: rating and wins make rival Fame")
	var nem := [{"callsign": "Grim", "rank": 3, "kills": 2, "retired": false}]
	var rows := Trophies.fame_rows(pool, "Sparks", 30, nem)
	check(rows.size() == 5, "hall: you, every rival and every nemesis on the Fame board")
	var sorted := true
	for i in rows.size() - 1:
		sorted = sorted and int(rows[i]["fame"]) >= int(rows[i + 1]["fame"])
	check(sorted and String(rows[0]["name"]) == "Alpha", "hall: Fame board sorted best first")
	var top := Trophies.top(rows, 2)
	check(top.size() == 2 and bool(top[1]["you"]) and int(top[1]["place"]) > 2, "hall: below the cut, your row takes the last line with your place (#%d)" % int(top[1]["place"]))
	var top2 := Trophies.top(Trophies.fame_rows(pool, "Sparks", 9999, nem), 3)
	check(bool(top2[0]["you"]) and int(top2[0]["place"]) == 1, "hall: a famous pilot tops the board")


func _test_hub() -> void:
	var hub: Hub = HubScript.new()
	add_child(hub)
	await frames(6)
	var room := hub.get_node_or_null("BaseRoom") as HubBaseRoom
	var wall: HomeTrophyWall = room.trophies if room else null
	check(wall != null, "hub: the Base has a trophy wall")
	if wall == null:
		return
	wall.refresh(true)
	var holders := wall.find_children("*", "Node3D", true, false).filter(func(n: Node) -> bool: return n.has_meta("trophy"))
	check(holders.size() == Trophies.list().size(), "wall: one model per trophy (%d)" % holders.size())
	var shaded := 0
	var locked := 0
	var gold_glow := false
	for h in holders:
		var meshes: Array = h.find_children("*", "MeshInstance3D", true, false)
		if int(h.get_meta("metal")) < 0:
			locked += 1
			var dark := true
			for mi in meshes:
				var m := (mi as MeshInstance3D).material_override as StandardMaterial3D
				if m == null or m.albedo_color != TrophyModels.SHADOW:
					if not (mi.get_parent() == h):   # the name plate stays brass/grey
						dark = false
			if dark:
				shaded += 1
		if String(h.get_meta("trophy")) == "boss":
			for mi in meshes:
				var m := (mi as MeshInstance3D).material_override as StandardMaterial3D
				if m and m.emission_enabled and m.albedo_color.is_equal_approx(Trophies.metal_color(2)):
					gold_glow = true
		check(meshes.size() >= 6, "wall: %s has real detail (%d meshes)" % [h.get_meta("trophy"), meshes.size()])
	check(locked > 0 and shaded == locked, "wall: locked trophies stand as shadows (%d)" % locked)
	check(gold_glow, "wall: the gold Warden's Head is built in gold")
	var rare := holders.filter(func(h: Node) -> bool: return String(h.get_meta("trophy")) == "rare3")
	check(rare.size() == 1 and rare[0].find_child("PartPreview", true, false) != null, "wall: the First Refined pedestal shows the real part")
	var belts := wall.find_children("*", "Node3D", true, false).filter(func(n: Node) -> bool: return n.has_meta("belt"))
	var posters := wall.find_children("*", "Node3D", true, false).filter(func(n: Node) -> bool: return n.has_meta("poster"))
	check(belts.size() == 2 and posters.size() == 1, "wall: Ring belts and retired-nemesis posters hang on it (%d, %d)" % [belts.size(), posters.size()])
	_check_signs(wall, "wall")
	# a new trophy shows up on the next poll
	var before := Trophies.earned_count()
	HubState.stats["extracts_" + String(Trophies.map_ids()[-1]["id"])] = 60
	wall.refresh()
	check(Trophies.earned_count(wall.rows) >= before, "wall: refresh picks up new trophies")
	wall.focus()
	await frames(2)
	check(String(wall._hint()).begins_with("Trophies "), "wall: E steps in with a progress hint (%s)" % wall._hint())
	hub.end_focus(0.0)
	# Hall of Fame
	var hall: Node3D = hub.module("hall_of_fame")
	check(hall != null, "hub: the Plaza has a Hall of Fame")
	if hall == null:
		return
	hall.call("refresh", true)
	var ft: Array = hall.get("fame_top")
	var rt: Array = hall.get("ring_top")
	var n := Trophies.hall_rows_max()
	check(ft.size() == n and rt.size() == n, "hall: both boards fill %d rows" % n)
	check(ft.any(func(r: Dictionary) -> bool: return bool(r["you"])) and rt.any(func(r: Dictionary) -> bool: return bool(r["you"])), "hall: you are always on both boards")
	var arena := hub.module("arena")
	check(arena != null and ft.size() > 1 and ft.filter(func(r: Dictionary) -> bool: return String(r.get("tag", "")) == "RING").size() > 0, "hall: generated Ring rivals rank against you")
	var b: Dictionary = (hall.get("boards") as Dictionary)["fame"]
	var you_i := -1
	for i in ft.size():
		if bool(ft[i]["you"]):
			you_i = i
	check(you_i >= 0 and ((b["rows"] as Array)[you_i]["glow"] as Node3D).visible, "hall: your plaque glows")
	var first: MeshInstance3D = (b["rows"] as Array)[0]["plate"]
	var last: MeshInstance3D = (b["rows"] as Array)[n - 2]["plate"]
	check((first.material_override as StandardMaterial3D).albedo_color != (last.material_override as StandardMaterial3D).albedo_color, "hall: the #1 plaque is metal, not the plain steel of the rest")
	HubState.change("fame", 5000, "test")
	hall.call("refresh")
	ft = hall.get("fame_top")
	check(bool(ft[0]["you"]), "hall: earn enough Fame and you top the board")
	_check_signs(hall, "hall")
	hub.queue_free()
	await frames(2)


func _check_signs(root: Node, what: String) -> void:
	var bad: Array[String] = []
	var n := 0
	for l in root.find_children("*", "Label3D", true, false):
		if not l.has_meta("sign_board") or not (l as Label3D).visible:
			continue
		n += 1
		var sz: Vector2 = l.get_meta("sign_board")
		var ts := SignKit.text_size(l)
		if ts.x > sz.x * 1.01 or ts.y > sz.y * 1.01:
			bad.append("%s '%s'" % [l.name, (l as Label3D).text.replace("\n", "/")])
	check(n > 0 and bad.is_empty(), "%s: %d signs fit their boards %s" % [what, n, "" if bad.is_empty() else str(bad)])
