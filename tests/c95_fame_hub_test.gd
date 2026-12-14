extends Node
## C95 (H39): Fame changes the hub. Crowd reactions scale with the Fame
## rank (nobody notices a Newcomer; Headliners get cheers and autograph
## seekers) and the VIP rope by the Lucky Bolt opens at Contender with a
## daily Chips comp.
##   godot --headless --path . res://tests/c95_fame_hub_test.tscn

const HubScript := preload("res://scripts/hub/hub.gd")

var failures := 0
var checks := 0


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
	print("== C95 fame hub test ==")
	GameState.save_path = "user://c95_test_game.json"
	GameState.new_game()
	HubState.save_path = "user://c95_test_hub.json"
	HubState.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"

	# --- data
	check(FameCrowd.react_dist(0) == 0.0, "a Newcomer goes unnoticed (react_dist 0)")
	check(FameCrowd.react_dist(1) > 0.0 and FameCrowd.react_dist(4) > FameCrowd.react_dist(1), "notice radius grows with rank")
	check(FameCrowd.gestures(0).is_empty(), "no reactions at rank 0")
	var g1 := FameCrowd.gestures(1)
	check(g1.has("look") and g1.has("wave") and not g1.has("cheer") and not g1.has("whisper"), "Regular: looks and waves only (%s)" % [g1])
	check(FameCrowd.gestures(2).has("whisper") and FameCrowd.gestures(2).has("point"), "Contender: pointing and whispers")
	check(FameCrowd.gestures(3).has("cheer"), "Headliner: cheers")
	check(not FameCrowd.autograph_open(2) and FameCrowd.autograph_open(3), "autograph seekers from Headliner")
	check(FameCrowd.line_for(4).contains("Sparks") or FameCrowd.line_for(4) != "", "fan lines exist for Legend")
	check(not VipLounge.open_for(1) and VipLounge.open_for(2), "VIP rope opens at Contender")
	check(VipLounge.comp_chips(1) == 0 and VipLounge.comp_chips(2) == 15 and VipLounge.comp_chips(4) == 50, "VIP comp scales with rank (0/15/50)")
	check(FameRank.unlock_lines(1, 2).has("VIP rope at the Lucky Bolt opens"), "rank-up banner lists the VIP rope")

	# --- hub as a Newcomer
	var hub: Hub = HubScript.new()
	add_child(hub)
	await frames(10)
	var mod: Node = hub.module("fame_hub")
	check(mod != null, "fame_hub module loaded")
	var fx: FameCrowd = mod.crowd_fx
	var lounge: VipLounge = mod.lounge
	check(fx.crowd != null and fx.crowd.npc_count() > 10, "FameCrowd bound to the plaza crowd")
	check(not lounge.is_open and lounge.rope_closed.visible and not lounge.rope_open.visible, "Newcomer: rope hooked across the gap")
	check(not lounge.gate_shape.disabled, "Newcomer: gate collision blocks the way in")
	check(lounge.stand_text.text.contains("CONTENDER"), "sign stand says who gets in (%s)" % lounge.stand_text.text.replace("\n", " "))
	check(lounge.gate_it.lock_text().contains("Contender"), "bouncer prompt explains the rank needed")
	check(lounge.comp_it.lock_text() != "" and VipLounge.take_comp() == 0, "no comp below VIP rank")
	hub.pilot.global_position = Vector3(0, 0.1, -14)
	hub.pilot.controls_enabled = false
	await frames(3)
	for i in 30:
		fx._check_t = 0.0
		fx._process(0.05)
	check(fx.counts.is_empty() and fx.react() == "", "nobody reacts to a Newcomer")

	# --- Contender: rope opens, comp once a day
	HubState.change("fame", 80, "test")
	await frames(3)
	check(FameRank.rank() == 2 and lounge.is_open, "Contender: VIP lounge open")
	check(lounge.rope_open.visible and not lounge.rope_closed.visible and lounge.gate_shape.disabled, "rope unhooked, gate collision off")
	check(lounge.stand_text.text.contains("WELCOME") and lounge.stand_text.text.contains("SPARKS"), "stand welcomes the pilot by name")
	check(lounge.gate_it.lock_text() == "" and lounge.comp_it.prompt.contains("+15"), "comp prompt shows today's Chips")
	var chips0 := HubState.chips
	check(VipLounge.take_comp("2031-05-01") == 15 and HubState.chips == chips0 + 15, "VIP comp pays 15 Chips")
	check(VipLounge.take_comp("2031-05-01") == 0 and HubState.chips == chips0 + 15, "comp only once a day")
	check(VipLounge.take_comp("2031-05-02") == 15, "comp again the next day")

	# --- reactions
	var node: Node3D = fx.crowd.chatters[0].node
	check(fx.react("whisper", node, true) == "whisper", "a chatter whispers about you")
	var walker: Node3D = fx.crowd.walkers[0].node
	var carry: bool = fx.crowd.walkers[0].carry != ""
	check(fx.react("wave", walker, true) == "wave", "a walker waves")
	await frames(4)   # the crowd's walk cycle runs, then FameCrowd poses over it
	for i in 3:
		fx._process(0.1)
	var arm := fx.crowd.walkers[0].parts.get("arm_l" if carry else "arm_r") as Node3D
	check(arm.rotation.x < -1.5, "waving arm is raised over the walk cycle (%.2f)" % arm.rotation.x)
	check(walker.get_node_or_null("SpeechBubble") != null, "waver calls out in a bubble")
	for i in 40:
		fx._process(0.1)
	check(not fx.is_reacting(walker) and is_equal_approx(walker.position.y, 0.0), "reaction ends and the pose resets")
	fx.counts.clear()
	fx._last.clear()
	for i in 40:
		fx._check_t = 0.0
		fx._process(0.05)
	var n := 0
	for k in fx.counts:
		n += int(fx.counts[k])
	check(n > 0 and not fx.counts.has("cheer"), "Contender: nearby crowd reacts on its own (%s), no cheers yet" % [fx.counts])

	# --- Headliner: cheers and an autograph
	HubState.change("fame", 120, "test")
	await frames(2)
	check(FameRank.rank() == 3, "Headliner rank")
	check(lounge.comp_it.prompt.contains("+30"), "Headliner comp is 30 Chips")
	check(fx.react("cheer", fx.crowd.walkers[1].node, true) == "cheer", "a walker cheers")
	var fan := fx.start_autograph(true)
	check(fan != null and fx.fan_state == "approach", "a fan heads over for an autograph")
	fan.global_position = hub.pilot.global_position + Vector3(1.5, 0, 0)
	fx._process(0.05)
	check(fx.fan_state == "ask" and fan.find_child("AutographPrompt", true, false) != null, "fan asks; [E] Sign an autograph appears")
	check(fan.find_child("AutographPad", true, false) != null, "fan holds out a notepad")
	var cr := HubState.credits
	check(fx.sign_autograph() and HubState.credits == cr + 15 and int(HubState.stats.get("autographs", 0)) == 1, "signing tips 15 Cr and counts the autograph")
	check(fx.fan == null and fx.is_reacting(fan), "fan cheers and goes on their way")
	await frames(2)
	check(fan.find_child("AutographPrompt", true, false) == null, "prompt removed after signing")
	var fan2 := fx.start_autograph(true)
	fx._fan_t = 0.0
	fx._process(0.05)
	check(fan2 != null and fx.fan == null, "a fan who can't reach you gives up")

	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
