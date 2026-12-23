class_name RaidEvents
extends Node
## Live raid events director. Schedules 2-4 timed world events per run from
## the run seed (data/events.json), places hackable terminals across the
## map's districts, runs the hacking minigame and hands out terminal rewards.
## Announces on the HUD banner and log, feeds markers to the minimap and
## tactical map, jams the scanner inside storms, pays bounties on extract
## and adds an "Events" line to the LAST RUN report.
##
## Usage (DeployWorld, after the EnemyDirector exists):
##   events = RaidEvents.new(); add_child(events); events.setup(self, map_id, seed)
## World contract (all optional except player/world_info): player, map_id,
## world_info, director, run_over, log_msg(), _banner(), add_alert().
##
## Events: supply_drop, hauler_convoy, mag_storm, bounty_mark, lockdown_vault,
## last_lift (C63: late-run only). C63 also adds late-run slots
## (RaidEventDB.late_schedule) and event exits (open_event_exit).
## (scripts/events/*.gd, base class RaidEvent).

signal event_started(event: RaidEvent)
signal event_resolved(event: RaidEvent, success: bool)
signal hack_finished(terminal: HackTerminal, success: bool, reason: String)

const EVENT_SCRIPTS := {
	"supply_drop": preload("res://scripts/events/supply_drop.gd"),
	"hauler_convoy": preload("res://scripts/events/hauler_convoy.gd"),
	"mag_storm": preload("res://scripts/events/mag_storm.gd"),
	"bounty_mark": preload("res://scripts/events/bounty_mark.gd"),
	"lockdown_vault": preload("res://scripts/events/lockdown_vault.gd"),
	"last_lift": preload("res://scripts/events/last_lift.gd"),  # C63
}
const TERMINAL_MAP_RANGE := 70.0

## Tests set this before a DeployWorld is built to pin the run seed.
static var force_seed: int = 0

var world: Node3D
var map_id: String = ""
var run_seed: int = 0
var elapsed: float = 0.0
var time_scale: float = 1.0
var auto_schedule: bool = true
var schedule: Array = []        # [{id, zone, start, index, started}]
var late_schedule: Array = []   # C63: late-run slots [{id, zone, start, index, late, started}]
var event_exits: Array = []     # C63: ExtractPoints opened by events (Last Lift, Wreck Lift)
var events: Array = []          # every RaidEvent started this run
var terminals: Array = []       # HackTerminal
var revealed: Array = []        # [{pos: Vector3, until: float, crate: bool, node: Node3D}]
var terminals_hacked: int = 0
var interact: EventInteract
var overlay: HackOverlay
var hacking: HackTerminal = null
var report_line: String = ""
var _layer: CanvasLayer
var _hack_player: PlayerRobot = null
var courier: CourierUplink = null   # C59: the live Courier Uplink channel
var courier_shipped: Array = []     # C59: names shipped home this run


func setup(p_world: Node3D, p_map_id: String, p_seed: int) -> void:
	world = p_world
	map_id = p_map_id
	run_seed = force_seed if force_seed != 0 else p_seed
	schedule = RaidEventDB.schedule(run_seed, map_id)
	for s in schedule:
		s["started"] = false
	late_schedule = RaidEventDB.late_schedule(run_seed, map_id, schedule)  # C63
	for s in late_schedule:
		s["started"] = false
	var plan := TerminalPlacer.plan(_world_info(), map_id, run_seed ^ 0x5eed, avoid_list())
	for t in TerminalPlacer.spawn(world, plan, self):
		register_terminal(t)
	var p := _player()
	if p and p is PlayerRobot:
		interact = EventInteract.new()
		interact.name = "EventInteract"
		p.add_child(interact)
	_layer = CanvasLayer.new()
	_layer.layer = 3
	add_child(_layer)
	overlay = HackOverlay.new()
	overlay.name = "HackOverlay"
	_layer.add_child(overlay)
	overlay.finished.connect(_on_hack_finished)
	overlay.missed.connect(_on_hack_missed)


