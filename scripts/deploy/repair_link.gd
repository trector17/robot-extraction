class_name RepairLink
extends Node3D
## Repair Link station (Tyler 12/17): a field repair pylon so a pilot who
## didn't pack a repair gadget can still patch up mid-raid.
##
## Hold E (EventInteract) to link in. While linked, green arcs feed the bot's
## most damaged part (like Patch Nanites) until the charge's heal pool runs
## out or nothing is left to fix. The risk:
##   - it's LOUD: linking in and every pulse after is loot-style noise, so
##     nearby rogue bots come to look and the zone alert creeps up,
##   - it's slow (~26 HP/s) and you must stay inside the tether ring,
##   - taking a hit breaks the link and the charge is spent anyway,
##   - each station has few charges and a recharge between uses,
##   - it never rebuilds destroyed parts.
## Numbers live in data/repair_links.json. Placed by RepairLinks.

signal link_started(station: RepairLink, robot: Robot)
signal link_ended(station: RepairLink, reason: String, healed: float)

const GROUP := "repair_links"
const CONFIG_PATH := "res://data/repair_links.json"
const READY_COL := Color(0.35, 1.0, 0.55)
const COOL_COL := Color(1.0, 0.68, 0.22)
const SPENT_COL := Color(0.5, 0.32, 0.3)

static var _cfg_cache: Dictionary = {}

var zone: String = "outer"
var world: Node = null
var max_uses: int = 2
var uses_left: int = 2
var cooldown: float = 0.0
var linked: Robot = null
var pool_left: float = 0.0
var healed: float = 0.0          # this link
var total_healed: float = 0.0    # this station, whole raid
var last_end_reason: String = ""

var _pulse: float = 0.0
var _arc_t: float = 0.0
var _t: float = 0.0
var _aura: Node3D = null
var _lamp_mat: StandardMaterial3D
var _cross_mat: StandardMaterial3D
var _ring_mat: StandardMaterial3D
var _ring: MeshInstance3D
var _light: OmniLight3D
var _label: Label3D
var _built := false


static func config() -> Dictionary:
	if _cfg_cache.is_empty():
		var f := FileAccess.open(CONFIG_PATH, FileAccess.READ)
		if f:
			var d: Variant = JSON.parse_string(f.get_as_text())
			if d is Dictionary:
				_cfg_cache = d
	return _cfg_cache


static func zone_value(key: String, p_zone: String, fallback: float) -> float:
	var v: Variant = config().get(key, fallback)
	if v is Dictionary:
		return float((v as Dictionary).get(p_zone, (v as Dictionary).get("outer", fallback)))
	return float(v)


func setup(p_zone: String, p_world: Node) -> void:
	zone = p_zone
	world = p_world
	max_uses = maxi(1, int(zone_value("uses", zone, 2)))
	uses_left = max_uses
	name = "RepairLink_%s" % zone


func tether_range() -> float:
	return zone_value("tether_range", zone, 4.5)


func heal_pool() -> float:
	return zone_value("heal_pool", zone, 220.0)


func heal_rate() -> float:
	return zone_value("heal_rate", zone, 26.0)


func is_ready() -> bool:
	return linked == null and uses_left > 0 and cooldown <= 0.0


func state() -> String:
	if linked != null:
		return "linked"
	if uses_left <= 0:
		return "drained"
	if cooldown > 0.0:
		return "recharging"
	return "ready"


func _ready() -> void:
	add_to_group(GROUP)
	add_to_group("event_interactables")
	if not _built:
		_build()
	_refresh()


