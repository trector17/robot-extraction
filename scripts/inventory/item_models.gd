class_name ItemModels
extends RefCounted
## Small 3D models for everything that goes in a grid: valuables, keys,
## tools, collectibles, treasure maps, components and attachments. Parts
## reuse RobotBuilder.build_part_preview. Used by ItemIcons to render the
## inventory art; world code can reuse them for pickups and shelves.
##
##   ItemModels.build(parent, "item", "copper_coil", 0.9)   # -> Node3D holder
##
## Models are picked by item id first, then by a keyword in the id, then by
## the item type, so a new item gets a sensible model without code changes
## (add an id branch in _item() to give it its own look).

const B := preload("res://scripts/robot/robot_builder.gd")

const BRASS := Color(0.82, 0.62, 0.3)
const CHROME := Color(0.86, 0.88, 0.92)
const PAPER := Color(0.86, 0.8, 0.64)
const PCB := Color(0.08, 0.34, 0.2)
const CERAMIC := Color(0.93, 0.92, 0.88)
const LEATHER := Color(0.36, 0.22, 0.13)
const GUNMETAL := Color(0.22, 0.23, 0.26)


## Builds the model for a grid entry kind ("part" | "item" | "attachment"
## | "gadget") and id, centred on the origin and scaled to `fit` metres.
static func build(parent: Node3D, kind: String, id: String, fit: float = 0.9, tier: int = -1) -> Node3D:
	if kind == "part":
		return B.build_part_preview(parent, id, fit, "player", tier)
	var holder := Node3D.new()
	holder.name = "ItemModel"
	parent.add_child(holder)
	var model := Node3D.new()
	holder.add_child(model)
	match kind:
		"attachment":
			_attachment(model, id)
			TierStyle.apply(model, tier if tier >= 0 else Attachments.tier(id), id)
		_:
			_item(model, id)
			# Items are unique per id already: rarity adds the aura only.
			TierStyle.apply(model, tier if tier >= 0 else tier_of("item", id), id, false)
	_fit(holder, model, fit)
	return holder


static func _fit(holder: Node3D, model: Node3D, fit: float) -> void:
	var box := AABB()
	var first := true
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var b := B._rel_xform(holder, m) * m.get_aabb()
		box = b if first else box.merge(b)
		first = false
	if first:
		return
	var longest := maxf(box.size.x, maxf(box.size.y, box.size.z))
	holder.scale = Vector3.ONE * (fit / maxf(longest, 0.01))
	model.position -= box.get_center()


static func tier_of(kind: String, id: String) -> int:
	if kind == "attachment":
		return Attachments.tier(id)
	return int(Loot.item_info(id).get("tier", 1))


