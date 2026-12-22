class_name TierStyle
extends RefCounted
## Rarity you can see in the model itself, not just a background colour.
## Many parts share a base model across tiers (every wheel set, every gun),
## so after a part / mod is built this dresses it for its tier:
##
##   0 Junk       rusty, dull, taped-up, rust blotches
##   1 Scrap      worn paint, a few bolts
##   2 Standard   clean paint, rivets, a coloured service stripe
##   3 Refined    polished metal, chrome edge trim, blue light seams, vents
##   4 Elite      violet-black satin, silver-violet edge trim, twin purple
##                seams, vents, a gem and a pair of swept blades
##   5 Legendary  gold trim, orange glowing seams and vents, fins / crest
##   6 Mystic     dark crimson alloy, red energy veins, crystal shards and a
##                floating halo
##
## Each part id seeds its own variation (fin count and angle, stripe colour,
## vein pattern), so two parts sharing a model still differ. Used by
## RobotBuilder.build (robots in the field), build_part_preview (pickups,
## icons) and ItemModels (mods; items get the aura only).
##
##   TierStyle.apply(model, tier, "scrap_rifle")
##
## Everything added has paint_role "none" (the paint shop leaves it alone)
## and meta "tier_style" so tools can find it.

const B := preload("res://scripts/robot/robot_builder.gd")

const RUST := Color(0.42, 0.22, 0.1)
const CHROME := Color(0.88, 0.9, 0.94)
const GOLD := Color(1.0, 0.74, 0.3)
const OBSIDIAN := Color(0.09, 0.05, 0.07)


static func seam_color(tier: int) -> Color:
	match tier:
		3: return Color(0.35, 0.7, 1.0)
		4: return Color(0.72, 0.36, 1.0)
		5: return Color(1.0, 0.55, 0.12)
		6: return Color(1.0, 0.12, 0.16)
	return Color(0.9, 0.9, 0.9)


## Dresses `model` (any Node3D with MeshInstance3D children) for `tier`.
## `full` false = aura only (used for valuables whose model is already
## unique per id). Returns the number of decorations added.
static func apply(model: Node3D, tier: int, id: String, full: bool = true, aura: bool = true) -> int:
	if model == null:
		return 0
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(id) ^ (tier * 7919)
	var meshes := _meshes(model)
	if meshes.is_empty():
		return 0
	var n := 0
	if full and model.has_meta("authored_model"):
		# The authored panels already have fasteners and wear. A refinement
		# should change their finish without dressing the combined mesh bounds.
		if tier != int(PartDB.get_part(id).get("tier", 1)):
			_restyle_materials(meshes.filter(func(m: MeshInstance3D) -> bool: return m.has_meta("enamel")), tier, rng)
	elif full:
		_restyle_materials(meshes, tier, rng)
		var boxes := _box_meshes(meshes)
		match tier:
			0: n += _junk(boxes, rng)
			1: n += _scrap(boxes, rng)
			2: n += _standard(boxes, rng)
			3: n += _refined(boxes, rng)
			4: n += _elite(boxes, rng)
			5: n += _legendary(boxes, rng)
			6: n += _mystic(boxes, rng)
	if tier >= PartDB.TIER_ELITE and aura:
		n += _aura(model, tier, rng)
	return n


# ------------------------------------------------------------ helpers
static func _meshes(root: Node) -> Array:
	var out: Array = []
	for m in root.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if mi.has_meta("tier_style"):
			continue
		out.append(mi)
	return out


