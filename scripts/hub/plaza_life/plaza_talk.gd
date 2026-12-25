class_name PlazaTalk
extends Node3D
## In-world conversations with the plaza's named NPCs. No dialogue window:
## the camera pans to an over-the-shoulder two-shot of your pilot and the
## NPC, the NPC turns to you and talks in speech bubbles with a typewriter
## reveal, gesturing as it goes. Click / E / Space advances. Replies float
## next to your pilot as small clickable world labels (or press 1-3).
## Esc leaves at any time.

signal talk_ended(npc_name: String)

const CHARS_PER_SEC := 48.0
const TALK_DIST := 1.6
const TALK_FOV := 50.0
const HINT := "Click / E / Space: continue    1-3 or click: reply    Esc: leave"
const BUBBLE_H := 2.32
const REPLY_DELAY := 0.75
## Per-NPC gesture style and bubble colour.
const STYLE := {
	"Old Sprocket": {"g": 0, "c": Color(1.0, 0.92, 0.78)},
	"Mira": {"g": 1, "c": Color(0.8, 0.93, 1.0)},
	"Lucky Lou": {"g": 2, "c": Color(1.0, 0.85, 0.5)},
	"Wire": {"g": 3, "c": Color(1.0, 0.97, 0.6)},
	"Dex": {"g": 4, "c": Color(0.9, 0.8, 1.0)},
}

var hub: Hub
## Set by tests: lines appear instantly and replies come without a pause.
var debug_fast: bool = false
var active: Dictionary = {}          # the talker dict from the module
var npc_name: String = ""
var state: String = ""               # "" | lines | wait | choose
var lines: Array[String] = []
var line_index: int = 0
var shown: float = 0.0
var options: Array = []              # [[label, goto], ...]
var option_nodes: Array[HubClickable] = []
var options_root: Node3D
var bubble: Label3D
var ending: bool = false
var cam_xform: Transform3D
var _wait: float = 0.0
var _pending: Array = []             # option chosen, waiting for the NPC to answer
var _t: float = 0.0
var _back_options: Array = []
## Soft key light on the NPC's face during a conversation (the plaza's
## corners are dark). One light, moved to whoever you talk to.
var key_light: OmniLight3D


func is_talking() -> bool:
	return state != ""


func is_typing() -> bool:
	return state == "lines" and int(shown) < current_line().length()


func current_line() -> String:
	if line_index < 0 or line_index >= lines.size():
		return ""
	return lines[line_index]


## Starts a conversation with a talker (dict with name, node, fig, parts,
## signs). Returns false if the camera is busy with something else.
func start(tk: Dictionary) -> bool:
	if hub == null or hub.is_focused() or is_talking():
		return false
	active = tk
	npc_name = String(tk["name"])
	var npc := tk["node"] as Node3D
	var pilot := hub.pilot
	# Step to a comfortable talking distance and face each other.
	var n := npc.global_position
	var p := pilot.global_position
	var flat := Vector3(p.x - n.x, 0, p.z - n.z)
	if flat.length() < 0.05:
		flat = Vector3(0, 0, 1)
	var d := TALK_DIST
	p = Vector3(n.x, p.y, n.z) + flat.normalized() * d
	pilot.global_position = p
	pilot.velocity = Vector3.ZERO
	var to_npc := Vector3(n.x - p.x, 0, n.z - p.z).normalized()
	pilot.model_root.rotation.y = atan2(-to_npc.x, -to_npc.z)
	var fig := tk["fig"] as Node3D
	fig.rotation.y = atan2(to_npc.x, to_npc.z)
	cam_xform = two_shot(p, n)
	_light_on(p, n)
	hub.focus_view(self, cam_xform, HINT, _on_exit, 0.9)
	hub.move_focus(cam_xform, 0.0 if debug_fast else 0.9, TALK_FOV)
	_clear_space(true)
	pilot.model_root.visible = true
	for s in tk.get("signs", []):
		(s as Node3D).visible = false
	var op := PlazaDialogue.opening(npc_name)
	PlazaDialogue.remember(npc_name)
	HubState.bump_stat("plaza_talks")
	_back_options = op["options"]
	ending = false
	_play(op["lines"], op["options"])
	return true