# ------------------------------------------------------------ materials
static func glass(c: Color, alpha: float = 0.45, glow: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(c, alpha)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.05
	m.metallic = 0.1
	m.metallic_specular = 0.9
	m.rim_enabled = true
	m.rim = 0.6
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = glow
	return m


static func shiny(c: Color, rough: float = 0.25) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = 0.9
	m.roughness = rough
	return m


static func _mat(mi: MeshInstance3D, m: Material) -> MeshInstance3D:
	mi.material_override = m
	mi.set_meta("paint_role", "none")
	return mi


## Hexagonal prism (nuts, bolt heads), axis along +Y.
static func _hex(p: Node3D, r: float, h: float, pos: Vector3, rot: Vector3, c: Color) -> MeshInstance3D:
	return B.add_cone(p, r, r, h, pos, rot, c, false, 6)


## Faceted gem: crown cone over a pavilion cone.
static func _gem(p: Node3D, r: float, pos: Vector3, c: Color, glow: float = 0.6, facets: int = 8) -> void:
	var crown := B.add_cone(p, r, r * 0.6, r * 0.45, pos + Vector3(0, r * 0.22, 0), Vector3.ZERO, c, false, facets)
	_mat(crown, glass(c.lightened(0.15), 0.85, glow))
	var pav := B.add_cone(p, 0.0, r, r * 0.9, pos - Vector3(0, r * 0.45, 0), Vector3.ZERO, c, false, facets)
	_mat(pav, glass(c, 0.9, glow * 0.8))


## Flat plate with a printed face (cards, posters, maps, badges).
static func _sheet(p: Node3D, size: Vector2, pos: Vector3, rot: Vector3, base: Color, face: Color, border: Color) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	n.rotation = rot
	p.add_child(n)
	B.add_plate(n, Vector3(size.x, 0.012, size.y), Vector3.ZERO, border, "none", Vector3.ZERO, 0.004)
	B.add_plate(n, Vector3(size.x * 0.86, 0.014, size.y * 0.86), Vector3(0, 0.002, 0), base, "none", Vector3.ZERO, 0.002)
	B.add_plate(n, Vector3(size.x * 0.7, 0.016, size.y * 0.5), Vector3(0, 0.004, -size.y * 0.1), face, "none", Vector3.ZERO, 0.002)
	return n


# ------------------------------------------------------------ items
static func _item(p: Node3D, id: String) -> void:
	var info := Loot.item_info(id)
	var t := int(info.get("tier", 1))
	var tc := Loot.tier_color(t)
	match id:
		"copper_coil": _coil(p, B.COPPER)
		"old_battery": _battery(p, Color(0.15, 0.35, 0.65), false)
		"fusion_cell": _fusion_cell(p, Color(0.3, 0.9, 1.0))
		"tuned_capacitor": _battery(p, Color(0.42, 0.24, 0.66), true)
		"amethyst_lens": _shard(p, Color(0.72, 0.4, 1.0), GUNMETAL)
		"servo_motor": _servo(p)
		"gold_contacts": _contacts(p)
		"data_shard": _shard(p, Color(0.2, 0.85, 1.0), GUNMETAL)
		"null_shard": _shard(p, Color(0.9, 0.1, 0.15), Color(0.05, 0.05, 0.06))
		"pilot_dogtag": _dogtag(p)
		"relic_idol": _idol(p)
		"brass_fittings": _fittings(p)
		"spark_plugs": _spark_plugs(p)
		"radio_valve": _valve(p)
		"hydraulic_pump": _pump(p)
		"slag_ingot": _ingot(p, Color(0.2, 0.18, 0.17), Color(1.0, 0.45, 0.1))
		"courier_satchel": _satchel(p)
		"nav_chip": _chip(p, Color(0.3, 0.9, 1.0))
		"crucible_glass": _glass_shards(p)
		"pilot_wings": _wings(p)
		"quantum_relay": _relay(p)
		"warden_badge": _badge(p, BRASS, Color(0.3, 0.7, 1.0))
		"titan_bolt": _bolt(p)
		"golden_gear": _gear(p, B.GOLD, true)
		"matron_eye": _eye(p)
		"recall_tag": _recall_tag(p)
		"cipher_core": _cipher_core(p)
		"kings_cog", "warden_lockplate", "titan_piston": _boss_component(p, id)  # C83
		"pry_bar": _pry_bar(p)
		"arc_cutter": _arc_cutter(p)
		"cipher_spike": _spike(p, Color(0.65, 0.3, 1.0))
		"codebreaker": _codebreaker(p)
		"null_key": _key(p, Color(0.08, 0.08, 0.09), Color(1.0, 0.15, 0.15), true)
		"cipher_keycard": _keycard(p, Color(0.35, 0.2, 0.6), Color(0.7, 0.4, 1.0))
		"ember_sigil": _sigil(p, Color(0.35, 0.12, 0.06), Color(1.0, 0.35, 0.05))
		"matrons_cipher": _sigil(p, Color(0.25, 0.1, 0.12), Color(1.0, 0.2, 0.3))
		"vault_code": _code_slip(p)
		"warden_seal": _badge(p, GUNMETAL, Color(0.3, 0.7, 1.0))
		_: _item_generic(p, id, info, t, tc)


static func _item_generic(p: Node3D, id: String, info: Dictionary, t: int, tc: Color) -> void:
	var type := String(info.get("type", ""))
	if id.begins_with("card_"):
		_card(p, id, t, tc)
		return
	if id.begins_with("fig_"):
		_figure(p, id, t, tc)
		return
	if id.begins_with("poster_"):
		_poster(p, id, tc)
		return
	if id.begins_with("gem_"):
		_gem_item(p, id, t)
		return
	if id.begins_with("watch_"):
		_watch(p, id, t)
		return
	if id.begins_with("tmap_") or type == "treasure_map":
		_map(p, t)
		return
	if type == "key" or id.ends_with("_key"):
		var kc: Color = [Color(0.45, 0.3, 0.2), Color(0.5, 0.36, 0.24), BRASS, BRASS, Color(0.5, 0.32, 0.72), B.GOLD, B.GOLD][clampi(t, 0, 6)]
		_key(p, kc, tc, t >= 4)
		return
	if type == "tool":
		_pry_bar(p)
		return
	if type == "component":
		_cipher_core(p)
		return
	if type == "salvage":
		SalvageModels.build(p, id)  # C80 typed salvage
		return
	if type == "collectible":
		_gem_item(p, id, t)
		return
	# Plain valuable: a tagged salvage block.
	B.add_plate(p, Vector3(0.5, 0.3, 0.35), Vector3.ZERO, GUNMETAL, "none")
	B.add_glow(p, Vector3(0.3, 0.02, 0.1), Vector3(0, 0.16, 0), tc, 2.0)


static func _coil(p: Node3D, c: Color) -> void:
	B.add_rod(p, 0.09, 0.9, Vector3.ZERO, Vector3(0, 0, PI / 2), Color(0.3, 0.3, 0.32))
	for i in 13:
		var tm := B.add_torus(p, 0.08, 0.2, Vector3(-0.33 + i * 0.055, 0, 0), Vector3(0, 0, PI / 2), c)
		_mat(tm, shiny(c.lightened(0.05 * (i % 2)), 0.3))
	for x in [-0.42, 0.42]:
		B.add_cylinder(p, 0.24, 0.04, Vector3(x, 0, 0), Vector3(0, 0, PI / 2), Color(0.15, 0.15, 0.16))
	B.add_strut(p, Vector3(0.44, 0.0, 0.0), Vector3(0.55, 0.12, 0.08), 0.02, c)


static func _battery(p: Node3D, c: Color, _glow: bool) -> void:
	B.add_cylinder(p, 0.2, 0.7, Vector3.ZERO, Vector3.ZERO, c)
	B.add_cylinder(p, 0.205, 0.2, Vector3(0, 0.12, 0), Vector3.ZERO, CERAMIC)
	B.add_cylinder(p, 0.205, 0.05, Vector3(0, -0.33, 0), Vector3.ZERO, CHROME)
	_mat(B.add_cylinder(p, 0.07, 0.08, Vector3(0, 0.39, 0), Vector3.ZERO, CHROME), shiny(CHROME))
	_mat(B.add_cylinder(p, 0.19, 0.03, Vector3(0, 0.355, 0), Vector3.ZERO, CHROME), shiny(CHROME, 0.4))
	B.add_glow(p, Vector3(0.05, 0.12, 0.02), Vector3(0, 0.12, 0.2), Color(0.95, 0.3, 0.2), 1.5)
	# a dent of rust
	B.add_sphere(p, 0.05, Vector3(0.13, -0.15, 0.13), Color(0.45, 0.25, 0.12))


static func _fusion_cell(p: Node3D, c: Color) -> void:
	_mat(B.add_cylinder(p, 0.2, 0.62, Vector3.ZERO, Vector3.ZERO, c), glass(c, 0.35, 0.6))
	B.add_cylinder(p, 0.08, 0.56, Vector3.ZERO, Vector3.ZERO, c).material_override = B.make_mat(c, true, 5.0)
	for y in [-0.36, 0.36]:
		B.add_cylinder(p, 0.24, 0.12, Vector3(0, y, 0), Vector3.ZERO, GUNMETAL)
		B.add_torus(p, 0.22, 0.26, Vector3(0, y, 0), Vector3.ZERO, B.HAZARD)
	for a in 4:
		var ang := a * PI / 2 + PI / 4
		B.add_rod(p, 0.025, 0.62, Vector3(cos(ang) * 0.22, 0, sin(ang) * 0.22), Vector3.ZERO, CHROME)
	_mat(B.add_cylinder(p, 0.06, 0.08, Vector3(0, 0.46, 0), Vector3.ZERO, CHROME), shiny(CHROME))


static func _servo(p: Node3D) -> void:
	B.add_plate(p, Vector3(0.5, 0.36, 0.3), Vector3.ZERO, Color(0.1, 0.1, 0.11), "none")
	B.add_plate(p, Vector3(0.72, 0.05, 0.3), Vector3(0, 0.06, 0), Color(0.12, 0.12, 0.13), "none")
	for x in [-0.31, 0.31]:
		B.add_cylinder(p, 0.035, 0.06, Vector3(x, 0.06, 0), Vector3.ZERO, CHROME)
	B.add_cylinder(p, 0.12, 0.1, Vector3(-0.1, 0.23, 0), Vector3.ZERO, Color(0.12, 0.12, 0.13))
	_mat(B.add_cylinder(p, 0.03, 0.12, Vector3(-0.1, 0.3, 0), Vector3.ZERO, BRASS), shiny(BRASS))
	var horn := B.add_plate(p, Vector3(0.36, 0.025, 0.07), Vector3(-0.02, 0.36, 0), CERAMIC, "none")
	horn.rotation.y = 0.5
	B.add_plate(p, Vector3(0.3, 0.12, 0.01), Vector3(0.0, -0.02, 0.155), Color(0.9, 0.75, 0.2), "none")
	for i in 3:
		var w := B.add_cylinder(p, 0.012, 0.35, Vector3(0.28, -0.12 + i * 0.03, 0.05), Vector3(0, 0, PI / 2), [Color(0.8, 0.1, 0.1), Color(0.1, 0.1, 0.1), Color(0.9, 0.8, 0.2)][i])
		w.position.x = 0.4


static func _contacts(p: Node3D) -> void:
	B.add_plate(p, Vector3(0.8, 0.04, 0.32), Vector3.ZERO, PCB, "none", Vector3.ZERO, 0.01)
	for i in 10:
		_mat(B.add_box(p, Vector3(0.05, 0.02, 0.12), Vector3(-0.34 + i * 0.075, 0.025, 0.12), B.GOLD), shiny(B.GOLD, 0.2))
	B.add_plate(p, Vector3(0.22, 0.05, 0.14), Vector3(-0.12, 0.04, -0.05), Color(0.06, 0.06, 0.07), "none")
	B.add_plate(p, Vector3(0.1, 0.05, 0.1), Vector3(0.2, 0.04, -0.05), Color(0.06, 0.06, 0.07), "none")
	for i in 4:
		B.add_cylinder(p, 0.025, 0.08, Vector3(0.05 + i * 0.05, 0.06, -0.1), Vector3.ZERO, [Color(0.2, 0.3, 0.8), B.COPPER, CERAMIC, Color(0.2, 0.3, 0.8)][i])


static func _shard(p: Node3D, c: Color, clamp_c: Color) -> void:
	var cr := B.add_cone(p, 0.13, 0.0, 0.5, Vector3(0, 0.2, 0), Vector3(0, 0, 0.12), c, false, 5)
	_mat(cr, glass(c, 0.85, 1.4))
	var cb := B.add_cone(p, 0.0, 0.13, 0.3, Vector3(0.03, -0.18, 0), Vector3(0, 0, 0.12), c, false, 5)
	_mat(cb, glass(c.darkened(0.2), 0.85, 1.0))
	B.add_plate(p, Vector3(0.36, 0.08, 0.24), Vector3(0.02, -0.03, 0), clamp_c, "none")
	B.add_glow(p, Vector3(0.2, 0.012, 0.01), Vector3(0.02, -0.03, 0.122), c, 3.0)
	for x in [-0.13, 0.17]:
		_mat(B.add_cylinder(p, 0.02, 0.1, Vector3(x, -0.03, 0.12), Vector3(PI / 2, 0, 0), CHROME), shiny(CHROME))


static func _dogtag(p: Node3D) -> void:
	for i in 2:
		var tag := B.add_plate(p, Vector3(0.32, 0.02, 0.5), Vector3(i * 0.12, i * 0.03, i * 0.08), CHROME, "none", Vector3(0, i * 0.35, 0), 0.008)
		_mat(tag, shiny(CHROME.darkened(i * 0.15), 0.35))
		for row in 3:
			B.add_box(p, Vector3(0.2 - row * 0.04, 0.008, 0.03), Vector3(i * 0.12, 0.016 + i * 0.03, i * 0.08 - 0.08 + row * 0.08), Color(0.35, 0.36, 0.4))
	for k in 9:
		var ang := k * 0.32
		B.add_torus(p, 0.012, 0.028, Vector3(-0.05 + sin(ang) * 0.3, 0.0, -0.3 - cos(ang) * 0.18), Vector3(PI / 2 * (k % 2), ang, 0), CHROME)


static func _idol(p: Node3D) -> void:
	_mat(B.add_cylinder(p, 0.24, 0.1, Vector3(0, -0.4, 0), Vector3.ZERO, GUNMETAL), shiny(GUNMETAL, 0.4))
	_mat(B.add_cone(p, 0.2, 0.12, 0.42, Vector3(0, -0.14, 0), Vector3.ZERO, CHROME, false, 8), shiny(CHROME, 0.08))
	_mat(B.add_sphere(p, 0.15, Vector3(0, 0.17, 0), CHROME), shiny(CHROME, 0.05))
	B.add_torus(p, 0.16, 0.2, Vector3(0, 0.17, 0), Vector3(PI / 2, 0, 0), B.GOLD, false)
	for s in [-1, 1]:
		_mat(B.add_strut(p, Vector3(s * 0.15, 0.0, 0), Vector3(s * 0.3, 0.2, 0.05), 0.06, CHROME), shiny(CHROME, 0.1))
	B.add_glow(p, Vector3(0.18, 0.03, 0.02), Vector3(0, 0.2, 0.14), Color(1.0, 0.2, 0.25), 4.0)
	B.add_sphere(p, 0.04, Vector3(0, 0.36, 0), Color(1.0, 0.2, 0.25), true)


static func _fittings(p: Node3D) -> void:
	_mat(B.add_rod(p, 0.07, 0.45, Vector3(-0.1, 0, 0), Vector3(0, 0, PI / 2), BRASS), shiny(BRASS, 0.3))
	_mat(B.add_rod(p, 0.07, 0.35, Vector3(0.12, 0.15, 0), Vector3.ZERO, BRASS), shiny(BRASS, 0.3))
	_mat(B.add_sphere(p, 0.09, Vector3(0.12, 0, 0), BRASS), shiny(BRASS, 0.3))
	for pos in [Vector3(-0.32, 0, 0), Vector3(0.12, 0.33, 0)]:
		var rot := Vector3(0, 0, PI / 2) if pos.x < 0 else Vector3.ZERO
		_mat(_hex(p, 0.1, 0.07, pos, rot, BRASS.darkened(0.1)), shiny(BRASS.darkened(0.15), 0.35))
	_mat(B.add_rod(p, 0.06, 0.3, Vector3(-0.05, -0.05, 0.25), Vector3(PI / 2, 0, 0), BRASS), shiny(BRASS.darkened(0.25), 0.5))
	_mat(_hex(p, 0.06, 0.06, Vector3(0.25, -0.1, 0.2), Vector3.ZERO, BRASS), shiny(BRASS, 0.35))


static func _spark_plugs(p: Node3D) -> void:
	B.add_plate(p, Vector3(0.75, 0.08, 0.26), Vector3(0, -0.24, 0), Color(0.55, 0.42, 0.25), "none")
	for i in 4:
		var x := -0.27 + i * 0.18
		var tilt := (i - 1.5) * 0.06
		var n := Node3D.new()
		n.position = Vector3(x, 0, 0)
		n.rotation.z = tilt
		p.add_child(n)
		_mat(B.add_cylinder(n, 0.05, 0.28, Vector3(0, 0.08, 0), Vector3.ZERO, CERAMIC), shiny(CERAMIC, 0.15))
		_mat(_hex(n, 0.07, 0.07, Vector3(0, -0.1, 0), Vector3.ZERO, CHROME), shiny(CHROME, 0.25))
		B.add_rod(n, 0.035, 0.1, Vector3(0, -0.18, 0), Vector3.ZERO, CHROME.darkened(0.2))
		B.add_rod(n, 0.02, 0.06, Vector3(0, 0.25, 0), Vector3.ZERO, CHROME)
		B.add_torus(n, 0.04, 0.055, Vector3(0, 0.15, 0), Vector3.ZERO, Color(0.8, 0.2, 0.15))


static func _valve(p: Node3D) -> void:
	B.add_cylinder(p, 0.17, 0.14, Vector3(0, -0.36, 0), Vector3.ZERO, Color(0.12, 0.1, 0.08))
	for i in 7:
		var a := i * TAU / 7
		B.add_rod(p, 0.012, 0.12, Vector3(cos(a) * 0.1, -0.48, sin(a) * 0.1), Vector3.ZERO, CHROME)
	_mat(B.add_cylinder(p, 0.15, 0.5, Vector3(0, -0.05, 0), Vector3.ZERO, Color(0.9, 0.95, 1.0)), glass(Color(0.85, 0.92, 1.0), 0.3))
	_mat(B.add_sphere(p, 0.15, Vector3(0, 0.2, 0), Color(0.9, 0.95, 1.0)), glass(Color(0.85, 0.92, 1.0), 0.3))
	B.add_plate(p, Vector3(0.16, 0.24, 0.02), Vector3(0, -0.05, 0), Color(0.3, 0.3, 0.32), "none")
	B.add_glow(p, Vector3(0.03, 0.22, 0.03), Vector3(0, -0.05, 0.03), Color(1.0, 0.55, 0.15), 6.0)
	B.add_sphere(p, 0.06, Vector3(0, -0.05, 0.03), Color(1.0, 0.5, 0.1), true)


static func _pump(p: Node3D) -> void:
	B.add_cylinder(p, 0.14, 0.6, Vector3(0, 0, 0), Vector3(0, 0, PI / 2), Color(0.75, 0.2, 0.12))
	_mat(B.add_rod(p, 0.05, 0.4, Vector3(0.45, 0, 0), Vector3(0, 0, PI / 2), CHROME), shiny(CHROME, 0.1))
	B.add_plate(p, Vector3(0.22, 0.32, 0.32), Vector3(-0.38, 0, 0), Color(0.2, 0.2, 0.22), "none")
	for x in [-0.2, 0.0, 0.2]:
		B.add_torus(p, 0.14, 0.17, Vector3(x, 0, 0), Vector3(0, 0, PI / 2), Color(0.15, 0.15, 0.16))
	B.add_cylinder(p, 0.07, 0.08, Vector3(0.66, 0, 0), Vector3(0, 0, PI / 2), Color(0.2, 0.2, 0.22))
	var hose := B.add_torus(p, 0.03, 0.06, Vector3(-0.38, 0.22, 0.1), Vector3(0.3, 0, 0), B.RUBBER)
	hose.scale = Vector3(1.6, 1, 1.6)
	B.add_sphere(p, 0.05, Vector3(0.1, -0.16, 0.08), Color(0.25, 0.18, 0.05))  # oil drip


static func _ingot(p: Node3D, c: Color, glow: Color) -> void:
	B.add_cone(p, 0.42, 0.32, 0.22, Vector3.ZERO, Vector3.ZERO, c, false, 4).rotation.y = PI / 4
	for i in 4:
		var g := B.add_glow(p, Vector3(0.24 - i * 0.04, 0.01, 0.015), Vector3(-0.12 + i * 0.08, 0.112, -0.1 + i * 0.06), glow, 4.0)
		g.rotation.y = 0.6 * (1 - 2 * (i % 2))
	B.add_glow(p, Vector3(0.01, 0.12, 0.2), Vector3(0.24, 0.0, 0.05), glow, 3.0)


static func _satchel(p: Node3D) -> void:
	B.fam_hint = "cloth"
	B.add_plate(p, Vector3(0.66, 0.46, 0.2), Vector3.ZERO, LEATHER, "none", Vector3.ZERO, 0.08)
	B.add_plate(p, Vector3(0.68, 0.3, 0.04), Vector3(0, 0.1, 0.11), LEATHER.lightened(0.08), "none", Vector3(0.15, 0, 0), 0.03)
	B.add_plate(p, Vector3(0.06, 0.32, 0.03), Vector3(-0.18, 0.06, 0.13), LEATHER.darkened(0.3), "none")
	B.add_plate(p, Vector3(0.06, 0.32, 0.03), Vector3(0.18, 0.06, 0.13), LEATHER.darkened(0.3), "none")
	B.fam_hint = ""
	for x in [-0.18, 0.18]:
		_mat(B.add_box(p, Vector3(0.08, 0.06, 0.02), Vector3(x, -0.07, 0.14), BRASS), shiny(BRASS, 0.3))
	B.add_plate(p, Vector3(0.14, 0.1, 0.02), Vector3(0, 0.12, 0.14), Color(0.8, 0.1, 0.1), "none")  # wax seal
	var strap := B.add_torus(p, 0.3, 0.34, Vector3(0, 0.25, 0), Vector3(0, 0, 0), LEATHER.darkened(0.2))
	strap.scale = Vector3(1.0, 1.0, 0.35)
	strap.rotation.x = PI / 2


static func _chip(p: Node3D, glow: Color) -> void:
	B.add_plate(p, Vector3(0.62, 0.05, 0.44), Vector3.ZERO, PCB, "none", Vector3.ZERO, 0.01)
	B.add_plate(p, Vector3(0.26, 0.06, 0.26), Vector3(0, 0.05, 0), Color(0.07, 0.07, 0.08), "none")
	B.add_glow(p, Vector3(0.12, 0.012, 0.12), Vector3(0, 0.085, 0), glow, 3.0)
	for i in 7:
		for s in [-1, 1]:
			_mat(B.add_box(p, Vector3(0.025, 0.015, 0.06), Vector3(-0.12 + i * 0.04, 0.03, s * 0.17), B.GOLD), shiny(B.GOLD, 0.2))
	for i in 8:
		_mat(B.add_box(p, Vector3(0.04, 0.01, 0.08), Vector3(-0.27 + i * 0.075, 0.03, 0.18), B.GOLD), shiny(B.GOLD, 0.2))
	B.add_cylinder(p, 0.03, 0.04, Vector3(0.24, 0.05, -0.15), Vector3.ZERO, CHROME)


static func _glass_shards(p: Node3D) -> void:
	var cols := [Color(0.9, 0.4, 1.0), Color(0.3, 0.9, 1.0), Color(1.0, 0.75, 0.2), Color(0.4, 1.0, 0.55)]
	for i in 5:
		var c: Color = cols[i % cols.size()]
		var sh := B.add_cone(p, 0.12 - i * 0.012, 0.0, 0.55 - i * 0.06, Vector3(-0.2 + i * 0.1, 0.0, (i % 2) * 0.08), Vector3(0, i * 0.7, -0.5 + i * 0.25), c, false, 3)
		_mat(sh, glass(c, 0.55, 0.5))
	B.add_plate(p, Vector3(0.7, 0.05, 0.35), Vector3(0, -0.25, 0), Color(0.18, 0.16, 0.15), "none")


static func _wings(p: Node3D) -> void:
	for s in [-1, 1]:
		for k in 4:
			var f := B.add_plate(p, Vector3(0.34 - k * 0.05, 0.02, 0.07), Vector3(s * (0.24 + k * 0.02), 0.0, -0.08 + k * 0.06), B.GOLD, "none", Vector3(0, s * (0.25 + k * 0.08), 0), 0.01)
			_mat(f, shiny(B.GOLD.darkened(k * 0.06), 0.2))
	_mat(B.add_cylinder(p, 0.13, 0.04, Vector3.ZERO, Vector3.ZERO, B.GOLD), shiny(B.GOLD, 0.15))
	B.add_cylinder(p, 0.08, 0.05, Vector3(0, 0.01, 0), Vector3.ZERO, Color(0.15, 0.3, 0.7))
	B.add_glow(p, Vector3(0.05, 0.01, 0.05), Vector3(0, 0.04, 0), Color(1, 1, 1), 1.5)


static func _relay(p: Node3D) -> void:
	B.add_plate(p, Vector3(0.7, 0.08, 0.3), Vector3(0, -0.25, 0), GUNMETAL, "none")
	var c := Color(0.75, 0.4, 1.0)
	for s in [-1, 1]:
		_mat(B.add_sphere(p, 0.13, Vector3(s * 0.22, 0.02, 0), c), glass(c, 0.6, 1.6))
		B.add_sphere(p, 0.05, Vector3(s * 0.22, 0.02, 0), Color.WHITE, true)
		B.add_torus(p, 0.15, 0.18, Vector3(s * 0.22, 0.02, 0), Vector3(PI / 2, 0, s * 0.5), CHROME)
		B.add_rod(p, 0.03, 0.2, Vector3(s * 0.22, -0.15, 0), Vector3.ZERO, CHROME)
	B.add_glow(p, Vector3(0.3, 0.015, 0.015), Vector3(0, 0.02, 0), c, 5.0)


static func _badge(p: Node3D, base: Color, gem: Color) -> void:
	var sh := B.add_cone(p, 0.32, 0.32, 0.05, Vector3.ZERO, Vector3(PI / 2, 0, 0), base, false, 6)
	_mat(sh, shiny(base, 0.3))
	sh.scale = Vector3(0.85, 1, 1.1)
	_mat(B.add_cone(p, 0.24, 0.24, 0.06, Vector3(0, 0, 0.01), Vector3(PI / 2, 0, 0), base, false, 6), shiny(base.darkened(0.3), 0.4))
	for k in 5:
		var a := k * TAU / 5
		var pt := B.add_cone(p, 0.05, 0.0, 0.14, Vector3(sin(a) * 0.08, cos(a) * 0.08, 0.04), Vector3(0, 0, -a), B.GOLD, false, 4)
		_mat(pt, shiny(B.GOLD, 0.2))
	_gem(p, 0.06, Vector3(0, 0, 0.07), gem, 1.2)


static func _bolt(p: Node3D) -> void:
	var steel := Color(0.4, 0.38, 0.36)
	_mat(_hex(p, 0.3, 0.2, Vector3(0, 0.38, 0), Vector3.ZERO, steel), shiny(steel, 0.5))
	B.add_cylinder(p, 0.32, 0.04, Vector3(0, 0.26, 0), Vector3.ZERO, steel.darkened(0.2))
	B.add_rod(p, 0.15, 0.7, Vector3(0, -0.1, 0), Vector3.ZERO, steel)
	for i in 11:
		B.add_torus(p, 0.14, 0.175, Vector3(0, -0.4 + i * 0.05, 0), Vector3(0.12, 0, 0), steel.darkened(0.1))
	B.add_sphere(p, 0.07, Vector3(0.12, -0.25, 0.1), Color(0.5, 0.26, 0.1))
	B.add_glow(p, Vector3(0.18, 0.01, 0.03), Vector3(0, 0.485, 0), Color(1.0, 0.45, 0.1), 2.5)


static func _gear(p: Node3D, c: Color, gleam: bool) -> void:
	var m := shiny(c, 0.15 if gleam else 0.5)
	_mat(B.add_cylinder(p, 0.36, 0.1, Vector3.ZERO, Vector3(PI / 2, 0, 0), c), m)
	for k in 14:
		var a := k * TAU / 14
		var tooth := B.add_box(p, Vector3(0.1, 0.1, 0.1), Vector3(cos(a) * 0.42, sin(a) * 0.42, 0), c)
		tooth.rotation.z = a
		_mat(tooth, m)
	for k in 5:
		var a := k * TAU / 5 + 0.3
		B.add_cylinder(p, 0.07, 0.11, Vector3(cos(a) * 0.2, sin(a) * 0.2, 0), Vector3(PI / 2, 0, 0), Color(0.05, 0.05, 0.05))
	_mat(B.add_cylinder(p, 0.1, 0.14, Vector3.ZERO, Vector3(PI / 2, 0, 0), c), shiny(c.darkened(0.15), 0.2))
	B.add_cylinder(p, 0.045, 0.16, Vector3.ZERO, Vector3(PI / 2, 0, 0), Color(0.05, 0.05, 0.05))


static func _eye(p: Node3D) -> void:
	_mat(B.add_cylinder(p, 0.34, 0.22, Vector3.ZERO, Vector3(PI / 2, 0, 0), GUNMETAL), shiny(GUNMETAL, 0.4))
	B.add_torus(p, 0.27, 0.36, Vector3(0, 0, 0.11), Vector3(PI / 2, 0, 0), CHROME)
	_mat(B.add_sphere(p, 0.25, Vector3(0, 0, 0.08), Color(1.0, 0.15, 0.2)), glass(Color(1.0, 0.15, 0.2), 0.85, 1.2))
	B.add_sphere(p, 0.09, Vector3(0, 0, 0.3), Color(1.0, 0.85, 0.3), true)
	for k in 6:
		var a := k * TAU / 6
		B.add_plate(p, Vector3(0.05, 0.12, 0.06), Vector3(cos(a) * 0.36, sin(a) * 0.36, -0.02), Color(0.5, 0.12, 0.12), "none", Vector3(0, 0, a))
	for k in 3:
		B.add_strut(p, Vector3(-0.3 + k * 0.08, -0.3, -0.1), Vector3(-0.45 + k * 0.05, -0.55, -0.15), 0.03, [B.RUBBER, Color(0.6, 0.1, 0.1), CHROME][k])


static func _recall_tag(p: Node3D) -> void:
	B.add_plate(p, Vector3(0.36, 0.08, 0.5), Vector3.ZERO, Color(0.9, 0.85, 0.75), "none", Vector3.ZERO, 0.03)
	B.add_plate(p, Vector3(0.36, 0.085, 0.12), Vector3(0, 0, -0.12), B.HAZARD, "none")
	B.add_torus(p, 0.035, 0.06, Vector3(0, 0, -0.2), Vector3.ZERO, CHROME)
	B.add_glow(p, Vector3(0.18, 0.01, 0.1), Vector3(0, 0.045, 0.1), Color(0.3, 1.0, 0.5), 3.0)
	B.add_rod(p, 0.012, 0.3, Vector3(0.12, 0.15, 0.2), Vector3(0.3, 0, 0), CHROME)
	B.add_sphere(p, 0.025, Vector3(0.12, 0.3, 0.25), Color(0.3, 1.0, 0.5), true)


static func _cipher_core(p: Node3D) -> void:
	var c := Color(0.65, 0.3, 1.0)
	B.add_plate(p, Vector3(0.44, 0.44, 0.44), Vector3.ZERO, Color(0.1, 0.09, 0.13), "none", Vector3(0, PI / 4, 0), 0.06)
	for f in 4:
		var a := f * PI / 2 + PI / 4
		var g := B.add_glow(p, Vector3(0.025, 0.3, 0.012), Vector3(sin(a) * 0.31, 0, cos(a) * 0.31), c, 4.0)
		g.rotation.y = a
		var g2 := B.add_glow(p, Vector3(0.16, 0.025, 0.012), Vector3(sin(a) * 0.31, 0.1, cos(a) * 0.31), c, 4.0)
		g2.rotation.y = a
	_mat(B.add_sphere(p, 0.12, Vector3(0, 0.3, 0), c), glass(c, 0.8, 2.0))
	for k in 4:
		var a2 := k * PI / 2
		B.add_rod(p, 0.02, 0.12, Vector3(cos(a2) * 0.1, 0.26, sin(a2) * 0.1), Vector3(0, 0, 0), CHROME)


## C83 boss components: each built from its boss's look so it reads at a glance.
static func _boss_component(p: Node3D, id: String) -> void:
	match id:
		"kings_cog":  # a crown-tooth cog: tarnished brass gear, gold crown points, ruby
			_gear(p, BRASS.darkened(0.15), false)
			for k in 5:
				var a := -0.9 + k * 0.45
				var pt := B.add_cone(p, 0.06, 0.0, 0.2, Vector3(sin(a) * 0.5, cos(a) * 0.5, 0), Vector3(0, 0, -a), B.GOLD, false, 4)
				_mat(pt, shiny(B.GOLD, 0.15))
				_gem(p, 0.035, Vector3(sin(a) * 0.62, cos(a) * 0.62, 0.02), Color(0.9, 0.1, 0.2), 1.0)
			_gem(p, 0.07, Vector3(0, 0, 0.09), Color(0.95, 0.15, 0.2), 1.4)
		"warden_lockplate":  # a vault lock plate: gunmetal slab, chrome bolts, blue keyhole glow
			_mat(B.add_plate(p, Vector3(0.62, 0.62, 0.1), Vector3.ZERO, GUNMETAL, "none", Vector3.ZERO, 0.04), shiny(GUNMETAL, 0.45))
			B.add_plate(p, Vector3(0.5, 0.5, 0.02), Vector3(0, 0, 0.055), Color(0.14, 0.15, 0.18), "none", Vector3.ZERO)
			for k in 4:
				var a := k * PI / 2 + PI / 4
				_mat(B.add_sphere(p, 0.045, Vector3(cos(a) * 0.3, sin(a) * 0.3, 0.06), CHROME), shiny(CHROME, 0.1))
			B.add_torus(p, 0.1, 0.15, Vector3(0, 0.04, 0.07), Vector3(PI / 2, 0, 0), BRASS)
			B.add_glow(p, Vector3(0.05, 0.05, 0.01), Vector3(0, 0.04, 0.08), Color(0.3, 0.7, 1.0), 4.0)
			B.add_glow(p, Vector3(0.025, 0.12, 0.01), Vector3(0, -0.06, 0.08), Color(0.3, 0.7, 1.0), 4.0)
			B.add_plate(p, Vector3(0.62, 0.06, 0.04), Vector3(0, -0.26, 0.06), B.HAZARD, "none", Vector3.ZERO)
		"titan_piston":  # a hydraulic piston: scorched steel cylinder, chrome rod, glowing slag seam
			var steel := Color(0.36, 0.34, 0.32)
			_mat(B.add_cylinder(p, 0.17, 0.5, Vector3(0, -0.12, 0), Vector3.ZERO, steel), shiny(steel, 0.55))
			_mat(B.add_rod(p, 0.07, 0.42, Vector3(0, 0.3, 0), Vector3.ZERO, CHROME), shiny(CHROME, 0.08))
			for i in 3:
				B.add_torus(p, 0.17, 0.2, Vector3(0, -0.32 + i * 0.2, 0), Vector3.ZERO, steel.darkened(0.3))
			B.add_cylinder(p, 0.1, 0.08, Vector3(0, 0.52, 0), Vector3(PI / 2, 0, 0), steel.darkened(0.2))
			B.add_glow(p, Vector3(0.35, 0.02, 0.35), Vector3(0, 0.0, 0), Color(1.0, 0.45, 0.1), 3.0)
			B.add_strut(p, Vector3(0.17, -0.3, 0), Vector3(0.3, -0.45, 0.05), 0.03, B.RUBBER)


static func _pry_bar(p: Node3D) -> void:
	var c := Color(0.6, 0.14, 0.1)
	B.add_rod(p, 0.035, 0.9, Vector3.ZERO, Vector3(0, 0, PI / 2 - 0.15), c)
	B.add_strut(p, Vector3(0.44, -0.06, 0), Vector3(0.52, 0.08, 0), 0.06, c)
	B.add_strut(p, Vector3(0.52, 0.08, 0), Vector3(0.48, 0.16, 0), 0.05, c)
	var claw := B.add_box(p, Vector3(0.08, 0.025, 0.08), Vector3(-0.46, 0.05, 0), CHROME)
	claw.rotation.z = 0.5
	B.add_cylinder(p, 0.05, 0.22, Vector3(0.18, 0.03, 0), Vector3(0, 0, PI / 2 - 0.15), Color(0.1, 0.1, 0.1))


static func _arc_cutter(p: Node3D) -> void:
	B.add_cylinder(p, 0.07, 0.4, Vector3(-0.2, -0.05, 0), Vector3(0, 0, PI / 2), Color(0.15, 0.3, 0.6))
	for i in 4:
		B.add_torus(p, 0.065, 0.08, Vector3(-0.35 + i * 0.07, -0.05, 0), Vector3(0, 0, PI / 2), B.RUBBER)
	B.add_plate(p, Vector3(0.18, 0.18, 0.16), Vector3(0.05, 0.0, 0), Color(0.18, 0.18, 0.2), "none")
	B.add_rod(p, 0.03, 0.3, Vector3(0.28, 0.04, 0), Vector3(0, 0, PI / 2 - 0.3), CHROME)
	B.add_cone(p, 0.04, 0.015, 0.08, Vector3(0.44, 0.09, 0), Vector3(0, 0, -PI / 2 - 0.3), CHROME)
	B.add_sphere(p, 0.04, Vector3(0.5, 0.12, 0), Color(0.5, 0.7, 1.0), true)
	B.add_glow(p, Vector3(0.06, 0.04, 0.01), Vector3(0.05, 0.03, 0.085), B.HAZARD, 2.0)
	B.add_strut(p, Vector3(-0.4, -0.05, 0), Vector3(-0.5, -0.2, 0.05), 0.03, B.RUBBER)


static func _spike(p: Node3D, c: Color) -> void:
	B.add_cylinder(p, 0.07, 0.3, Vector3(-0.25, 0, 0), Vector3(0, 0, PI / 2), Color(0.12, 0.1, 0.15))
	B.add_torus(p, 0.07, 0.09, Vector3(-0.1, 0, 0), Vector3(0, 0, PI / 2), CHROME)
	_mat(B.add_cone(p, 0.06, 0.0, 0.45, Vector3(0.15, 0, 0), Vector3(0, 0, -PI / 2), CHROME, false, 6), shiny(CHROME, 0.1))
	for i in 3:
		B.add_glow(p, Vector3(0.02, 0.012, 0.15), Vector3(-0.35 + i * 0.08, 0.07, 0), c, 4.0)
	B.add_glow(p, Vector3(0.3, 0.008, 0.008), Vector3(0.15, 0.02, 0.0), c, 5.0)


static func _codebreaker(p: Node3D) -> void:
	B.add_plate(p, Vector3(0.44, 0.1, 0.62), Vector3.ZERO, Color(0.16, 0.14, 0.12), "none")
	B.add_glow(p, Vector3(0.32, 0.012, 0.22), Vector3(0, 0.055, -0.14), Color(1.0, 0.55, 0.1), 2.0)
	for r in 3:
		for c in 3:
			B.add_plate(p, Vector3(0.08, 0.03, 0.06), Vector3(-0.1 + c * 0.1, 0.06, 0.07 + r * 0.075), Color(0.4, 0.4, 0.42), "none")
	B.add_rod(p, 0.015, 0.35, Vector3(0.16, 0.2, -0.3), Vector3.ZERO, CHROME)
	B.add_sphere(p, 0.03, Vector3(0.16, 0.38, -0.3), Color(1.0, 0.3, 0.1), true)
	for i in 2:
		B.add_strut(p, Vector3(-0.12 + i * 0.08, 0, -0.31), Vector3(-0.2 + i * 0.08, -0.05, -0.5), 0.025, [Color(0.8, 0.15, 0.1), Color(0.1, 0.1, 0.1)][i])


static func _key(p: Node3D, c: Color, glow: Color, ornate: bool) -> void:
	var m := shiny(c, 0.3)
	_mat(B.add_torus(p, 0.1, 0.18, Vector3(-0.3, 0, 0), Vector3(PI / 2, 0, 0), c), m)
	_mat(B.add_rod(p, 0.035, 0.55, Vector3(0.1, 0, 0), Vector3(0, 0, PI / 2), c), m)
	for i in 3:
		_mat(B.add_box(p, Vector3(0.05, 0.08 + (i % 2) * 0.04, 0.03), Vector3(0.24 + i * 0.07, -0.06 - (i % 2) * 0.02, 0), c), m)
	_mat(B.add_cylinder(p, 0.06, 0.05, Vector3(-0.1, 0, 0), Vector3(0, 0, PI / 2), c), m)
	if ornate:
		B.add_sphere(p, 0.06, Vector3(-0.3, 0, 0), glow, true)
		for k in 4:
			var a := k * PI / 2 + PI / 4
			_mat(B.add_cone(p, 0.03, 0.0, 0.07, Vector3(-0.3 + cos(a) * 0.2, sin(a) * 0.2, 0), Vector3(0, 0, a - PI / 2), c, false, 4), m)
	else:
		B.add_glow(p, Vector3(0.06, 0.06, 0.01), Vector3(-0.3, 0, 0.0), glow, 0.6)


static func _keycard(p: Node3D, c: Color, glow: Color) -> void:
	B.add_plate(p, Vector3(0.6, 0.02, 0.38), Vector3.ZERO, c, "none", Vector3.ZERO, 0.02)
	_mat(B.add_box(p, Vector3(0.1, 0.01, 0.08), Vector3(-0.17, 0.014, 0.04), B.GOLD), shiny(B.GOLD, 0.2))
	B.add_glow(p, Vector3(0.56, 0.01, 0.05), Vector3(0, 0.012, -0.13), glow, 2.5)
	B.add_plate(p, Vector3(0.2, 0.01, 0.16), Vector3(0.13, 0.013, 0.05), Color(0.85, 0.85, 0.9), "none")
	B.add_torus(p, 0.02, 0.035, Vector3(0.26, 0.01, -0.13), Vector3.ZERO, CHROME)


## A torn work order with the digits of this raid's vault code in marker pen.
static func _code_slip(p: Node3D) -> void:
	var paper := Color(0.86, 0.80, 0.62)
	B.add_plate(p, Vector3(0.62, 0.012, 0.40), Vector3.ZERO, paper, "none", Vector3.ZERO, 0.004)
	for i in 5:   # torn lower edge
		B.add_plate(p, Vector3(0.10, 0.011, 0.05 + 0.03 * (i % 2)), Vector3(-0.25 + i * 0.125, 0.0, 0.21), paper.darkened(0.04), "none", Vector3(0, 0.3 * (i % 3 - 1), 0), 0.003)
	B.add_plate(p, Vector3(0.62, 0.013, 0.07), Vector3(0, 0.001, -0.165), Color(0.55, 0.16, 0.10), "none", Vector3.ZERO, 0.003)
	for i in 3:
		B.add_box(p, Vector3(0.50 - 0.12 * i, 0.003, 0.012), Vector3(-0.03 * i, 0.008, 0.10 + i * 0.03), Color(0.35, 0.33, 0.30))
	var digits := Label3D.new()
	digits.text = String(Loot.item_info("vault_code").get("name", "")).right(4)
	digits.font_size = 72
	digits.pixel_size = 0.0028
	digits.modulate = Color(0.08, 0.10, 0.22)
	digits.outline_size = 0
	digits.rotation.x = -PI / 2
	digits.position = Vector3(0, 0.012, -0.02)
	digits.no_depth_test = false
	p.add_child(digits)
	B.add_torus(p, 0.02, 0.032, Vector3(0.24, 0.012, -0.17), Vector3.ZERO, CHROME)


static func _sigil(p: Node3D, c: Color, glow: Color) -> void:
	_mat(B.add_cylinder(p, 0.36, 0.06, Vector3.ZERO, Vector3(PI / 2, 0, 0), c), shiny(c, 0.4))
	B.add_torus(p, 0.3, 0.36, Vector3(0, 0, 0.03), Vector3(PI / 2, 0, 0), B.GOLD)
	for k in 3:
		var g := B.add_glow(p, Vector3(0.36, 0.025, 0.01), Vector3(0, 0, 0.035), glow, 4.0)
		g.rotation.z = k * PI / 3
	B.add_sphere(p, 0.07, Vector3(0, 0, 0.04), glow, true)
	for k in 8:
		var a := k * TAU / 8
		_mat(B.add_box(p, Vector3(0.04, 0.04, 0.04), Vector3(cos(a) * 0.4, sin(a) * 0.4, 0), B.GOLD), shiny(B.GOLD, 0.2))


static func _card(p: Node3D, id: String, t: int, tc: Color) -> void:
	var border: Color = [Color(0.6, 0.6, 0.6), Color(0.85, 0.85, 0.85), Color(0.72, 0.48, 0.25), CHROME, Color(0.62, 0.38, 0.92), B.GOLD, Color(0.8, 0.5, 1.0)][clampi(t, 0, 6)]
	var face := Color.from_hsv(float(hash(id) % 360) / 360.0, 0.55, 0.75)
	var n := _sheet(p, Vector2(0.5, 0.72), Vector3.ZERO, Vector3(PI / 2 - 0.25, 0, 0.12), Color(0.95, 0.93, 0.88), face, border)
	# Tiny robot silhouette on the art box.
	B.add_box(n, Vector3(0.1, 0.02, 0.12), Vector3(0, 0.012, -0.08), Color(0.12, 0.12, 0.14))
	B.add_box(n, Vector3(0.06, 0.02, 0.05), Vector3(0, 0.012, -0.17), Color(0.12, 0.12, 0.14))
	B.add_box(n, Vector3(0.36, 0.02, 0.06), Vector3(0, 0.012, 0.22), border.darkened(0.3))
	if t >= 3:
		var holo := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.44, 0.003, 0.66)
		holo.mesh = bm
		holo.position = Vector3(0, 0.014, 0)
		_mat(holo, glass(tc.lightened(0.4), 0.18, 0.8))
		n.add_child(holo)
	if id.contains("misprint"):
		n.rotate_object_local(Vector3.UP, PI)


