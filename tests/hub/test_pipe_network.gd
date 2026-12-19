extends RefCounted
## Pipe network tests (C102): a capsule stop at each far venue with a
## destination board, the network's lock (home lot or Fame rank), rides
## between stops and HOME, and the layout rules (stops on open ground,
## runs above the signs, board text fits).


static func run(t: Node, hub: Hub) -> void:
	var net := hub.module("pipe_network")
	t.check(net != null, "pipe network module loaded")
	if net == null:
		return
	net.set("debug_fast", true)
	var stops: Dictionary = net.get("stops")
	var defs: Array = net.get("STOPS")
	for id in ["plaza", "vendors", "ring", "casino", "bay"]:
		t.check(stops.has(id), "pipe stop built: %s" % id)
	# Each stop stands on open ground in its district (C-HUB2: the street or
	# forecourt in front of its venue), near the venue, never in a building.
	var near := {"vendors": Vector3(72.6, 0, -18), "ring": Vector3(0, 0, -82.8), "casino": Vector3(-72.6, 0, -12), "bay": Vector3(20, 0, 20.5), "plaza": Vector3(9.55, 0, -21)}
	var district := {"vendors": "market", "ring": "ring_road", "casino": "neon_strip", "bay": "plaza", "plaza": "plaza"}
	for id in near:
		var p := (stops[id]["node"] as Node3D).global_position
		var z := hub.zone_at(p)
		t.check(z == district[id] and not (Hub.ZONES["base"] as Rect2).has_point(Vector2(p.x, p.z)), "%s stop stands in its district, outside the venues and the Base (zone %s)" % [id, z])
		t.check(p.distance_to(near[id]) < 13.0, "%s stop is close to its venue (%.1f m)" % [id, p.distance_to(near[id])])
	# Stops keep apart from each other and from the home pipe capsule.
	var ids: Array = stops.keys()
	for i in ids.size():
		var a := (stops[ids[i]]["node"] as Node3D).global_position
		t.check(a.distance_to(HomePipe.PLAZA_POS) > 5.0, "%s stop keeps clear of the home pipe capsule" % ids[i])
		for j in range(i + 1, ids.size()):
			t.check(a.distance_to((stops[ids[j]]["node"] as Node3D).global_position) > 10.0, "%s and %s stops are far apart" % [ids[i], ids[j]])
	# Destination board: a plate for every other stop plus HOME, text that fits.
	for id in stops:
		var plates: Dictionary = stops[id]["plates"]
		t.check(plates.size() == defs.size() and plates.has("home") and not plates.has(id), "%s board has %d destination plates (every other stop + HOME)" % [id, plates.size()])
		var board := stops[id]["board"] as Node3D
		var bad := 0
		for l in board.find_children("*", "Label3D", true, false):
			var lb := l as Label3D
			if lb.text == "" or not lb.has_meta("sign_board"):
				continue
			var sz := SignKit.text_size(lb)
			var b: Vector2 = lb.get_meta("sign_board")
			if sz.x > b.x + 0.02 or sz.y > b.y + 0.02:
				bad += 1
				t.check(false, "%s board text fits: %s" % [id, lb.text])
		t.check(bad == 0, "%s board text all fits its plates" % id)
		var face := board.global_transform.basis.z.normalized()
		var sf: Vector3 = (net.call("stop_def", id)["face"] as Vector3).normalized()
		t.check(face.dot(sf) > 0.99, "%s board faces the same way as the capsule opening" % id)
	# Pipe runs: the plaza runs sit above every plaza sign.
	var runs := net.get("runs") as Node3D
	var low := 0
	for m in runs.get_children():
		if (m as Node3D).global_position.y < HomePipe.ROOF_Y - 0.6:
			low += 1
	t.check(low == 0, "pipe runs stay up at roof height (%d low pieces)" % low)

	# ---- lock: a starter without Fame or a lot can't ride
	var st := HomeBase.state()
	var was_unlocked := bool(st.get("unlocked", false))
	var was_fame := HubState.fame
	st["unlocked"] = false
	HubState.fame = 0
	net.call("refresh")
	var why := String(net.call("unlock_reason"))
	t.check(why.contains("Fame") and why.contains("home lot"), "network is locked for a Newcomer without a lot: " + why)
	var plate := stops["bay"]["plates"]["ring"] as HubClickable
	t.check(not plate.enabled and plate.tooltip == why, "locked board greys out its plates")
	t.check(String((stops["bay"]["status"] as Label3D).text).begins_with("LOCKED"), "locked board says LOCKED on its status line")
	hub.pilot.global_position = (stops["bay"]["node"] as Node3D).global_position + Vector3(-1.6, 0, 0)
	t.check(String(net.call("ride", "bay", "ring")) != "", "a locked ride is refused")
	# Fame rank unlocks it (data/hub/pipe_network.json unlock_rank).
	var need := int(net.call("cfg").get("unlock_rank", 1))
	HubState.fame = FameRank.threshold(need)
	net.call("refresh")
	t.check(String(net.call("unlock_reason")) == "", "reaching %s unlocks the network" % FameRank.rank_name(need))
	t.check(plate.enabled, "an open board lights its plates")
	t.check(not (stops["bay"]["plates"]["home"] as HubClickable).enabled, "HOME stays dark without a home lot")
	# Board focus: E at the stop pans onto the board.
	(net.get("interactables")["bay"] as HubInteractable).trigger()
	await t.frames(2)
	t.check(hub.is_focused() and hub.focus_owner == net, "E at a stop focuses its destination board")
	plate.click(MOUSE_BUTTON_LEFT)
	await t.frames(2)
	var rp := hub.pilot.global_position
	t.check(String(net.call("stop_near", rp)) == "ring" and hub.zone_at(rp) == "ring_road", "clicking RING rides the pipe to the Ring stop")
	t.check(not hub.is_focused() and hub.pilot.controls_enabled, "the ride hands the pilot back on arrival")
	t.check(rp.distance_to(Vector3(0, 0, -82.8)) < 9.0, "you step out a short walk from the Ring gate (%.1f m)" % rp.distance_to(Vector3(0, 0, -82.8)))
	for pair in [["ring", "casino"], ["casino", "vendors"], ["vendors", "plaza"], ["plaza", "bay"]]:
		t.check(String(net.call("ride", pair[0], pair[1])) == "" and String(net.call("stop_near", hub.pilot.global_position)) == pair[1], "ride %s -> %s" % pair)
	t.check(String(net.call("ride", "bay", "bay")) != "", "can't ride to the stop you're at")
	# Regression: Esc early in a real (animated) ride must not leave the
	# pilot stuck with controls off when the ride's camera moves fire.
	net.set("debug_fast", false)
	t.check(String(net.call("ride", "bay", "ring")) == "" and hub.is_focused(), "an animated ride focuses the camera")
	await t.frames(2)
	hub.end_focus()  # what Esc does
	await hub.get_tree().create_timer(3.5).timeout
	t.check(not hub.is_focused() and hub.pilot.controls_enabled, "Esc mid-ride hands the pilot back (controls on)")
	t.check(not bool(net.get("riding")) and String(net.call("stop_near", hub.pilot.global_position)) == "ring", "Esc mid-ride still drops you at the destination")
	net.set("debug_fast", true)
	net.call("ride", "ring", "bay")
	# A home lot opens the network and the HOME plate.
	HubState.fame = 0
	st["unlocked"] = true
	net.call("refresh")
	t.check(String(net.call("unlock_reason")) == "" and (stops["ring"]["plates"]["home"] as HubClickable).enabled, "a home lot opens the network and HOME")
	t.check(String(net.call("ride", "ring", "home")) == "" and hub.zone_at(hub.pilot.global_position) == "base", "HOME drops you in your Base")
	# Fare from the data file (0 by default; home owners ride free).
	var cfg: Dictionary = net.call("cfg")
	var old_fare: int = int(cfg.get("fare", 0))
	cfg["fare"] = 15
	t.check(int(net.call("fare")) == 0, "home owners ride free")
	st["unlocked"] = false
	HubState.fame = FameRank.threshold(need)
	var cr := HubState.credits
	t.check(int(net.call("fare")) == 15 and String(net.call("ride", "plaza", "ring")) == "" and HubState.credits == cr - 15, "a fare (when set) is charged in Credits")
	cfg["fare"] = old_fare
	HubState.fame = was_fame
	st["unlocked"] = was_unlocked
	net.call("refresh")
	hub.pilot.global_position = Hub.spawn_point()
	await t.frames(2)