func register_terminal(t: HackTerminal) -> void:
	if not terminals.has(t):
		terminals.append(t)
		t.director = self


# ------------------------------------------------------------------ frame
func _process(delta: float) -> void:
	if world == null or _run_over():
		if hacking and overlay:
			overlay.interrupt("run over")
		return
	elapsed += delta * time_scale
	if auto_schedule:
		for s in schedule:
			if not bool(s["started"]) and elapsed >= float(s["start"]):
				s["started"] = true
				start_event(String(s["id"]), String(s["zone"]), int(s["index"]))
		_tick_late_schedule()  # C63
	for e in events:
		if is_instance_valid(e) and (e as RaidEvent).is_active():
			(e as RaidEvent).tick(delta)
	if not revealed.is_empty():
		revealed = revealed.filter(func(r) -> bool: return float(r["until"]) > elapsed and _reveal_still_loot(r))


## A surveyed spot stays on the map only while there is still something to
## take: the container was not emptied or removed, the crate not picked up.
static func _reveal_still_loot(r: Dictionary) -> bool:
	if not r.has("node"):
		return true
	var n: Variant = r["node"]
	if not is_instance_valid(n):  # freed or removed (a freed object can read back as null)
		return false
	if bool(r.get("crate", false)):
		return not bool((n as Object).get("carried"))
	return not (n as Object).has_method("has_loot") or bool((n as Object).call("has_loot"))


## Starts an event right now. zone "" picks one from the event's weights.
## Returns null if the event cannot run on this map.
func start_event(id: String, zone: String = "", index: int = -1, late: bool = false) -> RaidEvent:
	if not EVENT_SCRIPTS.has(id):
		push_warning("RaidEvents: unknown event '%s'" % id)
		return null
	var cfg := RaidEventDB.event_cfg(id)
	var idx := index if index >= 0 else events.size() + 100
	var erng := RandomNumberGenerator.new()
	erng.seed = hash([run_seed, id, idx])
	if zone == "":
		zone = RaidEventDB.weighted_key(RaidEventDB.zone_weights(id, map_id), erng)
		if zone == "":
			zone = "outer"
	var ev: RaidEvent = EVENT_SCRIPTS[id].new()
	ev.setup(id, cfg, zone, self, world, hash([run_seed, id, idx, "ev"]))
	ev.late_run = late  # C63
	world.add_child(ev)
	if not ev.begin():
		ev.queue_free()
		return null
	events.append(ev)
	ev.resolved.connect(_on_event_resolved)
	event_started.emit(ev)
	return ev


func _on_event_resolved(ev: RaidEvent, success: bool) -> void:
	event_resolved.emit(ev, success)


func active_events() -> Array:
	return events.filter(func(e) -> bool: return is_instance_valid(e) and (e as RaidEvent).is_active())


func completed_events() -> Array:
	var out: Array = []
	for e in events:
		if is_instance_valid(e) and (e as RaidEvent).state == "completed":
			out.append(e)
	return out


func find_event(id: String) -> RaidEvent:
	for e in events:
		if is_instance_valid(e) and (e as RaidEvent).id == id:
			return e
	return null


## Spots events should keep away from: spawn, extracts, other event sites.
const LOCKED_DOOR_CLEARANCE := 8.0


func avoid_list() -> Array:
	var out: Array = []
	var cfg := MapDB.get_map(map_id)
	if cfg.has("spawn"):
		out.append({"pos": MapDB.v3(cfg["spawn"]), "radius": 45.0})
	for e in MapDB.extracts(map_id):
		out.append({"pos": MapDB.v3(e["pos"]), "radius": 22.0})
	for e in events:
		if is_instance_valid(e):
			out.append({"pos": (e as RaidEvent).site, "radius": 40.0})
	# Keep terminals (and the Courier Uplink) clear of locked-room doors, so a
	# console never steals Interact from a sealed door: door range 3.6 m plus
	# terminal range 2.8 m, with margin. Rooms spawn before terminals.
	if is_inside_tree():
		for r in get_tree().get_nodes_in_group(LockedRoom.GROUP):
			for dp in (r as LockedRoom).building.get("doors", []):
				out.append({"pos": dp as Vector3, "radius": LOCKED_DOOR_CLEARANCE})
	return out


