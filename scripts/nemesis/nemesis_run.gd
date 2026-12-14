class_name NemesisRun
extends Node
## Per-run side of the rival nemesis system. DeployWorld adds one
## (NemesisRun.attach) and calls before_finish/after_finish around
## GameState.finish_run; EnemyDirector.spawn_rival calls dress_rival so every
## AI rival pilot is a persistent NemesisRoster pilot.
##
##   - dress_rival: picks a roster pilot (nemeses first, by grudge), sets the
##     callsign, trait-tuned AI params, rank multipliers, the rank build and
##     the stolen part instances on the robot.
##   - announces nemeses when they link in, with a taunt
##   - nemesis wrecks hold the stolen instances; a player kill owes a
##     bounty, paid into HubState only if the player extracts
##   - a rival kill on the player in the Red Yard makes that pilot a nemesis
##     and hands them the player's best lost part instance

const NODE_NAME := "NemesisRun"
const NEMESIS_COL := Color(1.0, 0.25, 0.2)
const REVENGE_COL := Color(1.0, 0.55, 0.15)
const KILLER_WINDOW := 10.0   # seconds: last rival hit before death counts as the kill

var world: Node3D
var rng := RandomNumberGenerator.new()
var spawned: Dictionary = {}      # pilot id -> RivalRobot
var pending_bounty: int = 0
var report_bits: Array[String] = []
var last_attacker: Robot
var last_attacker_time: float = -100.0
var kill: Dictionary = {}         # {pilot_id, stolen} set by before_finish
var _last_hit_player: Dictionary = {}  # RivalRobot -> bool
var _now: float = 0.0
var promised_id: String = ""      # nemesis that won the early roll (_hurry_nemesis) and gets the first link-in

static var force_seed: int = -1   # tests: deterministic revenge rolls


static func attach(w: Node3D) -> NemesisRun:
	var n := NemesisRun.new()
	n.name = NODE_NAME
	n.world = w
	if force_seed >= 0:
		n.rng.seed = force_seed
	else:
		n.rng.randomize()
	w.add_child(n)
	var p: Variant = w.get("player")
	if p is Robot:
		(p as Robot).damaged.connect(n._on_player_damaged)
	n._hurry_nemesis()
	return n


static func of(w: Node) -> NemesisRun:
	if w == null or not is_instance_valid(w):
		return null
	return w.get_node_or_null(NODE_NAME) as NemesisRun


func _process(delta: float) -> void:
	_now += delta


## A nemesis on the roster links in sooner than the usual first rival, but
## only if one actually wins the nemesis roll: that pilot is then promised
## the first rival link-in.
func _hurry_nemesis() -> void:
	var d: Variant = world.get("director")
	if d == null:
		return
	var p := NemesisRoster.roll_nemesis(rng, spawned.keys())
	if p.is_empty():
		return
	promised_id = String(p["id"])
	var early := float((NemesisRoster.cfg("spawn", {}) as Dictionary).get("early_arrival_seconds", 25))
	if float(d.get("_next_arrival_time")) > early:
		d.set("_next_arrival_time", early)


# ------------------------------------------------------------- spawning
## Called by EnemyDirector.spawn_rival before RivalRobot.setup. Returns
## {loadout, instances} for setup, or {} to keep the map profile (no
## NemesisRun in this world, or the roster is full and all pilots are out).
static func dress_rival(w: Node, r: RivalRobot, director_rng: RandomNumberGenerator) -> Dictionary:
	var run := of(w)
	if run == null:
		return {}
	return run._dress(r, director_rng)