static func _figure(p: Node3D, id: String, t: int, tc: Color) -> void:
	var col := Color.from_hsv(float(hash(id) % 360) / 360.0, 0.6, 0.8)
	if id.contains("titan") or id.contains("kit"):
		# Model-kit box with sprue frame on top.
		B.add_plate(p, Vector3(0.7, 0.22, 0.5), Vector3.ZERO, Color(0.85, 0.82, 0.75), "none")
		B.add_plate(p, Vector3(0.5, 0.01, 0.3), Vector3(0, 0.115, 0), col, "none")
		B.add_box(p, Vector3(0.16, 0.012, 0.2), Vector3(-0.1, 0.12, 0), Color(0.2, 0.2, 0.22))
		B.add_glow(p, Vector3(0.64, 0.012, 0.04), Vector3(0, 0.115, 0.21), tc, 1.0)
		return
	var boxed := id.contains("visor") or id.contains("boxed")
	B.add_cylinder(p, 0.18, 0.05, Vector3(0, -0.32, 0), Vector3.ZERO, Color(0.12, 0.12, 0.14))
	B.add_plate(p, Vector3(0.18, 0.22, 0.12), Vector3(0, -0.06, 0), col, "none")
	B.add_plate(p, Vector3(0.06, 0.2, 0.06), Vector3(-0.05, -0.22, 0), col.darkened(0.3), "none")
	B.add_plate(p, Vector3(0.06, 0.2, 0.06), Vector3(0.05, -0.22, 0), col.darkened(0.3), "none")
	B.add_strut(p, Vector3(-0.1, 0.02, 0), Vector3(-0.2, -0.1, 0.04), 0.05, col.darkened(0.15))
	B.add_strut(p, Vector3(0.1, 0.02, 0), Vector3(0.18, 0.12, 0.04), 0.05, col.darkened(0.15))
	var head_r := 0.13 if id.contains("bobble") else 0.09
	B.add_sphere(p, head_r, Vector3(0, 0.1 + head_r, 0), Color(0.9, 0.75, 0.6) if not id.contains("drone") else CHROME)
	if id.contains("headset") or id.contains("visor") or id.contains("ace"):
		B.add_glow(p, Vector3(head_r * 1.6, 0.03, 0.02), Vector3(0, 0.12 + head_r, head_r), Color(0.3, 0.9, 1.0), 3.0)
		B.add_torus(p, head_r * 0.95, head_r * 1.15, Vector3(0, 0.12 + head_r, 0), Vector3(0, 0, PI / 2), Color(0.1, 0.1, 0.1))
	if id.contains("drone"):
		for s in [-1, 1]:
			B.add_sphere(p, 0.03, Vector3(s * 0.04, 0.2, 0.08), Color.WHITE)
			B.add_torus(p, 0.05, 0.07, Vector3(s * 0.15, 0.24, 0), Vector3.ZERO, Color(0.1, 0.1, 0.1))
	if id.contains("wrench"):
		B.add_rod(p, 0.015, 0.14, Vector3(0.2, 0.16, 0.04), Vector3(0, 0, 0.3), CHROME)
	if t >= 4:
		B.add_torus(p, 0.17, 0.2, Vector3(0, -0.3, 0), Vector3.ZERO, B.GOLD)
	if boxed:
		var blister := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.46, 0.8, 0.26)
		blister.mesh = bm
		blister.position = Vector3(0, -0.02, 0)
		_mat(blister, glass(Color(0.9, 0.95, 1.0), 0.18))
		p.add_child(blister)
		B.add_plate(p, Vector3(0.5, 0.84, 0.03), Vector3(0, -0.02, -0.15), col.darkened(0.45), "none")