# ------------------------------------------------------------ hacking
func is_hacking() -> bool:
	return hacking != null


func start_hack(t: HackTerminal) -> bool:
	var p := _player() as PlayerRobot
	if p == null or hacking != null or t.state != "ready":
		return false
	hacking = t
	_hack_player = p
	p.controls_enabled = false
	p.release_all_weapons()
	if not p.damaged.is_connected(_on_player_damaged_while_hacking):
		p.damaged.connect(_on_player_damaged_while_hacking)
	overlay.begin(RaidEventDB.hack_cfg(), t.seed_value + terminals_hacked * 7919, t.display_name, t.color)
	log_msg("Jacked into %s. Lock the lit cells. Taking damage breaks the link." % t.display_name)
	return true


func _on_player_damaged_while_hacking(_slot: String, _attacker: Robot) -> void:
	if hacking and overlay.active:
		overlay.interrupt("damage")


func _on_hack_missed(count: int) -> void:
	var hc := RaidEventDB.hack_cfg()
	_alert(float(hc.get("miss_alert", 6.0)), "hack trace")
	if hacking:
		log_msg("Trace spike! (%d/%d) Alert rising." % [count, overlay.max_misses])


func _on_hack_finished(success: bool, reason: String) -> void:
	var t := hacking
	hacking = null
	var p := _hack_player
	_hack_player = null
	if p and is_instance_valid(p):
		if p.damaged.is_connected(_on_player_damaged_while_hacking):
			p.damaged.disconnect(_on_player_damaged_while_hacking)
		if not _run_over():
			p.controls_enabled = true
	if t == null or not is_instance_valid(t):
		return
	var hc := RaidEventDB.hack_cfg()
	if success:
		terminals_hacked += 1
		t.set_state("done")
		_reward(t)
	elif reason in ["traced", "timeout"]:
		t.set_state("locked", float(hc.get("lockout_seconds", 25.0)))
		_alert(float(hc.get("fail_alert", 14.0)), "hack failed")
		log_msg("Hack failed: %s locked you out for %ds. Every bot nearby heard the alarm." % [t.display_name, int(hc.get("lockout_seconds", 25))])
		if world.has_method("on_loot_noise"):
			world.call("on_loot_noise", t.global_position, 0.6)
	elif reason == "damage":
		log_msg("Link broken: taking damage interrupted the hack.")
	else:
		log_msg("Hack aborted.")
	hack_finished.emit(t, success, reason)


