class_name PlazaRivals
extends Node3D
## C98: your nemeses and Ring rivals walk the Plaza.
##
## Active nemeses (Red Yard pilots holding a grudge, NemesisRoster.wanted)
## and the Ring rivals you have fought most recently (arena state "met",
## written by note_ring_bout after every ranked bout) appear as pilot figures
## with a name tag. Each one replaces a crowd walker, so the Plaza holds the
## same number of figures (C52). They roam with the crowd (PlazaCrowd quiet
## walkers), and when you pass close they stop, turn and bark a taunt about
## your last meeting (or, for a nemesis that adapted to your killing blow,
## the C68 bark about it). Press E on one ("Size up ...") for an in-world
## dossier card: record against you, last seen, stolen parts, adaptations.
## Nemesis figures wear their emblem colour and show a welded patch for
## every C68 scar. Tuning: data/hub/plaza_rivals.json.

const DATA_PATH := "res://data/hub/plaza_rivals.json"
const NEMESIS_COL := Color(1.0, 0.32, 0.25)
const RING_COL := Color(1.0, 0.2, 0.75)
const WELD := Color(1.0, 0.55, 0.18)
const CARD_SIZE := Vector2(1.6, 1.1)
const CARD_GLASS := Color(0.05, 0.06, 0.09)

static var _data: Dictionary = {}

var hub: Hub
var crowd: PlazaCrowd
## One per figure: {kind ("nemesis" | "ring"), id, name, node, parts, entry,
## last_bark}. entry is the roster pilot or the arena "met" record.
var rivals: Array[Dictionary] = []
var barks: int = 0
var card: Node3D
var card_for: Dictionary = {}
var _card_t: float = 0.0
var _check_t: float = 0.0
var _global_cd: float = 0.0
var _t: float = 0.0


static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(DATA_PATH, FileAccess.READ)
		var d: Variant = JSON.parse_string(f.get_as_text()) if f else null
		_data = d if d is Dictionary else {}
	return _data


static func cfg(key: String, fallback: Variant) -> Variant:
	return data().get(key, fallback)


# ============================================================ ring record
## Records a ranked bout against a Ring rival in the arena state (s =
## HubState.flags.arena) so the rival can walk the Plaza and knows the score.
static func note_ring_bout(s: Dictionary, rival: Dictionary, won: bool) -> void:
	if typeof(s.get("met")) != TYPE_DICTIONARY:
		s["met"] = {}
	var met: Dictionary = s["met"]
	var id := String(rival.get("id", ""))
	if id == "":
		return
	var m: Dictionary = met.get(id, {"w": 0, "l": 0})
	m["name"] = String(rival.get("name", "?"))
	m["team"] = String(rival.get("team", ""))
	m["look"] = int(rival.get("look", 0))
	m["w"] = int(m.get("w", 0)) + (1 if won else 0)     # your wins against them
	m["l"] = int(m.get("l", 0)) + (0 if won else 1)
	m["last_won"] = won
	m["last"] = int(s.get("fights", 0))
	met[id] = m


static func _arena_state() -> Dictionary:
	var s: Variant = HubState.flags.get("arena")
	return s if s is Dictionary else {}


# ================================================================ picking
## Who walks the Plaza now: [{kind, id, name, entry}], nemeses first
## (highest grudge first), then the Ring rivals you met most recently.
static func pick() -> Array:
	var out: Array = []
	for p in NemesisRoster.wanted(int(cfg("max_nemeses", 3))):
		out.append({"kind": "nemesis", "id": String(p["id"]), "name": String(p["callsign"]), "entry": p})
	var met: Variant = _arena_state().get("met", {})
	if met is Dictionary:
		var ids: Array = (met as Dictionary).keys()
		ids.sort_custom(func(a: Variant, b: Variant) -> bool:
			var la := int(met[a].get("last", 0))
			var lb := int(met[b].get("last", 0))
			return la > lb if la != lb else String(a) < String(b))
		for id in ids.slice(0, int(cfg("max_ring_rivals", 2))):
			var m: Dictionary = met[id]
			out.append({"kind": "ring", "id": String(id), "name": String(m.get("name", "?")), "entry": m})
	return out


