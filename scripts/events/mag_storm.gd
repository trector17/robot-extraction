class_name MagStormEvent
extends RaidEvent
## Magnetic Storm / Salvage Surge: a timed storm cell over a district.
## Inside it every wreck's salvage (parts and loose Scrap) is doubled, the
## minimap scanner is jammed and lightning strikes hit at random. Lasts
## `duration` seconds wherever the player is; the player completes it by
## stripping a surged wreck or by riding the storm out inside the cell.

const COL := Color(0.55, 0.45, 1.0)

var radius: float = 48.0
var duration: float = 150.0
var left: float = 150.0
var strike_left: float = 4.0
var strikes: int = 0
var surged: Array = []          # wrecks whose salvage was doubled
var player_entered: bool = false
var player_stripped: bool = false
var _scan_t: float = 0.0
var _sparks: CPUParticles3D
var _was_inside: bool = false


func begin() -> bool:
	radius = float(cfg.get("radius", 48))
	duration = float(cfg.get("duration", 150))
	left = duration
	var ds := RaidEventDB.districts(world_info(), zone)
	if ds.is_empty():
		ds = RaidEventDB.districts(world_info())
	if ds.is_empty():
		return false
	var d: Dictionary = ds[rng.randi() % ds.size()]
	site = (d["center"] as Vector3) + Vector3(rng.randf_range(-12, 12), 0, rng.randf_range(-12, 12))
	position = site
	_build()
	var iv := RaidEventDB.range2(cfg.get("strike_interval", [2.5, 6.0]), Vector2(2.5, 6))
	strike_left = rng.randf_range(iv.x, iv.y)
	banner("MAGNETIC STORM\nSalvage surge over %s" % place_name(site), 3.5)
	log_msg("Magnetic storm over %s for %ds: wreck salvage doubled inside, scanner jammed, lightning strikes." % [place_name(site), int(duration)])
	return true


func _build() -> void:
	EventFx.dome(self, radius, radius * 0.55, COL, 0.07)
	EventFx.ground_ring(self, radius, COL, 0.9)
	_sparks = CPUParticles3D.new()
	_sparks.amount = 160
	_sparks.lifetime = 3.0
	_sparks.local_coords = false
	var q := QuadMesh.new()
	q.size = Vector2(0.35, 0.35)
	var m := EventFx.unshaded(Color(0.75, 0.7, 1.0), 0.9, 4.0)
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	q.material = m
	_sparks.mesh = q
	_sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_sparks.emission_box_extents = Vector3(radius * 0.8, 6.0, radius * 0.8)
	_sparks.position = Vector3(0, 7, 0)
	_sparks.direction = Vector3(1, 0.2, 0)
	_sparks.spread = 60.0
	_sparks.gravity = Vector3.ZERO
	_sparks.initial_velocity_min = 3.0
	_sparks.initial_velocity_max = 8.0
	_sparks.orbit_velocity_min = 0.05
	_sparks.orbit_velocity_max = 0.15
	add_child(_sparks)
	var lab := EventFx.label(self, "MAGNETIC STORM\nSALVAGE x%d" % int(cfg.get("salvage_mult", 2)), Color(0.8, 0.75, 1.0), radius * 0.55 + 3.0, 96, 400.0)
	lab.pixel_size = 0.03
	EventFx.light(self, COL, radius * 0.8, 1.2, Vector3(0, 10, 0))


func contains(p: Vector3) -> bool:
	return Vector2(p.x - site.x, p.z - site.z).length() <= radius


func tick(delta: float) -> void:
	if state != "active":
		return
	age += delta
	left -= delta
	var inside := contains(player_pos())
	if inside:
		player_entered = true
		if not _was_inside:
			banner("INSIDE THE STORM\nScanner jammed · salvage x%d" % int(cfg.get("salvage_mult", 2)), 2.5)
	_was_inside = inside
	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = 0.5
		_surge_wrecks()
		_check_stripped()
	strike_left -= delta
	if strike_left <= 0.0:
		var iv := RaidEventDB.range2(cfg.get("strike_interval", [2.5, 6.0]), Vector2(2.5, 6))
		strike_left = rng.randf_range(iv.x, iv.y)
		var a := rng.randf_range(0, TAU)
		var r := sqrt(rng.randf()) * radius * 0.95
		strike(site + Vector3(cos(a) * r, 0, sin(a) * r))
	if left <= 0.0:
		_end()