func _dress(r: RivalRobot, director_rng: RandomNumberGenerator) -> Dictionary:
	var p := {}
	if promised_id != "":
		p = NemesisRoster.get_pilot(promised_id)
		promised_id = ""
		if not p.is_empty() and (bool(p.get("retired", false)) or spawned.has(String(p["id"]))):
			p = {}
	if p.is_empty():
		p = NemesisRoster.pick_for_spawn(director_rng if director_rng else rng, spawned.keys())
	if p.is_empty():
		return {}
	var id := String(p["id"])
	spawned[id] = r
	p["encounters"] = int(p["encounters"]) + 1
	p["last_run"] = GameState.runs + 1
	r.nemesis_id = id
	r.set_meta("nemesis_id", id)
	r.display_name = String(p["callsign"])
	apply_trait(r, p)
	NemesisAdapt.apply(r, p)  # C68: resists and range habit from how you killed them
	var rk := NemesisRoster.rank_cfg(int(p["rank"]))
	r.health_mult *= float(rk.get("health_mult", 1.0))
	r.damage_mult *= float(rk.get("damage_mult", 1.0))
	r.aim_error_deg *= float(rk.get("aim_mult", 1.0))
	NemesisRoster.refresh_build(p)  # C33: old saves re-roll rank builds from the current pools
	var lo := NemesisRoster.loadout_for(p)
	for inst in lo["cargo"]:
		r._add_cargo(String(inst["id"]), inst)
	r.detach_instances = (lo["instances"] as Dictionary).duplicate(true)  # a clean cut drops the stolen instance itself
	r.ready.connect(func() -> void: _on_rival_ready.call_deferred(r), CONNECT_ONE_SHOT)  # after the director's link-in line
	r.damaged.connect(_on_rival_damaged.bind(r))
	r.died.connect(_on_rival_died)
	return {"loadout": lo["loadout"], "instances": lo["instances"]}


## Trait hooks into the existing rival AI parameters.
static func apply_trait(r: RivalRobot, p: Dictionary) -> void:
	var t := NemesisRoster.trait_cfg(String(p.get("trait", "hunter")))
	r.personality = String(t.get("personality", r.personality))
	r.stalk_range *= float(t.get("stalk_range_mult", 1.0))
	r.detect_range *= float(t.get("detect_mult", 1.0))
	r.aim_error_deg *= float(t.get("aim_mult", 1.0))
	r.extract_after *= float(t.get("extract_after_mult", 1.0))
	r.reveal_mult = float(t.get("reveal_mult", 1.0))
	r.camp_extracts = bool(t.get("camp_extracts", false))
	r.camp_seconds = float(t.get("camp_seconds", 60.0))


## Ambusher hook (RivalRobot._goal_think): lie in wait by a Red Yard lift
## about half the time it has nothing better to do. Returns true if it did.
static func camp_extract(r: RivalRobot) -> bool:
	if randf() < 0.5:
		return false
	var best: ExtractPoint = null
	var bd := INF
	for n in r.get_tree().get_nodes_in_group("extracts"):
		var ep := n as ExtractPoint
		if ep == null or ep.zone != "red":
			continue
		var d := r.global_position.distance_to(ep.global_position)
		if d < bd:
			bd = d
			best = ep
	if best == null:
		return false
	r.ambush(best.global_position, r.camp_seconds)
	return r.goal_kind == "ambush"


func _on_rival_ready(r: RivalRobot) -> void:
	if not is_instance_valid(r):
		return
	var p := NemesisRoster.get_pilot(r.nemesis_id)
	if p.is_empty():
		return
	decorate(r, p)
	var stolen := NemesisRoster.stolen_names(p)
	var kind := String(p.get("grudge_kind", ""))
	if NemesisRoster.is_nemesis(p):
		var line := "%s has linked in." % p["callsign"]
		if not stolen.is_empty():
			line += " They're carrying your %s." % _join_and(stolen)
		elif kind == "revenge":
			line += " They want revenge."
		_log("NEMESIS: " + line)
		_log(NemesisRoster.taunt(kind if kind != "" else "nemesis", p, stolen[0] if not stolen.is_empty() else ""))
		if world.has_method("_banner"):
			world.call("_banner", "NEMESIS LINKED IN\n%s · rank %d · %d Cr bounty" % [String(p["callsign"]).to_upper(), int(p["rank"]), NemesisRoster.bounty_for(p)], 3.5)
	_bark_adapt(r, p)  # C68: after the link-in lines


