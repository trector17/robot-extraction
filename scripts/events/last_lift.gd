class_name LastLiftEvent
extends RaidEvent
## C63 (H8): the Last Lift. A late-run event only (RaidEventDB.late_schedule),
## timed to land around when the raid clock closes the last Outer Yard
## beacon. An emergency lift drops on an open spot in the Outer Yard just
## south of the Red Yard wall: inbound for inbound_seconds (flare smoke and
## a pinned map marker), then it holds open for open_seconds and leaves for
## good. It gives Outer Yard pilots one last way out that isn't a one-way
## Red Yard gate, at a price: the landing is loud (alert_on_land, a loot
## noise pull) and drops guards rogue bots on the pad.
## The exit itself is an ExtractPoint opened by RaidEvents.open_event_exit,
## so the pad, hold ring, lift chip and minimap work like any other lift.

const COL := Color(0.35, 1.0, 0.75)
const HULL := Color(0.78, 0.8, 0.74)
const DARK := Color(0.16, 0.17, 0.19)
const HAZARD := Color(1.0, 0.72, 0.12)
const DROP_HEIGHT := 90.0

var pad: ExtractPoint
var inbound: float = 30.0
var open_for: float = 80.0
var landed: bool = false
var boarded: bool = false
var departed: bool = false
var guards: Array = []
var lander: Node3D
var _flames: Array = []
var _smoke: CPUParticles3D


func begin() -> bool:
	inbound = float(cfg.get("inbound_seconds", 30))
	open_for = float(cfg.get("open_seconds", 80))
	if director and director.has_method("exit_fits") and not director.call("exit_fits", inbound + float(cfg.get("min_clock_seconds", 45))):
		return false  # too little raid left to land and be boarded
	var spot: Variant = pick_spot(world_info(), map_id(), rng, RaidEventDB.range2(cfg.get("wall_band", [12, 70]), Vector2(12, 70)), director.avoid_list() if director else [])
	if spot == null:
		return false
	site = spot
	position = site
	if director == null or not director.has_method("open_event_exit"):
		return false
	pad = director.call("open_event_exit", site, "last_lift", "Last Lift", inbound, open_for)
	if pad == null:
		return false
	pad.opened.connect(_on_landed)
	pad.closed.connect(_on_left)
	_build()
	banner("LAST LIFT INBOUND\n%s · lands in %ds" % [place_name(site), int(inbound)], 3.5)
	log_msg("Emergency Last Lift inbound to %s, by the Red Yard wall. Lands in %ds, holds %ds, then it's gone. The landing will be loud." % [place_name(site), int(inbound), int(open_for)])
	return true


## An open Outer Yard spot in a band just south of the Red Yard wall
## (band = metres from the wall). Falls back to the open Outer Yard spots
## nearest the wall. null when the map has no Outer Yard spots at all.
static func pick_spot(wi: Dictionary, p_map_id: String, r: RandomNumberGenerator, band: Vector2, avoid: Array = []) -> Variant:
	var spots := RaidEventDB.open_spots(wi, p_map_id, "outer", 5.0, avoid)
	if spots.is_empty():
		spots = RaidEventDB.open_spots(wi, p_map_id, "outer", 5.0)
	if spots.is_empty():
		return null
	var red: Dictionary = MapDB.zone(p_map_id, "red").get("bounds", {})
	if red.is_empty():
		return spots[r.randi() % spots.size()]
	var wall_z := float((red["z"] as Array)[1])
	var in_band: Array = spots.filter(func(p: Vector3) -> bool: return p.z >= wall_z + band.x and p.z <= wall_z + band.y)
	if not in_band.is_empty():
		return in_band[r.randi() % in_band.size()]
	var by_wall := spots.duplicate()
	by_wall.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.z < b.z)
	return by_wall[r.randi() % mini(4, by_wall.size())]


