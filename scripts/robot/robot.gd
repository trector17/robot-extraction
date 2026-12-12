class_name Robot
extends CharacterBody3D
## Shared robot logic for the player and AI: per-part health
## (location-based damage), heat and overheat shutdown, hitscan/melee
## weapons, and turning into a strippable wreck on death.
##
## Physics layers: 1 = world, 2 = robot bodies, 3 (bit value 4) = part hitboxes.
## Weapon rays test world + hitboxes, so they hit individual parts.

signal part_destroyed(slot: String, intact: bool)
signal damaged(slot: String, attacker: Robot)
signal died(robot: Robot)
## Combat event hooks (mechanics). Emitted on the ATTACKER when one of its
## hits lands, so the HUD, sound and camera can react without polling.
signal hit_landed(target: Robot, slot: String, amount: float, part_destroyed: bool)
## Emitted whenever a weapon actually fires/swings (recoil, muzzle FX, sound,
## and AI hearing).
signal weapon_fired(slot: String, from: Vector3, to: Vector3)

const GRAVITY := 22.0
const OVERHEAT_SHUTDOWN := 3.0
const LEGS_DESTROYED_SPEED := 0.35
const RAY_MASK := 1 | 4
## Damage type strengths from the design doc: kinetic vs armour plating,
## energy vs cores, cutting at joints (arms and locomotion).
const DAMAGE_MULT := {
	"kinetic": {"chassis": 1.2},
	"energy": {"core": 1.3},
	"cutting": {"weapon_l": 1.5, "weapon_r": 1.5, "legs": 1.5},
}
const TracerScript := preload("res://scripts/yard/tracer.gd")

var team: String = "enemy"
var display_name: String = "Bot"
var is_junk: bool = false
var health_mult: float = 1.0
var damage_mult: float = 1.0
var loadout: Dictionary = {}
var stats: Dictionary = {}
var parts: Dictionary = {}     # slot -> {id, data, hp, max_hp, destroyed}
var pivots: Dictionary = {}    # slot -> Node3D (visual group)
var muzzles: Dictionary = {}   # slot -> Node3D
var hitboxes: Array[Area3D] = []
var exclude_rids: Array[RID] = []
var chest_height: float = 1.0
var heat: float = 0.0
var shutdown_timer: float = 0.0
var cooldowns: Dictionary = {"weapon_l": 0.0, "weapon_r": 0.0}
var dead: bool = false
var visual_root: Node3D

# Wreck contents (filled on death)
var salvage: Array = []        # [{slot, id}]
var salvage_scrap: int = 0
var _scrap_from_destroyed: int = 0


## Call before add_child(). Builds visuals, body collider and hitboxes.
## p_instances: optional slot -> owned part instance (condition, stars, ...).
## The player's own build uses GameState's equipped instances by default.
func setup(p_loadout: Dictionary, p_team: String, p_junk: bool = false, p_instances: Variant = null) -> void:
	loadout = p_loadout.duplicate()
	team = p_team
	is_junk = p_junk
	var insts: Dictionary = p_instances if p_instances is Dictionary else (
		GameState.active_instances() if p_team == "player" and not p_junk else {})
	stats = GameState.compute_stats(loadout, insts)
	collision_layer = 2
	collision_mask = 1 | 2

	visual_root = Node3D.new()
	visual_root.name = "Visual"
	add_child(visual_root)
	var info := RobotBuilder.build(visual_root, loadout, team)
	chest_height = float(info["chest_height"])
	muzzles = info["muzzles"]

	var body_size: Vector3 = info["body_size"]
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = body_size
	cs.shape = bs
	cs.position = Vector3(0, body_size.y * 0.5, 0)
	add_child(cs)
	exclude_rids.append(get_rid())

	for slot in PartDB.SLOTS:
		var id := String(loadout.get(slot, ""))
		if id == "" or not info["slots"].has(slot):
			continue
		var data: Dictionary = (stats.get("part_data", {}) as Dictionary).get(slot, PartDB.get_part(id))
		var hp := float(data.get("health", 50)) * health_mult
		parts[slot] = {"id": id, "data": data, "hp": hp, "max_hp": hp, "destroyed": false}
		var s: Dictionary = info["slots"][slot]
		pivots[slot] = s["pivot"]
		var area := Area3D.new()
		area.name = "Hitbox_" + slot
		area.collision_layer = 4
		area.collision_mask = 0
		area.monitoring = false
		var acs := CollisionShape3D.new()
		acs.shape = s["shape"]
		acs.position = s["pos"]
		area.add_child(acs)
		area.set_meta("robot", self)
		area.set_meta("slot", slot)
		add_child(area)
		hitboxes.append(area)
		exclude_rids.append(area.get_rid())


# ------------------------------------------------------------ per-frame core
## Subclasses call this at the start of _physics_process.
func robot_tick(delta: float) -> void:
	for slot in cooldowns:
		cooldowns[slot] = maxf(0.0, float(cooldowns[slot]) - delta)
	var cooling := float(stats.get("cooling", 10.0))
	if shutdown_timer > 0.0:
		shutdown_timer -= delta
		heat = maxf(0.0, heat - cooling * 1.5 * delta)
		if shutdown_timer <= 0.0:
			heat = minf(heat, 40.0)
	else:
		heat = maxf(0.0, heat - cooling * delta)
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	else:
		velocity.y = -0.5


