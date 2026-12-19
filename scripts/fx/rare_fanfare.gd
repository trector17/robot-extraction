class_name RareFanfare
extends Node3D
## C104 rare-drop fanfare. When a search, wreck, dig or crate crack turns up
## a Legendary or Mystic drop, a light pillar in the tier colour rises at
## the spot with a burst of sparks, a bell sting plays, a banner names the
## find and the camera gets a small nudge.
##
## Legendary: one orange beam, a shock ring and rising sparks.
## Mystic: a taller red beam with a dark core, two rings and motes that
## spiral up the beam (rarity changes the look, not just the colour).
## "Reduce flashing" (C55, A11y.steady) dims the burst, holds the beam
## steady and skips the camera nudge.
##
##   RareFanfare.celebrate(drops, container)      # anywhere drops appear
##   RareFanfare.play(parent, pos, PartDB.TIER_LEGENDARY, "Null Shard")
##
## Tuning: data/loot.json "fanfare".

const BANNER_LAYER := 45
## Meta on a LootContainer whose drops already had their fanfare (wreck
## loot bags, dig-site leftovers): searching it does not play another.
const DONE_META := &"rare_fanfare_done"

## Fanfares shown this process (tests).
static var shown: int = 0
## The last fanfare: {tier, title, pos, steady}.
static var last: Dictionary = {}
static var _last_ms: int = -100000
static var _last_tier: int = -1

var tier: int = PartDB.TIER_LEGENDARY
var title: String = ""
var height: float = 16.0
var life: float = 4.0
var steady: bool = false

var _t: float = 0.0
var _beam: Node3D   # base pivots: scale.y grows the columns upwards
var _core: Node3D
var _beam_mat: StandardMaterial3D
var _core_mat: StandardMaterial3D
var _light: OmniLight3D
var _rings: Array[MeshInstance3D] = []
var _motes: Array[MeshInstance3D] = []


# ------------------------------------------------------------------ config
static func cfg() -> Dictionary:
	return Loot.section("fanfare")


static func min_tier() -> int:
	return int(cfg().get("min_tier", PartDB.TIER_LEGENDARY))


## Rarity tier of one drop (Loot.roll format). A locked crate counts as its
## matching item tier (Loot.crate_item_tier: 4 orange Encrypted, 5 red Null
## match Legendary / Mystic).
## Scrap and unknown kinds are -1.
static func drop_tier(d: Dictionary) -> int:
	match String(d.get("kind", "")):
		"part":
			var inst: Dictionary = d.get("instance", {})
			return Loot.part_tier(String(inst.get("id", d.get("id", ""))))
		"item":
			return int(Loot.item_info(String(d.get("id", ""))).get("tier", 1))
		"gadget":
			return GadgetDB.tier(String(d.get("id", "")))
		"attachment":
			return Attachments.tier(String((d.get("instance", {}) as Dictionary).get("id", "")))
		"crate":
			return Loot.crate_item_tier(int(d.get("tier", 0)))
	return -1


## The best drop in `drops`: {tier, drop}, tier -1 when there is none.
static func best_drop(drops: Array) -> Dictionary:
	var best := {"tier": -1, "drop": {}}
	for d in drops:
		if typeof(d) != TYPE_DICTIONARY:
			continue
		var t := drop_tier(d)
		if t > int(best["tier"]):
			best = {"tier": t, "drop": d}
	return best


## Short display name of a drop ("Ion Lance", "Null Crate").
static func drop_title(d: Dictionary) -> String:
	match String(d.get("kind", "")):
		"crate":
			return String(Loot.crate_info(int(d.get("tier", 0))).get("name", "Locked Crate"))
		"part":
			return PartDB.part_name(String((d.get("instance", {}) as Dictionary).get("id", "")))
	var s := Loot.describe_drop(d)
	var cut := s.find(" (")
	return s.substr(0, cut) if cut > 0 else s


# ------------------------------------------------------------------- entry
## Plays the fanfare at `at` if `drops` hold a Legendary or Mystic find.
## `local_pos` (in `at` space) moves the pillar off the node's origin;
## `p_height` > 0 overrides the pillar height (indoor reveals).
## Returns the fanfare node, or null when nothing rare was found.
static func celebrate(drops: Array, at: Node3D, local_pos: Vector3 = Vector3.ZERO, p_height: float = -1.0) -> RareFanfare:
	if at == null or not at.is_inside_tree():
		return null
	var b := best_drop(drops)
	var t := int(b["tier"])
	if t < min_tier():
		return null
	var parent: Node = at.get_parent() if at.get_parent() is Node3D else at
	return play(parent, at.to_global(local_pos), t, drop_title(b["drop"]), p_height)