func _reward(t: HackTerminal) -> void:
	var info := RaidEventDB.terminal_type(t.terminal_type)
	var at := t.global_position
	match t.terminal_type:
		"scanner":
			var rr := float(info.get("reveal_radius", 80))
			var until := elapsed + float(info.get("reveal_seconds", 90))
			var nc := 0
			var nk := 0
			for n in get_tree().get_nodes_in_group("loot_containers"):
				var c := n as Node3D
				if c and c.global_position.distance_to(at) < rr and (not c.has_method("has_loot") or c.call("has_loot")):
					revealed.append({"pos": c.global_position, "until": until, "crate": false, "node": c})
					nc += 1
			for n in get_tree().get_nodes_in_group("locked_crates"):
				var k := n as Node3D
				if k and k.global_position.distance_to(at) < rr and not bool(k.get("carried")):
					revealed.append({"pos": k.global_position, "until": until, "crate": true, "node": k})
					nk += 1
			banner("SURVEY COMPLETE\n%d containers · %d crates marked" % [nc, nk], 2.5)
			log_msg("Survey uplink: %d containers and %d locked crates marked on your map for %ds." % [nc, nk, int(info.get("reveal_seconds", 90))])
		"override":
			var rr := float(info.get("radius", 45))
			var secs := float(info.get("disable_seconds", 10))
			var n := 0
			for e in get_tree().get_nodes_in_group("enemies"):
				var en := e as EnemyRobot
				if en == null or en.dead or en is RivalRobot or en.global_position.distance_to(at) > rr:
					continue
				en.shutdown_timer = maxf(en.shutdown_timer, secs)
				en.release_all_weapons()
				EventFx.burst(world, en.global_position + Vector3(0, en.chest_height, 0), Color(1.0, 0.85, 0.3), 18, 4.0, 0.3, 0.8, 0.6)
				n += 1
			banner("OVERRIDE SENT\n%d bots shut down for %ds" % [n, int(secs)], 2.5)
			log_msg("Override: %d rogue bots within %dm shut down for %d seconds." % [n, int(rr), int(secs)])
		"beacon":
			var best: ExtractPoint = null
			var bd := INF
			for n in get_tree().get_nodes_in_group("extracts"):
				var pt := n as ExtractPoint
				if pt and pt.mode == "call_in" and pt.state != "open":
					var d := pt.global_position.distance_to(at)
					if d < bd:
						bd = d
						best = pt
			if best:
				var secs := float(info.get("call_seconds", 20))
				best.state = "calling"
				best.timer = minf(best.timer, secs) if best.timer > 0.0 and best.caller != null else secs
				best.caller = _player()
				if best.has_method("_refresh"):
					best.call("_refresh")
				banner("LIFT CALLED QUIETLY\n%s opens in %ds" % [best.display_name, int(best.timer)], 3.0)
				log_msg("Lift beacon spoofed: %s opens in %ds. No flare, no alert." % [best.display_name, int(best.timer)])
			else:
				log_msg("Lift beacon: no lift to call.")
		"cache":
			var kind := String(info.get("container", "safe"))
			var c := LootContainer.create(kind, map_id, t.zone, t.seed_value)
			c.display_name = "Terminal Cache"
			c.search_time = 0.5
			world.add_child(c)
			var side := t.global_transform.basis.x
			c.global_position = at + side * 1.4
			c.global_position.y = 0.0
			EventFx.burst(world, c.global_position + Vector3(0, 0.8, 0), t.color, 20, 4.0, 0.4, 0.8, 0.8)
			log_msg("Cache lock released: a %s popped open beside the terminal." % kind.replace("_", " "))
		"vault":
			log_msg("Vault lock released.")
		"courier":
			_start_courier(t)


# ------------------------------------------------------------ courier (C59)
## A won hack on a Courier Uplink starts the shipping channel.
func _start_courier(t: HackTerminal) -> void:
	var p := _player() as PlayerRobot
	var why := CourierUplink.block_reason(self, p)
	var cu := CourierUplink.new()
	cu.name = "CourierUplink"
	if why != "" or not cu.begin(self, t, p):
		cu.free()
		t.set_state("ready")
		t.add_to_group("event_interactables")
		log_msg(why if why != "" else "Courier Uplink: nothing in the bag to ship.")
		return
	# A won hack marks terminals done: the uplink stays live until it ships.
	t.state = "ready"
	t.add_to_group("event_interactables")
	add_child(cu)
	courier = cu
	cu.finished.connect(_on_courier_finished)
	var c := CourierUplink.cfg()
	banner("COURIER UPLINK ONLINE\nShipping %s home · hold within %dm for %ds" % [cu.pick_name, int(cu.radius()), int(cu.seconds())], 3.5)
	log_msg("Courier Uplink: paid %d Scrap. Shipping %s home. The dish is loud: every bot nearby heard it. Stay within %dm for %ds." % [int(c.get("scrap_cost", 15)), cu.pick_name, int(cu.radius()), int(cu.seconds())])


func _on_courier_finished(ok: bool, what: String) -> void:
	if ok:
		courier_shipped.append(what)
		banner("SHIPPED HOME\n%s is safe in your stash" % what, 3.0)
		log_msg("Courier Uplink: %s shipped home. It's in your stash even if the link is severed." % what)
	else:
		log_msg("Courier Uplink dropped (%s). Nothing was shipped; the fee is gone." % what)
		banner("UPLINK DROPPED\n%s" % what.capitalize(), 2.5)
	if courier and is_instance_valid(courier):
		courier.queue_free()
	courier = null