# ================================================================== build
## Builds the figures for picks (from pick()) and hands them to the crowd.
func build(p_hub: Hub, p_crowd: PlazaCrowd, picks: Array) -> void:
	hub = p_hub
	crowd = p_crowd
	var i := 0
	for pk in picks:
		var node := Node3D.new()
		node.name = "Rival_" + String(pk["id"])
		var wp := PlazaCrowd.WAYPOINTS[(i * 7 + 13) % PlazaCrowd.WAYPOINTS.size()]
		node.position = wp
		var look := _look_for(pk)
		var parts := PilotModel.build(node, look)
		_dress(node, parts, pk, look)
		var col := NEMESIS_COL if pk["kind"] == "nemesis" else RING_COL
		hub.add_sign(String(pk["name"]), Vector3(0, 2.28, 0), col, 34, node, true)
		hub.add_sign(_subtitle(pk), Vector3(0, 2.05, 0), col.lerp(Color.WHITE, 0.45), 20, node, true)
		var it := HubInteractable.make("Size up " + String(pk["name"]), _on_size_up.bind(String(pk["id"])), 2.2)
		it.name = "SizeUp"
		node.add_child(it)
		crowd.add_walker(node, parts, float(cfg("walk_speed_mul", 0.85)))
		rivals.append({"kind": pk["kind"], "id": pk["id"], "name": pk["name"], "node": node, "parts": parts,
			"entry": pk["entry"], "last_bark": -999.0})
		i += 1


## Rebuilds the figures from fresh picks (after a ranked bout changed the
## records): a rival who stays keeps its spot in the Plaza.
func rebuild(picks: Array) -> void:
	close_card()
	var spots := {}
	for r in rivals:
		var node := r["node"] as Node3D
		if is_instance_valid(node):
			spots[String(r["id"])] = node.position
			if not crowd.remove_walker(node):
				node.queue_free()
	rivals.clear()
	build(hub, crowd, picks)
	for r in rivals:
		if spots.has(String(r["id"])):
			(r["node"] as Node3D).position = spots[String(r["id"])]


func count() -> int:
	return rivals.size()


func rival(id: String) -> Dictionary:
	for r in rivals:
		if String(r["id"]) == id:
			return r
	return {}


static func _look_for(pk: Dictionary) -> Dictionary:
	var e: Dictionary = pk["entry"]
	if pk["kind"] == "nemesis":
		var look := PilotModel.random_look(int(e.get("seed", 0)))
		var c := NemesisRoster.color_of(e)
		look["jacket"] = c.darkened(0.35)
		look["visor"] = c
		if int(look.get("headset", -1)) < 0:
			look["headset"] = 0   # nemeses always wear their visor
		return look
	var rl := PilotModel.random_look(int(e.get("look", 0)))
	rl["outfit"] = 3            # Ring pilots wear flight suits
	return rl


static func _subtitle(pk: Dictionary) -> String:
	var e: Dictionary = pk["entry"]
	if pk["kind"] == "nemesis":
		var parts: Array[String] = ["NEMESIS", NemesisRoster.rank_title(e)]
		var lab := NemesisAdapt.labels_for(e)
		if not lab.is_empty():
			parts.append(lab[-1])
		return " · ".join(parts)
	var team := String(e.get("team", ""))
	return "RING RIVAL" + (" · " + team if team != "" and not team.begins_with("CHAMPION") else "")