## Over-the-shoulder camera: behind the pilot's right shoulder, looking at
## the NPC, both in frame.
static func two_shot(pilot_pos: Vector3, npc_pos: Vector3) -> Transform3D:
	var dir := Vector3(npc_pos.x - pilot_pos.x, 0, npc_pos.z - pilot_pos.z).normalized()
	var right := dir.cross(Vector3.UP).normalized()
	var eye := pilot_pos - dir * 1.5 + right * 1.0 + Vector3(0, 1.72, 0)
	var dist := Vector2(npc_pos.x - pilot_pos.x, npc_pos.z - pilot_pos.z).length()
	var look := pilot_pos + dir * dist * 0.7 + right * 0.15 + Vector3(0, 1.42, 0)
	return Hub.view(eye, look)


func _play(p_lines: Array, p_options: Array) -> void:
	lines.clear()
	for l in p_lines:
		lines.append(String(l))
	options = p_options
	line_index = 0
	_clear_options()
	if lines.is_empty():
		_show_options()
		return
	state = "lines"
	_show_line()


func _show_line() -> void:
	shown = 0.0
	if debug_fast:
		shown = float(current_line().length())
	var c: Color = (STYLE.get(npc_name, {}) as Dictionary).get("c", Color.WHITE)
	bubble = HubFX.say(active["node"] as Node3D, "", 0.0, BUBBLE_H, c)
	if bubble:
		bubble.font_size = 31
		bubble.width = 560
		bubble.no_depth_test = true
		bubble.render_priority = 2
	_update_bubble()


func _update_bubble() -> void:
	if bubble == null or not is_instance_valid(bubble):
		return
	var line := current_line()
	var n := mini(int(shown), line.length())
	var more := "" if n < line.length() or line_index >= lines.size() - 1 else "  >"
	bubble.text = line.substr(0, n) + more


## Click / E / Space: finish the line being typed, or go to the next one.
func advance() -> void:
	match state:
		"lines":
			if is_typing():
				shown = float(current_line().length())
				_update_bubble()
				return
			line_index += 1
			if line_index >= lines.size():
				if ending or options.is_empty():
					end()
				else:
					_show_options()
			else:
				_show_line()
		"wait":
			_wait = 0.0
		_:
			pass


func _show_options() -> void:
	state = "choose"
	_clear_options()
	options_root = Node3D.new()
	options_root.name = "Replies"
	add_child(options_root)
	var cb := cam_xform.basis
	var right := cb.x.normalized()
	var up := cb.y.normalized()
	var fwd := -cb.z.normalized()
	# Float beside the pilot's shoulder, facing the camera.
	options_root.global_transform = Transform3D(cb.orthonormalized(),
		cam_xform.origin + fwd * 1.55 + right * 0.36 + up * 0.0)
	for i in options.size():
		var opt: Array = options[i]
		var label := String(opt[0])
		var y := -0.115 * i
		var txt := "%d  %s" % [i + 1, label]
		var w := 0.06 + txt.length() * 0.0165
		var plate := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(w, 0.095)
		plate.mesh = q
		plate.position = Vector3(w * 0.5, y, -0.002)
		var pm := StandardMaterial3D.new()
		pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		pm.no_depth_test = true
		pm.render_priority = 3
		pm.albedo_color = Color(0.05, 0.06, 0.09, 0.82)
		plate.material_override = pm
		options_root.add_child(plate)
		var edge := MeshInstance3D.new()
		var eq := QuadMesh.new()
		eq.size = Vector2(0.008, 0.095)
		edge.mesh = eq
		edge.position = Vector3(0.004, y, -0.001)
		var em := pm.duplicate() as StandardMaterial3D
		em.albedo_color = HubUI.ACCENT
		em.render_priority = 4
		edge.material_override = em
		options_root.add_child(edge)
		var l := Label3D.new()
		l.text = txt
		l.font_size = 30
		l.pixel_size = 0.0017
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		l.position = Vector3(0.03, y, 0.0)
		l.no_depth_test = true
		l.render_priority = 5
		l.outline_render_priority = 4
		l.outline_size = 6
		l.modulate = Color(0.95, 0.95, 0.98)
		options_root.add_child(l)
		var idx := i
		# No hover tooltip: the label itself is the reply.
		var c := HubClickable.make(options_root, Vector3(w, 0.095, 0.03), Vector3(w * 0.5, y, 0), "",
			func(_b: int, _p: Vector3) -> void: choose(idx))
		c.payload = String(opt[1])
		c.hover_changed.connect(func(h: bool) -> void:
			pm.albedo_color = Color(0.25, 0.18, 0.05, 0.92) if h else Color(0.05, 0.06, 0.09, 0.82)
			l.modulate = HubUI.ACCENT if h else Color(0.95, 0.95, 0.98))
		option_nodes.append(c)
		# Pop in one after another.
		options_root.scale = Vector3.ONE
		l.modulate.a = 0.0
		var tw := l.create_tween()
		tw.tween_interval(0.06 * i)
		tw.tween_property(l, "modulate:a", 1.0, 0.15)


