class_name SupplyDropEvent
extends RaidEvent
## A cargo pod falls on a smoke trail to an open spot and fires a flare.
## Rogue bots nearby come to look; Red Yard rival pilots converge on it.
## Hold E for open_seconds (taking damage resets it) to crack it: loot is
## rolled with the loot roller at the zone's tier cap + tier_bump. If nobody
## opens it within claim_seconds it fizzles, and a rival pilot camping it
## for rival_claim_seconds takes the haul into its own cargo.

const POD_COLOR := Color(0.85, 0.55, 0.15)
const FLARE_COLOR := Color(1.0, 0.25, 0.15)
const RIVAL_CLAIM_RADIUS := 6.0  # a rival this close to the pod is camping it

var phase: String = "falling"   # falling | landed | opened
var fall_t: float = 0.0
var fall_seconds: float = 7.0
var fall_height: float = 140.0
var open_progress: float = 0.0
var claim_left: float = 240.0
var rival_camp: float = 0.0
var opened_by_player: bool = false
var pod: Node3D
var _body: StaticBody3D
var _trail: CPUParticles3D
var _flare: Node3D
var _label: Label3D
var _lid: Node3D
var _light: OmniLight3D


func begin() -> bool:
	fall_seconds = float(cfg.get("fall_seconds", 7.0))
	fall_height = float(cfg.get("fall_height", 140.0))
	claim_left = float(cfg.get("claim_seconds", 240))
	var spots := RaidEventDB.open_spots(world_info(), map_id(), zone, 5.0, director.avoid_list() if director else [])
	if spots.is_empty():
		spots = RaidEventDB.open_spots(world_info(), map_id(), "", 5.0)
	if spots.is_empty():
		return false
	site = spots[rng.randi() % spots.size()]
	_build_pod()
	position = site
	pod.position = Vector3(0, fall_height, 0)
	banner("SUPPLY DROP INBOUND\n%s" % place_name(site), 3.5)
	log_msg("Supply drop inbound over %s. Rogue bots and rival pilots will want it too." % place_name(site))
	return true


func _build_pod() -> void:
	pod = Node3D.new()
	pod.name = "Pod"
	add_child(pod)
	var dark := Color(0.2, 0.21, 0.23)
	var hull := Color(0.86, 0.5, 0.12)
	RobotBuilder.add_box(pod, Vector3(2.2, 1.7, 2.2), Vector3(0, 0.95, 0), hull)
	RobotBuilder.add_box(pod, Vector3(2.3, 0.3, 2.3), Vector3(0, 0.15, 0), dark)
	RobotBuilder.add_box(pod, Vector3(2.3, 0.22, 2.3), Vector3(0, 1.75, 0), dark)
	for sx in [-1, 1]:
		RobotBuilder.add_box(pod, Vector3(0.1, 1.2, 1.4), Vector3(sx * 1.12, 0.95, 0), dark)
		RobotBuilder.add_box(pod, Vector3(1.4, 1.2, 0.1), Vector3(0, 0.95, sx * 1.12), dark)
		RobotBuilder.add_box(pod, Vector3(0.06, 0.9, 0.12), Vector3(sx * 1.18, 0.95, 0), Color(1.0, 0.9, 0.5), true)
		RobotBuilder.add_box(pod, Vector3(0.12, 0.9, 0.06), Vector3(0, 0.95, sx * 1.18), Color(1.0, 0.9, 0.5), true)
	_lid = Node3D.new()
	_lid.position = Vector3(0, 1.86, -1.1)
	pod.add_child(_lid)
	RobotBuilder.add_box(_lid, Vector3(2.0, 0.18, 2.0), Vector3(0, 0.09, 1.1), dark.lightened(0.15))
	RobotBuilder.add_box(_lid, Vector3(0.6, 0.14, 0.6), Vector3(0, 0.24, 1.1), FLARE_COLOR, true)
	# Retro burn under the pod while falling.
	var burn := Node3D.new()
	burn.name = "Burn"
	pod.add_child(burn)
	var flame := RobotBuilder.add_cone(burn, 0.9, 0.05, 2.6, Vector3(0, -1.3, 0), Vector3(PI, 0, 0), Color(1.0, 0.6, 0.15))
	flame.material_override = EventFx.unshaded(Color(1.0, 0.6, 0.2), 0.85, 4.0)
	EventFx.light(burn, Color(1.0, 0.55, 0.2), 16.0, 4.0, Vector3(0, -1.0, 0))
	# Drogue chute while falling.
	var chute := Node3D.new()
	chute.name = "Chute"
	chute.position = Vector3(0, 5.5, 0)
	pod.add_child(chute)
	var cm := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 2.6
	sm.height = 2.2
	sm.is_hemisphere = true
	cm.mesh = sm
	cm.material_override = EventFx.unshaded(Color(1.0, 0.45, 0.1), 0.9, 1.2)
	chute.add_child(cm)
	for a in 4:
		var ang := a * TAU / 4.0 + PI / 4.0
		RobotBuilder.add_strut(chute, Vector3(0, 1.6 - chute.position.y, 0), Vector3(cos(ang) * 2.4, 0, sin(ang) * 2.4), 0.04, Color(0.9, 0.9, 0.85))
	_trail = EventFx.smoke_trail(pod)
	_trail.position = Vector3(0, 0.4, 0)
	_light = EventFx.light(pod, FLARE_COLOR, 14.0, 3.0, Vector3(0, 2.5, 0))
	_label = EventFx.label(self, "SUPPLY DROP", Color(1.0, 0.75, 0.3), 4.2, 56, 220.0)
	_label.visible = false
	add_to_group("event_interactables")


