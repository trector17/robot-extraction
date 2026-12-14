class_name RangeTarget
extends Robot
## C71 Firing Range target: a real robot body (so every weapon, splash,
## flame cone and melee swing hits it like a raid bot) that never fights
## back. Three kinds (data/home/firing_range.json):
##   post   a dummy bolted to a floor stand, standing still
##   sled   a dummy on a rail carriage that slides across the lane
##   drone  a frame with four rotors hovering and circling over the lane
## A target repairs itself after `reset_after` seconds without a hit. When
## its core or chassis breaks it drops, then FiringRangeWorld puts up a
## fresh one. Nothing is salvaged: no wreck, no pocket loot, no pickups.

var kind: String = "post"
var label_text: String = ""
var anchor: Vector3 = Vector3.ZERO        # rail centre / orbit centre / post spot
var span: float = 6.0                     # sled: half the rail length
var speed: float = 3.0                    # sled m/s, drone rad/s
var radius: float = 5.0                   # drone orbit
var height: float = 4.0                   # drone hover height
var reset_after: float = 4.0
var since_hit: float = 0.0
var _t: float = 0.0
var _rotors: Array[Node3D] = []
var _tag: Label3D


## def: one entry of firing_range.json targets; loadouts: its loadouts table.
static func make(def: Dictionary, loadouts: Dictionary, hp_mult: float, p_reset_after: float) -> RangeTarget:
	var t := RangeTarget.new()
	t.kind = String(def.get("kind", "post"))
	t.label_text = String(def.get("label", ""))
	var p: Array = def.get("pos", [0.0, -10.0])
	t.anchor = Vector3(float(p[0]), 0.0, float(p[1]))
	t.span = float(def.get("span", 6.0))
	t.speed = float(def.get("speed", 3.0 if t.kind == "sled" else 0.6))
	t.radius = float(def.get("radius", 5.0))
	t.height = float(def.get("height", 4.0))
	t.reset_after = p_reset_after
	t.health_mult = hp_mult
	t.display_name = "Target dummy" if t.kind != "drone" else "Target drone"
	t.name = "Target_%s" % t.kind
	t.setup((loadouts.get(t.kind, {}) as Dictionary).duplicate(), "enemy", false, {})
	t.position = t.spot(0.0)
	t.rotation.y = PI  # face the firing line (+Z)
	return t


func _ready() -> void:
	add_to_group("range_targets")
	# Pad aim friction only; NOT "enemies" (AI, minimap, boss bar, director,
	# companions... all iterate that group and must not see dummies).
	add_to_group("aim_targets")  # pad_input.gd AIM_GROUP
	collision_layer = 2
	collision_mask = 0          # driven by script, never pushed by physics
	match kind:
		"post":
			_build_post()
		"sled":
			_build_sled()
		"drone":
			_build_drone()
	_tag = Label3D.new()
	_tag.text = label_text
	_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_tag.pixel_size = 0.006
	_tag.font_size = 48
	_tag.outline_size = 10
	_tag.modulate = Color(1.0, 0.8, 0.3)
	_tag.position = Vector3(0, chest_height + 1.4, 0)
	_tag.visible = label_text != ""
	add_child(_tag)


## Where the target sits at time t (local to the range).
func spot(t: float) -> Vector3:
	match kind:
		"sled":
			return anchor + Vector3(sin(t * speed / maxf(0.5, span)) * span, 0.0, 0.0)
		"drone":
			var a := t * speed
			return anchor + Vector3(cos(a) * radius, height + sin(t * 1.7) * 0.4, sin(a) * radius * 0.5)
	return anchor


func _physics_process(delta: float) -> void:
	robot_tick(delta)       # heat, burn and stagger timers
	velocity = Vector3.ZERO
	knock_velocity = Vector3.ZERO
	if dead:
		return
	_t += delta
	position = spot(_t)
	rotation = Vector3(0, PI, 0)
	for r in _rotors:
		r.rotate_y(delta * 40.0)
	since_hit += delta
	if since_hit >= reset_after:
		repair()


## Back to full health (parts that broke stay broken until the respawn).
func repair() -> void:
	since_hit = 0.0
	for slot in parts:
		var p: Dictionary = parts[slot]
		if not bool(p["destroyed"]) and float(p["hp"]) < float(p["max_hp"]):
			p["hp"] = float(p["max_hp"])
			_update_tint(slot)


func _on_damaged(_slot: String, _attacker: Robot) -> void:
	since_hit = 0.0


func die() -> void:
	super.die()
	# A range dummy is not a wreck: nothing to strip, nothing in its pockets.
	salvage.clear()
	salvage_scrap = 0
	remove_from_group("wrecks")
	if _tag:
		_tag.text = "DOWN"
		_tag.modulate = Color(1.0, 0.35, 0.3)
	if kind == "drone":
		var tw := create_tween()
		tw.tween_property(self, "position:y", 0.3, 0.6).set_ease(Tween.EASE_IN)


