class_name MissionRun
extends Node
## Mission objectives inside a raid (Missions, scripts/missions/missions.gd).
## For every tracked mission on this map it resolves the current step
## against this raid's world (MissionPlaces), spawns its objective (a
## MissionSite, or a named elite for destroy steps), checks it a few times a
## second, advances the mission and moves on to the next step live.
##
## Run rules:
##   * reach / scan / plant / destroy / survive steps bank as soon as they
##     are done (a later death doesn't undo them);
##   * a recovered item only counts once you extract with it: if the link is
##     severed, the mission goes back to its recover step;
##   * extract steps finish at run end (zone "red": from the Red Yard);
##   * rewards are paid at run end, after the haul is banked (pay_pending).
##
## DeployWorld hooks (marked "# missions:"):
##   MissionRun.attach(self)                 end of _ready (after RunTracker)
##   MissionRun.run_ended(self, extracted)   in end_run, after finish_run
## RaidEvents.markers() appends MissionRun.markers(tree) (minimap + compass
## markers, the same hook RepairLinks uses). MissionTracker is the HUD panel
## (its own CanvasLayer, mirrors the Hud's visibility; hud.gd untouched).

const GROUP := "mission_run"
const TICK := 0.2
const COL := MissionSite.COL
const ELITE_COL := Color(1.0, 0.55, 0.35)
const TOGGLE_ACTION := "missions_toggle"

var world: Node
var map_id: String = ""
var info: Dictionary = {}
var rng := RandomNumberGenerator.new()
## One entry per tracked mission on this map:
## {id, step0, step, place: {pos, name, zone}, site, target, scan_t, survive_t, carrying: Array}
var entries: Array = []
var tracker: MissionTracker
var report: Array[String] = []    # finished-step lines for the debrief
var finished: bool = false
var _t: float = 0.0


# ---------------------------------------------------------------- hooks
static func attach(w: Node) -> MissionRun:
	var r := MissionRun.new()
	r.name = "MissionRun"
	r.world = w
	w.add_child(r)
	r.setup()
	return r


static func find(n: Node) -> MissionRun:
	if n == null or not n.is_inside_tree():
		return null
	return n.get_tree().get_first_node_in_group(GROUP) as MissionRun


## Settles the run. Safe when no MissionRun exists. Returns the lines added
## to the LAST RUN report.
static func run_ended(w: Node, extracted: bool) -> Array[String]:
	var r := find(w)
	var out: Array[String] = []
	if r:
		out = r.finish(extracted)
	else:
		for l in Missions.pay_pending():
			out.append(l)
	if not out.is_empty():
		var gs := w.get_node_or_null("/root/GameState") if w and w.is_inside_tree() else null
		if gs:
			gs.set("last_report", String(gs.get("last_report")) + " Missions: " + "; ".join(out) + ".")
			gs.call("save_game")
	return out


static func ensure_action() -> void:
	if not InputMap.has_action(TOGGLE_ACTION):
		InputMap.add_action(TOGGLE_ACTION)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_J   # free: see Settings.RESERVED_KEYS
	for ev in InputMap.action_get_events(TOGGLE_ACTION):
		if ev is InputEventKey and (ev as InputEventKey).physical_keycode == KEY_J:
			return
	InputMap.action_add_event(TOGGLE_ACTION, key)


# ---------------------------------------------------------------- setup
func _ready() -> void:
	add_to_group(GROUP)


func setup() -> void:
	ensure_action()
	map_id = String(world.get("map_id")) if world.get("map_id") != null else ""
	var wi: Variant = world.get("world_info")
	info = wi if wi is Dictionary else {}
	var wr: Variant = world.get("rng")
	rng.seed = hash(map_id) ^ (int((wr as RandomNumberGenerator).seed) if wr is RandomNumberGenerator else 7)
	for id in Missions.tracked_on(map_id):
		_drop_stale_items(String(id))
		var e := {"id": String(id), "step0": Missions.step_index(String(id)), "carrying": []}
		entries.append(e)
		_start_step(e)
	var hud: Variant = world.get("hud")
	if hud is CanvasLayer:
		# Own layer above the tactical map (layer 2) so the expanded list
		# can sit beside the map; it follows the HUD's visibility and hides
		# under the HUD's inventory / loot screens (MissionTracker).
		var layer := CanvasLayer.new()
		layer.name = "MissionLayer"
		layer.layer = 3
		add_child(layer)
		tracker = MissionTracker.new()
		tracker.name = "MissionTracker"
		tracker.run = self
		tracker.hud = hud
		layer.add_child(tracker)
	for e in entries:
		_log("Mission: %s · %s" % [Missions.mission(e["id"]).get("title", ""), step_text(e)])