func _clear_options() -> void:
	option_nodes.clear()
	if options_root and is_instance_valid(options_root):
		options_root.queue_free()
		# Make the old clickables unpickable at once.
		for c in options_root.get_children():
			if c is HubClickable:
				(c as HubClickable).enabled = false
				(c as HubClickable).collision_layer = 0
	options_root = null


## Picks reply i: your pilot says it, then the NPC answers.
func choose(i: int) -> void:
	if state != "choose" or i < 0 or i >= options.size():
		return
	var opt: Array = options[i]
	_clear_options()
	var label := String(opt[0])
	var goto := String(opt[1])
	var pb := HubFX.say(hub.pilot, label, 1.6, 2.02, HubUI.ACCENT)
	if pb:
		pb.font_size = 32
		pb.no_depth_test = true
	_pending = [goto]
	state = "wait"
	_wait = 0.0 if debug_fast else REPLY_DELAY
	if bubble and is_instance_valid(bubble):
		bubble.queue_free()
	bubble = null
	if debug_fast:
		_answer()


func _answer() -> void:
	if _pending.is_empty():
		return
	var goto := String(_pending[0])
	_pending.clear()
	if goto == "bye":
		ending = true
		var bye := PlazaDialogue.node(npc_name, "bye")
		_play(bye.get("lines", ["See you around."]), [])
	elif goto == "memory":
		var rest: Array = []
		for o in _back_options:
			if String((o as Array)[1]) != "memory":
				rest.append(o)
		_play([PlazaDialogue.memory_line(npc_name)], rest)
	else:
		var nd := PlazaDialogue.node(npc_name, goto)
		_play(nd.get("lines", ["..."]), nd.get("options", [["Bye", "bye"]]))


## Ends the conversation and pans back to the pilot.
func end() -> void:
	if hub.focus_owner == self:
		hub.end_focus()
	else:
		_on_exit()


func _light_on(p: Vector3, n: Vector3) -> void:
	if key_light == null:
		key_light = OmniLight3D.new()
		key_light.name = "TalkKeyLight"
		key_light.shadow_enabled = false
		key_light.light_color = Color(1.0, 0.9, 0.78)
		key_light.omni_range = 4.5
		key_light.light_energy = 0.0
		add_child(key_light)
	var dir := Vector3(n.x - p.x, 0, n.z - p.z).normalized()
	var right := dir.cross(Vector3.UP).normalized()
	key_light.global_position = Vector3(n.x, 0, n.z) - dir * 1.3 + right * 0.9 + Vector3(0, 2.3, 0)
	key_light.visible = true
	var tw := key_light.create_tween()
	tw.tween_property(key_light, "light_energy", 1.4, 0.6)


func _light_off() -> void:
	if key_light == null:
		return
	var tw := key_light.create_tween()
	tw.tween_property(key_light, "light_energy", 0.0, 0.6)
	tw.tween_callback(func() -> void: key_light.visible = false)


## Keeps passers-by from wandering into the shot: a temporary crowd
## obstacle between the camera and the pair.
var _space_idx: int = -1


func _clear_space(on: bool) -> void:
	var crowd := (get_parent().get("crowd") as PlazaCrowd) if get_parent() else null
	if crowd == null:
		return
	if on and _space_idx < 0:
		var mid := (cam_xform.origin + (active["node"] as Node3D).global_position) * 0.5
		_space_idx = crowd.obstacles.size()
		crowd.add_obstacle(Vector3(mid.x, 0, mid.z), 2.0)
	elif not on and _space_idx >= 0:
		if _space_idx < crowd.obstacles.size():
			crowd.obstacles.remove_at(_space_idx)
		_space_idx = -1


func _on_exit() -> void:
	if state == "" and active.is_empty():
		return
	_clear_space(false)
	_light_off()
	_clear_options()
	if bubble and is_instance_valid(bubble):
		var tw := bubble.create_tween()
		tw.tween_interval(0.8)
		tw.tween_property(bubble, "modulate:a", 0.0, 0.3)
		tw.tween_callback(bubble.queue_free)
	bubble = null
	for s in active.get("signs", []):
		if is_instance_valid(s):
			(s as Node3D).visible = true
	var parts: Dictionary = active.get("parts", {})
	for k in ["arm_l", "arm_r"]:
		var a := parts.get(k) as Node3D
		if a:
			a.rotation = Vector3.ZERO
	for k in ["elbow_l", "elbow_r"]:
		var e := parts.get(k) as Node3D
		if e:
			e.rotation.x = PilotModel.ELBOW_REST
	var who := npc_name
	state = ""
	active = {}
	npc_name = ""
	_pending.clear()
	talk_ended.emit(who)