## Spawns the pillar, burst, sting, banner and nudge for a `p_tier` find.
static func play(parent: Node, pos: Vector3, p_tier: int, p_title: String, p_height: float = -1.0) -> RareFanfare:
	if parent == null or not parent.is_inside_tree():
		return null
	var c := cfg()
	var now := Time.get_ticks_msec()
	# Back-to-back finds (a crate spilling two Legendaries): one fanfare,
	# unless the second one outranks the first.
	if now - _last_ms < int(float(c.get("cooldown", 1.2)) * 1000.0) and p_tier <= _last_tier:
		return null
	_last_ms = now
	_last_tier = p_tier
	var f := RareFanfare.new()
	f.name = "RareFanfare"
	f.tier = p_tier
	f.title = p_title
	f.height = p_height if p_height > 0.0 else float(c.get("pillar_height", 16.0))
	f.life = float(c.get("pillar_time", 4.0))
	f.steady = A11y.steady()
	# Place it before add_child: _ready() spawns the flash and puffs at
	# global_position, which must already be the loot spot.
	f.position = (parent as Node3D).global_transform.affine_inverse() * pos if parent is Node3D else pos
	parent.add_child(f)
	shown += 1
	last = {"tier": p_tier, "title": p_title, "pos": pos, "steady": f.steady}
	f._sting(float(c.get("sting_db", -2.0)))
	f._banner(float(c.get("banner_time", 3.2)))
	if not f.steady:
		f._nudge(float(c.get("trauma", 0.14)))
	return f


func is_mystic() -> bool:
	return tier >= PartDB.TIER_MYSTIC


# ------------------------------------------------------------------ visual
func _ready() -> void:
	var col := Loot.tier_color(tier)
	var mystic := is_mystic()
	var h := height * (1.25 if mystic else 1.0)
	var fl := A11y.flash_scale()
	# Outer beam: a soft tapered column that fades out towards the top.
	_beam_mat = _beam_material(col, 2.2)
	_beam = _column(0.55 if mystic else 0.42, 0.85 if mystic else 0.6, h, _beam_mat)
	_beam.name = "Beam"
	# Core: thin and white-hot for Legendary, a dark ember thread for Mystic.
	var core_col := col.darkened(0.55) if mystic else col.lerp(Color.WHITE, 0.65)
	_core_mat = _beam_material(core_col, 3.5 if not mystic else 1.6)
	_core = _column(0.1, 0.16, h * 0.92, _core_mat)
	_core.name = "Core"
	# Base glow and shock ring(s).
	_light = OmniLight3D.new()
	_light.light_color = col
	_light.light_energy = 3.0 * fl
	_light.omni_range = 9.0
	_light.position = Vector3(0, 1.2, 0)
	add_child(_light)
	for i in (2 if mystic else 1):
		_rings.append(_ring(col, 0.6 + i * 0.25))
	if mystic:
		for i in 2:
			var m := MeshInstance3D.new()
			var s := SphereMesh.new()
			s.radius = 0.16
			s.height = 0.32
			s.radial_segments = 10
			s.rings = 6
			m.mesh = s
			m.material_override = _beam_material(col.lerp(Color.WHITE, 0.4), 4.0)
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(m)
			_motes.append(m)
	# Burst: a flash (dimmed with reduce flashing), glow puffs and sparks.
	var top := get_parent()
	VfxKit.flash_quad(top, global_position + Vector3(0, 1.0, 0), col.lerp(Color.WHITE, 0.3), (5.0 if mystic else 3.6) * fl, 0.5)
	VfxKit.puffs(top, global_position + Vector3(0, 0.4, 0), 10 if mystic else 7, 1.1, VfxKit.dust_ramp(col), 3.0, 0.9, 1.2, true)
	_sparks(col, 40 if mystic else 26)
	_set_alpha(0.0)
	_beam.scale = Vector3(1, 0.05, 1)
	_core.scale = Vector3(1, 0.05, 1)


