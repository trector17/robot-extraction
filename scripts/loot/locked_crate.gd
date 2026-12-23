class_name LockedCrate
extends Node3D
## A heavy locked crate lying in the world. The player hauls it out to put
## it in the Vault (opened later at base with a cracking tool). Hold [E]
## for PICKUP_TIME to lift it; while carried the bot is slowed by the tier's
## weight against its chassis capacity (C75, LootInteract.crate_speed_mult),
## both arms still work (Tyler 12/16), and [G] drops it. Only one
## crate can be carried at a time. Carry logic lives in LootInteract.

const GROUP := "locked_crates"
const PICKUP_TIME := 1.0
const DROP_ACTION := "drop_crate"
const BOX_SIZE := Vector3(1.0, 0.7, 0.75)

var tier: int = 1
var display_name: String = "Crate"
var carried: bool = false
var carrier: Node3D = null

var _light: OmniLight3D
var _glow: Array[MeshInstance3D] = []
var _body: StaticBody3D
var _label: Label3D
var _t: float = 0.0
var _sigil: Node3D = null
var _orbit: Node3D = null
var _beam_mat: StandardMaterial3D = null
const DARKC := Color(0.09, 0.09, 0.1)


static func create(p_tier: int) -> LockedCrate:
	ensure_input()
	var c := LockedCrate.new()
	c.tier = clampi(p_tier, 1, 5)
	c.display_name = String(Loot.crate_info(c.tier).get("name", CRATE_NAMES[c.tier - 1]))
	c.name = "LockedCrate_T%d" % c.tier
	return c


## Adds the "drop_crate" action ([G]) if nothing defined it yet.
static func ensure_input() -> void:
	if InputMap.has_action(DROP_ACTION):
		return
	InputMap.add_action(DROP_ACTION)
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_G
	InputMap.action_add_event(DROP_ACTION, ev)


## Crate rarity colours (Tyler, 12/12): 1 Rust green, 2 Steel blue,
## 3 Cipher purple, 4 Encrypted orange, 5 Null red. Data can override with a
## "glow": [r, g, b] on the crate entry in data/loot.json.
const CRATE_PURPLE := Color(0.72, 0.36, 1.0)
const CRATE_NAMES: Array[String] = ["Rust Crate", "Steel Crate", "Cipher Crate", "Encrypted Crate", "Null Crate"]
const CRATE_BASE: Array[Color] = [Color(0.55, 0.4, 0.25), Color(0.45, 0.5, 0.55), Color(0.22, 0.2, 0.38),
	Color(0.2, 0.17, 0.14), Color(0.07, 0.07, 0.08)]


## Haul weight of this tier (data/loot.json crates[tier].weight).
func carry_weight() -> int:
	return int(Loot.crate_info(tier).get("weight", 20))


func rarity_color() -> Color:
	return crate_color(tier)


## Rarity colour of crate tier `t` (1-5). Shared by UI (Salvage Bay, loot
## lists) so every crate reads the same colour everywhere.
static func crate_color(t: int) -> Color:
	var g: Variant = Loot.crate_info(t).get("glow", null)
	if g is Array and (g as Array).size() >= 3:
		return Color(float(g[0]), float(g[1]), float(g[2]))
	# 1 green Standard, 2 blue Refined, 3 purple Elite, 4 orange Legendary,
	# 5 red Mystic (Loot.crate_item_tier).
	return Loot.tier_color(Loot.crate_item_tier(t))


func _ready() -> void:
	add_to_group(GROUP)
	var fb := CRATE_BASE[clampi(tier - 1, 0, 4)]
	var col: Array = Loot.crate_info(tier).get("color", [fb.r, fb.g, fb.b])
	var base := Color(float(col[0]), float(col[1]), float(col[2]))
	var rc := rarity_color()
	var h := BOX_SIZE.y
	_build_visual(base, rc)
	_light = OmniLight3D.new()
	_light.light_color = rc
	_light.omni_range = 4.0
	_light.light_energy = 1.5
	_light.omni_range = 4.0 + 1.5 * maxf(0, tier - 2)
	_light.position = Vector3(0, h + 0.4, 0)
	add_child(_light)
	_body = StaticBody3D.new()
	_body.collision_layer = 1
	_body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = BOX_SIZE
	cs.shape = bs
	cs.position = Vector3(0, h * 0.5, 0)
	_body.add_child(cs)
	add_child(_body)
	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.pixel_size = 0.007
	_label.font_size = 40
	_label.outline_size = 8
	_label.modulate = rc
	_label.position = Vector3(0, h + 0.7, 0)
	_label.text = "%s\n%s Tier %d locked crate" % [display_name, A11y.PIP.repeat(tier), tier]  # C55: pips per crate tier
	add_child(_label)
	RaidLabel.attach(_label)  # raid text never swells up close