# ------------------------------------------------------------ visuals
## A boxy emergency lander: hull with hazard trim, cockpit glass, four legs
## with foot pads, four thruster bells, a cargo ramp; plus landing-light
## posts and flare smoke on the ground while it is inbound. The pad's own
## ExtractPoint label shows the name and the countdown.
func _build() -> void:
	for i in 4:
		var a := TAU * i / 4.0 + PI / 4.0
		var post := Node3D.new()
		post.position = Vector3(cos(a), 0, sin(a)) * (MapDB.extract_radius() + 1.2)
		add_child(post)
		RobotBuilder.add_rod(post, 0.09, 1.6, Vector3(0, 0.8, 0), Vector3.ZERO, Color(0.42, 0.44, 0.46))
		RobotBuilder.add_box(post, Vector3(0.5, 0.12, 0.5), Vector3(0, 0.06, 0), DARK)
		RobotBuilder.add_glow(post, Vector3(0.22, 0.22, 0.22), Vector3(0, 1.7, 0), COL, 4.0)
	_smoke = EventFx.flare_smoke(self, COL)
	lander = Node3D.new()
	lander.name = "Lander"
	add_child(lander)
	lander.position = Vector3(0, DROP_HEIGHT, 0)
	lander.rotation.y = rng.randf_range(0, TAU)
	# Hull and roof.
	RobotBuilder.add_plate(lander, Vector3(4.2, 2.2, 6.0), Vector3(0, 2.6, 0), HULL, "primary")
	RobotBuilder.add_plate(lander, Vector3(3.6, 0.5, 5.2), Vector3(0, 3.95, 0), HULL.darkened(0.15), "secondary")
	RobotBuilder.add_box(lander, Vector3(4.3, 0.35, 6.1), Vector3(0, 1.45, 0), DARK)
	for sx in [-1.0, 1.0]:
		RobotBuilder.add_glow(lander, Vector3(0.06, 0.16, 5.6), Vector3(sx * 2.13, 2.0, 0), HAZARD, 2.0)
		# Side tanks.
		RobotBuilder.add_rod(lander, 0.45, 4.0, Vector3(sx * 2.45, 2.5, 0.2), Vector3(PI / 2, 0, 0), Color(0.55, 0.57, 0.6))
	# Cockpit glass at the nose (-Z).
	RobotBuilder.add_glow(lander, Vector3(2.6, 0.7, 0.08), Vector3(0, 3.1, -3.02), Color(0.3, 0.75, 0.9), 1.5)
	RobotBuilder.add_box(lander, Vector3(2.9, 0.18, 0.4), Vector3(0, 3.55, -2.95), DARK)
	# Cargo ramp at the tail (+Z), lowered.
	var ramp := RobotBuilder.add_plate(lander, Vector3(2.4, 0.15, 2.6), Vector3(0, 0.85, 3.9), DARK.lightened(0.2), "trim", Vector3(0.5, 0, 0))
	ramp.name = "Ramp"
	# Legs and foot pads.
	for lx in [-1.0, 1.0]:
		for lz in [-1.0, 1.0]:
			RobotBuilder.add_strut(lander, Vector3(lx * 1.8, 1.5, lz * 2.4), Vector3(lx * 2.5, 0.15, lz * 3.0), 0.22, Color(0.35, 0.36, 0.38))
			RobotBuilder.add_box(lander, Vector3(0.8, 0.12, 0.8), Vector3(lx * 2.5, 0.06, lz * 3.0), DARK)
			var bell := RobotBuilder.add_cone(lander, 0.55, 0.3, 0.7, Vector3(lx * 1.3, 1.05, lz * 1.9), Vector3.ZERO, Color(0.3, 0.3, 0.32))
			bell.name = "Bell"
			var flame := RobotBuilder.add_cone(lander, 0.45, 0.05, 2.4, Vector3(lx * 1.3, -0.2, lz * 1.9), Vector3(PI, 0, 0), Color(0.5, 1.0, 0.85), true)
			flame.material_override = EventFx.unshaded(Color(0.55, 1.0, 0.85), 0.8, 4.0)
			_flames.append(flame)
	EventFx.light(lander, COL, 18.0, 3.0, Vector3(0, -0.5, 0))