func _process(delta: float) -> void:
	_t += delta
	var grow := smoothstep(0.0, 0.35, _t)
	_beam.scale = Vector3(1, maxf(0.05, grow), 1)
	_core.scale = Vector3(1, maxf(0.05, grow), 1)
	var fade := 1.0 - smoothstep(life * 0.6, life, _t)
	var pulse := 1.0 if steady else 0.85 + 0.15 * sin(_t * (9.0 if is_mystic() else 6.0))
	_set_alpha(minf(1.0, _t / 0.15) * fade * pulse)
	_light.light_energy = 3.0 * A11y.flash_scale() * fade * (1.0 + (1.0 - grow) * (0.0 if steady else 1.5))
	for i in _rings.size():
		var r := _rings[i]
		var k := clampf((_t - i * 0.18) / 0.9, 0.0, 1.0)
		r.scale = Vector3.ONE * (0.3 + k * (4.5 + i * 1.5))
		(r.material_override as StandardMaterial3D).albedo_color.a = (1.0 - k) * 0.9
		r.visible = k < 1.0
	var h := height * 1.25
	for i in _motes.size():
		var m := _motes[i]
		var ph := _t * 3.2 + i * PI
		var y := fmod(_t * h * 0.35 + i * h * 0.5, h * 0.8)
		m.position = Vector3(cos(ph) * 0.9, y + 0.3, sin(ph) * 0.9)
		(m.material_override as StandardMaterial3D).albedo_color.a = fade
	if _t >= life:
		queue_free()


func _beam_material(c: Color, energy: float) -> StandardMaterial3D:
	var m := VfxKit.additive_mat(c, _fade_tex(), energy, BaseMaterial3D.BILLBOARD_DISABLED)
	m.vertex_color_use_as_albedo = false
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## Open tapered cylinder standing on the ground. Returns its base pivot.
func _column(top_r: float, bottom_r: float, h: float, mat: Material) -> Node3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = top_r
	cm.bottom_radius = bottom_r
	cm.height = h
	cm.radial_segments = 20
	cm.rings = 1
	cm.cap_top = false
	cm.cap_bottom = false
	mi.mesh = cm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Pivot at the base so scale.y grows it upwards.
	var pivot := Node3D.new()
	add_child(pivot)
	pivot.add_child(mi)
	mi.position = Vector3(0, h * 0.5, 0)
	return pivot


func _ring(c: Color, thick: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 1.0
	tm.outer_radius = 1.0 + thick * 0.25
	tm.rings = 32
	tm.ring_segments = 6
	mi.mesh = tm
	var m := VfxKit.additive_mat(c, null, 3.0, BaseMaterial3D.BILLBOARD_DISABLED)
	m.vertex_color_use_as_albedo = false
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(0, 0.08, 0)
	mi.scale = Vector3.ONE * 0.3
	add_child(mi)
	return mi


func _sparks(c: Color, amount: int) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.75
	p.amount = amount
	p.lifetime = 1.6
	var q := QuadMesh.new()
	q.size = Vector2(0.16, 0.16)
	p.mesh = q
	var m := VfxKit.additive_mat(c.lerp(Color.WHITE, 0.35), VfxKit.soft_dot(), 4.0, BaseMaterial3D.BILLBOARD_PARTICLES)
	p.material_override = m
	p.direction = Vector3.UP
	p.spread = 35.0
	p.initial_velocity_min = 4.0
	p.initial_velocity_max = 9.0
	p.gravity = Vector3(0, -3.0, 0)
	p.damping_min = 1.0
	p.damping_max = 2.5
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.5
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	p.color_ramp = g
	add_child(p)
	p.position = Vector3(0, 0.3, 0)
	p.emitting = true


func _set_alpha(a: float) -> void:
	_beam_mat.albedo_color.a = 0.55 * a
	_core_mat.albedo_color.a = 0.9 * a


## Vertical fade: opaque at the base, gone at the top (cylinder v runs
## top -> bottom).
static func _fade_tex() -> Texture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0))
	g.set_color(1, Color(1, 1, 1, 1))
	g.add_point(0.7, Color(1, 1, 1, 0.55))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 4
	t.height = 64
	t.fill_from = Vector2(0, 0)
	t.fill_to = Vector2(0, 1)
	return t