func can_act() -> bool:
	return not dead and shutdown_timer <= 0.0


func move_speed() -> float:
	var s := float(stats.get("speed", 5.0))
	if parts.has("legs") and parts["legs"]["destroyed"]:
		s *= LEGS_DESTROYED_SPEED
	return s


func add_heat(amount: float) -> void:
	if shutdown_timer > 0.0:
		return
	heat += amount
	if heat >= 100.0:
		heat = 100.0
		shutdown_timer = OVERHEAT_SHUTDOWN
		_log("%s OVERHEATED and shut down!" % display_name)


func has_weapon(slot: String) -> bool:
	return parts.has(slot) and not parts[slot]["destroyed"]


func weapon_ready(slot: String) -> bool:
	return can_act() and has_weapon(slot) and float(cooldowns[slot]) <= 0.0


func weapon_data(slot: String) -> Dictionary:
	return parts[slot]["data"] if parts.has(slot) else {}


func chest_point() -> Vector3:
	return global_position + Vector3(0, chest_height, 0)


# ------------------------------------------------------------------ weapons
## Fires the weapon in `slot` toward `aim_point`. Ranged weapons hitscan
## from the muzzle; melee weapons check a short ray from the chest.
func fire_weapon(slot: String, aim_point: Vector3, extra_spread_deg: float = 0.0) -> void:
	if not weapon_ready(slot):
		return
	var w := weapon_data(slot)
	cooldowns[slot] = 1.0 / maxf(0.1, float(w.get("fire_rate", 1.0)))
	add_heat(float(w.get("heat", 0)))
	var melee := String(w.get("kind", "ranged")) == "melee"
	var from: Vector3 = chest_point() if melee else (muzzles[slot] as Node3D).global_position
	var dir := (aim_point - from)
	if dir.length() < 0.01:
		dir = -global_transform.basis.z
	dir = dir.normalized()
	var spread := deg_to_rad(float(w.get("spread", 0)) + extra_spread_deg)
	if spread > 0.0:
		var axis := dir.cross(Vector3.UP)
		if axis.length() < 0.01:
			axis = Vector3.RIGHT
		dir = dir.rotated(axis.normalized(), randf_range(-spread, spread))
		dir = dir.rotated(Vector3.UP, randf_range(-spread, spread))
	var reach := float(w.get("range", 30)) + (1.5 if melee else 0.0)
	var to := from + dir * reach
	var q := PhysicsRayQueryParameters3D.create(from, to, RAY_MASK, exclude_rids)
	q.collide_with_areas = true
	q.collide_with_bodies = true
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var end := to
	if not hit.is_empty():
		end = hit["position"]
		var col: Object = hit["collider"]
		if col is Area3D and col.has_meta("robot"):
			var target: Robot = col.get_meta("robot")
			if target != self and not target.dead and target.team != team:
				target.take_hit(String(col.get_meta("slot")), float(w["damage"]) * damage_mult, String(w["dmg_type"]), self)
	if melee:
		_swing(slot)
	else:
		_spawn_tracer(from, end, String(w.get("dmg_type", "kinetic")))
	weapon_fired.emit(slot, from, end)


func _swing(slot: String) -> void:
	var pv: Node3D = pivots.get(slot)
	if pv == null:
		return
	var base := pv.position
	var tw := create_tween()
	tw.tween_property(pv, "position", base + Vector3(0, 0, -0.5), 0.06)
	tw.tween_property(pv, "position", base, 0.12)


func _spawn_tracer(from: Vector3, to: Vector3, dmg_type: String) -> void:
	var parent := get_parent()
	if parent == null:
		return
	var color := Color(1.0, 0.85, 0.4)
	if dmg_type == "energy":
		color = Color(0.3, 0.9, 1.0)
	var t: Node3D = TracerScript.new()
	t.setup(from, to, color)
	parent.add_child(t)


# ------------------------------------------------------------------- damage
func take_hit(slot: String, amount: float, dmg_type: String, attacker: Robot) -> void:
	if dead:
		return
	if not parts.has(slot) or parts[slot]["destroyed"]:
		slot = "chassis"  # hits on missing parts land on the frame
	if not parts.has(slot):
		return
	var p: Dictionary = parts[slot]
	var mult: float = DAMAGE_MULT.get(dmg_type, {}).get(slot, 1.0)
	var dealt := amount * mult
	p["hp"] = float(p["hp"]) - dealt
	_update_tint(slot)
	damaged.emit(slot, attacker)
	_on_damaged(slot, attacker)
	var broke := float(p["hp"]) <= 0.0
	if broke:
		_destroy_part(slot, dmg_type)
	if attacker and is_instance_valid(attacker):
		attacker.hit_landed.emit(self, slot, dealt, broke)