func _set_flames(on: bool) -> void:
	for f in _flames:
		if is_instance_valid(f):
			(f as Node3D).visible = on


# ------------------------------------------------------------ running
func tick(delta: float) -> void:
	if state != "active":
		return
	age += delta
	if pad == null or not is_instance_valid(pad):
		fail("The Last Lift was lost.")
		return
	if pad.state == "calling" and lander:
		var k := clampf(1.0 - pad.timer / maxf(0.1, inbound), 0.0, 1.0)
		lander.position.y = DROP_HEIGHT * pow(1.0 - k, 2.0)
		lander.rotation.y += delta * 0.25 * (1.0 - k)


## The run ended on a successful extraction (RaidEvents.on_run_end). It
## completes only if the player went out through this pad: stepping on and
## leaving before the hold finishes doesn't count.
func on_extracted() -> void:
	var p := player()
	if state != "active" or pad == null or not is_instance_valid(pad) or p == null:
		return
	if pad.is_open() and pad.contains(p.global_position):
		boarded = true
		complete("Boarded the Last Lift at %s." % place_name(site))


func _on_landed(_pt: ExtractPoint) -> void:
	landed = true
	if lander:
		lander.position.y = 0.0
	_set_flames(false)
	if _smoke:
		_smoke.emitting = false
	EventFx.burst(world, site + Vector3(0, 1.0, 0), Color(0.75, 0.75, 0.7), 50, 9.0, 1.6, 1.4, 0.2)
	if director and director.has_method("_alert"):
		director.call("_alert", float(cfg.get("alert_on_land", 25)), "last lift")
	if world.has_method("on_loot_noise"):
		world.call("on_loot_noise", site, float(cfg.get("noise", 1.0)))
	var types: Array = cfg.get("guard_types", ["patrol"])
	for i in int(cfg.get("guards", 2)):
		var a := TAU * i / maxf(1.0, float(cfg.get("guards", 2))) + rng.randf_range(-0.4, 0.4)
		var at := site + Vector3(cos(a), 0, sin(a)) * rng.randf_range(10.0, 16.0)
		var e := spawn_enemy(String(types[i % types.size()]), at, {"name": "Lift Raider"})
		if e:
			guards.append(e)
			wake(e)
			e.home = site
			e.patrol_route = [site]
	if state == "active":
		banner("LAST LIFT DOWN\n%s · open %ds · every bot heard it" % [place_name(site), int(open_for)], 3.0)
		log_msg("The Last Lift is down at %s. It holds %ds. The landing woke the yard: raiders are closing on the pad." % [place_name(site), int(open_for)])


func _on_left(pt: ExtractPoint) -> void:
	if departed or (pt.state != "idle" and pt.state != "closed"):
		return
	departed = true
	if lander and is_instance_valid(lander) and lander.position.y < 1.0:
		_set_flames(true)
		var tw := lander.create_tween()
		tw.tween_property(lander, "position:y", DROP_HEIGHT, 6.0).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		tw.tween_callback(lander.hide)
	if state == "active":
		fail("The Last Lift left %s without you." % place_name(site))
		log_msg(result_text)


func markers() -> Array:
	if state != "active":
		return []
	# No label: the exit itself is drawn and named on both maps; this pulse
	# just keeps it pinned to the corner map's rim while it is live.
	return [{"pos": Vector2(site.x, site.z), "kind": "drop", "color": COL, "label": "", "pin": true}]


func objective() -> String:
	if pad == null or not is_instance_valid(pad):
		return ""
	if pad.state == "calling":
		return "LAST LIFT to %s: lands in %s (%dm)" % [place_name(site), time_left_text(pad.timer), int(dist_to_player(site))]
	if pad.is_open():
		return "LAST LIFT OPEN at %s: %s left (%dm)" % [place_name(site), time_left_text(pad.timer), int(dist_to_player(site))]
	return ""