# ------------------------------------------------------------------ look
func _build() -> void:
	_built = true
	var steel := Color(0.27, 0.29, 0.28)
	var dark := Color(0.13, 0.14, 0.14)
	# Base plinth with hazard stripes front and back.
	RobotBuilder.add_box(self, Vector3(1.8, 0.3, 1.8), Vector3(0, 0.15, 0), steel)
	RobotBuilder.add_box(self, Vector3(1.82, 0.07, 0.22), Vector3(0, 0.31, 0.78), Color(0.92, 0.74, 0.14))
	RobotBuilder.add_box(self, Vector3(1.82, 0.07, 0.22), Vector3(0, 0.31, -0.78), Color(0.92, 0.74, 0.14))
	# Pylon body and side cooling fins.
	RobotBuilder.add_box(self, Vector3(0.62, 2.4, 0.52), Vector3(0, 1.5, 0), Color(0.19, 0.24, 0.21))
	for sx in [-1.0, 1.0]:
		for k in 3:
			RobotBuilder.add_box(self, Vector3(0.1, 0.12, 0.44), Vector3(0.36 * sx, 0.9 + k * 0.22, 0), dark)
	# Front emblem: a glowing green cross on a dark panel.
	RobotBuilder.add_box(self, Vector3(0.66, 0.66, 0.06), Vector3(0, 1.85, 0.28), dark)
	_cross_mat = EventFx.unshaded(READY_COL, 1.0, 2.6)
	for sz in [Vector3(0.44, 0.13, 0.04), Vector3(0.13, 0.44, 0.04)]:
		var bar := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = sz
		bar.mesh = bm
		bar.material_override = _cross_mat
		bar.position = Vector3(0, 1.85, 0.32)
		add_child(bar)
	# Overhead arm, clamp head and the dangling link cable.
	RobotBuilder.add_box(self, Vector3(0.18, 0.18, 1.35), Vector3(0, 2.62, 0.55), Color(0.36, 0.37, 0.35))
	RobotBuilder.add_box(self, Vector3(0.34, 0.3, 0.34), Vector3(0, 2.46, 1.18), dark)
	RobotBuilder.add_cylinder(self, 0.035, 1.1, Vector3(0, 1.78, 1.18), Vector3.ZERO, Color(0.07, 0.07, 0.07))
	# Status lamp on top.
	var lamp := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.17
	sm.height = 0.34
	lamp.mesh = sm
	_lamp_mat = EventFx.unshaded(READY_COL, 1.0, 3.0)
	lamp.material_override = _lamp_mat
	lamp.position = Vector3(0, 2.92, 0)
	add_child(lamp)
	_light = EventFx.light(self, READY_COL, 8.0, 1.3, Vector3(0, 2.3, 0.9))
	_label = EventFx.label(self, "REPAIR LINK", READY_COL, 3.45, 36, 45.0)
	_label.pixel_size = 0.007
	# Tether ring on the ground: stay inside it while repairing.
	_ring = EventFx.ground_ring(self, tether_range(), READY_COL, 0.22)
	_ring_mat = EventFx.unshaded(READY_COL, 0.45, 2.0)
	_ring.material_override = _ring_mat
	# Solid pylon.
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.7, 2.7, 0.6)
	cs.shape = bs
	cs.position = Vector3(0, 1.35, 0)
	body.add_child(cs)
	add_child(body)


func _refresh() -> void:
	if not _built:
		return
	var s := state()
	var c := READY_COL
	var txt := "REPAIR LINK\n%d/%d CHARGES" % [uses_left, max_uses]
	match s:
		"linked":
			txt = "REPAIR LINK\nREPAIRING"
		"recharging":
			c = COOL_COL
			txt = "REPAIR LINK\nRECHARGING"
		"drained":
			c = SPENT_COL
			txt = "REPAIR LINK\nDRAINED"
	for m in [_lamp_mat, _cross_mat]:
		m.albedo_color = c
		m.emission = c
	_ring_mat.albedo_color = Color(c, 0.85 if s == "linked" else 0.4)
	_ring_mat.emission = c
	_ring.visible = s != "drained"
	_light.light_color = c
	_light.light_energy = 0.35 if s == "drained" else (2.2 if s == "linked" else 1.3)
	_label.modulate = c.lightened(0.25)
	_label.text = txt


# ------------------------------------------------------------------ frame
func _process(delta: float) -> void:
	_t += delta
	if cooldown > 0.0 and linked == null:
		cooldown -= delta
		if cooldown <= 0.0:
			cooldown = 0.0
			_refresh()
	if linked != null:
		_tick_link(delta)
		if _lamp_mat:
			var k := 0.5 + 0.5 * sin(_t * 12.0)
			_lamp_mat.emission_energy_multiplier = 1.5 + 3.0 * k


func _tick_link(delta: float) -> void:
	var r := linked
	if r == null or not is_instance_valid(r) or r.dead:
		_end("lost")
		return
	var rp := r.global_position
	if Vector2(rp.x - global_position.x, rp.z - global_position.z).length() > tether_range() + 0.3:
		_end("left")
		return
	var slot := GadgetEffects.most_damaged_slot(r)
	if slot == "":
		_end("done")
		return
	var p: Dictionary = r.parts[slot]
	var amount := minf(heal_rate() * delta, pool_left)
	var before := float(p["hp"])
	p["hp"] = minf(float(p["max_hp"]), before + amount)
	var got := float(p["hp"]) - before
	healed += got
	pool_left -= amount
	r._update_tint(slot)
	var last: Variant = r.get("_last_hp")
	if last is Dictionary:
		(last as Dictionary)[slot] = float(p["hp"])
	_pulse -= delta
	if _pulse <= 0.0:
		_pulse = float(config().get("pulse_seconds", 3.0))
		_noise(float(config().get("pulse_noise", 0.18)))
		GadgetFx.sound(get_tree(), "saw", global_position + Vector3(0, 2.0, 0), -10.0, 1.6)
	_arc_t -= delta
	if _arc_t <= 0.0:
		_arc_t = 0.22
		GadgetFx.bolt(get_parent(), to_global(Vector3(0, 1.25, 1.18)), r.chest_point(), READY_COL, 0.18, 0.3, 0.05)
	if pool_left <= 0.0:
		_end("done")