func tick(delta: float) -> void:
	if state != "active":
		return
	age += delta
	match phase:
		"falling":
			fall_t += delta
			var k := clampf(fall_t / fall_seconds, 0.0, 1.0)
			pod.position = Vector3(sin(k * 9.0) * (1.0 - k) * 2.0, fall_height * (1.0 - k) * (1.0 - k * 0.15), 0)
			pod.rotation.y += delta * 0.6 * (1.0 - k)
			if k >= 1.0:
				_land()
		"landed":
			claim_left -= delta
			_update_rival_claim(delta)
			if claim_left <= 0.0 and state == "active":
				if dist_to_player(site) < 40.0:
					claim_left = 20.0  # the player is right there: keep it alive
				else:
					_fizzle()


func _land() -> void:
	phase = "landed"
	pod.position = Vector3.ZERO
	pod.rotation = Vector3(0, pod.rotation.y, 0)
	for nm in ["Chute", "Burn"]:
		var n := pod.get_node_or_null(nm)
		if n:
			n.queue_free()
	_trail.emitting = false
	_body = StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(2.0, 1.6, 2.0)
	cs.shape = bs
	cs.position = Vector3(0, 0.8, 0)
	_body.add_child(cs)
	add_child(_body)
	EventFx.burst(world, site + Vector3(0, 0.5, 0), Color(0.6, 0.55, 0.45), 50, 10.0, 2.4, 1.6, 0.2)
	_flare = Node3D.new()
	_flare.name = "Flare"
	_flare.position = Vector3(2.4, 0, 1.8)
	add_child(_flare)
	EventFx.flare_smoke(_flare, FLARE_COLOR)
	EventFx.beam(_flare, FLARE_COLOR, 70.0, 0.35, 0.3)
	RobotBuilder.add_cylinder(_flare, 0.08, 0.5, Vector3(0, 0.25, 0), Vector3.ZERO, FLARE_COLOR)
	EventFx.light(_flare, FLARE_COLOR, 12.0, 2.5, Vector3(0, 1.0, 0))
	_label.visible = true
	_label.text = "SUPPLY DROP\nHold E to open"
	log_msg("Supply drop down at %s. Hold [E] on the pod to crack it." % place_name(site))
	_converge()


## Rogue bots near the pod come to look; rival pilots in the same zone head
## for it (they ambush the spot like an extract flare).
func _converge() -> void:
	var radius := float(cfg.get("converge_radius", 110))
	var hold := claim_left
	for e in get_tree().get_nodes_in_group("enemies"):
		var en := e as EnemyRobot
		if en == null or en.dead or en is RivalRobot:
			continue
		if en.global_position.distance_to(site) < radius:
			en.investigate(site + Vector3(rng.randf_range(-4, 4), 0, rng.randf_range(-4, 4)), 30.0)
	for r in get_tree().get_nodes_in_group("rivals"):
		var rv := r as RivalRobot
		if rv == null or rv.dead:
			continue
		if MapDB.zone_at(map_id(), rv.global_position) == zone:
			# Camp right beside the pod (inside RIVAL_CLAIM_RADIUS) so the
			# rival can actually crack it, not 12-18 m out like an extract.
			rv.ambush(site, hold, 2.4, RIVAL_CLAIM_RADIUS - 2.6)  # + 2.5 m arrive radius


