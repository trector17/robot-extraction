extends Node
## C98: nemeses and Ring rivals walk the Plaza. Seeds two nemeses (one
## that killed you and stole a part, one revenge pilot with a C68 scar) and a
## Ring rival you beat, boots the real hub and checks: the figures are in
## the crowd (crowd size unchanged), wear tags / emblem / scars, walk, bark
## taunts about the last meeting when you pass, keep out of the crowd's
## generic chatter, and show a dossier card (record vs you, last seen) that
## closes when you walk off. Also checks the arena records ranked bouts.
##
## Run headless:  godot --headless --path . res://tests/c98_plaza_rivals_test.tscn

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


static func seed_rivals() -> Dictionary:
	NemesisRoster.force_salt = 98
	NemesisRoster.new_game()
	GameState.runs = 6
	var killer := NemesisRoster.new_pilot("hunter")
	NemesisRoster.on_killed_player(killer, {"id": "scrap_rifle", "uid": "x1", "slot": "weapon_l"}, 5)
	killer["last_run"] = 6
	var avenger := NemesisRoster.new_pilot("duelist")
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	NemesisRoster.on_killed_by_player(avenger, rng, {"kind": "ballistic", "slot": "chassis"})
	avenger["grudge"] = 1
	avenger["grudge_kind"] = "revenge"
	avenger["last_run"] = 3
	var calm := NemesisRoster.new_pilot("scavenger")   # no grudge: stays out of the Plaza
	var s := {"fights": 4}
	PlazaRivals.note_ring_bout(s, {"id": "r3", "name": "Ironclad Ivy", "team": "Rust Belles", "look": 12345}, false)
	PlazaRivals.note_ring_bout(s, {"id": "r3", "name": "Ironclad Ivy", "team": "Rust Belles", "look": 12345}, true)
	HubState.flags["arena"] = s
	return {"killer": killer, "avenger": avenger, "calm": calm}