# ------------------------------------------------------------------ link
func start_link(r: Robot) -> bool:
	if r == null or not is_instance_valid(r) or r.dead or not is_ready():
		return false
	if GadgetEffects.most_damaged_slot(r) == "":
		return false
	uses_left -= 1
	linked = r
	pool_left = heal_pool()
	healed = 0.0
	_pulse = float(config().get("pulse_seconds", 3.0))
	_arc_t = 0.0
	if bool(config().get("damage_breaks_link", true)) and r.has_signal("damaged"):
		r.damaged.connect(_on_linked_damaged)
	_noise(float(config().get("link_noise", 0.32)))
	var sk := get_tree().root.get_node_or_null("SoundKit") if is_inside_tree() else null
	if sk and sk.has_method("cue_at"):
		sk.call("cue_at", "workshop_fab", self, -2.0)
	GadgetFx.sound(get_tree(), "saw", global_position + Vector3(0, 2.0, 0), -8.0, 1.4)
	_aura = GadgetFx.aura(r, READY_COL, pool_left / maxf(1.0, heal_rate()) + 1.0, 30, false)
	_log("Repair Link engaged. Stay in the ring. The noise carries, so watch your back.")
	_refresh()
	link_started.emit(self, r)
	return true


func _on_linked_damaged(_slot: String, _attacker: Robot) -> void:
	if linked != null:
		_end.call_deferred("hit")


func _end(reason: String) -> void:
	if linked == null:
		return
	var r := linked
	linked = null
	if is_instance_valid(r) and r.damaged.is_connected(_on_linked_damaged):
		r.damaged.disconnect(_on_linked_damaged)
	if _aura and is_instance_valid(_aura):
		_aura.queue_free()
	_aura = null
	total_healed += healed
	last_end_reason = reason
	if uses_left > 0:
		cooldown = float(config().get("cooldown_seconds", 60.0))
	if _lamp_mat:
		_lamp_mat.emission_energy_multiplier = 3.0
	var hp := roundi(healed)
	match reason:
		"done":
			_log("Repair Link: %d HP restored. %s" % [hp, _charges_line()])
		"hit":
			_log("Repair Link broken by incoming fire (%d HP restored). %s" % [hp, _charges_line()])
		"left":
			_log("Repair Link broken: you left the ring (%d HP restored). %s" % [hp, _charges_line()])
	_refresh()
	link_ended.emit(self, reason, healed)


func _charges_line() -> String:
	if uses_left <= 0:
		return "Station drained."
	return "%d charge%s left, recharging." % [uses_left, "" if uses_left == 1 else "s"]


func _noise(amount: float) -> void:
	if world and is_instance_valid(world) and world.has_method("on_loot_noise"):
		world.call("on_loot_noise", global_position, amount)


func _log(text: String) -> void:
	if world and is_instance_valid(world) and world.has_method("log_msg"):
		world.call("log_msg", text)


# ------------------------------------------------ interaction (EventInteract)
func ev_can_interact(p: Robot) -> bool:
	return is_ready() and p != null and GadgetEffects.most_damaged_slot(p) != ""


func ev_position() -> Vector3:
	return global_position


func ev_range() -> float:
	return 3.0 if linked == null else tether_range()


func ev_hold_time() -> float:
	return float(config().get("hold_seconds", 1.2))


func ev_prompt(progress: float) -> String:
	match state():
		"linked":
			return "Repairing... %d HP left in this charge. Stay in the ring." % roundi(pool_left)
		"drained":
			return "Repair Link drained"
		"recharging":
			return "Repair Link recharging (%ds)" % ceili(cooldown)
	if progress > 0.0:
		return "Linking in..."
	if linked == null and world and is_instance_valid(world):
		var pl: Variant = world.get("player")
		if pl is Robot and GadgetEffects.most_damaged_slot(pl) == "":
			return "Repair Link: no damage to repair"
	return "Hold [E] Repair Link: up to %d HP (%d/%d charges, loud)" % [roundi(heal_pool()), uses_left, max_uses]


func ev_progress(_p: float) -> void:
	pass


func ev_interact(p: Robot) -> void:
	start_link(p)