# ------------------------------------------------------------------ looks
func _mat(c: Color, metal: float = 0.6, rough: float = 0.45) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metal
	m.roughness = rough
	return m


func _glow(c: Color, e: float = 2.5) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = e
	return m


func _box(size: Vector3, pos: Vector3, m: Material, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.position = pos
	mi.material_override = m
	(parent if parent else self).add_child(mi)
	return mi


func _cyl(r: float, h: float, pos: Vector3, m: Material, rot: Vector3 = Vector3.ZERO, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 16
	mi.mesh = c
	mi.position = pos
	mi.rotation = rot
	mi.material_override = m
	(parent if parent else self).add_child(mi)
	return mi


## Bullseye on the chest: painted rings on a plate (the "this is a dummy" read).
func _bullseye() -> void:
	var pv: Node3D = pivots.get("chassis")
	if pv == null:
		return
	var csize := RobotBuilder._v3((parts.get("chassis", {}) as Dictionary).get("data", {}).get("size", null), Vector3(1.2, 1.0, 1.0))
	var z := -csize.z * 0.5 - 0.02  # robots face -Z
	var rings := [[0.34, Color(0.95, 0.93, 0.88)], [0.26, Color(0.85, 0.15, 0.1)], [0.18, Color(0.95, 0.93, 0.88)], [0.09, Color(0.85, 0.15, 0.1)]]
	for i in rings.size():
		var r: Array = rings[i]
		_cyl(float(r[0]), 0.02, Vector3(0, 0, z - i * 0.004), _mat(r[1], 0.0, 0.8), Vector3(PI / 2, 0, 0), pv)


func _build_post() -> void:
	_bullseye()
	var steel := _mat(Color(0.32, 0.33, 0.36), 0.8, 0.35)
	var base := _mat(Color(0.12, 0.12, 0.14), 0.5, 0.6)
	_box(Vector3(1.6, 0.12, 1.6), Vector3(0, 0.06, 0), base)
	for sx in [-0.7, 0.7]:
		for sz in [-0.7, 0.7]:
			_cyl(0.05, 0.05, Vector3(sx, 0.14, sz), steel)
	# hazard band round the base plate
	var hz := _mat(Color(0.95, 0.7, 0.1), 0.1, 0.6)
	_box(Vector3(1.62, 0.04, 0.08), Vector3(0, 0.1, 0.78), hz)
	_box(Vector3(1.62, 0.04, 0.08), Vector3(0, 0.1, -0.78), hz)
	_cyl(0.09, chest_height, Vector3(0, chest_height * 0.5, 0.55), steel)


func _build_sled() -> void:
	_bullseye()
	var rail_m := _mat(Color(0.45, 0.46, 0.5), 0.9, 0.25)
	var carriage := _mat(Color(0.9, 0.55, 0.08), 0.3, 0.5)
	_box(Vector3(1.4, 0.18, 1.2), Vector3(0, 0.12, 0), carriage)
	for sx in [-0.55, 0.55]:
		_cyl(0.1, 0.12, Vector3(sx, 0.05, 0.5), rail_m, Vector3(0, 0, PI / 2))
		_cyl(0.1, 0.12, Vector3(sx, 0.05, -0.5), rail_m, Vector3(0, 0, PI / 2))
	var lamp := _glow(Color(1.0, 0.5, 0.1), 3.0)
	_cyl(0.06, 0.08, Vector3(0.6, 0.25, -0.5), lamp)


func _build_drone() -> void:
	_bullseye()
	var arm_m := _mat(Color(0.2, 0.21, 0.24), 0.7, 0.4)
	var blade_m := _mat(Color(0.75, 0.76, 0.8), 0.9, 0.2)
	var y := chest_height + 0.55
	for i in 4:
		var a := PI / 4 + i * PI / 2
		var d := Vector3(cos(a), 0, sin(a))
		var arm := _box(Vector3(0.12, 0.08, 1.1), d * 0.55 + Vector3(0, y, 0), arm_m)
		arm.rotation.y = -a + PI / 2
		_cyl(0.1, 0.2, d * 1.1 + Vector3(0, y, 0), arm_m)
		var rotor := Node3D.new()
		rotor.position = d * 1.1 + Vector3(0, y + 0.12, 0)
		add_child(rotor)
		_box(Vector3(0.9, 0.02, 0.1), Vector3.ZERO, blade_m, rotor)
		_box(Vector3(0.1, 0.02, 0.9), Vector3.ZERO, blade_m, rotor)
		_rotors.append(rotor)
	var nav := [_glow(Color(1.0, 0.2, 0.15)), _glow(Color(0.2, 1.0, 0.4))]
	_cyl(0.05, 0.05, Vector3(-0.7, y - 0.1, 0), nav[0])
	_cyl(0.05, 0.05, Vector3(0.7, y - 0.1, 0), nav[1])
