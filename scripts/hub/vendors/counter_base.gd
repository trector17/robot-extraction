extends Node3D
## Shared bits for the in-world Vendor Row counters (broker, scrap scale,
## contract board, ramen bar). Each counter is a Node3D placed at its stall
## centre (local +X runs from the plaza into the shop, local Z along the
## row), owns the camera focus while the player uses it, and talks through
## its shopkeeper's speech bubble.

var v: Node3D            # the vendors module
var hub: Hub
var keeper: Dictionary = {}   # see vendors.gd _build_keeper (may be empty)
var active: bool = false
var bubble_h: float = 2.15    # speech bubble height above the keeper's feet


func init(p_v: Node3D, p_keeper: Dictionary) -> void:
	v = p_v
	hub = p_v.get("hub")
	keeper = p_keeper


## Keeper says a line in a speech bubble.
func say(text: String, seconds: float = 3.5) -> void:
	if keeper.is_empty():
		return
	var l := HubFX.say(keeper["root"] as Node3D, text, seconds, bubble_h)
	if l:
		# Smaller than the plaza bubbles: the counter camera is close.
		l.pixel_size = 0.0026
		l.font_size = 36
		l.width = 620
	keeper["last_line"] = text


func callsign() -> String:
	return String(HubState.profile.get("callsign", "pilot"))


## Plays a keeper gesture for a moment ("reach", "inspect", "ladle", "nod").
func keeper_act(action: String, seconds: float) -> void:
	if keeper.is_empty():
		return
	keeper["action"] = action
	keeper["action_t"] = seconds


func focus(xform: Transform3D, hint: String) -> void:
	active = true
	# Views are given in the counter's own space (stall centre at z = 0).
	hub.focus_view(self, global_transform * xform, hint, _on_exit)


func leave() -> void:
	if is_mine():
		hub.end_focus()


func _on_exit() -> void:
	active = false
	on_leave()


## Override: tidy up when the player walks away (Esc).
func on_leave() -> void:
	pass


func is_mine() -> bool:
	return hub != null and hub.is_focused() and hub.focus_owner == self


func _unhandled_input(event: InputEvent) -> void:
	if not is_mine():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if handle_key((event as InputEventKey).keycode):
			get_viewport().set_input_as_handled()


## Override: return true if the key was used.
func handle_key(_k: int) -> bool:
	return false


static func is_confirm(k: int) -> bool:
	return k == KEY_ENTER or k == KEY_KP_ENTER or k == KEY_SPACE


## Label readable from the plaza side (west), standing upright.
static func label(parent: Node3D, text: String, pos: Vector3, color: Color, size: int = 32, pixel: float = 0.0025) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = pixel
	l.modulate = color
	l.outline_size = 8
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.position = pos
	l.rotation.y = -PI / 2
	parent.add_child(l)
	return l


static func mat(c: Color, glow: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.7
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = glow
	return m


## Moves a node along a little arc (used for parts hopping around).
static func hop(node: Node3D, to: Vector3, duration: float = 0.45, height: float = 0.25) -> Tween:
	var from := node.position
	var tw := node.create_tween()
	tw.tween_method(func(u: float) -> void:
		if is_instance_valid(node):
			node.position = from.lerp(to, u) + Vector3(0, sin(u * PI) * height, 0), 0.0, 1.0, duration).set_trans(Tween.TRANS_SINE)
	return tw
