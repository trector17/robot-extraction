class_name FactionMarks
extends RefCounted
## C53: faction lights so a bot reads as friend or foe at 50-80 m, by day,
## at night and in rain. Added to a field robot's chassis pivot after
## RobotBuilder.build() (Robot._build_body), so they dim with damage
## (tint_pivot) and are rebuilt on refit.
##
## Colour AND shape (colour-blind safe):
##   hostile  - a wide eye slit under angry angled brows, corner seam strips,
##              a dorsal spine strip and a V chevron on the back. Colour by
##              faction: scavenger bots red-orange, Red Yard rivals magenta,
##              a nemesis its own roster colour (kept off friendly cyan).
##   friendly - a round ring eye and round back lamps, cyan. On the pilot's
##              own bot the marks take paint role "glow", so a Customize paint
##              job recolours them like the stock eyes; companions keep cyan.

const FRIENDLY := Color(0.2, 0.9, 1.0)
const SCAV := Color(1.0, 0.2, 0.04)
const RIVAL := Color(1.0, 0.16, 0.82)
const MARK_META := "faction_mark"

## Off = the old look (before/after screenshots only).
static var enabled := true


## "friendly", "companion", "scav", "rival" or "nemesis".
static func faction_of(r: Node) -> String:
	var team := String(r.get("team")) if r != null and r.get("team") != null else "enemy"
	if team == "player":
		return "companion" if r is CompanionRobot else "friendly"
	if team.begins_with("rival"):
		return "nemesis" if String(r.get_meta("nemesis_id", "")) != "" else "rival"
	return "scav"


static func color_for(faction: String, r: Node = null) -> Color:
	match faction:
		"friendly", "companion":
			return FRIENDLY
		"rival":
			return RIVAL
		"nemesis":
			var c := RIVAL
			if r != null and r.has_meta("nemesis_id"):
				var p := NemesisRoster.get_pilot(String(r.get_meta("nemesis_id")))
				if not p.is_empty():
					c = NemesisRoster.color_of(p)
			return away_from_friendly(c)
	return SCAV


static func is_hostile(faction: String) -> bool:
	return not (faction in ["friendly", "companion"])


## A hostile colour too close to friendly cyan (hue and saturation) is
## turned to violet, so no enemy ever wears the friendly colour.
static func away_from_friendly(c: Color) -> Color:
	if is_friendly_hue(c):
		return Color.from_hsv(fposmod(FRIENDLY.h + 0.25, 1.0), maxf(c.s, 0.75), maxf(c.v, 0.95))
	return c


## Adds the marks for robot `r` under `visual_root`. Safe with no chassis.
static func apply_to(r: Node, visual_root: Node3D, loadout: Dictionary) -> void:
	var f := faction_of(r)
	build(visual_root, loadout, f, color_for(f, r))