# ------------------------------------------------------------ map hooks
## Called by the Minimap (events: hook) on both the corner map and the
## tactical map.
func draw_minimap(c: CanvasItem, to_screen: Callable, ppm: float, clip: Rect2, full: bool) -> void:
	EventMarkers.draw(c, markers(full), to_screen, ppm, clip, full, elapsed, ThemeDB.fallback_font)


func markers(full: bool = true) -> Array:
	var out: Array = []
	var pp := _player_pos()
	for r in revealed:
		var p: Vector3 = r["pos"]
		out.append({"pos": Vector2(p.x, p.z), "kind": "reveal", "color": Color(1.0, 0.75, 0.3) if r.get("crate", false) else Color(0.45, 1.0, 1.0)})
	for t in terminals:
		if not is_instance_valid(t):
			continue
		var term := t as HackTerminal
		var p := Vector2(term.global_position.x, term.global_position.z)
		if term.terminal_type == "courier":
			# C59: always on both maps (pinned to the corner map's rim) until it ships.
			if term.state != "done" and (courier == null or courier.terminal != term):
				out.append({"pos": p, "kind": "uplink", "color": term.color, "label": "COURIER UPLINK", "pin": true})
			continue
		if term.state == "done" or (not full and p.distance_to(pp) > TERMINAL_MAP_RANGE and term.terminal_type != "vault"):
			continue
		out.append({"pos": p, "kind": "terminal", "color": term.color, "label": term.display_name, "pin": term.terminal_type == "vault"})
	if courier and is_instance_valid(courier):
		out.append_array(courier.markers())
	for e in events:
		if is_instance_valid(e):
			out.append_array((e as RaidEvent).markers())
	out.append_array(RepairLinks.markers(get_tree()) if is_inside_tree() else [])  # repair links
	out.append_array(MissionRun.markers(get_tree()) if is_inside_tree() else [])  # missions: objective markers (minimap + compass)
	return out


## Scanner multiplier from active events at a world xz (storm jamming).
func scanner_mult_at(pos: Vector2) -> float:
	var m := 1.0
	for e in events:
		if is_instance_valid(e) and (e as RaidEvent).is_active():
			m = minf(m, (e as RaidEvent).scanner_mult_at(pos))
	return m


## Lines for the HUD objective box (up to two active events).
func objective_lines() -> Array:
	var out: Array = []
	for e in active_events():
		var s := (e as RaidEvent).objective()
		if s != "":
			out.append(s)
		if out.size() >= 2:
			break
	if courier and is_instance_valid(courier):
		var cl := courier.objective()
		if cl != "":
			out.push_front(cl)
	if hacking:
		out.append("HACKING %s" % hacking.display_name.to_upper())
	return out


# ------------------------------------------------------------ run end
## Called by DeployWorld right after GameState.finish_run. Pays bounties on
## extract (HubState ledger) and appends the events line to LAST RUN.
func on_run_end(extracted: bool) -> String:
	if hacking and overlay:
		overlay.interrupt("run over")
	if courier and is_instance_valid(courier):
		courier._drop("run over")
	if extracted:  # C63: an event that resolves on extracting (Last Lift) settles first
		for e in events:
			if is_instance_valid(e) and (e as RaidEvent).state == "active" and e.has_method("on_extracted"):
				e.call("on_extracted")
	var started := events.size()
	var done: Array[String] = []
	var bounty := 0
	for e in events:
		if not is_instance_valid(e):
			continue
		var ev := e as RaidEvent
		if ev.state == "completed":
			done.append(ev.display_name)
		if ev.has_method("payout"):
			bounty += int(ev.call("payout"))
	var line := ""
	if started > 0 or terminals_hacked > 0:
		line = " Events: %d of %d completed" % [done.size(), started]
		if not done.is_empty():
			line += " (%s)" % ", ".join(done)
		line += "."
		if terminals_hacked > 0:
			line += " Terminals hacked: %d." % terminals_hacked
	if not courier_shipped.is_empty():
		line += " Courier Uplink shipped home: %s (safe whatever happened)." % ", ".join(courier_shipped)
	if bounty > 0:
		if extracted:
			var hub := get_node_or_null("/root/HubState")
			if hub and hub.has_method("change"):
				hub.call("change", "credits", bounty, "bounty")
			line += " Bounty paid: %d Cr." % bounty
		else:
			line += " Bounty forfeited (%d Cr): you didn't make it out." % bounty
	report_line = line
	if line != "" and "last_report" in GameState:
		GameState.last_report += line
		if GameState.has_method("save_game"):
			GameState.save_game()
	return line