## Box-like meshes (bevel boxes, plates), biggest first: decorations sit on
## their real faces instead of floating on a bounding box.
static func _box_meshes(meshes: Array) -> Array:
	var out: Array = []
	for m in meshes:
		var mi := m as MeshInstance3D
		if mi.mesh is CylinderMesh or mi.mesh is SphereMesh or mi.mesh is TorusMesh:
			continue
		var mat := mi.material_override as StandardMaterial3D
		if mat != null and mat.emission_enabled:
			continue
		var s := mi.get_aabb().size
		if minf(s.x, minf(s.y, s.z)) < 0.015:
			continue
		out.append(mi)
	out.sort_custom(func(a: MeshInstance3D, b: MeshInstance3D) -> bool:
		var sa := a.get_aabb().size
		var sb := b.get_aabb().size
		return sa.x * sa.y * sa.z > sb.x * sb.y * sb.z)
	return out


static func _tag(mi: MeshInstance3D) -> MeshInstance3D:
	# Glowing trim is shared between many meshes by the builders below, but
	# RobotBuilder.tint_pivot dims emission per mesh from a recorded
	# baseline. Give each glowing mesh its own material and baseline so
	# damage dimming can't compound across meshes.
	var em := mi.material_override as StandardMaterial3D
	if em != null and em.emission_enabled:
		em = em.duplicate() as StandardMaterial3D
		mi.material_override = em
		mi.set_meta("base_energy", em.emission_energy_multiplier)
	mi.set_meta("tier_style", true)
	mi.set_meta("paint_role", "none")
	mi.set_meta("base_color", (mi.material_override as StandardMaterial3D).albedo_color if mi.material_override is StandardMaterial3D else Color.WHITE)
	return mi