func _run() -> void:
	print("== C98 plaza rivals test ==")
	GameState.save_path = "user://c98_test_game.json"
	GameState.new_game()
	HubState.save_path = "user://c98_test_hub.json"
	HubState.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	var seeded := seed_rivals()
	var killer: Dictionary = seeded["killer"]
	var avenger: Dictionary = seeded["avenger"]

	# ---------------------------------------------------------------- data
	var s: Dictionary = HubState.flags["arena"]
	var met: Dictionary = s["met"]["r3"]
	check(int(met["w"]) == 1 and int(met["l"]) == 1 and bool(met["last_won"]), "note_ring_bout keeps the record vs you and the last result")
	var picks := PlazaRivals.pick()
	var ids: Array = picks.map(func(p: Dictionary) -> String: return String(p["id"]))
	check(picks.size() == 3, "pick: 2 nemeses + 1 Ring rival (%d)" % picks.size())
	check(String(picks[0]["kind"]) == "nemesis" and String(picks[-1]["kind"]) == "ring", "pick: nemeses first, then Ring rivals")
	check(not ids.has(String(seeded["calm"]["id"])), "pick: a pilot with no grudge stays away")

	# ----------------------------------------------------------------- hub
	var hub: Hub = HubScript.new()
	add_child(hub)
	await frames(10)
	var m: Node3D = hub.module("plaza_life")
	var rivals: PlazaRivals = m.get("rivals")
	var crowd: PlazaCrowd = m.get("crowd")
	check(rivals != null and rivals.count() == 3, "three rivals walk the Plaza")
	check(crowd.walkers.size() == m.WALKERS, "each rival replaces a crowd walker (walkers %d)" % crowd.walkers.size())
	var quiet := 0
	for w in crowd.walkers:
		if w.quiet:
			quiet += 1
	check(quiet == 3, "rivals are quiet crowd walkers")
	var r_kill := rivals.rival(String(killer["id"]))
	var r_rev := rivals.rival(String(avenger["id"]))
	var r_ring := rivals.rival("r3")
	var kn := r_kill["node"] as Node3D
	check(not crowd.npc_nodes().has(kn), "rivals stay out of the crowd's generic chatter")
	var tags: Array[String] = []
	for c in kn.get_children():
		if c is Label3D:
			tags.append((c as Label3D).text)
	check(tags.has(String(killer["callsign"])), "name tag shows the callsign")
	check(tags.any(func(t: String) -> bool: return t.begins_with("NEMESIS")), "sub tag says NEMESIS")
	var scars := (r_rev["node"] as Node3D).find_children("Scar", "", true, false)
	check(scars.size() == 1, "the revenge pilot wears its C68 scar patch")
	var rev_tags: Array[String] = []
	for c in (r_rev["node"] as Node3D).get_children():
		if c is Label3D:
			rev_tags.append((c as Label3D).text)
	check(rev_tags.any(func(t: String) -> bool: return t.contains("PLATED")), "sub tag shows the adaptation")
	check((kn.get_node_or_null("SizeUp") as HubInteractable) != null, "rivals can be sized up with E")

	# walking
	var start := kn.position
	var start2 := (r_ring["node"] as Node3D).position
	hub.pilot.global_position = Vector3(0, 0, 30)   # far away in the Base
	await frames(240)
	check(kn.position.distance_to(start) > 0.5 or (r_ring["node"] as Node3D).position.distance_to(start2) > 0.5, "rivals walk around")

	# barks
	var line := rivals.line_for(r_kill)
	check(line.contains("Scrap Rifle") or line.contains("last run") or line.contains("Sparks") or line.contains("Red Yard"), "nemesis taunt references the last meeting: " + line)
	var ring_line := rivals.line_for(r_ring)
	check(ring_line != "" and not ring_line.contains("{"), "Ring taunt filled: " + ring_line)
	var rev_lines := {}
	for k in 6:
		rivals.barks = k
		rev_lines[rivals.line_for(r_rev)] = true
	check(rev_lines.keys().any(func(l: String) -> bool: return l.contains("armour") or l.contains("plate")), "adapted pilot sometimes brags about its C68 counter")
	check(rev_lines.keys().all(func(l: String) -> bool: return not l.contains("{") and not l.begins_with(String(avenger["callsign"]) + ":")), "bubble lines have no speaker prefix or holes")
	hub.pilot.global_position = kn.global_position + Vector3(0, 0, 2.0)
	var before := rivals.barks
	var who := rivals.bark_check()
	await frames(2)
	check(not who.is_empty() and rivals.barks == before + 1, "passing a rival makes it bark")
	check(kn.get_node_or_null("SpeechBubble") != null or (who["node"] as Node3D).get_node_or_null("SpeechBubble") != null, "bark shows a speech bubble")
	check(rivals.bark_check().is_empty(), "bark cooldown holds")

	# card
	var c := rivals.show_card(String(killer["id"]))
	await frames(2)
	check(c != null and is_instance_valid(c), "size up opens the dossier card")
	var txt := rivals.card_text(r_kill)
	check(txt[2].contains("you 0 - 1 them"), "card: record vs you")
	check(txt[2].contains("Last seen:  Red Yard, on your last run"), "card: last seen")
	check(txt[2].contains("Scrap Rifle"), "card: stolen part")
	var rtxt := rivals.card_text(r_ring)
	check(rtxt[2].contains("you 1 - 1 them") and rtxt[2].contains("you won"), "Ring card: record and last result")
	var labels := c.find_children("*", "Label3D", true, false)
	check(labels.size() == 3 and (labels[0] as Label3D).text == String(killer["callsign"]), "card is an in-world sign board")
	hub.pilot.global_position = kn.global_position + Vector3(0, 0, 12.0)
	await frames(3)
	check(rivals.card == null, "card closes when you walk off")

	# a ranked bout refreshes the Plaza rivals (Codex P2: built only once)
	var arena: Node = hub.module("arena")
	HubState.credits = 100000
	var sub: Dictionary = arena.submit_ranked(77, 0)
	check(bool(sub.get("ok", false)), "ranked: bout sealed (%s)" % String(sub.get("error", "")))
	var opp_id := String(arena.pool[int(sub.get("opp", 0))]["id"])
	arena.settle_ranked()
	await frames(2)
	var fresh := rivals.rival(opp_id)
	check(not fresh.is_empty(), "ranked: the rival you just fought walks the Plaza (%s)" % opp_id)
	check(rivals.count() == PlazaRivals.pick().size(), "ranked: Plaza rivals match the new picks (%d)" % rivals.count())
	check(not fresh.is_empty() and int((fresh["entry"] as Dictionary).get("last", -1)) == int(arena.state()["fights"]), "ranked: the refreshed rival knows the latest bout")
	check(crowd.walkers.size() == m.WALKERS, "ranked: the Plaza keeps its figure budget (walkers %d)" % crowd.walkers.size())
	var live := 0
	for r in rivals.rivals:
		if is_instance_valid(r["node"]) and crowd.is_walker(r["node"]):
			live += 1
	check(live == rivals.count(), "ranked: every refreshed rival is a live crowd walker")

	hub.queue_free()
	await frames(2)
	NemesisRoster.force_salt = -1
	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