static func _poster(p: Node3D, id: String, tc: Color) -> void:
	var face := Color.from_hsv(float(hash(id) % 360) / 360.0, 0.6, 0.6)
	B.fam_hint = "card"
	# Rolled tube with an unrolled flap.
	B.add_cylinder(p, 0.09, 0.8, Vector3(0, 0.0, -0.18), Vector3(0, 0, PI / 2), PAPER)
	B.add_cylinder(p, 0.05, 0.81, Vector3(0, 0.0, -0.18), Vector3(0, 0, PI / 2), PAPER.darkened(0.25))
	var n := _sheet(p, Vector2(0.76, 0.5), Vector3(0, -0.06, 0.1), Vector3(0.12, 0, 0), PAPER, face, PAPER.darkened(0.1))
	B.fam_hint = ""
	B.add_box(n, Vector3(0.5, 0.02, 0.05), Vector3(0, 0.01, 0.16), Color(0.95, 0.9, 0.7))
	B.add_sphere(n, 0.06, Vector3(0.0, 0.02, -0.06), face.lightened(0.4))
	if id.contains("signal") or id.contains("noir") or id.contains("night"):
		B.add_glow(n, Vector3(0.3, 0.005, 0.02), Vector3(0, 0.02, 0.07), tc, 2.0)
	B.add_torus(p, 0.09, 0.11, Vector3(0.25, 0.0, -0.18), Vector3(0, 0, PI / 2), Color(0.8, 0.15, 0.1))