## Name tag, emblem banner and (for nemeses) a ground ring.
static func decorate(r: RivalRobot, p: Dictionary) -> void:
	var col := NemesisRoster.color_of(p)
	var nem := NemesisRoster.is_nemesis(p)
	if r.name_tag:
		var head := "%s  %s" % [String(p["callsign"]).to_upper(), _stars(int(p["rank"]))]
		var sub := "%s · %s" % [NemesisRoster.rank_title(p), String(NemesisRoster.trait_cfg(String(p["trait"])).get("name", p["trait"]))]
		if nem:
			sub = ("NEMESIS" if String(p["grudge_kind"]) != "revenge" else "REVENGE") + " · " + sub
		var lines := [head, sub]
		lines.append_array(NemesisAdapt.labels_for(p))  # C68
		var stolen := NemesisRoster.stolen_names(p)
		if not stolen.is_empty():
			lines.append("has your " + _join_and(stolen))
		r.name_tag.text = "\n".join(lines)
		r.name_tag.modulate = (NEMESIS_COL if String(p["grudge_kind"]) != "revenge" else REVENGE_COL) if nem else col.lerp(Color.WHITE, 0.35)
		r.name_tag.font_size = 46 if nem else 40
		r.name_tag.position.y += 0.25 * (lines.size() - 1)
	# Emblem: a pennant on a mast in the pilot's colour.
	var mast_h := r.chest_height + 1.0
	var root := Node3D.new()
	root.name = "NemesisEmblem"
	root.position = Vector3(-0.45, 0, 0.35)
	r.add_child(root)
	RobotBuilder.add_box(root, Vector3(0.05, mast_h, 0.05), Vector3(0, mast_h * 0.5 + 0.3, 0), Color(0.15, 0.15, 0.17))
	RobotBuilder.add_box(root, Vector3(0.04, 0.32, 0.5), Vector3(0, mast_h + 0.1, 0.25), col, true)
	NemesisAdapt.dress(r, p)  # C68: counter-mods and welded scars
	if nem:
		EventFx.ground_ring(r, 1.7, NEMESIS_COL if String(p["grudge_kind"]) != "revenge" else REVENGE_COL, 0.22)


## C68: a pilot you killed before radios in about how you did it.
func _bark_adapt(r: RivalRobot, p: Dictionary) -> void:
	var line := NemesisAdapt.bark(p)
	if line == "":
		return
	_log("[RADIO] " + line)
	NemesisAdapt.say(r, line, 6.0)


## C68: first hit each encounter that the adaptation soaks gets a bark.
func on_resisted(r: RivalRobot, kind: String) -> void:
	var p := NemesisRoster.get_pilot(r.nemesis_id)
	var line := NemesisAdapt.resist_bark(p, kind) if not p.is_empty() else ""
	if line == "":
		return
	_log("[RADIO] " + line)
	NemesisAdapt.say(r, line, 3.0)


static func _stars(n: int) -> String:
	return "*".repeat(clampi(n, 1, 5))


static func _join_and(names: Array) -> String:
	if names.size() <= 1:
		return "" if names.is_empty() else String(names[0])
	return ", ".join(names.slice(0, names.size() - 1)) + " and " + String(names[-1])


# --------------------------------------------------------------- deaths
func _player() -> Robot:
	var p: Variant = world.get("player") if world else null
	return p as Robot if p is Robot else null


func _on_player_damaged(_slot: String, attacker: Robot) -> void:
	if attacker != null and is_instance_valid(attacker) and attacker != _player():
		last_attacker = attacker
		last_attacker_time = _now


func _on_rival_damaged(_slot: String, attacker: Robot, r: RivalRobot) -> void:
	_last_hit_player[r] = attacker != null and attacker == _player()


func _on_rival_died(rr: Robot) -> void:
	var r := rr as RivalRobot
	if r == null:
		return
	var p := NemesisRoster.get_pilot(r.nemesis_id)
	if p.is_empty():
		return
	_put_stolen_in_wreck(r, p)
	if bool(_last_hit_player.get(r, false)):
		var res := NemesisRoster.on_killed_by_player(p, rng, {"kind": r.last_hit_kind, "slot": r.last_hit_slot})
		var cs := String(p["callsign"])
		if bool(res["was_nemesis"]):
			pending_bounty += int(res["bounty"])
			_log("NEMESIS DOWN: %s. %d Cr bounty paid on extract. Strip the wreck for your parts." % [cs, int(res["bounty"])])
			_log(NemesisRoster.taunt("defeat", p))
			report_bits.append("%s destroyed (rank %d, %d Cr)" % [cs, int(res["rank"]), int(res["bounty"])])
			if world.has_method("_banner"):
				world.call("_banner", "NEMESIS DESTROYED\n%s · %d Cr on extract" % [cs.to_upper(), int(res["bounty"])], 3.0)
		if bool(res["retired"]):
			_log("%s has been beaten %d times and retires from the Red Yard." % [cs, int(p["defeats"])])
			report_bits.append("%s retired" % cs)
		elif bool(res["revenge"]):
			_log("%s will remember this." % cs)
			report_bits.append("%s swore revenge" % cs)
	else:
		NemesisRoster.on_killed_by_other(p)
	_last_hit_player.erase(r)