# ------------------------------------------------------------------ visuals
## Tier look: 1 Rust: bolted case + padlock, 2 Steel: ribbed + keypad,
## 3+ premium armour with glowing lid seams, a holo sigil and a light pillar;
## 4 Encrypted adds glowing circuit traces and rising embers; 5 Null adds an
## orbiting ring and the tallest beam.
func _build_visual(base: Color, rc: Color) -> void:
	var RB := RobotBuilder
	var sz := BOX_SIZE
	var h := sz.y
	var fz := sz.z * 0.5
	var premium := tier >= 3
	var mystic := tier >= 4     # embers + brighter seams
	var null_t := tier >= 5     # orbit ring
	var body_c := base
	var edge := base.darkened(0.5)
	# Body and lid (split line just below the top).
	RB.add_plate(self, Vector3(sz.x, h * 0.72, sz.z), Vector3(0, h * 0.36, 0), body_c, "none", Vector3.ZERO, 0.03)
	RB.add_plate(self, Vector3(sz.x * 1.02, h * 0.26, sz.z * 1.02), Vector3(0, h * 0.86, 0), body_c.lightened(0.06), "none", Vector3.ZERO, 0.03)
	RB.add_plate(self, Vector3(sz.x * 1.03, 0.02, sz.z * 1.03), Vector3(0, h * 0.73, 0), DARKC, "none", Vector3.ZERO, 0.0)
	# Corner guards and bottom skid.
	for sx in [-1, 1]:
		for sz2 in [-1, 1]:
			RB.add_plate(self, Vector3(0.13, h + 0.03, 0.13), Vector3(sx * sz.x * 0.46, h * 0.5, sz2 * sz.z * 0.45), edge, "none", Vector3.ZERO, 0.02)
			RB.add_plate(self, Vector3(0.16, 0.16, 0.16), Vector3(sx * sz.x * 0.46, h - 0.06, sz2 * sz.z * 0.45), edge.lightened(0.1), "none", Vector3.ZERO, 0.03)
	RB.add_plate(self, Vector3(sz.x * 0.9, 0.06, sz.z * 0.9), Vector3(0, 0.03, 0), DARKC, "none")
	# Side carry handles.
	for sx in [-1.0, 1.0]:
		var hx: float = sx * (sz.x * 0.5 + 0.04)
		RB.add_strut(self, Vector3(hx, h * 0.55, -0.15), Vector3(hx + sx * 0.05, h * 0.55, -0.15), 0.03, DARKC)
		RB.add_strut(self, Vector3(hx, h * 0.55, 0.15), Vector3(hx + sx * 0.05, h * 0.55, 0.15), 0.03, DARKC)
		RB.add_strut(self, Vector3(hx + sx * 0.05, h * 0.55, -0.15), Vector3(hx + sx * 0.05, h * 0.55, 0.15), 0.035, DARKC)
	match tier:
		1:
			# Rusty: bolted bands, rust streaks, chunky padlock on a hasp.
			for y in [0.2, 0.55]:
				RB.add_plate(self, Vector3(sz.x * 1.01, 0.06, sz.z * 1.01), Vector3(0, h * y, 0), edge, "none")
				for k in 5:
					RB.add_sphere(self, 0.016, Vector3(-sz.x * 0.36 + k * sz.x * 0.18, h * y, fz + 0.012), Color(0.55, 0.5, 0.45))
			for k in 3:
				RB.add_plate(self, Vector3(0.05, h * 0.3, 0.01), Vector3(-0.3 + k * 0.22, h * 0.35, fz + 0.006), Color(0.4, 0.2, 0.1), "none", Vector3(0, 0, 0.05), 0.0)
			RB.add_plate(self, Vector3(0.12, 0.14, 0.03), Vector3(0, h * 0.72, fz + 0.02), Color(0.5, 0.48, 0.44), "none")
			RB.add_plate(self, Vector3(0.14, 0.12, 0.06), Vector3(0, h * 0.55, fz + 0.05), Color(0.7, 0.6, 0.3), "none", Vector3.ZERO, 0.02)
			RB.add_torus(self, 0.035, 0.055, Vector3(0, h * 0.65, fz + 0.05), Vector3(0, 0, 0), Color(0.6, 0.6, 0.62))
		2:
			# Steel: ribbed panels and an electronic keypad.
			for k in 5:
				RB.add_plate(self, Vector3(0.04, h * 0.55, 0.02), Vector3(-sz.x * 0.36 + k * sz.x * 0.18, h * 0.36, fz + 0.01), body_c.darkened(0.2), "none", Vector3.ZERO, 0.006)
			RB.add_plate(self, Vector3(0.2, 0.2, 0.04), Vector3(sz.x * 0.25, h * 0.4, fz + 0.03), DARKC, "none", Vector3.ZERO, 0.01)
			for r in 3:
				for k in 3:
					RB.add_plate(self, Vector3(0.035, 0.035, 0.012), Vector3(sz.x * 0.25 - 0.05 + k * 0.05, h * 0.47 - r * 0.05, fz + 0.055), Color(0.7, 0.72, 0.75), "none", Vector3.ZERO, 0.004)
		_:
			# Premium: smooth armour panels with recessed bevels.
			for sx in [-1.0, 1.0]:
				RB.add_plate(self, Vector3(sz.x * 0.36, h * 0.5, 0.03), Vector3(sx * sz.x * 0.2, h * 0.36, fz + 0.012), body_c.lightened(0.08), "none", Vector3.ZERO, 0.012)
			RB.add_plate(self, Vector3(sz.x * 0.75, 0.025, sz.z * 0.75), Vector3(0, h + 0.005, 0), body_c.darkened(0.25), "none", Vector3.ZERO, 0.008)
	# Rarity markings: tier pips on the front, and on premium crates glowing
	# seams around the lid edge plus a holo sigil on top.
	for i in tier:
		var off := (i - (tier - 1) * 0.5) * 0.09
		_glow.append(RB.add_glow(self, Vector3(0.05, 0.05, 0.015), Vector3(-sz.x * 0.28 + off, h * 0.86, fz + 0.022), rc, 3.0))
	# Lock module: rarity-lit scanner.
	RB.add_plate(self, Vector3(0.18, 0.16, 0.05), Vector3(0, h * 0.73, fz + 0.03), DARKC, "none", Vector3.ZERO, 0.012)
	_glow.append(RB.add_glow(self, Vector3(0.11, 0.025, 0.012), Vector3(0, h * 0.75, fz + 0.06), rc, 3.0))
	var lbl := Label3D.new()
	lbl.text = "T%d" % tier
	lbl.font_size = 64
	lbl.pixel_size = 0.0018
	lbl.modulate = Color(0.95, 0.92, 0.85, 0.85)
	lbl.shaded = true
	lbl.position = Vector3(sz.x * 0.3, h * 0.86, fz + 0.025)
	add_child(lbl)
	if premium:
		var e := 3.5 if mystic else 2.6
		for sx in [-1.0, 1.0]:
			_glow.append(RB.add_glow(self, Vector3(sz.x * 0.8, 0.02, 0.02), Vector3(0, h * 0.73, sx * (fz + 0.02)), rc, e))
			_glow.append(RB.add_glow(self, Vector3(0.02, 0.02, sz.z * 0.8), Vector3(sx * (sz.x * 0.5 + 0.02), h * 0.73, 0), rc, e))
			_glow.append(RB.add_glow(self, Vector3(0.02, h * 0.5, 0.02), Vector3(sx * sz.x * 0.2, h * 0.36, fz + 0.03), rc, e))
		# Holo sigil: a ring with a diamond core floating over the lid.
		_sigil = Node3D.new()
		_sigil.position = Vector3(0, h + 0.18, 0)
		add_child(_sigil)
		RB.add_torus(_sigil, 0.13, 0.16, Vector3.ZERO, Vector3.ZERO, rc, true)
		var gem := RB.add_glow(_sigil, Vector3(0.09, 0.09, 0.09), Vector3(0, 0.02, 0), rc.lerp(Color.WHITE, 0.35), 4.0)
		gem.rotation = Vector3(PI / 4, 0, PI / 4)
		_glow.append(gem)
		# Light pillar visible across the yard.
		var beam := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.05
		cm.bottom_radius = 0.22
		cm.height = 6.0 + 2.0 * (tier - 3)
		cm.cap_top = false
		cm.cap_bottom = false
		beam.mesh = cm
		var bm := StandardMaterial3D.new()
		bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		bm.cull_mode = BaseMaterial3D.CULL_DISABLED
		bm.albedo_color = Color(rc.r, rc.g, rc.b, 0.14 + 0.04 * (tier - 3))
		beam.material_override = bm
		beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		beam.position = Vector3(0, h + cm.height * 0.5, 0)
		beam.name = "Beam"
		add_child(beam)
		_beam_mat = bm
	if tier == 4:
		# Encrypted: circuit traces etched across the front and sides.
		for k in 4:
			var y := h * (0.2 + k * 0.11)
			var x0 := -sz.x * 0.38 + (k % 2) * 0.12
			_glow.append(RB.add_glow(self, Vector3(sz.x * 0.36, 0.012, 0.01), Vector3(x0 + sz.x * 0.18, y, fz + 0.032), rc, 2.2))
			_glow.append(RB.add_glow(self, Vector3(0.012, 0.09, 0.01), Vector3(x0 + sz.x * 0.36, y + 0.045, fz + 0.032), rc, 2.2))
			RB.add_sphere(self, 0.018, Vector3(x0, y, fz + 0.035), rc, true)
		for sx in [-1.0, 1.0]:
			for k in 3:
				_glow.append(RB.add_glow(self, Vector3(0.01, 0.012, sz.z * 0.5), Vector3(sx * (sz.x * 0.5 + 0.01), h * (0.2 + k * 0.15), 0), rc, 2.0))
	if null_t:
		# Null: a void-black shell, orbiting ring.
		_orbit = Node3D.new()
		_orbit.position = Vector3(0, h * 0.5, 0)
		add_child(_orbit)
		RB.add_torus(_orbit, 0.78, 0.82, Vector3.ZERO, Vector3(0.25, 0, 0), rc, true)
		for k in 3:
			var a := TAU * k / 3.0
			RB.add_glow(_orbit, Vector3(0.06, 0.06, 0.06), Vector3(cos(a) * 0.8, sin(a) * 0.2, sin(a) * 0.8), rc.lerp(Color.WHITE, 0.3), 4.0)
	if mystic:
		var embers := CPUParticles3D.new()
		embers.amount = 24
		embers.lifetime = 2.0
		var q := QuadMesh.new()
		q.size = Vector2(0.06, 0.06)
		var em := VfxKit.additive_mat(rc, VfxKit.soft_dot(), 3.0, BaseMaterial3D.BILLBOARD_PARTICLES)
		q.material = em
		embers.mesh = q
		embers.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		embers.emission_box_extents = Vector3(sz.x * 0.5, 0.1, sz.z * 0.5)
		embers.direction = Vector3.UP
		embers.spread = 15.0
		embers.gravity = Vector3(0, 0.6, 0)
		embers.initial_velocity_min = 0.3
		embers.initial_velocity_max = 0.8
		var g := Gradient.new()
		g.set_color(0, Color(rc.r, rc.g, rc.b, 0.0))
		g.add_point(0.2, Color(rc.r, rc.g, rc.b, 1.0))
		g.set_color(g.get_point_count() - 1, Color(rc.r, rc.g, rc.b, 0.0))
		embers.color_ramp = g
		embers.position = Vector3(0, h, 0)
		embers.name = "Embers"
		add_child(embers)