static func _mat(c: Color, metallic: float, rough: float, glow: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metallic
	m.roughness = rough
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = glow
	m.set_meta("no_auto_surface", true)
	return m


static func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	# rounded trims (graphics pass): edges catch the light like the armour
	mi.mesh = MeshKit.bevel_box(size, minf(minf(minf(size.x, size.y), size.z) * 0.25, 0.02), 1)
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return _tag(mi)


static func _cyl(parent: Node3D, r: float, h: float, pos: Vector3, rot: Vector3, mat: Material, segs: int = 10, top_r: float = -1.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.bottom_radius = r
	cm.top_radius = r if top_r < 0.0 else top_r
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return _tag(mi)


static var _hue := 0.0


static func _biggest(meshes: Array) -> MeshInstance3D:
	var best: MeshInstance3D = null
	var bv := -1.0
	for m in meshes:
		var s := (m as MeshInstance3D).get_aabb().size
		if s.x * s.y * s.z > bv:
			bv = s.x * s.y * s.z
			best = m
	return best


static func _restyle_materials(meshes: Array, tier: int, rng: RandomNumberGenerator) -> void:
	_hue = rng.randf()
	var sorted := meshes.duplicate()
	sorted.sort_custom(func(a: MeshInstance3D, b: MeshInstance3D) -> bool:
		var sa := a.get_aabb().size
		var sb := b.get_aabb().size
		return sa.x * sa.y * sa.z > sb.x * sb.y * sb.z)
	var ranks := {}
	for i in sorted.size():
		ranks[sorted[i]] = float(i) / maxf(1.0, sorted.size() - 1)
	for m in meshes:
		var mi := m as MeshInstance3D
		var mat := mi.material_override as StandardMaterial3D
		if mat == null or mat.emission_enabled:
			continue
		var c := mat.albedo_color
		var big := mi == _biggest(meshes)
		var rank := ranks.get(mi, 1.0) as float  # 0 = biggest, 1 = smallest
		match tier:
			0:
				c = c.lerp(RUST, 0.38 + rng.randf() * 0.15).darkened(0.12)
				mat.roughness = 0.95
				mat.metallic = 0.1
			1:
				c = c.lerp(Color(c.v, c.v, c.v), 0.3)
				mat.roughness = maxf(mat.roughness, 0.82)
			2:
				# Fresh two-tone paint: the main shell takes a per-part colour.
				c = c.lerp(Color.from_hsv(_hue, 0.45, 0.7), 0.35 if big else 0.08)
				mat.roughness = 0.55
			3:
				# Polished blue steel.
				c = c.lerp(Color(0.5, 0.62, 0.85), 0.35)
				mat.roughness = 0.3
				mat.metallic = maxf(mat.metallic, 0.7)
			4:
				# Violet-black satin: big shells take a deep amethyst, the
				# rest a dark gunmetal with a cool rim.
				c = c.lerp(Color(0.36, 0.2, 0.55), 0.5) if rank < 0.4 else c.lerp(Color(0.13, 0.12, 0.17), 0.55)
				mat.roughness = 0.26
				mat.metallic = 0.8
				mat.rim_enabled = true
				mat.rim = 0.4
				mat.rim_tint = 0.6
			5:
				# Black and gold.
				# Big shells in gold, the rest in black lacquer.
				c = c.lerp(Color(0.98, 0.7, 0.24), 0.6) if rank < 0.4 else c.lerp(Color(0.08, 0.075, 0.07), 0.6)
				mat.roughness = 0.22
				mat.metallic = 0.85
			6:
				# Obsidian alloy with a crimson sheen.
				c = c.lerp(OBSIDIAN, 0.7)
				mat.roughness = 0.15
				mat.metallic = 0.9
				mat.rim_enabled = true
				mat.rim = 0.7
				mat.rim_tint = 0.9
		mat.albedo_color = c
		mi.set_meta("base_color", c)


# Corners / edges of a box mesh's local AABB.
static func _top_edges(parent: MeshInstance3D, mat: Material, thick: float, out: float = 1.0) -> int:
	var b := parent.get_aabb()
	var t := thick
	var y := b.end.y + t * 0.2
	var cx := b.get_center().x
	var cz := b.get_center().z
	_box(parent, Vector3(b.size.x + t, t, t), Vector3(cx, y, b.position.z - t * 0.2 * out), mat)
	_box(parent, Vector3(b.size.x + t, t, t), Vector3(cx, y, b.end.z + t * 0.2 * out), mat)
	_box(parent, Vector3(t, t, b.size.z + t), Vector3(b.position.x - t * 0.2 * out, y, cz), mat)
	_box(parent, Vector3(t, t, b.size.z + t), Vector3(b.end.x + t * 0.2 * out, y, cz), mat)
	return 4


static func _thick(mi: MeshInstance3D, k: float = 0.07) -> float:
	var s := mi.get_aabb().size
	return clampf(minf(s.x, minf(s.y, s.z)) * k, 0.012, 0.05)


## Rivet heads along the top face corners.
static func _rivets(mi: MeshInstance3D, mat: Material, per_side: int) -> int:
	var b := mi.get_aabb()
	var r := _thick(mi, 0.05)
	var n := 0
	for i in per_side:
		var f := (i + 0.5) / per_side
		for z in [b.position.z + r * 2.5, b.end.z - r * 2.5]:
			_cyl(mi, r, r * 0.8, Vector3(lerpf(b.position.x + r * 2.5, b.end.x - r * 2.5, f), b.end.y + r * 0.3, z), Vector3.ZERO, mat, 8)
			n += 1
	return n


## A glowing seam around a box mesh (both long sides) at height `hf`.
static func _seam(mi: MeshInstance3D, c: Color, hf: float, energy: float) -> int:
	var b := mi.get_aabb()
	var t := _thick(mi, 0.05)
	var y := lerpf(b.position.y, b.end.y, hf)
	var gm := _mat(c, 0.0, 0.5, energy)
	_box(mi, Vector3(t * 0.6, t, b.size.z * 0.8), Vector3(b.position.x - t * 0.15, y, b.get_center().z), gm)
	_box(mi, Vector3(t * 0.6, t, b.size.z * 0.8), Vector3(b.end.x + t * 0.15, y, b.get_center().z), gm)
	_box(mi, Vector3(b.size.x * 0.8, t, t * 0.6), Vector3(b.get_center().x, y, b.position.z - t * 0.15), gm)
	_box(mi, Vector3(b.size.x * 0.8, t, t * 0.6), Vector3(b.get_center().x, y, b.end.z + t * 0.15), gm)
	return 4


## Slatted vents on a side face.
static func _vents(mi: MeshInstance3D, c: Color, energy: float, count: int, side: float) -> int:
	var b := mi.get_aabb()
	var t := _thick(mi, 0.05)
	var x := (b.end.x + t * 0.2) if side > 0 else (b.position.x - t * 0.2)
	var dark := _mat(Color(0.05, 0.05, 0.06), 0.4, 0.6)
	var gm := _mat(c, 0.0, 0.5, energy)
	var h := b.size.y * 0.4
	_box(mi, Vector3(t * 0.5, h * 1.15, b.size.z * 0.42), Vector3(x, b.get_center().y, b.get_center().z), dark)
	for i in count:
		var y := b.get_center().y - h * 0.45 + h * 0.9 * (i + 0.5) / count
		_box(mi, Vector3(t * 0.7, h * 0.08, b.size.z * 0.36), Vector3(x + side * t * 0.1, y, b.get_center().z), gm)
	return count + 1


## Bolt-on armour plates over both side faces, edged with `edge`.
static func _armor(mi: MeshInstance3D, plate: Material, edge: Material) -> int:
	var b := mi.get_aabb()
	var t := _thick(mi, 0.1)
	var n := 0
	for side in [-1.0, 1.0]:
		var x := (b.end.x + t * 0.5) if side > 0 else (b.position.x - t * 0.5)
		var p := _box(mi, Vector3(t, b.size.y * 0.72, b.size.z * 0.78), Vector3(x, b.get_center().y, b.get_center().z), plate)
		p.mesh = MeshKit.bevel_box(Vector3(t, b.size.y * 0.72, b.size.z * 0.78), t * 0.4)
		_box(mi, Vector3(t * 1.3, t * 0.6, b.size.z * 0.8), Vector3(x + side * t * 0.1, b.get_center().y + b.size.y * 0.36, b.get_center().z), edge)
		_box(mi, Vector3(t * 1.3, t * 0.6, b.size.z * 0.8), Vector3(x + side * t * 0.1, b.get_center().y - b.size.y * 0.36, b.get_center().z), edge)
		n += 3
	return n


## Spikes jutting out of both sides.
static func _spikes(mi: MeshInstance3D, mat: Material, count: int) -> int:
	var b := mi.get_aabb()
	var l := clampf(minf(b.size.y, b.size.z) * 0.45, 0.05, 0.28)
	var n := 0
	for side in [-1.0, 1.0]:
		for k in count:
			var z := lerpf(b.position.z + b.size.z * 0.2, b.end.z - b.size.z * 0.2, (k + 0.5) / count)
			var x := (b.end.x + l * 0.45) if side > 0 else (b.position.x - l * 0.45)
			_cyl(mi, l * 0.22, l, Vector3(x, b.get_center().y + b.size.y * 0.2, z), Vector3(0, 0, -side * PI / 2), mat, 6, 0.0)
			n += 1
	return n


## A glowing gem set into the front face.
static func _gem(mi: MeshInstance3D, c: Color, energy: float) -> int:
	var b := mi.get_aabb()
	var r := clampf(minf(b.size.x, b.size.y) * 0.14, 0.03, 0.12)
	var setting := _mat(GOLD, 1.0, 0.2) if c.r > 0.9 and c.g > 0.4 else _mat(Color(0.3, 0.05, 0.07), 0.9, 0.2)
	_cyl(mi, r * 1.4, r * 0.5, Vector3(b.get_center().x, b.get_center().y + b.size.y * 0.1, b.position.z - r * 0.1), Vector3(PI / 2, 0, 0), setting, 8)
	var g := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 1.4
	sm.radial_segments = 8
	sm.rings = 4
	g.mesh = sm
	g.material_override = _mat(c, 0.2, 0.05, energy)
	g.position = Vector3(b.get_center().x, b.get_center().y + b.size.y * 0.1, b.position.z - r * 0.35)
	mi.add_child(g)
	_tag(g)
	return 2


# ------------------------------------------------------------ tiers
static func _junk(boxes: Array, rng: RandomNumberGenerator) -> int:
	var n := 0
	var rust := _mat(RUST.darkened(0.1), 0.05, 1.0)
	var tape := _mat(Color(0.55, 0.55, 0.52), 0.0, 0.9)
	for i in mini(3, boxes.size()):
		var mi: MeshInstance3D = boxes[i]
		var b := mi.get_aabb()
		for k in 2 + rng.randi() % 2:
			var r := minf(b.size.x, b.size.z) * rng.randf_range(0.12, 0.22)
			var blob := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = r
			sm.height = r * 0.5
			sm.radial_segments = 7
			sm.rings = 3
			blob.mesh = sm
			blob.material_override = rust
			blob.position = Vector3(rng.randf_range(b.position.x + r, b.end.x - r), b.end.y, rng.randf_range(b.position.z + r, b.end.z - r))
			mi.add_child(blob)
			_tag(blob)
			n += 1
		if i == 0:
			var t := _thick(mi, 0.05)
			_box(mi, Vector3(b.size.x * 0.25, t * 0.6, b.size.z + t), Vector3(b.get_center().x + b.size.x * rng.randf_range(-0.2, 0.2), b.end.y + t * 0.2, b.get_center().z), tape, Vector3(0, rng.randf_range(-0.4, 0.4), 0))
			n += 1
	return n


static func _scrap(boxes: Array, _rng: RandomNumberGenerator) -> int:
	if boxes.is_empty():
		return 0
	return _rivets(boxes[0], _mat(Color(0.45, 0.42, 0.38), 0.6, 0.7), 2)


static func _standard(boxes: Array, rng: RandomNumberGenerator) -> int:
	if boxes.is_empty():
		return 0
	var n := 0
	var mi: MeshInstance3D = boxes[0]
	var b := mi.get_aabb()
	var t := _thick(mi, 0.06)
	n += _rivets(mi, _mat(CHROME.darkened(0.2), 0.8, 0.35), 3)
	# Service stripe in a per-part colour across both sides.
	var hue := rng.randf()
	var stripe := _mat(Color.from_hsv(hue, 0.65, 0.85), 0.1, 0.55)
	for x in [b.position.x - t * 0.15, b.end.x + t * 0.15]:
		_box(mi, Vector3(t * 0.5, b.size.y * 0.14, b.size.z * 0.82), Vector3(x, lerpf(b.position.y, b.end.y, 0.68), b.get_center().z), stripe)
		n += 1
	return n


static func _refined(boxes: Array, rng: RandomNumberGenerator) -> int:
	var n := 0
	var chrome := _mat(CHROME, 0.95, 0.12)
	var c := seam_color(3)
	for i in mini(2, boxes.size()):
		var mi: MeshInstance3D = boxes[i]
		n += _top_edges(mi, chrome, _thick(mi))
		n += _armor(mi, _mat(Color(0.42, 0.52, 0.72), 0.8, 0.3), chrome)
		if i == 0:
			n += _seam(mi, c, 0.45, 2.5)
			n += _vents(mi, c, 1.2, 3, 1.0 if rng.randf() < 0.5 else -1.0)
	return n


## Elite (C-tier purple, 2026-12-19): between Refined's chrome and
## Legendary's gold crest. Silver-violet trim on the two biggest boxes, twin
## glowing seams, vents on both sides, a gem and a pair of swept side blades
## (Legendary gets the fin crest, Elite never does).
static func _elite(boxes: Array, rng: RandomNumberGenerator) -> int:
	var n := 0
	var trim := _mat(Color(0.78, 0.72, 0.92), 0.95, 0.15)
	var c := seam_color(4)
	for i in mini(2, boxes.size()):
		var mi: MeshInstance3D = boxes[i]
		n += _top_edges(mi, trim, _thick(mi, 0.075))
		n += _armor(mi, _mat(Color(0.2, 0.15, 0.3), 0.85, 0.25), trim)
		if i == 0:
			n += _seam(mi, c, 0.4, 3.0)
			n += _seam(mi, c, 0.65, 3.0)
			n += _vents(mi, c, 1.8, 3, 1.0)
			n += _vents(mi, c, 1.8, 3, -1.0)
			n += _gem(mi, c, 3.0)
			# Swept blades on both flanks (angle seeded per part).
			var b := mi.get_aabb()
			var t := _thick(mi, 0.05)
			var sweep := rng.randf_range(0.25, 0.6)
			var bh := clampf(b.size.y * 0.45, 0.06, 0.3)
			for side in [-1.0, 1.0]:
				var x: float = (b.end.x + t * 0.6) if side > 0 else (b.position.x - t * 0.6)
				_box(mi, Vector3(t * 0.5, bh, b.size.z * 0.35), Vector3(x, lerpf(b.position.y, b.end.y, 0.7), b.get_center().z - b.size.z * 0.1), trim, Vector3(sweep, 0, 0))
				n += 1
	return n


static func _legendary(boxes: Array, rng: RandomNumberGenerator) -> int:
	var n := 0
	var gold := _mat(GOLD, 1.0, 0.18)
	var c := seam_color(5)
	for i in mini(3, boxes.size()):
		var mi: MeshInstance3D = boxes[i]
		n += _top_edges(mi, gold, _thick(mi, 0.08))
		n += _armor(mi, _mat(Color(0.12, 0.1, 0.09), 0.8, 0.25), gold)
		if i == 0:
			n += _seam(mi, c, 0.35, 3.5)
			n += _seam(mi, c, 0.7, 3.5)
			n += _vents(mi, c, 2.5, 4, 1.0)
			n += _vents(mi, c, 2.5, 4, -1.0)
			n += _spikes(mi, gold, 2)
			n += _gem(mi, c, 4.0)
			# Crest of fins along the top (count / sweep seeded per part).
			var b := mi.get_aabb()
			var fins := 2 + rng.randi() % 3
			var sweep := rng.randf_range(-0.5, 0.2)
			var fh := clampf(b.size.y * 0.7, 0.08, 0.4)
			for k in fins:
				var z := lerpf(b.position.z + b.size.z * 0.2, b.end.z - b.size.z * 0.2, (k + 0.5) / fins)
				_box(mi, Vector3(_thick(mi, 0.06), fh * (1.0 - 0.15 * k), b.size.z * 0.16), Vector3(b.get_center().x, b.end.y + fh * 0.45, z), gold, Vector3(sweep, 0, 0))
				n += 1
	return n


static func _mystic(boxes: Array, rng: RandomNumberGenerator) -> int:
	var n := 0
	var trim := _mat(Color(0.35, 0.06, 0.08), 0.95, 0.15)
	var c := seam_color(6)
	var vein := _mat(c, 0.0, 0.4, 5.0)
	for i in mini(3, boxes.size()):
		var mi: MeshInstance3D = boxes[i]
		var b := mi.get_aabb()
		n += _top_edges(mi, trim, _thick(mi, 0.08))
		# Energy veins: jagged glowing lines across the side faces.
		var t := _thick(mi, 0.07)
		for side in [-1.0, 1.0]:
			var x := (b.end.x + t * 0.2) if side > 0 else (b.position.x - t * 0.2)
			var y := lerpf(b.position.y, b.end.y, rng.randf_range(0.25, 0.75))
			var z := b.position.z + b.size.z * 0.1
			for seg in 4:
				var z2 := z + b.size.z * 0.2
				var y2 := clampf(y + rng.randf_range(-0.25, 0.25) * b.size.y, b.position.y + t, b.end.y - t)
				var l := Vector2(z2 - z, y2 - y).length()
				_box(mi, Vector3(t * 0.6, t, l), Vector3(x, (y + y2) * 0.5, (z + z2) * 0.5), vein, Vector3(-atan2(y2 - y, z2 - z), 0, 0))
				n += 1
				z = z2
				y = y2
		if i == 0:
			n += _vents(mi, c, 4.0, 3, 1.0)
			n += _spikes(mi, _mat(Color(0.25, 0.03, 0.05), 0.9, 0.15), 3)
			n += _gem(mi, c, 6.0)
			# Crystal shards breaking out of the top.
			var shards := 3 + rng.randi() % 3
			for k in shards:
				var h := clampf(b.size.y * rng.randf_range(0.6, 1.1), 0.1, 0.6)
				var pos := Vector3(rng.randf_range(b.position.x, b.end.x) * 0.7, b.end.y + h * 0.4, rng.randf_range(b.position.z, b.end.z) * 0.7)
				var cm := _mat(Color(0.9, 0.04, 0.1), 0.3, 0.05, 3.0)
				cm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				cm.albedo_color.a = 0.85
				_cyl(mi, h * 0.22, h, pos, Vector3(rng.randf_range(-0.4, 0.4), 0, rng.randf_range(-0.4, 0.4)), cm, 5, 0.0)
				n += 1
	return n


## Elite: two faint motes. Legendary: a few glowing motes. Mystic: a floating halo and shards around
## the whole model. Sized from the model's bounds.
static func _aura(model: Node3D, tier: int, rng: RandomNumberGenerator) -> int:
	var box := _bounds(model)
	if box.size == Vector3.ZERO:
		return 0
	var r := maxf(box.size.x, box.size.z) * 0.5
	var top := box.end.y
	var c := seam_color(tier)
	var n := 0
	var holder := Node3D.new()
	holder.name = "TierAura"
	holder.set_meta("tier_style", true)
	model.add_child(holder)
	if tier >= PartDB.TIER_MYSTIC:
		var halo := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = r * 0.32
		tm.outer_radius = r * 0.38
		tm.rings = 32
		tm.ring_segments = 6
		halo.mesh = tm
		halo.material_override = _mat(c, 0.0, 0.3, 4.0)
		halo.position = Vector3(box.get_center().x, top + box.size.y * 0.08, box.get_center().z)
		halo.rotation = Vector3(0.25, 0, 0.1)
		holder.add_child(halo)
		_tag(halo)
		n += 1
		for k in 3:
			var a := TAU * k / 3.0 + rng.randf() * 0.5
			var h := maxf(box.size.y * 0.22, 0.05)
			var cm := _mat(Color(0.9, 0.04, 0.1), 0.3, 0.05, 3.0)
			cm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			cm.albedo_color.a = 0.8
			_cyl(holder, h * 0.25, h, Vector3(box.get_center().x + cos(a) * r * 0.95, box.get_center().y + box.size.y * 0.1 * k, box.get_center().z + sin(a) * r * 1.1), Vector3(0.3, a, 0.2), cm, 4, 0.0)
			n += 1
	else:
		var motes := 2 if tier == PartDB.TIER_ELITE else 4
		for k in motes:
			var a := TAU * k / float(motes) + rng.randf()
			var mote := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = maxf(r * 0.04, 0.012)
			sm.height = sm.radius * 2.0
			sm.radial_segments = 6
			sm.rings = 3
			mote.mesh = sm
			mote.material_override = _mat(c, 0.0, 0.5, 5.0)
			mote.position = Vector3(box.get_center().x + cos(a) * r * 1.05, lerpf(box.position.y, top, rng.randf_range(0.3, 1.0)), box.get_center().z + sin(a) * r * 1.05)
			holder.add_child(mote)
			_tag(mote)
			n += 1
	return n


static func _bounds(model: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for m in model.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		var b := B._rel_xform(model, mi) * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box