## Emblem badge, nemesis armband or Ring patch, and one welded patch per C68
## scar on the matching body part.
func _dress(node: Node3D, parts: Dictionary, pk: Dictionary, look: Dictionary) -> void:
	var width: float = [0.36, 0.44, 0.54][clampi(int(look.get("body", 1)), 0, 2)]
	var torso := parts.get("torso") as Node3D
	var e: Dictionary = pk["entry"]
	if torso == null:
		return
	if pk["kind"] == "nemesis":
		var c := NemesisRoster.color_of(e)
		# chest emblem: dark plate, glowing emblem chip
		RobotBuilder.add_box(torso, Vector3(0.12, 0.12, 0.02), Vector3(-width * 0.22, 0.42, -0.14), Color(0.1, 0.1, 0.12))
		RobotBuilder.add_box(torso, Vector3(0.07, 0.07, 0.015), Vector3(-width * 0.22, 0.42, -0.155), c, true)
		var arm := parts.get("arm_l") as Node3D
		if arm:   # red grudge armband
			RobotBuilder.add_cylinder(arm, 0.086, 0.07, Vector3(0.012, -0.2, 0), Vector3.ZERO, NEMESIS_COL.darkened(0.2))
		for s in e.get("scars", []):
			_scar(parts, String((s as Dictionary).get("slot", "chassis")), width)
	else:
		# Ring patch on the chest and a magenta stripe down the suit
		RobotBuilder.add_box(torso, Vector3(0.1, 0.06, 0.015), Vector3(width * 0.2, 0.44, -0.14), RING_COL, true)
		RobotBuilder.add_box(torso, Vector3(0.03, 0.5, 0.01), Vector3(-width * 0.3, 0.3, -0.135), RING_COL.darkened(0.3))


func _scar(parts: Dictionary, slot: String, width: float) -> void:
	var host: Node3D
	var pos := Vector3.ZERO
	match slot:
		"weapon_l":
			host = parts.get("arm_l")
			pos = Vector3(0, -0.32, -0.065)
		"weapon_r":
			host = parts.get("arm_r")
			pos = Vector3(0, -0.32, -0.065)
		"legs":
			host = parts.get("leg_r")
			pos = Vector3(0, -0.4, -0.12)
		"head":
			host = parts.get("head")
			pos = Vector3(0.04, 0.172, -0.128)
		_:
			host = parts.get("torso")
			var n := host.get_child_count() if host else 0
			pos = Vector3(width * (0.18 if n % 2 == 0 else -0.05), 0.18 + 0.05 * (n % 3), -0.14)
	if host == null:
		return
	var patch := Node3D.new()
	patch.name = "Scar"
	patch.position = pos
	patch.rotation.z = 0.35
	if slot == "head":
		patch.scale = Vector3.ONE * 0.6
	host.add_child(patch)
	RobotBuilder.add_box(patch, Vector3(0.1, 0.07, 0.018), Vector3.ZERO, Color(0.36, 0.37, 0.39))
	for k in 4:   # glowing weld seam round the patch
		var horiz := k < 2
		var off := (0.04 if k % 2 == 0 else -0.04) if horiz else (0.055 if k % 2 == 0 else -0.055)
		RobotBuilder.add_box(patch, Vector3(0.11, 0.008, 0.02) if horiz else Vector3(0.008, 0.085, 0.02),
			Vector3(0, off, -0.004) if horiz else Vector3(off, 0, -0.004), WELD, true)


# ================================================================== barks
## The taunt rival r says when you pass: about your last meeting.
func line_for(r: Dictionary) -> String:
	var e: Dictionary = r["entry"]
	var key := ""
	var when := ""
	var part := "parts"
	var slot := "hull"
	if r["kind"] == "nemesis":
		key = "nemesis" if String(e.get("grudge_kind", "")) == "nemesis" else "revenge"
		when = _runs_ago(int(e.get("last_run", 0)))
		var stolen := NemesisRoster.stolen_names(e)
		if not stolen.is_empty():
			part = stolen[-1]
		var scars: Array = e.get("scars", [])
		if not scars.is_empty():
			slot = String(NemesisAdapt.SLOT_WORDS.get(String((scars[-1] as Dictionary).get("slot", "")), "hull"))
		# C68: a pilot that adapted to your killing blow brags about it every other time.
		var adapt := NemesisAdapt.bark(e)
		if adapt != "" and (barks + int(e.get("seed", 0))) % 2 == 0:
			return _strip_speaker(adapt)
	else:
		key = "ring_won" if not bool(e.get("last_won", false)) else "ring_lost"
		when = _bouts_ago(int(e.get("last", 0)))
	var lines: Array = (cfg("lines", {}) as Dictionary).get(key, [])
	if lines.is_empty():
		return ""
	var i := absi(hash("%s:%s:%d" % [key, String(r["id"]), barks])) % lines.size()
	return String(lines[i]).replace("{you}", String(HubState.profile.get("callsign", "pilot"))) \
		.replace("{part}", part).replace("{when}", when).replace("{slot}", slot)