## Lifts the crate onto `bot` (a Robot). Returns false if already carried.
func attach_to(bot: Node3D, height: float) -> bool:
	if carried:
		return false
	carried = true
	carrier = bot
	_body.collision_layer = 0
	_label.visible = false
	if get_parent():
		get_parent().remove_child(self)
	bot.add_child(self)
	position = Vector3(0, height, 0)
	rotation = Vector3.ZERO
	return true


## Puts the crate down on the ground at `world_pos` under `world_parent`.
func drop_at(world_parent: Node, world_pos: Vector3) -> void:
	carried = false
	carrier = null
	if get_parent():
		get_parent().remove_child(self)
	world_parent.add_child(self)
	global_position = Vector3(world_pos.x, WorldGen.surface_at(world_pos), world_pos.z)  # 12-18 relief: not under a hill
	rotation = Vector3(0, randf_range(-0.4, 0.4), 0)
	if _body:
		_body.collision_layer = 1
	if _label:
		_label.visible = true


func _process(delta: float) -> void:
	_t += delta
	var pulse := 0.5 + 0.5 * sin(_t * 3.0)
	if _light:
		_light.light_energy = 0.8 + 1.6 * pulse
	for g in _glow:
		(g.material_override as StandardMaterial3D).emission_energy_multiplier = 1.0 + 2.5 * pulse
	if _sigil:
		_sigil.rotation.y += delta * 1.2
		_sigil.position.y = BOX_SIZE.y + 0.18 + sin(_t * 2.0) * 0.04
		_sigil.visible = not carried
	if _orbit:
		_orbit.rotation.y -= delta * 0.8
	if _beam_mat:
		_beam_mat.albedo_color.a = (0.12 + 0.08 * pulse) * (0.0 if carried else 1.0)