func _unhandled_input(event: InputEvent) -> void:
	if hub == null or hub.focus_owner != self or not is_talking():
		return
	if event is InputEventKey and event.pressed and not event.is_echo():
		var k := (event as InputEventKey).physical_keycode
		if k == KEY_E or k == KEY_SPACE or k == KEY_ENTER or k == KEY_KP_ENTER:
			advance()
			get_viewport().set_input_as_handled()
		elif k >= KEY_1 and k <= KEY_3:
			choose(int(k - KEY_1))
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		if hub.pick_clickable((event as InputEventMouseButton).position).is_empty():
			advance()
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_t += delta
	if not is_talking():
		return
	if state == "lines" and is_typing():
		shown += delta * CHARS_PER_SEC
		_update_bubble()
	elif state == "wait":
		_wait -= delta
		if _wait <= 0.0:
			_answer()
	_animate(delta)


## The NPC gestures while it talks, nods while listening, and keeps its head
## turned to your pilot. Your pilot nods along.
func _animate(delta: float) -> void:
	var parts: Dictionary = active.get("parts", {})
	var talking := state == "lines"
	var typing := is_typing()
	var g := int((STYLE.get(npc_name, {}) as Dictionary).get("g", 0))
	var t := _t
	var arm_r := parts.get("arm_r") as Node3D
	var arm_l := parts.get("arm_l") as Node3D
	var head := parts.get("head") as Node3D
	var k := clampf(7.0 * delta, 0.0, 1.0)
	var rx := 0.0
	var rz := 0.0
	var lx := 0.0
	var lz := 0.0
	if talking:
		var amp := 1.0 if typing else 0.35
		match g:
			0:  # slow, pointing with the right arm
				rx = 1.1 + sin(t * 2.2) * 0.25 * amp
				lx = 0.15
			1:  # hand on hip, explaining with the right
				rx = 0.75 + sin(t * 3.5) * 0.35 * amp
				rz = 0.2
				lx = 0.2
				lz = -0.55
			2:  # rubbing hands, leaning in
				rx = 0.9 + sin(t * 6.0) * 0.12 * amp
				lx = 0.9 + sin(t * 6.0 + PI) * 0.12 * amp
				rz = -0.35
				lz = 0.35
			3:  # waving the paper overhead
				rx = 2.6 + sin(t * 7.0) * 0.3 * amp
				lx = 0.4 + sin(t * 3.0) * 0.2 * amp
			_:  # energetic, both hands
				rx = 1.0 + sin(t * 5.0) * 0.45 * amp
				lx = 0.8 + sin(t * 4.3 + 1.0) * 0.45 * amp
				rz = 0.15
				lz = -0.15
	# Gestures up to chest height bend at the elbow; overhead ones use the
	# whole arm.
	for side: Array in [["elbow_r", rx], ["elbow_l", lx]]:
		var elbow := parts.get(side[0]) as Node3D
		var up := float(side[1])
		if elbow:
			elbow.rotation.x = lerpf(elbow.rotation.x, PilotModel.ELBOW_REST + (up * 0.75 if up < 2.0 else 0.0), k)
	rx *= 0.5 if rx < 2.0 else 1.0
	lx *= 0.5
	if arm_r:
		arm_r.rotation.x = lerpf(arm_r.rotation.x, rx, k)
		arm_r.rotation.z = lerpf(arm_r.rotation.z, rz, k)
	if arm_l:
		arm_l.rotation.x = lerpf(arm_l.rotation.x, lx, k)
		arm_l.rotation.z = lerpf(arm_l.rotation.z, lz, k)
	if head:
		head.rotation.y = lerpf(head.rotation.y, sin(t * 1.3) * 0.12, k)
		head.rotation.x = sin(t * 9.0) * 0.05 if typing else lerpf(head.rotation.x, 0.08 * maxf(0.0, sin(t * 2.0)), k)
	var ph := hub.pilot.model_parts.get("head") as Node3D
	if ph:
		ph.rotation.x = 0.12 * maxf(0.0, sin(t * 2.4)) if state == "choose" or (talking and not typing) else lerpf(ph.rotation.x, 0.0, k)