static func _gem_item(p: Node3D, id: String, t: int) -> void:
	var c := Color(0.85, 0.85, 0.9)
	if id.contains("opal"): c = Color(0.7, 0.9, 0.95)
	elif id.contains("garnet"): c = Color(0.75, 0.12, 0.15)
	elif id.contains("sapphire"): c = Color(0.15, 0.35, 1.0)
	elif id.contains("furnace") or id.contains("ruby"): c = Color(1.0, 0.15, 0.1)
	elif id.contains("cat"): c = Color(0.75, 0.8, 0.2)
	elif id.contains("quartz"): c = Color(0.92, 0.9, 0.95)
	elif id.contains("amethyst"): c = Color(0.65, 0.3, 1.0)
	var r := 0.3 + t * 0.02
	if id.contains("quartz"):
		B.add_plate(p, Vector3(0.6, 0.3, 0.45), Vector3(0, -0.12, 0), Color(0.4, 0.38, 0.36), "none", Vector3(0.1, 0.4, 0.05), 0.1)
		for i in 4:
			_mat(B.add_cone(p, 0.08, 0.0, 0.4 - i * 0.05, Vector3(-0.15 + i * 0.1, 0.1, (i % 2) * 0.08 - 0.04), Vector3(0, 0, -0.3 + i * 0.2), c, false, 6), glass(c, 0.7, 0.2))
		return
	_gem(p, r, Vector3.ZERO, c, 0.4 + t * 0.25, 10 if t >= 4 else 8)
	if id.contains("opal"):
		_mat(B.add_sphere(p, r * 0.5, Vector3(0, r * 0.1, 0), Color(1.0, 0.5, 0.8)), glass(Color(1.0, 0.5, 0.8), 0.4, 0.8))
	if id.contains("cat"):
		B.add_glow(p, Vector3(r * 1.4, 0.01, 0.03), Vector3(0, r * 0.45 + 0.005, 0), Color(1.0, 1.0, 0.85), 3.0)