## A new run starts with empty hands: if the mission sits past a recover
## step with no extract since (the last run was cut short by a crash or a
## closed game), it goes back to that recover step.
static func _drop_stale_items(id: String) -> void:
	var st := Missions.steps(id)
	for i in range(Missions.step_index(id) - 1, Missions.banked_step(id) - 1, -1):
		var k := String(st[i].get("kind", ""))
		if k == "extract":
			return
		if k == "recover":
			Missions.set_step(id, i)
			return


func _start_step(e: Dictionary) -> void:
	_clear_step(e)
	var id := String(e["id"])
	e["step"] = Missions.step_index(id)
	var s := Missions.current_step(id)
	e["scan_t"] = 0.0
	e["survive_t"] = Missions.step_time(id)
	e["place"] = {}
	if s.is_empty():
		return
	var k := String(s.get("kind", ""))
	if k == "extract" or (k == "survive" and String(s.get("where", "")) == "red"):
		return
	var deep := k in ["recover", "plant", "destroy"]
	var place := MissionPlaces.resolve(info, map_id, s.get("at", []), rng, deep)
	e["place"] = place
	var pos: Vector3 = place["pos"]
	var short := String(s.get("item", s.get("target", Missions.mission(id).get("title", ""))))
	match k:
		"recover":
			e["site"] = _site("cache", short, pos, 2.0, float(s.get("hold", 2.5)), e)
		"plant":
			e["site"] = _site("beacon", "Beacon socket", pos, 2.0, float(s.get("hold", 3.0)), e)
		"reach", "scan", "survive":
			e["site"] = _site("marker", String(place["name"]), pos, radius_of(s), 0.0, e)
		"destroy":
			e["target"] = _spawn_target(s, pos)
			e["had_target"] = e["target"] != null


func _site(kind: String, text: String, pos: Vector3, radius: float, hold: float, e: Dictionary) -> MissionSite:
	var site := MissionSite.create(kind, text, radius, hold)
	world.add_child(site)
	site.global_position = Vector3(pos.x, WorldGen.surface_at(pos), pos.z)  # relief-aware: not under a hill
	site.used.connect(_on_site_used.bind(e))
	return site


static func radius_of(s: Dictionary) -> float:
	match String(s.get("kind", "")):
		"scan": return float(s.get("radius", 14.0))
		"survive": return float(s.get("radius", 40.0))
	return float(s.get("radius", 18.0))


## The named elite: one extra bot, spawned asleep-safe through the enemy
## director so it gets the usual AI, LOD and loot. Density stays put: only
## one target per tracked destroy step, and only while it is the current step.
func _spawn_target(s: Dictionary, pos: Vector3) -> Robot:
	var dir: Variant = world.get("director")
	var type := String(s.get("type", "brute"))
	if not PartDB.enemy_types.has(type):
		type = "brute"
	if not (dir is EnemyDirector) or not (dir as EnemyDirector).has_method("_make_enemy"):
		return null
	var d := dir as EnemyDirector
	var zone := MapDB.zone_at(map_id, pos)
	var e: EnemyRobot = d._make_enemy(type, {"name": String(s.get("target", "Elite")), "health_mult": float(PartDB.enemy_types[type].get("health_mult", 1.0)) * float(s.get("health_mult", 1.6))}, zone, pos)
	if e == null:
		return null
	e.set_meta("mission", true)
	if e.name_tag:
		e.name_tag.text = "TARGET: %s" % String(s.get("target", "Elite"))
		e.name_tag.modulate = ELITE_COL
		e.name_tag.font_size = 54
	EventFx.ground_ring(e, 1.8, ELITE_COL, 0.25)
	if world.has_method("_tag_robot"):
		world.call("_tag_robot", e)
	return e


func _clear_step(e: Dictionary) -> void:
	var site: Variant = e.get("site")
	if site is Node and is_instance_valid(site) and not (site as MissionSite).done:
		(site as Node).queue_free()
	e["site"] = null
	e["target"] = null
	e["had_target"] = false