# -------------------------------------------------------- sound and banner
func _sting(db: float) -> void:
	var pitch := 0.84 if is_mystic() else 1.0
	var sfx := _run_sfx()
	if sfx:
		sfx.call("play_2d", "rare_sting", db, pitch)
		return
	# Hub / home: no run Sfx, so play the buffer directly.
	Sfx.ensure_buffers()
	if DisplayServer.get_name() == "headless":
		return
	var p := AudioStreamPlayer.new()
	p.stream = Sfx.buffers.get("rare_sting")
	p.volume_db = db
	p.pitch_scale = pitch
	p.bus = Sfx.BUS if AudioServer.get_bus_index(Sfx.BUS) >= 0 else &"Master"
	add_child(p)
	p.play()


func _run_sfx() -> Node:
	var y := get_tree().get_first_node_in_group("yard")
	if y == null:
		return null
	var hud: Variant = y.get("hud")
	if not (hud is Node) or not is_instance_valid(hud):
		return null
	var fx: Variant = (hud as Node).get("fx")
	if not (fx is Node) or not is_instance_valid(fx):
		return null
	var sfx: Variant = (fx as Node).get("sfx")
	if sfx is Node and is_instance_valid(sfx) and (sfx as Node).has_method("play_2d"):
		return sfx
	return null


func _nudge(trauma: float) -> void:
	var y := get_tree().get_first_node_in_group("yard")
	if y == null:
		return
	var p: Variant = y.get("player")
	if not (p is Node) or not is_instance_valid(p):
		return
	var cam: Variant = (p as Node).get("pilot_cam")
	if cam is Node and is_instance_valid(cam) and (cam as Node).has_method("add_trauma"):
		(cam as Node).call("add_trauma", trauma)


## Banner across the top of the screen: "LEGENDARY FIND" in the tier colour
## over the pips and the item name. Mystic gets a double frame and diamonds.
func _banner(seconds: float) -> void:
	var host: Node = get_tree().current_scene if get_tree().current_scene else get_tree().root
	var old := host.get_node_or_null("RareFanfareBanner")
	if old:
		old.free()
	var layer := CanvasLayer.new()
	layer.name = "RareFanfareBanner"
	layer.layer = BANNER_LAYER
	host.add_child(layer)
	var col := Loot.tier_color(tier)
	var mystic := is_mystic()
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	var panel := PanelContainer.new()
	panel.name = "Panel"
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.035, 0.045, 0.88)
	sb.border_color = col
	sb.border_width_top = 2
	sb.border_width_bottom = 2
	sb.border_width_left = 6 if mystic else 3
	sb.border_width_right = 6 if mystic else 3
	sb.shadow_color = Color(col, 0.45)
	sb.shadow_size = 14 if mystic else 8
	sb.content_margin_left = 34
	sb.content_margin_right = 34
	sb.content_margin_top = 10
	sb.content_margin_bottom = 12
	sb.corner_detail = 1
	sb.skew = Vector2(0.18, 0)
	panel.add_theme_stylebox_override("panel", sb)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(panel)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 2)
	panel.add_child(box)
	var head := Label.new()
	head.name = "Head"
	var word := Loot.tier_name(tier).to_upper() + " FIND"
	head.text = ("◆  %s  ◆" % word) if mystic else word
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.add_theme_font_size_override("font_size", 38 if mystic else 34)
	head.add_theme_color_override("font_color", col.lerp(Color.WHITE, 0.15))
	head.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	head.add_theme_constant_override("outline_size", 8)
	box.add_child(head)
	var sub := Label.new()
	sub.name = "Sub"
	sub.text = "%s  %s" % [A11y.pips(tier), title]
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 20)
	sub.add_theme_color_override("font_color", Color(0.93, 0.92, 0.88))
	sub.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	sub.add_theme_constant_override("outline_size", 6)
	box.add_child(sub)
	A11y.scale_text(root)
	# Centred under the top edge, growing both ways; scale from its middle.
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.offset_top = 96
	panel.resized.connect(func() -> void: panel.pivot_offset = panel.size * 0.5)
	panel.modulate.a = 0.0
	var tw := layer.create_tween()
	tw.tween_property(panel, "modulate:a", 1.0, 0.18)
	if not steady:
		panel.scale = Vector2(1.08, 1.08)
		tw.parallel().tween_property(panel, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(maxf(0.5, seconds - 0.6))
	tw.tween_property(panel, "modulate:a", 0.0, 0.4)
	tw.tween_callback(layer.queue_free)