## Each stolen part instance is recovered exactly once. One cut off intact
## in the fight already dropped as a pickup carrying the instance (Robot.
## _destroy_part consumes it from detach_instances), so it is skipped here.
## The rest go in the wreck: the fitted salvage entry gets the instance, and
## a stolen part blown to scrap is added as a pocket entry.
func _put_stolen_in_wreck(r: RivalRobot, p: Dictionary) -> void:
	var lo := NemesisRoster.loadout_for(p)
	var insts: Dictionary = lo["instances"]
	for slot in insts:
		var inst: Dictionary = (insts[slot] as Dictionary).duplicate(true)
		if r.parts.has(slot) and bool(r.parts[slot].get("destroyed", false)) and not r.detach_instances.has(slot):
			continue  # detached intact: the pickup holds this instance
		var placed := false
		for e in r.salvage:
			var entry := e as Dictionary
			if String(entry.get("slot", "")) == slot and String(entry.get("id", "")) == String(inst["id"]):
				entry["instance"] = inst
				placed = true
				break
		if not placed:
			r.salvage.append({"slot": "pocket", "id": String(inst["id"]), "instance": inst})


# -------------------------------------------------------------- run end
## Called by DeployWorld.end_run before GameState.finish_run: if a roster
## rival killed the player in the Red Yard, remember the best lost part
## instance (highest tier, then condition) for them to take.
func before_finish(extracted: bool, lost: Array, zone: String) -> void:
	kill = {}
	if extracted or zone != "red":
		return
	var k := last_attacker as RivalRobot
	if k == null or not is_instance_valid(k) or k.nemesis_id == "" or _now - last_attacker_time > KILLER_WINDOW:
		return
	var best := {}
	var best_score := -1.0
	for e in lost:
		var slot := String(e.get("slot", ""))
		var inst := GameState.get_instance(String(GameState.equipped.get(slot, "")))
		if inst.is_empty() or String(inst.get("id", "")) != String(e.get("id", "")):
			continue
		var score := int(PartDB.get_part(String(inst["id"])).get("tier", 0)) * 10.0 + float(inst.get("condition", 1.0))
		if score > best_score:
			best_score = score
			best = inst.duplicate(true)
			best["slot"] = slot
	kill = {"pilot_id": k.nemesis_id, "stolen": best}


## Called by DeployWorld.end_run after GameState.finish_run: commits the
## kill, pays the bounty on extract, adds the Nemesis line to LAST RUN and
## saves.
func after_finish(extracted: bool) -> String:
	if not kill.is_empty():
		var p := NemesisRoster.get_pilot(String(kill["pilot_id"]))
		var stolen: Dictionary = kill["stolen"]
		NemesisRoster.on_killed_player(p, stolen, GameState.runs)
		NewsWire.note_nemesis_kill(p)  # C96: the hub ticker leads with this kill
		var pname := PartDB.part_name(String(stolen.get("id", ""))) if not stolen.is_empty() else ""
		var bit := "%s killed you and is now your nemesis (rank %d)" % [p["callsign"], int(p["rank"])]
		if pname != "":
			bit += ", taking your %s" % pname
		report_bits.append(bit)
		_log(NemesisRoster.taunt("kill", p, pname))
	var line := ""
	if pending_bounty > 0:
		if extracted:
			var hub := get_node_or_null("/root/HubState")
			if hub and hub.has_method("change"):
				hub.call("change", "credits", pending_bounty, "nemesis_bounty")
			report_bits.append("bounty paid: %d Cr" % pending_bounty)
		else:
			report_bits.append("bounty forfeited (%d Cr): you didn't make it out" % pending_bounty)
	if not report_bits.is_empty():
		line = " Nemesis: %s." % "; ".join(report_bits)
		GameState.last_report += line
	GameState.save_game()
	return line


func _log(text: String) -> void:
	if text != "" and world and world.has_method("log_msg"):
		world.log_msg(text)