func _update_rival_claim(delta: float) -> void:
	var camping: RivalRobot = null
	for r in get_tree().get_nodes_in_group("rivals"):
		var rv := r as RivalRobot
		if rv and not rv.dead and Vector2(rv.global_position.x - site.x, rv.global_position.z - site.z).length() < RIVAL_CLAIM_RADIUS:
			camping = rv
			break
	if camping == null or open_progress > 0.0:
		rival_camp = maxf(0.0, rival_camp - delta)
		return
	rival_camp += delta
	if rival_camp >= float(cfg.get("rival_claim_seconds", 9.0)):
		var drops := roll_drops()
		var n := 0
		for d in drops:
			if String(d.get("kind", "")) == "part" and camping.has_method("_add_cargo"):
				var inst: Dictionary = d["instance"]
				camping.call("_add_cargo", String(inst.get("id", "")), inst)
				n += 1
		_open_visual()
		fail("Rival %s cracked the supply drop (%d parts). Its wreck would hold them." % [camping.display_name, n])
		log_msg(result_text)


func _fizzle() -> void:
	_label.text = "SUPPLY DROP\n(stripped)"
	_open_visual()
	fail("The supply drop at %s was stripped by scavengers." % place_name(site))
	log_msg(result_text)


func roll_drops() -> Array:
	var cap := Loot.zone_cap(map_id(), zone) + int(cfg.get("tier_bump", 1))
	cap = clampi(cap, 1, maxi(1, Loot.tier_count() - 1))
	var out: Array = []
	var table := String(cfg.get("table", "c_crate"))
	for i in int(cfg.get("rolls", 3)):
		out.append_array(Loot.roll(table, rng, map_id(), zone, cap))
	if rng.randf() < float(cfg.get("crate_chance", 0.4)):
		var ct := RaidEventDB.range2(cfg.get("crate_tier", [1, 2]), Vector2(1, 2))
		out.append({"kind": "crate", "tier": rng.randi_range(int(ct.x), int(ct.y))})
	return Loot._merge(out)


func _open_visual() -> void:
	phase = "opened"
	if _lid:
		var tw := create_tween()
		tw.tween_property(_lid, "rotation:x", -1.9, 0.6).set_trans(Tween.TRANS_BACK)
	if _flare:
		_flare.queue_free()
		_flare = null
	if _light:
		_light.light_energy = 0.8
	remove_from_group("event_interactables")


# ------------------------------------------------ interaction (EventInteract)
func ev_can_interact(_p: Robot) -> bool:
	return state == "active" and phase == "landed"


func ev_position() -> Vector3:
	return site


func ev_range() -> float:
	return 3.4


func ev_hold_time() -> float:
	return float(cfg.get("open_seconds", 6.0))


func ev_prompt(progress: float) -> String:
	if phase != "landed" or state != "active":
		return ""
	if progress > 0.0:
		return "Cracking supply drop... %d%%" % int(minf(progress / ev_hold_time(), 1.0) * 100.0)
	return "Hold [E] to crack the supply drop (%ds)" % int(ev_hold_time())


func ev_progress(p: float) -> void:
	open_progress = p


func ev_interact(p: Robot) -> void:
	if state != "active":
		return
	opened_by_player = true
	var drops := roll_drops()
	_open_visual()
	_label.text = "SUPPLY DROP\n(opened)"
	EventFx.burst(world, site + Vector3(0, 1.6, 0), Color(1.0, 0.8, 0.3), 30, 6.0, 0.5, 1.0, 0.8)
	if p is PlayerRobot:
		# The pod's cargo goes into a lootable cache at the pod: it opens in
		# the loot window (searched item by item) and whatever doesn't fit in
		# the bag stays inside to take later. Nothing spills on the ground.
		var bag := LootContainer.create("duffel", map_id(), zone, rng.randi() | 1)
		bag.display_name = "Supply Drop"
		bag.prefill(drops)
		world.add_child(bag)
		bag.global_position = site + Vector3(-1.8, 0, 1.4)
		var pl := p as PlayerRobot
		if pl.loot_interact != null:
			pl.loot_interact.open_or_take(bag)
		else:
			bag.keep_leftovers(LootInteract.give_drops(pl, bag.complete_search(), bag))
	complete("Supply drop cracked at %s." % place_name(site))
	log_msg("Supply drop cracked! Bumped-tier loot inside.")


func markers() -> Array:
	if state != "active":
		return []
	return [{"pos": Vector2(site.x, site.z), "kind": "drop", "color": Color(1.0, 0.55, 0.15),
		"label": "SUPPLY DROP" if phase == "landed" else "DROP INBOUND", "pin": true}]


func objective() -> String:
	if phase == "falling":
		return "SUPPLY DROP inbound: %s (%dm)" % [place_name(site), int(dist_to_player(site))]
	return "SUPPLY DROP at %s (%dm) · %s" % [place_name(site), int(dist_to_player(site)), time_left_text(claim_left)]
