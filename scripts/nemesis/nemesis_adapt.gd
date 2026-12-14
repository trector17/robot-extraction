class_name NemesisAdapt
extends RefCounted
## C68: nemeses adapt to how you killed them.
##
## The killing blow's weapon class (melee, ballistic, energy, explosive) and
## the part it landed on are written into the roster pilot by
## NemesisRoster.on_killed_by_player (record). When that pilot links in again
## it has adapted (apply): incoming damage of each learned class is cut
## (data/nemesis.json adapt.kinds.<kind>.resist), a melee-killed gunner holds
## its distance, a counter-mod is bolted on the hull (plating, heat tiles,
## blast skirts or a spike collar), every old killing blow shows as a welded
## scar patch on that part, and the pilot radios a bark about it (log line
## + speech bubble). The first resisted hit each encounter gets a short bark.
##
## Pilot keys (JSON-safe): killed_by ("" | kind), learned [kind...],
## scars [{slot, kind}...].

const KINDS: Array[String] = ["ballistic", "energy", "explosive", "melee"]
const SLOT_WORDS := {"chassis": "hull", "weapon_l": "left arm", "weapon_r": "right arm",
	"legs": "legs", "core": "core", "head": "head"}
const WELD := Color(1.0, 0.55, 0.18)
const PATCH := Color(0.36, 0.37, 0.39)
const BUBBLE_COL := Color(1.0, 0.82, 0.6)


static func cfg() -> Dictionary:
	return NemesisRoster.data().get("adapt", {})


static func kind_cfg(kind: String) -> Dictionary:
	return (cfg().get("kinds", {}) as Dictionary).get(kind, {})


## The weapon class of a hit. Direct weapon hits (WeaponSystem sets
## attacker.hit_weapon_slot) read the weapon part; melee arms and cutting
## are "melee". Energy and burn are "energy". Other kinetic hits with no
## weapon slot are shells, splash and grenades: "explosive".
static func classify(attacker: Robot, dmg_type: String) -> String:
	var slot := ""
	if attacker != null and is_instance_valid(attacker):
		slot = attacker.hit_weapon_slot
	if slot != "" and attacker.parts.has(slot):
		var w: Dictionary = attacker.parts[slot].get("data", {})
		if String(w.get("kind", "")) == "melee" or dmg_type == "cutting":
			return "melee"
	if dmg_type == "cutting":
		return "melee"
	if dmg_type == "energy" or dmg_type == "burn":
		return "energy"
	if slot == "":
		return "explosive"
	return "ballistic"


# -------------------------------------------------------------- roster
## The player killed pilot p; how = {kind, slot} of the killing blow.
static func record(p: Dictionary, how: Dictionary) -> void:
	var kind := String(how.get("kind", ""))
	if p.is_empty() or not KINDS.has(kind):
		return
	p["killed_by"] = kind
	var learned: Array = p.get("learned", [])
	learned.erase(kind)
	learned.append(kind)
	while learned.size() > int(cfg().get("max_learned", 2)):
		learned.pop_front()
	p["learned"] = learned
	var scars: Array = p.get("scars", [])
	var slot := String(how.get("slot", "chassis"))
	scars.append({"slot": slot if SLOT_WORDS.has(slot) else "chassis", "kind": kind})
	while scars.size() > int(cfg().get("max_scars", 4)):
		scars.pop_front()
	p["scars"] = scars


static func normalise(p: Dictionary) -> void:
	if not KINDS.has(String(p.get("killed_by", ""))):
		p["killed_by"] = ""
	p["learned"] = (p.get("learned", []) as Array).filter(func(k: Variant) -> bool: return KINDS.has(String(k)))
	p["scars"] = (p.get("scars", []) as Array).filter(func(s: Variant) -> bool:
		return s is Dictionary and KINDS.has(String(s.get("kind", ""))) and SLOT_WORDS.has(String(s.get("slot", ""))))


## Damage multiplier against each learned class: {kind: mult}.
static func resists_for(p: Dictionary) -> Dictionary:
	var out := {}
	for k in p.get("learned", []):
		out[String(k)] = float(kind_cfg(String(k)).get("resist", 1.0))
	return out