# ---------------------------------------------------------------- frame
func _process(delta: float) -> void:
	if finished or entries.is_empty():
		return
	if world.get("run_over") == true:
		return
	_t -= delta
	if _t > 0.0:
		return
	var dt := TICK - _t
	_t = TICK
	var p := _player()
	if p == null:
		return
	for e in entries.duplicate():
		_tick_entry(e, p, dt)


func _tick_entry(e: Dictionary, p: Node3D, dt: float) -> void:
	var id := String(e["id"])
	if Missions.is_done(id):
		return
	var s := Missions.current_step(id)
	var k := String(s.get("kind", ""))
	var place: Dictionary = e.get("place", {})
	var near := false
	if place.has("pos"):
		var pos: Vector3 = place["pos"]
		near = Vector2(p.global_position.x - pos.x, p.global_position.z - pos.z).length() <= radius_of(s)
	match k:
		"reach":
			if near:
				_step_done(e)
		"scan":
			if near:
				e["scan_t"] = float(e["scan_t"]) + dt
				if float(e["scan_t"]) >= float(s.get("seconds", 6)):
					_step_done(e)
		"survive":
			var inside := near
			if String(s.get("where", "")) == "red":
				inside = String(world.get("player_zone")) == "red"
			if inside:
				e["survive_t"] = float(e["survive_t"]) + dt
				Missions.add_step_time(id, dt)
				if float(e["survive_t"]) >= float(s.get("seconds", 60)):
					_step_done(e)
		"destroy":
			if bool(e.get("had_target", false)):
				var t: Variant = e.get("target")
				if not is_instance_valid(t) or bool((t as Robot).dead):
					_step_done(e)   # the target is down (or gone): the mark is off the board
			elif not place.is_empty() and near:
				_step_done(e)   # no director to spawn one (bare test worlds): reaching the spot counts


func _on_site_used(e: Dictionary) -> void:
	var s := Missions.current_step(String(e["id"]))
	if String(s.get("kind", "")) == "recover":
		(e["carrying"] as Array).append(String(s.get("item", "item")))
		_banner("RECOVERED\n%s · extract with it" % String(s.get("item", "item")))
	_step_done(e)


## Finishes the entry's current step (same for tests: simulate events by
## calling this). Returns true when that finished the mission.
func _step_done(e: Dictionary) -> bool:
	var id := String(e["id"])
	var s := Missions.current_step(id)
	var m := Missions.mission(id)
	var line := "%s: %s" % [String(m.get("title", id)), Missions.step_text(s, String((e.get("place", {}) as Dictionary).get("name", "")))]
	var site: Variant = e.get("site")
	if site is MissionSite and is_instance_valid(site):
		(site as MissionSite).mark_done()
		e["site"] = null
	var complete := Missions.advance(id)
	report.append(line)
	if complete:
		_log("MISSION COMPLETE: %s. Rewards paid when the run ends: %s" % [m.get("title", id), Missions.reward_text(m)])
		_banner("MISSION COMPLETE\n%s" % String(m.get("title", id)))
		entries.erase(e)
		return true
	_log("Mission step done: %s. Next: %s" % [line, Missions.step_text(Missions.current_step(id))])
	if String(s.get("kind", "")) != "recover":
		_banner("OBJECTIVE DONE\n%s" % Missions.step_text(s, String((e.get("place", {}) as Dictionary).get("name", ""))))
	_start_step(e)
	return false


# -------------------------------------------------------------- run end
func finish(extracted: bool) -> Array[String]:
	if finished:
		return []
	finished = true
	var out: Array[String] = []
	var zone := "outer"
	var p := _player()
	if p and world.has_method("run_zone"):
		zone = String(world.call("run_zone", p.global_position))
	for e in entries.duplicate():
		var id := String(e["id"])
		if Missions.is_done(id):
			continue
		var s := Missions.current_step(id)
		if extracted and String(s.get("kind", "")) == "extract" and (String(s.get("zone", "")) != "red" or zone == "red"):
			_step_done(e)
			if not Missions.is_done(id):
				Missions.bank_steps(id)
			continue
		if extracted and String(s.get("kind", "")) != "extract":
			# Out with the item while a later step (reach, scan, plant ...) is
			# still open: the recovered item stays banked for the next raid.
			Missions.bank_steps(id)
		elif extracted:
			# The extract step wants the Red Yard and you left from the Outer
			# Yard: the recovered item stays behind. Say so instead of
			# quietly rolling the mission back at the next drop.
			_lose_carried(e, out, "this step needs a Red Yard extract")
		else:
			# A severed link drops what you carried: back to the recover step.
			_lose_carried(e, out, "")
	for l in Missions.pay_pending():
		out.append("COMPLETE " + l)
	Missions._save()
	return out


