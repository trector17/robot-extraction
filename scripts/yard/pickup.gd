extends Node3D
## A part lying on the ground (detached by cutting damage, or overflow from
## a searched container). Glows in its rarity colour. The player picks it
## up with [E]. Carries the full part instance when it has one, so
## condition and affixes survive the trip.

var part_id: String = ""
var instance: Dictionary = {}
var _spin: Node3D


func setup(id: String, p_instance: Dictionary = {}) -> void:
	part_id = id
	instance = p_instance
	add_to_group("pickups")
	var rarity := Loot.part_color(id)
	_spin = Node3D.new()
	add_child(_spin)
	# The actual part as a small floating model over a rarity-lit pad.
	var tier0 := Loot.part_tier(id)
	_spin.position.y = 0.55
	RobotBuilder.build_part_preview(_spin, id, 0.85)
	var pad := Node3D.new()
	add_child(pad)
	RobotBuilder.add_torus(pad, 0.36, 0.42, Vector3(0, 0.03, 0), Vector3.ZERO, rarity, true)
	RobotBuilder.add_torus(pad, 0.2, 0.23, Vector3(0, 0.03, 0), Vector3.ZERO, rarity.darkened(0.2), true)
	if tier0 >= PartDB.TIER_ELITE:
		# Elite and up: a light pillar so good drops read from afar (Elite's
		# is short; Legendary 4 m, Mystic 6 m).
		var beam := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.02
		cm.bottom_radius = 0.12
		cm.height = 2.5 if tier0 == PartDB.TIER_ELITE else 4.0 + 2.0 * (tier0 - PartDB.TIER_LEGENDARY)
		cm.cap_top = false
		cm.cap_bottom = false
		beam.mesh = cm
		var bm := StandardMaterial3D.new()
		bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		bm.cull_mode = BaseMaterial3D.CULL_DISABLED
		bm.albedo_color = Color(rarity.r, rarity.g, rarity.b, 0.18)
		beam.material_override = bm
		beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		beam.position = Vector3(0, cm.height * 0.5, 0)
		add_child(beam)
	var light := OmniLight3D.new()
	light.light_color = rarity
	light.omni_range = 3.0 + maxf(0, tier0 - 2)
	light.light_energy = 1.5
	light.position = Vector3(0, 0.6, 0)
	add_child(light)
	var label := Label3D.new()
	var tier := Loot.part_tier(id)
	var txt := "%s\n[%s]" % [PartDB.part_name(id), A11y.tier_tag(tier)]  # C55 pips
	var afx: Array = instance.get("affixes", [])
	if tier >= 3 and not afx.is_empty():
		var names: Array[String] = []
		for af in afx:
			names.append(String(Loot.section("affixes").get(String(af.get("id", "")), {}).get("name", af.get("id", "?"))))
		txt += "\n" + ", ".join(names)
	label.text = txt
	label.modulate = rarity.lightened(0.2)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.pixel_size = 0.008
	label.font_size = 40
	label.outline_size = 8
	label.position = Vector3(0, 1.35, 0)
	add_child(label)


func _process(delta: float) -> void:
	if _spin:
		_spin.rotate_y(delta * 2.0)
		_spin.position.y = 0.55 + 0.1 * sin(Time.get_ticks_msec() * 0.003)