static func _watch(p: Node3D, id: String, t: int) -> void:
	var case_c: Color = [CHROME, CHROME, BRASS, B.GOLD, Color(0.55, 0.42, 0.7), CHROME, B.GOLD][clampi(t, 0, 6)]
	if id.contains("tin"):
		case_c = Color(0.6, 0.62, 0.65)
	var face_c := Color(0.95, 0.93, 0.85)
	if id.contains("digital"):
		B.add_plate(p, Vector3(0.36, 0.1, 0.3), Vector3.ZERO, Color(0.12, 0.12, 0.13), "none", Vector3.ZERO, 0.04)
		B.add_glow(p, Vector3(0.24, 0.01, 0.14), Vector3(0, 0.055, 0), Color(0.4, 1.0, 0.5), 2.0)
		B.add_plate(p, Vector3(0.22, 0.04, 0.6), Vector3(0, -0.03, 0), B.RUBBER, "none")
		return
	_mat(B.add_cylinder(p, 0.26, 0.09, Vector3.ZERO, Vector3.ZERO, case_c), shiny(case_c, 0.15))
	B.add_cylinder(p, 0.22, 0.095, Vector3.ZERO, Vector3.ZERO, face_c)
	for k in 12:
		var a := k * TAU / 12
		B.add_box(p, Vector3(0.015, 0.01, 0.04 if k % 3 == 0 else 0.02), Vector3(sin(a) * 0.18, 0.05, cos(a) * 0.18), Color(0.1, 0.1, 0.1)).rotation.y = a
	var h := B.add_box(p, Vector3(0.018, 0.01, 0.12), Vector3(0.03, 0.055, -0.05), Color(0.05, 0.05, 0.06))
	h.rotation.y = 0.6
	B.add_box(p, Vector3(0.012, 0.01, 0.17), Vector3(-0.04, 0.056, 0.06), Color(0.05, 0.05, 0.06)).rotation.y = -0.6
	if id.contains("chrono"):
		for s in [-1, 1]:
			B.add_cylinder(p, 0.05, 0.097, Vector3(s * 0.08, 0.0, 0.07), Vector3.ZERO, Color(0.2, 0.2, 0.25))
		B.add_plate(p, Vector3(0.24, 0.05, 0.7), Vector3(0, -0.02, 0), LEATHER, "none")
	elif id.contains("regulator") or id.contains("eternity"):
		_mat(B.add_cylinder(p, 0.232, 0.1, Vector3(0, 0.005, 0), Vector3.ZERO, Color(0.6, 0.9, 1.0)), glass(Color(0.7, 0.9, 1.0), 0.25, 0.4))
		for k in 3:
			B.add_torus(p, 0.04 + k * 0.02, 0.06 + k * 0.02, Vector3(-0.06 + k * 0.06, 0.055, 0.05), Vector3.ZERO, B.GOLD)
		B.add_sphere(p, 0.025, Vector3(0, 0.06, 0), Color(1.0, 0.2, 0.25), true)
	else:
		# Pocket watch: crown, bow and a bit of chain.
		_mat(B.add_cylinder(p, 0.04, 0.06, Vector3(0, 0, -0.29), Vector3(PI / 2, 0, 0), case_c), shiny(case_c, 0.2))
		B.add_torus(p, 0.05, 0.07, Vector3(0, 0, -0.36), Vector3(0, 0, PI / 2), case_c)
		for k in 6:
			B.add_torus(p, 0.012, 0.03, Vector3(0.06 * k, 0, -0.42 - k * 0.04), Vector3(PI / 2 * (k % 2), 0.4, 0), case_c)
		if id.contains("brass") or id.contains("foreman"):
			_mat(B.add_box(p, Vector3(0.16, 0.003, 0.012), Vector3(0.05, 0.06, 0.05), Color(0.9, 0.95, 1.0)), glass(Color.WHITE, 0.6))  # cracked glass line