## '{name}: "text"' radio lines -> 'text' (the speaker is right there).
static func _strip_speaker(s: String) -> String:
	var i := s.find(": \"")
	if i >= 0 and s.ends_with("\""):
		return s.substr(i + 3, s.length() - i - 4)
	return s


static func _runs_ago(last_run: int) -> String:
	var ago := GameState.runs - last_run
	if last_run <= 0 or ago < 0:
		return "out in the Yard"
	if ago == 0:
		return "on your last run"
	return "%d runs ago" % (ago + 1)


static func _bouts_ago(last: int) -> String:
	var ago := int(_arena_state().get("fights", 0)) - last
	if ago <= 0:
		return "last bout"
	return "%d bouts ago" % (ago + 1)


## Makes rival r stop, face the pilot and say its taunt. Returns the bubble.
func bark(r: Dictionary) -> Label3D:
	var node := r["node"] as Node3D
	var text := line_for(r)
	if text == "" or node == null:
		return null
	var pp := hub.pilot.global_position if hub and hub.pilot else node.global_position + Vector3(0, 0, 2)
	var secs := float(cfg("bark_seconds", 3.6))
	crowd.glance(node, pp, secs)
	var l := HubFX.say(node, text, secs, 2.75, Color(1.0, 0.85, 0.8) if r["kind"] == "nemesis" else Color(1.0, 0.85, 0.97))
	if l:
		l.font_size = 36
		l.width = 460
	r["last_bark"] = _t
	barks += 1
	_global_cd = float(cfg("bark_global_cooldown", 6.0))
	return l


## The nearest rival in bark range whose cooldown has passed, or {}.
## force skips the cooldowns (tests).
func bark_check(force: bool = false) -> Dictionary:
	if hub == null or hub.pilot == null or rivals.is_empty():
		return {}
	if not force and (_global_cd > 0.0 or hub.is_focused() or hub.is_panel_open()):
		return {}
	var pp := hub.pilot.global_position
	var best: Dictionary = {}
	var best_d := float(cfg("bark_dist", 4.5))
	for r in rivals:
		var n := r["node"] as Node3D
		var d := Vector2(n.global_position.x - pp.x, n.global_position.z - pp.z).length()
		if d < best_d and (force or _t - float(r["last_bark"]) > float(cfg("bark_cooldown", 25.0))):
			best = r
			best_d = d
	if not best.is_empty():
		bark(best)
	return best


# =================================================================== card
func _on_size_up(id: String) -> void:
	show_card(id)


## The dossier lines for rival r: [header, sub, body].
func card_text(r: Dictionary) -> Array[String]:
	var e: Dictionary = r["entry"]
	var body: Array[String] = []
	if r["kind"] == "nemesis":
		var you := int(e.get("defeats", 0))
		var them := int(e.get("kills", 0))
		body.append("Record vs you:  you %d - %d them" % [you, them])
		body.append("Last seen:  Red Yard, %s" % _runs_ago(int(e.get("last_run", 0))))
		var stolen := NemesisRoster.stolen_names(e)
		if not stolen.is_empty():
			body.append("Holding your:  " + ", ".join(stolen))
		var lab := NemesisAdapt.labels_for(e)
		if not lab.is_empty():
			body.append("Adapted:  " + ", ".join(lab))
		body.append("Bounty:  %s" % HubUI.money(NemesisRoster.bounty_for(e)))
		var sub := "NEMESIS · Rank %d %s" % [int(e.get("rank", 1)), NemesisRoster.rank_title(e)]
		return [String(r["name"]), sub, "\n".join(body)]
	body.append("Ring record vs you:  you %d - %d them" % [int(e.get("w", 0)), int(e.get("l", 0))])
	body.append("Last bout:  %s, %s" % [_bouts_ago(int(e.get("last", 0))), "you won" if bool(e.get("last_won", false)) else "they won"])
	var team := String(e.get("team", ""))
	if team != "":
		body.append("Stable:  " + team)
	return [String(r["name"]), "RING RIVAL", "\n".join(body)]