## Sends mission `e` back to its recover step when this run recovered an item
## (a recover step between where the run began and where the mission is now).
func _lose_carried(e: Dictionary, out: Array[String], why: String) -> void:
	var id := String(e["id"])
	var st := Missions.steps(id)
	for i in range(int(e["step0"]), Missions.step_index(id)):
		if String(st[i].get("kind", "")) == "recover":
			Missions.set_step(id, i)
			var title := String(Missions.mission(id).get("title", id))
			var item := String(st[i].get("item", "item"))
			out.append("%s: lost the %s" % [title, item] if why == "" else "%s: the %s stays behind (%s)" % [title, item, why])
			break


# ---------------------------------------------------------------- views
## Current objective text for an entry (HUD, briefing, log).
func step_text(e: Dictionary) -> String:
	var id := String(e["id"])
	var s := Missions.current_step(id)
	var t := Missions.step_text(s, String((e.get("place", {}) as Dictionary).get("name", "")))
	match String(s.get("kind", "")):
		"scan":
			t += " · %d%%" % int(clampf(float(e.get("scan_t", 0.0)) / float(s.get("seconds", 6)), 0.0, 1.0) * 100.0)
		"survive":
			var left := maxf(0.0, float(s.get("seconds", 60)) - float(e.get("survive_t", 0.0)))
			t += " · %d:%02d left" % [int(left) / 60, int(left) % 60]
	return t


## Metres from the player to the entry's objective (-1 when it has none).
func distance(e: Dictionary) -> int:
	var p := _player()
	var pos: Variant = objective_pos(e)
	if p == null or pos == null:
		return -1
	return int(Vector2(p.global_position.x - pos.x, p.global_position.z - pos.z).length())


func objective_pos(e: Dictionary) -> Variant:
	var t: Variant = e.get("target")
	if bool(e.get("had_target", false)) and is_instance_valid(t) and not bool((t as Robot).dead):
		return (t as Node3D).global_position
	var place: Dictionary = e.get("place", {})
	return place.get("pos", null)


## Minimap / compass markers for every live objective (RaidEvents hook).
static func markers(tree: SceneTree) -> Array:
	var r := tree.get_first_node_in_group(GROUP) as MissionRun if tree else null
	if r == null or r.finished:
		return []
	var out: Array = []
	for e in r.entries:
		var pos: Variant = r.objective_pos(e)
		if pos == null:
			continue
		var s := Missions.current_step(String(e["id"]))
		var k := String(s.get("kind", ""))
		var m := {"pos": Vector2(pos.x, pos.z), "color": COL, "pin": true,
			"label": "MISSION: " + String(s.get("item", s.get("target", (e.get("place", {}) as Dictionary).get("name", "")))).to_upper()}
		match k:
			"destroy":
				m["kind"] = "bounty"
				m["color"] = ELITE_COL
			"recover", "plant":
				m["kind"] = "drop"
			_:
				m["kind"] = "mission"
				m["radius"] = radius_of(s)
		out.append(m)
	return out


## The briefing row (C99 visor) for the missions tracked on this map.
static func briefing_row(map_id: String) -> Dictionary:
	var lines: Array[String] = []
	for id in Missions.tracked_on(map_id):
		lines.append("%s · %s" % [String(Missions.mission(String(id)).get("title", id)), Missions.step_text(Missions.current_step(String(id)))])
	var other := Missions.tracked().size() - lines.size()
	return {"key": "missions", "label": "MISSIONS", "color": COL if not lines.is_empty() else DeployBriefing.DIM,
		"text": "\n".join(lines) if not lines.is_empty() else "No missions tracked here",
		"sub": ("%d more tracked on other maps" % other) if other > 0 else ("" if not lines.is_empty() else "Pick some on the MISSIONS screen in the mech bay")}


# --------------------------------------------------------------- helpers
func _player() -> Node3D:
	var p: Variant = world.get("player") if world else null
	return p as Node3D if p is Node3D and is_instance_valid(p) else null


func _log(t: String) -> void:
	if world and world.has_method("log_msg"):
		world.call("log_msg", t)


func _banner(t: String) -> void:
	if world and world.has_method("_banner"):
		world.call("_banner", t, 3.0)