## A lightning strike: damages robots in strike_radius, visual only near
## the player (cheap when far).
func strike(pos: Vector3) -> void:
	strikes += 1
	var sr := float(cfg.get("strike_radius", 5.0))
	var dmg := float(cfg.get("strike_damage", 28))
	if dist_to_player(pos) < 220.0:
		EventFx.bolt(world, pos, Color(0.7, 0.65, 1.0), rng)
	for r in get_tree().get_nodes_in_group("robots"):
		var robot := r as Robot
		if robot == null or robot.dead or not is_instance_valid(robot):
			continue
		var d := Vector2(robot.global_position.x - pos.x, robot.global_position.z - pos.z).length()
		if d < sr:
			if robot is PlayerRobot:
				robot.set_meta(RunEndScreen.CAUSE_META, "Mag storm strike")  # C27: named on the debrief
			robot.take_hit("chassis", dmg * (1.0 - d / sr * 0.5), "energy", null)
			if robot == player():
				log_msg("Storm strike! Chassis fried.")


## Doubles the salvage of every wreck inside the cell (once per wreck).
func _surge_wrecks() -> void:
	var mult := maxi(1, int(cfg.get("salvage_mult", 2)))
	for w in get_tree().get_nodes_in_group("wrecks"):
		var wreck := w as Robot
		if wreck == null or wreck.team == "player" or wreck.has_meta("surged") or not contains(wreck.global_position):
			continue
		surge(wreck, mult)


func surge(wreck: Robot, mult: int) -> void:
	wreck.set_meta("surged", true)
	var extra: Array = []
	for i in mult - 1:
		for e in wreck.salvage:
			var copy: Dictionary = (e as Dictionary).duplicate(true)
			copy["slot"] = "pocket"   # surge copies have no body part to hide
			if bool(copy.get("wrecked", false)):
				copy["instance"] = Robot.wrecked_part_instance(String(copy["id"]))  # wrecked salvage
			elif copy.has("instance"):  # part condition: the copy is as worn as the original
				copy["instance"] = Loot.make_instance(String(copy["id"]), rng, float((copy["instance"] as Dictionary).get("condition", 1.0)))
			extra.append(copy)
	wreck.salvage.append_array(extra)
	wreck.salvage_scrap *= mult
	wreck.set_meta("surge_count", wreck.salvage.size())
	surged.append(wreck)
	EventFx.burst(world, wreck.global_position + Vector3(0, 1, 0), COL, 24, 5.0, 0.4, 1.0, 0.8)


func _check_stripped() -> void:
	for w in surged:
		if is_instance_valid(w) and (w as Robot).salvage.size() < int((w as Robot).get_meta("surge_count", 0)):
			if dist_to_player((w as Robot).global_position) < 8.0:
				player_stripped = true


func _end() -> void:
	if _sparks:
		_sparks.emitting = false
	if player_stripped or (player_entered and contains(player_pos())):
		complete("Rode out the magnetic storm over %s (%d strikes)." % [place_name(site), strikes])
	else:
		fail("The magnetic storm over %s blew out." % place_name(site))
	log_msg("The magnetic storm is passing. Scanner restored.")
	var tw := create_tween()
	tw.tween_property(self, "scale", Vector3(1, 0.01, 1), 2.0)
	tw.tween_callback(hide)


func scanner_mult_at(pos: Vector2) -> float:
	if state != "active":
		return 1.0
	if Vector2(site.x, site.z).distance_to(pos) <= radius:
		return float(cfg.get("scanner_mult", 0.12))
	return 1.0


func markers() -> Array:
	if state != "active":
		return []
	return [{"pos": Vector2(site.x, site.z), "kind": "storm", "color": COL, "label": "MAG STORM", "radius": radius, "pin": true}]


func objective() -> String:
	return "MAG STORM at %s: salvage x%d · %s" % [place_name(site), int(cfg.get("salvage_mult", 2)), time_left_text(left)]
