class_name GateManifest
extends RefCounted
## C64 (improvements H9): the Red Yard gate manifest. A board at every gate
## (Outer Yard side) letters who is inside, what is going on and what a death
## past the gate would cost, so the pilot decides with the facts in front of
## them. DeployWorld re-letters it every REFRESH seconds through
## RedGate.set_manifest; the stake line is HaulValue.gate_line (junk-aware).

const REFRESH := 1.0      # seconds between re-letters
const MAX_RIVALS := 4     # names listed; more show as "+N more"
const MAX_EVENTS := 3


## Rivals alive inside the Red Yard: [{name, personality, jackpot}], by name.
static func rivals_inside(tree: SceneTree, map_id: String) -> Array:
	var out: Array = []
	if tree == null:
		return out
	for n in tree.get_nodes_in_group("rivals"):
		var r := n as RivalRobot
		if r == null or not is_instance_valid(r) or r.is_queued_for_deletion() or r.dead or not r.is_inside_tree():
			continue
		if MapDB.zone_at(map_id, r.global_position) != "red":
			continue
		out.append({"name": r.display_name, "personality": r.personality, "jackpot": r.jackpot})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a["name"]) < String(b["name"]))
	return out


## Active raid events: [{name, zone}].
static func active_events(events: RaidEvents) -> Array:
	var out: Array = []
	if events == null or not is_instance_valid(events):
		return out
	for e in events.active_events():
		var ev := e as RaidEvent
		out.append({"name": ev.display_name, "zone": ev.zone})
	return out


## The board text. Pure: rivals/events as rivals_inside/active_events give
## them, stake as HaulValue.gate_line gives it.
static func text(rivals: Array, events: Array, stake: String) -> String:
	var lines: Array = ["RED YARD MANIFEST"]
	if rivals.is_empty():
		lines.append("RIVALS INSIDE: NONE YET")
		lines.append("more pilots link in as the run goes on")
	else:
		lines.append("RIVALS INSIDE: %d" % rivals.size())
		for i in mini(rivals.size(), MAX_RIVALS):
			var r: Dictionary = rivals[i]
			var tag := String(r.get("personality", ""))
			if bool(r.get("jackpot", false)):
				tag += (", " if tag != "" else "") + "JACKPOT"
			lines.append("%s%s" % [String(r.get("name", "?")).to_upper(), " (%s)" % tag if tag != "" else ""])
		if rivals.size() > MAX_RIVALS:
			lines.append("+%d more" % (rivals.size() - MAX_RIVALS))
	if events.is_empty():
		lines.append("EVENTS: NONE ACTIVE")
	else:
		var names: Array = []
		for i in mini(events.size(), MAX_EVENTS):
			var e: Dictionary = events[i]
			names.append("%s (%s)" % [String(e.get("name", "?")).to_upper(), "inside" if String(e.get("zone", "")) == "red" else "Outer Yard"])
		lines.append("EVENTS: " + " · ".join(names))
	if stake != "":
		lines.append(stake.replace(" (", "\n(").to_upper())
	return "\n".join(lines)


## The board text for a live deploy (DeployWorld or a stand-in with
## map_id, player, events, junk_run).
static func for_world(world: Node) -> String:
	var map_id := String(world.get("map_id"))
	var p: Variant = world.get("player")
	var stake := HaulValue.gate_line(map_id, p as PlayerRobot if p is PlayerRobot else null, bool(world.get("junk_run")))
	var ev: Variant = world.get("events")
	return text(rivals_inside(world.get_tree(), map_id), active_events(ev as RaidEvents if ev is RaidEvents else null), stake)
