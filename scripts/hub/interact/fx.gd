class_name HubFX
extends RefCounted
## Small in-world effects: rising "+250" text, speech bubbles over NPCs,
## pulsing markers. All are Label3D / mesh based so they live in the scene,
## not on a 2D overlay.


## Text that rises and fades, e.g. a payout over a chip stack.
static func float_text(parent: Node3D, pos: Vector3, text: String, color: Color = Color(1, 0.85, 0.3), size: int = 48, rise: float = 0.35, seconds: float = 1.6) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = 0.004
	l.modulate = color
	l.outline_size = 10
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.position = pos
	parent.add_child(l)
	var tw := l.create_tween().set_parallel(true)
	tw.tween_property(l, "position", pos + Vector3(0, rise, 0), seconds).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, seconds * 0.5).set_delay(seconds * 0.5)
	tw.chain().tween_callback(l.queue_free)
	return l


## Speech bubble above a node (an NPC root). Replaces any bubble it already
## has. height = metres above the node's origin.
static func say(speaker: Node3D, text: String, seconds: float = 3.0, height: float = 2.15, color: Color = Color.WHITE) -> Label3D:
	if speaker == null or not is_instance_valid(speaker):
		return null
	var old: Node = speaker.get_node_or_null("SpeechBubble")
	if old:
		old.queue_free()
		old.name = "OldBubble"
	var l := Label3D.new()
	l.name = "SpeechBubble"
	l.text = text
	l.font_size = 40
	l.pixel_size = 0.0045
	l.modulate = color
	l.outline_size = 12
	l.outline_modulate = Color(0.05, 0.05, 0.08, 0.95)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.width = 520
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	l.position = Vector3(0, height, 0)
	speaker.add_child(l)
	l.scale = Vector3.ONE * 0.6
	var tw := l.create_tween()
	tw.tween_property(l, "scale", Vector3.ONE, 0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if seconds > 0.0:
		tw.tween_interval(seconds)
		tw.tween_property(l, "modulate:a", 0.0, 0.3)
		tw.tween_callback(l.queue_free)
	return l


## A glowing puck that bobs and pulses (winning-number marker, "you are here").
static func marker(parent: Node3D, pos: Vector3, color: Color = Color(1, 0.9, 0.3), radius: float = 0.03) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	parent.add_child(root)
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius * 0.7
	cm.bottom_radius = radius
	cm.height = radius * 1.4
	mi.mesh = cm
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 2.5
	mi.material_override = m
	mi.position.y = radius * 0.7
	root.add_child(mi)
	var tw := root.create_tween().set_loops()
	tw.tween_property(mi, "position:y", radius * 1.6, 0.5).set_trans(Tween.TRANS_SINE)
	tw.tween_property(mi, "position:y", radius * 0.7, 0.5).set_trans(Tween.TRANS_SINE)
	return root


## Plain coloured box mesh with an optional glow (no collision).
static func box(parent: Node3D, size: Vector3, pos: Vector3, color: Color, glow: float = 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.6
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = glow
	mi.material_override = m
	parent.add_child(mi)
	return mi


## Flat world label lying on or standing near a surface.
static func text(parent: Node3D, pos: Vector3, s: String, color: Color = Color.WHITE, size: int = 32, pixel: float = 0.003) -> Label3D:
	var l := Label3D.new()
	l.text = s
	l.font_size = size
	l.pixel_size = pixel
	l.modulate = color
	l.outline_size = 6
	l.outline_modulate = Color(0, 0, 0, 0.8)
	l.position = pos
	parent.add_child(l)
	return l