## Name-tag lines, e.g. "PLATED vs GUNS".
static func labels_for(p: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for k in p.get("learned", []):
		out.append(String(kind_cfg(String(k)).get("label", String(k).to_upper())))
	return out


## The link-in radio bark about the last killing blow, or "".
static func bark(p: Dictionary) -> String:
	var kind := String(p.get("killed_by", ""))
	if kind == "":
		return ""
	var scars: Array = p.get("scars", [])
	var slot := String((scars[-1] as Dictionary).get("slot", "chassis")) if not scars.is_empty() else "chassis"
	return _line(cfg().get("barks", {}), kind, p, slot)


static func resist_bark(p: Dictionary, kind: String) -> String:
	return _line(cfg().get("resist_barks", {}), kind, p, "chassis")


static func _line(table: Dictionary, kind: String, p: Dictionary, slot: String) -> String:
	var lines: Array = table.get(kind, [])
	if lines.is_empty():
		return ""
	var i := absi(hash("%s:%d:%d" % [kind, int(p.get("seed", 0)), int(p.get("encounters", 0))])) % lines.size()
	return String(lines[i]).replace("{name}", String(p.get("callsign", "?"))).replace("{slot}", String(SLOT_WORDS.get(slot, "hull")))


# --------------------------------------------------------------- rival
## Sets the rival's resistances and range habit for pilot p (before setup).
static func apply(r: RivalRobot, p: Dictionary) -> void:
	r.adapt_resist = resists_for(p)
	r.keep_distance = 0.0
	if r.adapt_resist.has("melee"):
		r.keep_distance = float(kind_cfg("melee").get("keep_distance", 24.0))


## The bubble text without the "Name: " prefix and quotes.
static func spoken(line: String) -> String:
	var i := line.find(": \"")
	if i < 0:
		return line
	return line.substr(i + 2)


## Speech bubble over a rival (in-world, billboarded).
static func say(r: Robot, line: String, seconds: float = 5.0) -> Label3D:
	if r == null or not is_instance_valid(r) or line == "":
		return null
	var h := r.chest_height + 2.55
	var tag: Variant = r.get("name_tag")
	if tag is Label3D:  # sit just above the (multi-line) name tag
		var t := tag as Label3D
		var lines := t.text.count("\n") + 1
		h = t.position.y + lines * t.font_size * t.pixel_size * 0.62 + 0.2
	var l := HubFX.say(r, spoken(line), seconds, h, BUBBLE_COL)
	if l:
		l.pixel_size = 0.0085
		l.width = 620
		l.font_size = 44
		l.no_depth_test = true
	return l


# ------------------------------------------------------------- visuals
## Bolts the counter-mods and welds the scars onto a built rival.
static func dress(r: Robot, p: Dictionary) -> void:
	var pv: Node3D = r.pivots.get("chassis")
	if pv:
		var box := local_aabb(pv)
		for k in p.get("learned", []):
			_mod(pv, String(k), box)
	var n := 0
	for s in p.get("scars", []):
		var slot := String(s.get("slot", "chassis"))
		var spv: Node3D = r.pivots.get(slot, r.pivots.get("chassis"))
		if spv:
			_scar(spv, slot, String(s.get("kind", "ballistic")), int(p.get("seed", 0)) + n * 31, n)
		n += 1


## Bounding box of a pivot's meshes in pivot space.
static func local_aabb(pv: Node3D) -> AABB:
	var out := AABB()
	var first := true
	var inv := pv.global_transform.affine_inverse() if pv.is_inside_tree() else Transform3D.IDENTITY
	for mi in pv.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null or m.name.begins_with("Nemesis"):
			continue
		var xf := (inv * m.global_transform) if pv.is_inside_tree() else _rel(pv, m)
		var b: AABB = xf * m.mesh.get_aabb()
		out = b if first else out.merge(b)
		first = false
	if first:
		out = AABB(Vector3(-0.6, -0.5, -0.5), Vector3(1.2, 1.0, 1.0))
	return out


static func _rel(top: Node3D, n: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var c: Node = n
	while c != null and c != top:
		if c is Node3D:
			xf = (c as Node3D).transform * xf
		c = c.get_parent()
	return xf


static func _mat(c: Color, fam: String) -> StandardMaterial3D:
	return RobotBuilder.make_mat(c, false, 2.0, fam)


static func _slab(parent: Node3D, size: Vector3, pos: Vector3, c: Color, fam: String, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = MeshKit.bevel_box(size, minf(minf(minf(size.x, size.y), size.z) * 0.2, 0.03))
	mi.material_override = _mat(c, fam)
	mi.position = pos
	mi.rotation = rot
	mi.set_meta("paint_role", "none")
	parent.add_child(mi)
	return mi


static func _bolt(parent: Node3D, pos: Vector3, rot: Vector3, r: float = 0.028) -> void:
	var b := RobotBuilder.add_rod(parent, r, 0.03, pos, rot, Color(0.62, 0.6, 0.55))
	b.name = "NemesisBolt"


static func _group(pv: Node3D, name: String) -> Node3D:
	var g := Node3D.new()
	g.name = name
	pv.add_child(g)
	return g


static func _mod(pv: Node3D, kind: String, b: AABB) -> void:
	var g := _group(pv, "NemesisAdapt_" + kind)
	var front := b.position.z - 0.02
	var cx := b.get_center().x
	var cy := b.get_center().y
	var w := b.size.x
	var h := b.size.y
	match kind:
		"ballistic":
			# Thick gunmetal slabs over the front and flanks, bolted, with a
			# hazard-striped lip: improvised armour against slugs.
			var gun := Color(0.42, 0.44, 0.46)
			for sx in [-1.0, 1.0]:
				var px: float = cx + sx * w * 0.27
				var py := cy - h * 0.18
				var plate := _slab(g, Vector3(w * 0.36, h * 0.42, 0.09), Vector3(px, py, front - 0.05), gun, "steel", Vector3(0.12, sx * 0.12, 0))
				plate.name = "NemesisPlate"
				for by in [-1.0, 1.0]:
					for bx in [-1.0, 1.0]:
						_bolt(g, Vector3(px + bx * w * 0.13, py + by * h * 0.16, front - 0.11), Vector3(PI / 2, 0, 0))
				_slab(g, Vector3(0.09, h * 0.5, b.size.z * 0.7), Vector3(cx + sx * (w * 0.5 + 0.06), cy - h * 0.1, b.get_center().z), gun.darkened(0.15), "steel")
			for i in 5:
				var c := Color(0.95, 0.75, 0.1) if i % 2 == 0 else Color(0.08, 0.08, 0.08)
				_slab(g, Vector3(w * 0.18, 0.07, 0.04), Vector3(cx - w * 0.36 + i * w * 0.18, cy - h * 0.43, front - 0.12), c, "paint", Vector3(0, 0, 0.5))
		"energy":
			# Off-white ceramic heat tiles in a grid + two grounding rods.
			for row in 3:
				for col in 4:
					var shade := 0.86 - 0.06 * float((row * 7 + col * 3) % 3)
					var t := _slab(g, Vector3(w * 0.21, h * 0.2, 0.05), Vector3(cx - w * 0.33 + col * w * 0.22, cy + h * 0.24 - row * h * 0.22, front - 0.03), Color(shade, shade, shade * 0.95), "matte")
					t.name = "NemesisTile"
			for sx in [-1.0, 1.0]:
				RobotBuilder.add_rod(g, 0.03, h * 1.3, Vector3(cx + sx * w * 0.38, cy + h * 0.45, b.end.z - 0.1), Vector3(0.25, 0, sx * 0.2), Color(0.55, 0.42, 0.3))
				RobotBuilder.add_sphere(g, 0.07, Vector3(cx + sx * w * 0.5, cy + h * 1.05, b.end.z + 0.05), Color(0.35, 0.9, 1.0), true)
		"explosive":
			# Spaced blast skirts on standoff struts around the lower hull.
			var olive := Color(0.33, 0.34, 0.24)
			for sx in [-1.0, 1.0]:
				var x: float = cx + sx * (w * 0.5 + 0.2)
				var sk := _slab(g, Vector3(0.06, h * 0.55, b.size.z * 0.95), Vector3(x, cy - h * 0.28, b.get_center().z), olive, "paint", Vector3(0, 0, sx * 0.25))
				sk.name = "NemesisSkirt"
				for zf in [-0.3, 0.3]:
					RobotBuilder.add_strut(g, Vector3(cx + sx * w * 0.48, cy - h * 0.2, b.get_center().z + zf * b.size.z), Vector3(x, cy - h * 0.22, b.get_center().z + zf * b.size.z), 0.04, Color(0.2, 0.2, 0.21))
			var fs := _slab(g, Vector3(w * 1.05, h * 0.32, 0.06), Vector3(cx, cy - h * 0.38, front - 0.16), olive.darkened(0.15), "paint", Vector3(-0.3, 0, 0))
			fs.name = "NemesisSkirt"
		"melee":
			# A spiked collar: steel cones around the front and shoulders.
			var ring := _slab(g, Vector3(w * 1.02, 0.1, 0.12), Vector3(cx, cy + h * 0.32, front - 0.04), Color(0.2, 0.2, 0.22), "steel")
			ring.name = "NemesisCollar"
			for i in 6:
				var x: float = cx - w * 0.45 + i * w * 0.18
				var sp := RobotBuilder.add_cone(g, 0.06, 0.0, 0.3, Vector3(x, cy + h * 0.32, front - 0.2), Vector3(-PI / 2, 0, 0), Color(0.8, 0.8, 0.82))
				sp.material_override = RobotBuilder.metal_mat(Color(0.8, 0.8, 0.82))
				sp.name = "NemesisSpike"
			for sx in [-1.0, 1.0]:
				var sp2 := RobotBuilder.add_cone(g, 0.07, 0.0, 0.34, Vector3(cx + sx * (w * 0.5 + 0.12), cy + h * 0.32, b.get_center().z), Vector3(0, 0, -sx * PI / 2), Color(0.8, 0.8, 0.82))
				sp2.name = "NemesisSpike"


## A welded patch where a killing blow landed: a mismatched steel plate,
## rivets, a glowing weld seam and damage marks that say what did it.
static func _scar(pv: Node3D, slot: String, kind: String, seed: int, idx: int) -> void:
	var b := local_aabb(pv)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var g := _group(pv, "NemesisScar_%d" % idx)
	var sz := clampf(minf(b.size.x, b.size.y) * 0.4, 0.18, 0.42)
	# Which face: arms show it on top, the core on its back, the rest in front.
	var pos: Vector3
	var rot: Vector3
	match slot:
		"weapon_l", "weapon_r":
			pos = Vector3(b.get_center().x, b.end.y + 0.02, b.get_center().z + rng.randf_range(-0.2, 0.2) * b.size.z)
			rot = Vector3(PI / 2, 0, 0)  # face -Z turned to +Y: up, away from the arm
		"core":
			pos = Vector3(b.get_center().x, b.get_center().y, b.end.z + 0.02)
			rot = Vector3(0, PI, 0)
		_:
			var oy := b.get_center().y + rng.randf_range(-0.25, 0.15) * b.size.y
			if slot == "legs":
				oy = b.position.y + b.size.y * 0.65
			pos = Vector3(b.get_center().x + rng.randf_range(-0.3, 0.3) * b.size.x, oy, b.position.z - 0.02)
			rot = Vector3.ZERO
	var face := Node3D.new()
	face.name = "Face"
	face.position = pos
	face.rotation = rot + Vector3(0, 0, rng.randf_range(-0.5, 0.5))
	g.add_child(face)
	# Face space: the patch lies in XY, facing -Z (outward).
	var col := PATCH.lerp(Color(0.5, 0.36, 0.26), rng.randf_range(0.0, 0.4))
	var patch := _slab(face, Vector3(sz * 1.25, sz, 0.035), Vector3(0, 0, -0.018), col, "rust" if rng.randf() < 0.5 else "steel")
	patch.name = "NemesisPatch"
	for cx in [-1.0, 1.0]:
		for cy in [-1.0, 1.0]:
			_bolt(face, Vector3(cx * sz * 0.5, cy * sz * 0.38, -0.04), Vector3(PI / 2, 0, 0), 0.022)
	# Weld bead round the edge (hot orange, still cooling).
	for e in [[Vector3(sz * 1.3, 0.025, 0.025), Vector3(0, sz * 0.52, -0.03)], [Vector3(sz * 1.3, 0.025, 0.025), Vector3(0, -sz * 0.52, -0.03)],
			[Vector3(0.025, sz * 1.05, 0.025), Vector3(sz * 0.65, 0, -0.03)], [Vector3(0.025, sz * 1.05, 0.025), Vector3(-sz * 0.65, 0, -0.03)]]:
		var bead := RobotBuilder.add_glow(face, e[0], e[1], WELD, 1.3)
		bead.name = "NemesisWeld"
	var dark := Color(0.07, 0.06, 0.06)
	match kind:
		"ballistic":
			for i in 4:  # bullet dents punched through the patch
				RobotBuilder.add_cylinder(face, 0.025, 0.02, Vector3(rng.randf_range(-0.4, 0.4) * sz, rng.randf_range(-0.3, 0.3) * sz, -0.04), Vector3(PI / 2, 0, 0), dark)
		"energy":
			var burn := _slab(face, Vector3(sz * 1.6, sz * 0.18, 0.01), Vector3(0, rng.randf_range(-0.2, 0.2) * sz, -0.042), dark, "steel", Vector3(0, 0, 0.35))
			burn.name = "NemesisBurn"
			RobotBuilder.add_glow(face, Vector3(sz * 0.9, 0.012, 0.01), Vector3(0, 0, -0.05), Color(0.4, 0.85, 1.0), 0.8)
		"explosive":
			var soot := _slab(face, Vector3(sz * 1.7, sz * 1.4, 0.01), Vector3(0, 0, 0.0), dark, "steel")
			soot.name = "NemesisSoot"
			for i in 3:
				_slab(face, Vector3(0.05, sz * 0.5, 0.01), Vector3(rng.randf_range(-0.5, 0.5) * sz, 0, -0.045), dark, "steel", Vector3(0, 0, rng.randf_range(-1.2, 1.2)))
		"melee":
			var slash := _slab(face, Vector3(sz * 1.9, 0.04, 0.012), Vector3(0, 0, -0.045), dark, "steel", Vector3(0, 0, 0.6))
			slash.name = "NemesisSlash"
			RobotBuilder.add_glow(face, Vector3(sz * 1.7, 0.018, 0.014), Vector3(0, 0, -0.05), WELD, 1.1).rotation = Vector3(0, 0, 0.6)