static func _map(p: Node3D, t: int) -> void:
	B.fam_hint = "card"
	var aged := PAPER.darkened(0.06 * t)
	B.add_plate(p, Vector3(0.8, 0.012, 0.56), Vector3.ZERO, aged, "none", Vector3(0, 0.1, 0), 0.004)
	B.add_cylinder(p, 0.06, 0.6, Vector3(0.42, 0.04, 0.02), Vector3(PI / 2, 0.1, 0), aged.darkened(0.1))
	B.fam_hint = ""
	# Terrain lines, a route and the X.
	for i in 4:
		var l := B.add_box(p, Vector3(0.5 - i * 0.08, 0.004, 0.01), Vector3(-0.1, 0.01, -0.18 + i * 0.1), Color(0.45, 0.35, 0.22))
		l.rotation.y = 0.2 * (i - 1.5)
	for i in 5:
		B.add_box(p, Vector3(0.05, 0.004, 0.012), Vector3(-0.28 + i * 0.08, 0.012, 0.15 - i * 0.04), Color(0.2, 0.2, 0.25))
	for a in [PI / 4, -PI / 4]:
		var x := B.add_box(p, Vector3(0.14, 0.006, 0.03), Vector3(0.15, 0.014, -0.06), Color(0.85, 0.1, 0.08))
		x.rotation.y = a
	if t >= 4:
		B.add_plate(p, Vector3(0.1, 0.02, 0.1), Vector3(-0.3, 0.015, -0.2), Color(0.75, 0.1, 0.1), "none")  # wax seal