## Opens the floating dossier card over rival id. Returns the card node.
func show_card(id: String) -> Node3D:
	var r := rival(id)
	if r.is_empty():
		return null
	close_card()
	var node := r["node"] as Node3D
	var col := NEMESIS_COL if r["kind"] == "nemesis" else RING_COL
	var txt := card_text(r)
	card = Node3D.new()
	card.name = "RivalCard"
	add_child(card)
	var w := CARD_SIZE.x
	var h := CARD_SIZE.y
	# smoked glass slab with a lit frame and a header strip
	RobotBuilder.add_box(card, Vector3(w, h, 0.03), Vector3.ZERO, CARD_GLASS)
	RobotBuilder.add_box(card, Vector3(w, 0.22, 0.035), Vector3(0, h * 0.5 - 0.11, 0.002), col.darkened(0.55))
	for e2 in [[Vector3(w + 0.04, 0.02, 0.04), Vector3(0, h * 0.5, 0)], [Vector3(w + 0.04, 0.02, 0.04), Vector3(0, -h * 0.5, 0)],
			[Vector3(0.02, h, 0.04), Vector3(-w * 0.5, 0, 0)], [Vector3(0.02, h, 0.04), Vector3(w * 0.5, 0, 0)]]:
		RobotBuilder.add_box(card, e2[0], e2[1], col, true)
	SignKit.on_board(card, Transform3D(Basis(), Vector3(0, h * 0.5 - 0.11, 0.02)), Vector2(w - 0.1, 0.18), 0.02, txt[0],
		{"font_size": 64, "pixel": 0.003, "color": Color.WHITE, "name": "CardName"})
	SignKit.on_board(card, Transform3D(Basis(), Vector3(0, h * 0.5 - 0.3, 0.0)), Vector2(w - 0.12, 0.12), 0.03, txt[1],
		{"font_size": 44, "pixel": 0.003, "color": col.lightened(0.3), "name": "CardSub"})
	SignKit.on_board(card, Transform3D(Basis(), Vector3(0, -0.12, 0.0)), Vector2(w - 0.14, h - 0.48), 0.03, txt[2],
		{"font_size": 40, "pixel": 0.003, "color": Color(0.88, 0.9, 0.95), "name": "CardBody"})
	card_for = r
	_show_tags(r, false)   # the card carries the name
	_card_t = float(cfg("card_seconds", 10.0))
	_place_card()
	crowd.glance(node, hub.pilot.global_position if hub and hub.pilot else node.global_position, _card_t)
	if (r["node"] as Node3D).get_node_or_null("SpeechBubble") == null:
		bark(r)
	return card


func close_card() -> void:
	if card and is_instance_valid(card):
		card.queue_free()
	if not card_for.is_empty():
		_show_tags(card_for, true)
	card = null
	card_for = {}


func _show_tags(r: Dictionary, on: bool) -> void:
	var node := r["node"] as Node3D
	if node == null or not is_instance_valid(node):
		return
	for c in node.get_children():
		if c is Label3D and c.name != "SpeechBubble":
			(c as Label3D).visible = on


func _place_card() -> void:
	if card == null or card_for.is_empty():
		return
	var node := card_for["node"] as Node3D
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var at := node.global_position + Vector3(0, 1.5, 0)
	var face := Vector3(0, 0, 1)
	if cam:
		face = cam.global_position - at
		face.y = 0.0
		if face.length() < 0.01:
			face = Vector3(0, 0, 1)
		face = face.normalized()
		# beside the figure on the camera's left (the over-the-shoulder camera
		# sits right of the pilot, so the pilot never covers the card)
		var left := Vector3(-face.z, 0, face.x)
		at += left * 1.05 + face * 0.25
	card.global_position = at
	card.global_rotation = Vector3(0, atan2(face.x, face.z), 0)


func _process(delta: float) -> void:
	_t += delta
	_global_cd = maxf(0.0, _global_cd - delta)
	_check_t -= delta
	if _check_t <= 0.0:
		_check_t = float(cfg("bark_check", 0.4))
		bark_check()
	if card:
		_card_t -= delta
		var far := false
		if hub and hub.pilot:
			var n := card_for["node"] as Node3D
			far = n.global_position.distance_to(hub.pilot.global_position) > float(cfg("card_close_dist", 7.0))
		if _card_t <= 0.0 or far:
			close_card()
		else:
			_place_card()