static func build(visual_root: Node3D, loadout: Dictionary, faction: String, col: Color) -> void:
	if visual_root == null or not enabled:
		return
	var pv := visual_root.get_node_or_null("chassis") as Node3D
	var chassis := PartDB.get_part(String(loadout.get("chassis", "")))
	if pv == null or chassis.is_empty():
		return
	var cs := RobotBuilder._v3(chassis.get("size", null), Vector3(1.2, 1.0, 1.0))
	var w := cs.x
	var h := cs.y
	var d := cs.z
	var role := "glow" if faction == "friendly" else "none"
	var fz := -d * 0.5 - 0.09   # just proud of the front armour
	var bz := d * 0.5 + 0.09    # just proud of the back
	if is_hostile(faction):
		_recolor_friendly_glows(visual_root, col)
		# Front: wide eye slit under two angled brows ( \ / ).
		_mark(RobotBuilder.add_glow(pv, Vector3(w * 0.56, 0.1, 0.06), Vector3(0, h * 0.3, fz), col, 6.0), role)
		for sx in [-1.0, 1.0]:
			var brow := RobotBuilder.add_glow(pv, Vector3(w * 0.24, 0.06, 0.05), Vector3(sx * w * 0.16, h * 0.3 + 0.13, fz), col, 4.5)
			brow.rotation = Vector3(0, 0, sx * 0.42)
			_mark(brow, role)
		# Seam strips down the four body corners.
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				_mark(RobotBuilder.add_glow(pv, Vector3(0.07, h * 0.66, 0.07),
					Vector3(sx * (w * 0.47 + 0.03), h * 0.02, sz * (d * 0.47 + 0.03)), col, 3.6), role)
		# Dorsal spine strip (reads from above and the sides).
		_mark(RobotBuilder.add_glow(pv, Vector3(0.08, 0.06, d * 0.82), Vector3(0, h * 0.5 + 0.08, 0.0), col, 3.6), role)
		# Back: a V chevron.
		for sx in [-1.0, 1.0]:
			var arm := RobotBuilder.add_glow(pv, Vector3(w * 0.34, 0.08, 0.06), Vector3(sx * w * 0.13, h * 0.2, bz), col, 4.5)
			arm.rotation = Vector3(0, 0, -sx * 0.6)
			_mark(arm, role)
	else:
		if pv.get_meta("authored_model", "") == "light_frame":
			# IFF sockets on the new apron and either side of the battery.
			_mark(RobotBuilder.add_torus(pv, 0.043, 0.062, Vector3(0, 0.298, -0.57), Vector3(PI / 2, 0, 0), col, true), role)
			_mark(RobotBuilder.add_sphere(pv, 0.022, Vector3(0, 0.298, -0.57), col, true), role)
			for side in [-1.0, 1.0]:
				_mark(RobotBuilder.add_sphere(pv, 0.046, Vector3(side * 0.451, 0.219, 0.524), col, true), role)
			return
		if pv.has_meta("authored_model"):
			var socket := (pv.find_child("IFF", true, false) as Node3D).position
			_mark(RobotBuilder.add_torus(pv, 0.039, 0.056, socket, Vector3(PI / 2, 0, 0), col, true), role)
			_mark(RobotBuilder.add_sphere(pv, 0.021, socket, col, true), role)
			for tail in ["TailR", "TailL"]:
				var rear := (pv.find_child(tail, true, false) as Node3D).position
				_mark(RobotBuilder.add_sphere(pv, 0.036, rear, col, true), role)
			return
		# Front: a round ring eye with a round pupil.
		var ring := RobotBuilder.add_torus(pv, 0.1, 0.15, Vector3(0, h * 0.3, fz), Vector3(PI / 2, 0, 0), col, true)
		_mark(ring, role)
		_mark(RobotBuilder.add_sphere(pv, 0.05, Vector3(0, h * 0.3, fz), col, true), role)
		# Back: two round lamps.
		for sx in [-1.0, 1.0]:
			_mark(RobotBuilder.add_sphere(pv, 0.07, Vector3(sx * w * 0.28, h * 0.22, bz), col, true), role)


## Stock body / locomotion glows in friendly cyan (hover skirts, knee
## lights) and the stock red eyes take the faction colour on a hostile, so
## no enemy shows a friendly light and a rival's eyes match its marks.
## Weapon emitters and the core keep theirs (they tell you the damage type).
static func _recolor_friendly_glows(visual_root: Node3D, col: Color) -> void:
	for pname in ["chassis", "legs", "head_part"]:
		var pv := visual_root.get_node_or_null(pname)
		if pv == null:
			continue
		for n in pv.find_children("*", "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			var m := mi.material_override as StandardMaterial3D
			if m == null or not m.emission_enabled:
				continue
			if not (is_friendly_hue(m.emission) or m.emission.is_equal_approx(RobotBuilder.EYE_ENEMY)):
				continue
			m.emission = col
			m.albedo_color = col
			mi.set_meta("base_color", col)


static func is_friendly_hue(c: Color) -> bool:
	var dh := absf(c.h - FRIENDLY.h)
	return minf(dh, 1.0 - dh) < 0.11 and c.s > 0.3


static func _mark(mi: MeshInstance3D, role: String) -> void:
	mi.set_meta("paint_role", role)
	mi.set_meta(MARK_META, true)
	mi.set_meta("no_auto_surface", true)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := mi.material_override as StandardMaterial3D
	if m:
		m.set_meta("no_auto_surface", true)