## Called by controllers when the fire input for `slot` is released.
## Charge-up weapons fire here; ordinary weapons ignore it.
func release_weapon(_slot: String, _aim_point: Vector3) -> void:
	pass


## Hook for subclasses (AI aggro, HUD flashes).
func _on_damaged(_slot: String, _attacker: Robot) -> void:
	pass


func _destroy_part(slot: String, dmg_type: String) -> void:
	var p: Dictionary = parts[slot]
	if p["destroyed"]:
		return
	p["destroyed"] = true
	p["hp"] = 0.0
	var pv: Node3D = pivots.get(slot)
	var junk_part := bool(p["data"].get("junk", false))
	# Cutting damage detaches a part cleanly (intact salvage drops on the
	# ground). Anything else breaks it into scrap.
	var intact := dmg_type == "cutting" and slot != "chassis" and not junk_part
	if slot == "chassis":
		_tint_pivot(pv, 0.75)
	else:
		if pv:
			if not intact:
				_spawn_debris(pv.global_position, (p["data"] as Dictionary))
			pv.visible = false
		# The player's own parts never become salvage: an intact pickup of an
		# equipped part would let the player bank a copy while keeping it.
		if team == "player":
			pass
		elif intact:
			get_tree().call_group("yard", "spawn_part_pickup", String(p["id"]), pv.global_position if pv else global_position)
		elif not junk_part:
			_scrap_from_destroyed += 4 + 3 * int(p["data"].get("tier", 1))
	var verb := "DETACHED intact" if intact else "destroyed"
	_log("%s: %s %s" % [display_name, PartDB.part_name(String(p["id"])), verb])
	part_destroyed.emit(slot, intact)
	if slot == "chassis" or slot == "core":
		die()


func die() -> void:
	if dead:
		return
	dead = true
	velocity = Vector3.ZERO
	for a in hitboxes:
		a.collision_layer = 0
	salvage.clear()
	for slot in PartDB.SLOTS:
		if not parts.has(slot):
			continue
		var p: Dictionary = parts[slot]
		if not p["destroyed"] and not bool(p["data"].get("junk", false)):
			salvage.append({"slot": slot, "id": String(p["id"])})
	salvage_scrap = 8 + _scrap_from_destroyed
	for slot in pivots:
		_tint_pivot(pivots[slot], 0.6)
	if visual_root:
		visual_root.rotation = Vector3(deg_to_rad(randf_range(-8, 8)), 0, deg_to_rad(randf_range(-12, 12)))
	add_to_group("wrecks")
	_log("%s is down. Wreck can be stripped." % display_name)
	died.emit(self)


## Removes the next part from a wreck. Returns its id, or "" if empty.
func strip_next() -> String:
	return String(strip_next_entry().get("id", ""))


## Removes the next salvage entry ({slot, id, optional instance}) from a
## wreck, hiding its part. "pocket" entries (carried loot) have no pivot.
## Returns {} if the wreck is empty.
func strip_next_entry() -> Dictionary:
	if salvage.is_empty():
		return {}
	var entry: Dictionary = salvage.pop_front()
	var pv: Node3D = pivots.get(entry["slot"])
	if pv and entry["slot"] != "chassis":
		pv.visible = false
	return entry


func take_wreck_scrap() -> int:
	var s := salvage_scrap
	salvage_scrap = 0
	return s


# ------------------------------------------------------------------ visuals
func _update_tint(slot: String) -> void:
	var p: Dictionary = parts[slot]
	var ratio := clampf(float(p["hp"]) / maxf(1.0, float(p["max_hp"])), 0.0, 1.0)
	_tint_pivot(pivots.get(slot), (1.0 - ratio) * 0.6)


func _tint_pivot(pv: Node3D, darken: float) -> void:
	if pv == null:
		return
	for child in pv.get_children():
		if child is MeshInstance3D and child.has_meta("base_color"):
			var m: StandardMaterial3D = child.material_override
			var base: Color = child.get_meta("base_color")
			m.albedo_color = base.darkened(darken)
			if m.emission_enabled:
				m.emission_energy_multiplier = 2.0 * (1.0 - darken)


func _spawn_debris(pos: Vector3, data: Dictionary) -> void:
	var parent := get_parent()
	if parent == null:
		return
	var col := RobotBuilder.part_color(data, team).darkened(0.3)
	for i in 5:
		var rb := RigidBody3D.new()
		rb.collision_layer = 0
		rb.collision_mask = 1
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		var sz := randf_range(0.12, 0.3)
		bs.size = Vector3(sz, sz, sz)
		cs.shape = bs
		rb.add_child(cs)
		RobotBuilder.add_box(rb, bs.size, Vector3.ZERO, col)
		parent.add_child(rb)
		rb.global_position = pos + Vector3(randf_range(-0.3, 0.3), randf_range(0, 0.3), randf_range(-0.3, 0.3))
		rb.apply_central_impulse(Vector3(randf_range(-2, 2), randf_range(2, 4), randf_range(-2, 2)) * rb.mass)
		get_tree().create_timer(4.0).timeout.connect(rb.queue_free)


func _log(text: String) -> void:
	get_tree().call_group("yard", "log_msg", text)