# ------------------------------------------------------------ helpers
func log_msg(text: String) -> void:
	if world and world.has_method("log_msg"):
		world.log_msg(text)


func banner(text: String, seconds: float = 3.0) -> void:
	if world and world.has_method("_banner"):
		world.call("_banner", text, seconds)


func _alert(amount: float, reason: String) -> void:
	if world and world.has_method("add_alert"):
		world.add_alert(amount, reason)


func _run_over() -> bool:
	var r: Variant = world.get("run_over") if world else null
	return r != null and bool(r)


func _player() -> Robot:
	var p: Variant = world.get("player") if world else null
	return p if p is Robot and is_instance_valid(p) else null


func _player_pos() -> Vector2:
	var p := _player()
	return Vector2(p.global_position.x, p.global_position.z) if p else Vector2.ZERO


func _world_info() -> Dictionary:
	var wi: Variant = world.get("world_info") if world else null
	return wi if wi is Dictionary else {}


# ------------------------------------------------------------ late run (C63)
## Starts due late-run slots. A slot whose event can't fit before the raid
## clock runs out is dropped quietly.
func _tick_late_schedule() -> void:
	for s in late_schedule:
		if bool(s["started"]) or elapsed < float(s["start"]):
			continue
		s["started"] = true
		start_event(String(s["id"]), String(s["zone"]), int(s["index"]), true)


## Seconds left on the raid clock (INF when the world has none, e.g. tests).
func clock_remaining() -> float:
	var rc: Variant = world.get("raid_clock") if world else null
	if rc is RaidClock and is_instance_valid(rc):
		return (rc as RaidClock).remaining
	return INF


## True when an exit that needs `seconds` before it opens can still be
## reached and held before the raid clock hits 0:00.
func exit_fits(seconds: float) -> bool:
	var hold := float(world.get("hold_seconds")) if world and world.get("hold_seconds") != null else MapDB.extract_hold_seconds()
	return clock_remaining() >= seconds + hold + RaidClock.LIFT_MARGIN


## Opens an event exit at `pos`: a lift that is inbound for `inbound`
## seconds (state "calling", flare on the map), holds open for `open_secs`
## and then goes dark for good. Registered with DeployWorld so the pad,
## minimap and extract hold work like any other exit. Returns null when the
## raid clock can't fit it.
func open_event_exit(pos: Vector3, exit_id: String, exit_name: String, inbound: float, open_secs: float) -> ExtractPoint:
	if world == null or not exit_fits(inbound):
		return null
	var p := ExtractPoint.new()
	p.setup({"id": exit_id, "name": exit_name, "zone": MapDB.zone_at(map_id, pos), "mode": "call_in",
		"call_seconds": inbound, "open_seconds": open_secs, "pos": [pos.x, pos.z]}, MapDB.extract_radius())
	p.set_meta("event_exit", true)
	world.add_child(p)
	p.state = "calling"
	p.timer = maxf(0.1, inbound)
	p._refresh()
	# A spent event lift never comes back (a plain call_in pad would idle
	# and take a new call).
	p.closed.connect(func(pt: ExtractPoint) -> void:
		if pt.state == "idle":
			pt.close_for_good())
	var eps: Variant = world.get("extract_points")
	if eps is Array:
		(eps as Array).append(p)
	event_exits.append(p)
	return p