# ------------------------------------------------------------ attachments
static func _attachment(p: Node3D, id: String) -> void:
	var info := Attachments.info(id)
	var socket := String(info.get("socket", ""))
	var t := Attachments.tier(id)
	var tc := Loot.tier_color(t)
	var body: Color = [Color(0.3, 0.3, 0.32), Color(0.34, 0.34, 0.36), Color(0.3, 0.36, 0.3), Color(0.28, 0.33, 0.42), Color(0.3, 0.24, 0.4), Color(0.32, 0.26, 0.2), Color(0.3, 0.12, 0.13)][clampi(t, 0, 6)]
	match socket:
		"muzzle":
			B.add_cylinder(p, 0.12, 0.5 if id != "long_bore" else 0.75, Vector3.ZERO, Vector3(0, 0, PI / 2), body)
			for i in 4:
				B.add_box(p, Vector3(0.04, 0.03, 0.26), Vector3(-0.15 + i * 0.1, 0.1, 0), Color(0.05, 0.05, 0.05))
			B.add_torus(p, 0.1, 0.14, Vector3(0.25, 0, 0), Vector3(0, 0, PI / 2), CHROME)
			if id == "choke_collar":
				B.add_cone(p, 0.12, 0.07, 0.15, Vector3(0.32, 0, 0), Vector3(0, 0, -PI / 2), body.darkened(0.2))
			B.add_cylinder(p, 0.05, 0.52, Vector3.ZERO, Vector3(0, 0, PI / 2), Color(0.02, 0.02, 0.02))
		"optic":
			B.add_cylinder(p, 0.09, 0.6, Vector3(0, 0.08, 0), Vector3(0, 0, PI / 2), body)
			B.add_cylinder(p, 0.13, 0.12, Vector3(0.28, 0.08, 0), Vector3(0, 0, PI / 2), body.darkened(0.15))
			B.add_cylinder(p, 0.11, 0.1, Vector3(-0.28, 0.08, 0), Vector3(0, 0, PI / 2), body.darkened(0.15))
			_mat(B.add_cylinder(p, 0.1, 0.02, Vector3(0.345, 0.08, 0), Vector3(0, 0, PI / 2), tc), glass(tc.lightened(0.2), 0.85, 2.0))
			B.add_plate(p, Vector3(0.3, 0.08, 0.12), Vector3(0, -0.05, 0), Color(0.12, 0.12, 0.13), "none")
			B.add_cylinder(p, 0.04, 0.08, Vector3(0, 0.2, 0), Vector3.ZERO, CHROME)
			B.add_cylinder(p, 0.04, 0.08, Vector3(0, 0.08, 0.12), Vector3(PI / 2, 0, 0), CHROME)
		"feed":
			B.add_cylinder(p, 0.3, 0.2, Vector3.ZERO, Vector3(PI / 2, 0, 0), body)
			B.add_torus(p, 0.27, 0.31, Vector3(0, 0, 0.1), Vector3(PI / 2, 0, 0), CHROME)
			B.add_cylinder(p, 0.08, 0.22, Vector3.ZERO, Vector3(PI / 2, 0, 0), Color(0.1, 0.1, 0.1))
			B.add_plate(p, Vector3(0.16, 0.25, 0.14), Vector3(0, 0.34, 0), body.darkened(0.25), "none")
			if id == "coolant_jacket":
				for i in 5:
					B.add_torus(p, 0.3, 0.33, Vector3(0, 0, -0.08 + i * 0.04), Vector3(PI / 2, 0, 0), Color(0.2, 0.5, 0.85))
		"edge":
			var blade := B.add_cone(p, 0.22, 0.0, 0.8, Vector3(0, 0, 0), Vector3(0, 0, -PI / 2), CHROME, false, 3)
			blade.scale = Vector3(1, 1, 0.18)
			_mat(blade, shiny(CHROME, 0.15))
			B.add_plate(p, Vector3(0.12, 0.3, 0.08), Vector3(-0.42, 0, 0), body, "none")
			if id.contains("serrated") or id.contains("teeth"):
				for i in 6:
					B.add_cone(p, 0.03, 0.0, 0.07, Vector3(-0.3 + i * 0.1, -0.12 + i * 0.018, 0), Vector3(0, 0, PI), CHROME, false, 3)
			if id.contains("spade"):
				B.add_plate(p, Vector3(0.3, 0.35, 0.03), Vector3(0.25, 0, 0), body, "none")
		"grip":
			B.add_cylinder(p, 0.1, 0.5, Vector3.ZERO, Vector3.ZERO, B.RUBBER)
			for i in 5:
				B.add_torus(p, 0.09, 0.115, Vector3(0, -0.2 + i * 0.1, 0), Vector3.ZERO, body)
			B.add_cylinder(p, 0.16, 0.08, Vector3(0, 0.28, 0), Vector3.ZERO, CHROME)
			B.add_sphere(p, 0.1, Vector3(0, -0.28, 0), body)
		"plating":
			B.add_plate(p, Vector3(0.7, 0.08, 0.55), Vector3.ZERO, body, "none", Vector3.ZERO, 0.04)
			B.add_plate(p, Vector3(0.5, 0.05, 0.38), Vector3(0, 0.05, 0), body.lightened(0.08), "none", Vector3.ZERO, 0.03)
			for x in [-0.3, 0.3]:
				for z in [-0.22, 0.22]:
					_mat(B.add_cylinder(p, 0.03, 0.03, Vector3(x, 0.05, z), Vector3.ZERO, CHROME), shiny(CHROME, 0.3))
			if id == "cargo_rack":
				for i in 4:
					B.add_rod(p, 0.02, 0.6, Vector3(0, 0.14, -0.2 + i * 0.13), Vector3(0, 0, PI / 2), CHROME)
			for i in 3:
				B.add_box(p, Vector3(0.08, 0.06, 0.02), Vector3(-0.15 + i * 0.15, 0.085, 0.2), B.HAZARD if i != 1 else Color(0.08, 0.08, 0.08))
		"drive":
			B.add_cylinder(p, 0.22, 0.3, Vector3.ZERO, Vector3(0, 0, PI / 2), body)
			for k in 8:
				var a := k * TAU / 8
				B.add_box(p, Vector3(0.32, 0.05, 0.05), Vector3(0, cos(a) * 0.24, sin(a) * 0.24), body.darkened(0.2)).rotation.x = a
			_mat(B.add_rod(p, 0.06, 0.55, Vector3.ZERO, Vector3(0, 0, PI / 2), CHROME), shiny(CHROME, 0.2))
			B.add_torus(p, 0.08, 0.12, Vector3(0.28, 0, 0), Vector3(0, 0, PI / 2), B.HAZARD)
		"regulator":
			B.add_plate(p, Vector3(0.4, 0.2, 0.3), Vector3.ZERO, body, "none")
			for i in 7:
				B.add_plate(p, Vector3(0.02, 0.2, 0.32), Vector3(-0.18 + i * 0.06, 0.18, 0), CHROME.darkened(0.2), "none")
			if id.contains("coil") or id.contains("perpetual"):
				for i in 6:
					B.add_torus(p, 0.08, 0.11, Vector3(0.28, -0.1 + i * 0.04, 0), Vector3.ZERO, B.COPPER)
		"sensor":  # head mods (gameplay mods): a small dish on a sensor block
			B.add_plate(p, Vector3(0.36, 0.18, 0.28), Vector3.ZERO, body, "none")
			B.add_cone(p, 0.2, 0.05, 0.12, Vector3(0, 0.2, 0), Vector3.ZERO, CHROME)
			_mat(B.add_cylinder(p, 0.06, 0.03, Vector3(0, 0.27, 0), Vector3.ZERO, tc), glass(tc.lightened(0.2), 0.85, 2.0))
			B.add_rod(p, 0.015, 0.3, Vector3(0.14, 0.3, 0), Vector3.ZERO, CHROME)
		_:
			B.add_plate(p, Vector3(0.5, 0.2, 0.35), Vector3.ZERO, body, "none")
	# Rarity light: a glowing tier stripe on every mod (brighter at the top).
	B.add_glow(p, Vector3(0.18, 0.03, 0.03), Vector3(-0.05, 0.16, 0.14), tc, 1.5 + Loot.tier_glow(t) * 2.0)
