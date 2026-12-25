class_name ExtractFeedback
extends Control
## C28 (improvements N4): real extraction feedback.
##   - a progress ring around the reticle while you hold an extract, and the
##     same ring filling on the beacon pad in the world (ExtractPoint.set_hold)
##   - "EXTRACTION INTERRUPTED" when the hold breaks (you stepped off, or the
##     beacon closed under you) instead of the countdown silently resetting
##   - a lift chip in the top-right stack that stays up while a called Red
##     Yard lift is inbound or open ("LIFT INBOUND 0:42" / "LIFT OPEN 0:18")
##   - a hack chip in the same stack while you hack a locked exit terminal
##     ("HACKING Vault Gate 41%"), so the progress lives at the edge and not
##     in giant world text in the middle of the view
## It only reads DeployWorld (extract_timer, hold_seconds, extract_points,
## run_over): the yard's own extract logic and its centre banners are left
## alone. Nothing here runs after the run ends (C27 owns the debrief).

const RING_R := 46.0
const RING_W := 7.0
const FLASH_TIME := 2.4
const C_HOLD := Color(0.3, 1.0, 0.5)
const C_TRACK := Color(0.02, 0.05, 0.07, 0.55)
const C_BAD := Color(1.0, 0.28, 0.2)
const C_AMBER := Color(1.0, 0.65, 0.1)
const C_PAD_HOLD := Color(0.85, 1.0, 0.9)

var world: Node            # DeployWorld
var hud: Node              # Hud
var progress: float = 0.0  # 0..1, the current hold
var interrupts: int = 0    # holds broken so far (tests)
var interrupt_text: String = ""
var lift_text: String = ""
var hack_text: String = ""

var _flash: float = 0.0
var _flash_frac: float = 0.0
var _prev_timer: float = 0.0
var _point: ExtractPoint = null
var _msg: Label
var _lift_panel: PanelContainer
var _lift_label: Label
var _lift_open := false
var _hack_panel: PanelContainer
var _hack_label: Label
## What the ring last drew. It only draws while a hold or the interrupt flash
## is up, so an idle HUD never rebuilds this canvas.
var _drawn_key: Array = []


static func attach(p_hud: Node, p_world: Node) -> ExtractFeedback:
	var w := ExtractFeedback.new()
	w.name = "ExtractFeedback"
	w.world = p_world
	w.hud = p_hud
	p_hud.add_child(w)
	return w


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_msg = Label.new()
	_msg.name = "InterruptLabel"
	_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_msg.add_theme_font_size_override("font_size", 26)
	_msg.add_theme_color_override("font_color", C_BAD)
	_msg.add_theme_color_override("font_outline_color", Color.BLACK)
	_msg.add_theme_constant_override("outline_size", 6)
	_msg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_msg.anchor_left = 0.0
	_msg.anchor_right = 1.0
	_msg.anchor_top = 0.5
	_msg.anchor_bottom = 0.5
	_msg.offset_top = 118.0   # under the interaction prompt (centre +60)
	_msg.offset_bottom = 190.0
	_msg.visible = false
	add_child(_msg)
	# Lift chip: top-right stack, right under the objective lines.
	var box: Control = hud.get("top_right_box") if hud != null else null
	if box != null:
		_lift_panel = PanelContainer.new()
		_lift_panel.name = "LiftChip"
		_lift_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_lift_panel.size_flags_horizontal = Control.SIZE_SHRINK_END
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.02, 0.05, 0.07, 0.72)
		sb.border_color = C_AMBER
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(5)
		sb.content_margin_left = 10
		sb.content_margin_right = 10
		sb.content_margin_top = 3
		sb.content_margin_bottom = 3
		_lift_panel.add_theme_stylebox_override("panel", sb)
		_lift_label = Label.new()
		_lift_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		# Wrap inside the top-right box: a lift line ("LIFT OPEN 0:30 · Vault
		# Lift (433m) · get on the pad") is wider than its 414 px, and an
		# unwrapped label would widen the whole stack and push the objective
		# and cargo lines off the right edge (Codex P2 on PR 113).
		_lift_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_lift_label.add_theme_font_size_override("font_size", 18)
		_lift_label.add_theme_color_override("font_outline_color", Color.BLACK)
		_lift_label.add_theme_constant_override("outline_size", 4)
		_lift_panel.add_child(_lift_label)
		_lift_panel.visible = false
		box.add_child(_lift_panel)
		box.move_child(_lift_panel, mini(1, box.get_child_count() - 1))
		# Hack chip: same stack, red, with a thin fill bar under the text.
		_hack_panel = PanelContainer.new()
		_hack_panel.name = "HackChip"
		_hack_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_hack_panel.size_flags_horizontal = Control.SIZE_SHRINK_END
		var hsb := sb.duplicate() as StyleBoxFlat
		hsb.border_color = C_BAD
		_hack_panel.add_theme_stylebox_override("panel", hsb)
		_hack_label = Label.new()
		_hack_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_hack_label.add_theme_font_size_override("font_size", 18)
		_hack_label.add_theme_color_override("font_color", C_BAD)
		_hack_label.add_theme_color_override("font_outline_color", Color.BLACK)
		_hack_label.add_theme_constant_override("outline_size", 4)
		_hack_panel.add_child(_hack_label)
		_hack_panel.visible = false
		box.add_child(_hack_panel)
		box.move_child(_hack_panel, mini(2, box.get_child_count() - 1))


func _process(delta: float) -> void:
	if world == null or not is_instance_valid(world):
		return
	var over := bool(world.get("run_over"))
	var timer := float(world.get("extract_timer"))
	var hold := maxf(0.01, float(world.get("hold_seconds")))
	var player: Node3D = world.get("player")
	if over:
		# Run finished (extracted or lost): hand over to the debrief, show nothing.
		progress = 0.0
		_flash = 0.0
		_set_pad(null, 0.0, C_PAD_HOLD)
		_msg.visible = false
		if _lift_panel:
			_lift_panel.visible = false
		if _hack_panel:
			_hack_panel.visible = false
		hack_text = ""
		_prev_timer = 0.0
		_redraw_if_changed()
		return
	if timer > 0.0:
		progress = clampf(timer / hold, 0.0, 1.0)
		if _point == null or not _point_has(player, _point):
			_point = _point_under(player)
		_flash = 0.0
		_set_pad(_point, progress, C_PAD_HOLD)
	elif _prev_timer > 0.0:
		_interrupted(player, clampf(_prev_timer / hold, 0.0, 1.0))
	else:
		progress = 0.0
	_prev_timer = timer
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta)
		var on := int(_flash * 6.0) % 2 == 0
		_set_pad(_point, _flash_frac if _flash > 0.0 else 0.0, C_BAD if on else C_AMBER)
		_msg.visible = _flash > 0.0
		_msg.modulate.a = minf(1.0, _flash * 2.0)
		if _flash <= 0.0:
			_set_pad(null, 0.0, C_PAD_HOLD)
			_point = null
	else:
		_msg.visible = false
	_update_lift_chip(player)
	_update_hack_chip()
	_redraw_if_changed()


## The hold ring follows `progress` (snapped under a pixel of arc); the
## interrupt flash blinks and fades every frame while it lasts.
func _redraw_if_changed() -> void:
	var key: Array = [snappedf(progress, 0.001), snappedf(_flash, 0.0001) if _flash > 0.0 else 0.0, _flash_frac if _flash > 0.0 else 0.0]
	if key != _drawn_key:
		_drawn_key = key
		queue_redraw()


func _interrupted(player: Node3D, frac: float) -> void:
	interrupts += 1
	progress = 0.0
	_flash = FLASH_TIME
	_flash_frac = frac
	var why := "Get back on the pad"
	if _point != null and is_instance_valid(_point) and not _point.is_open():
		why = "%s closed" % _point.display_name if _point.is_closed() or _point.mode == "fixed" else "%s lift left" % _point.display_name
	elif _point != null and is_instance_valid(_point) and player != null and _point.contains(player.global_position):
		why = "Hold restarted"
	interrupt_text = "EXTRACTION INTERRUPTED\n%s · the hold starts over" % why
	_msg.text = interrupt_text
	var fx: Variant = hud.get("fx") if hud != null else null
	if fx != null and is_instance_valid(fx) and fx.get("sfx") != null:
		fx.sfx.play_2d("alarm", -8.0, 0.55)


func _point_has(player: Node3D, p: ExtractPoint) -> bool:
	return player != null and is_instance_valid(p) and p.is_open() and p.contains(player.global_position)


func _point_under(player: Node3D) -> ExtractPoint:
	for p in world.get("extract_points"):
		if _point_has(player, p):
			return p
	return null


func _set_pad(p: ExtractPoint, frac: float, col: Color) -> void:
	for q in world.get("extract_points"):
		var e := q as ExtractPoint
		if e == null or not is_instance_valid(e):
			continue
		if e == p:
			e.set_hold(frac, col)
		elif e.hold_progress > 0.0:
			e.set_hold(0.0)


## Called-in lifts the player cares about: every lift in their zone that is
## inbound or open, plus any lift they called themselves.
func _update_lift_chip(player: Node3D) -> void:
	var lines: Array[String] = []
	var any_open := false
	var zone := String(world.get("player_zone"))
	for q in world.get("extract_points"):
		var p := q as ExtractPoint
		if p == null or p.mode != "call_in" or (p.state != "calling" and p.state != "open"):
			continue
		if p.zone != zone and p.caller != player:
			continue
		var dist := ""
		if player != null:
			dist = " (%dm)" % int(p.global_position.distance_to(player.global_position))
		var who := "" if p.caller == player or p.caller == null else " · rival flare"
		if p.state == "calling":
			lines.append("LIFT INBOUND  %s · %s%s%s" % [RaidClock.fmt(p.timer), p.display_name, dist, who])
		else:
			any_open = true
			lines.append("LIFT OPEN  %s · %s%s · get on the pad" % [RaidClock.fmt(p.timer), p.display_name, dist])
	var text := "\n".join(lines)
	var changed := text != lift_text or any_open != _lift_open
	lift_text = text
	if _lift_panel == null:
		return
	_lift_panel.visible = not lines.is_empty()
	if lines.is_empty() or not changed:
		return
	_lift_open = any_open
	_lift_label.text = lift_text
	_fit_lift_label()
	var col := C_HOLD if any_open else C_AMBER
	_lift_label.add_theme_color_override("font_color", col)
	(_lift_panel.get_theme_stylebox("panel") as StyleBoxFlat).border_color = col


## Hack progress of any exit terminal being hacked right now (progress > 0 and
## the exit still locked), shown at the edge instead of as world text.
func _update_hack_chip() -> void:
	var text := ""
	for q in world.get("extract_points"):
		var p := q as ExtractPoint
		if p == null or not is_instance_valid(p) or p.kind != "hack" or not p.is_locked() or p.hack_progress <= 0.0 or Time.get_ticks_msec() - p.hack_tick_msec > 500:
			continue
		text = "HACKING %s  %d%%" % [p.display_name, int(p.hack_progress / maxf(p.hack_seconds, 0.01) * 100.0)]
		break
	if text == "":
		for n in get_tree().get_nodes_in_group(LockedRoom.GROUP):
			if n is VaultRoom and (n as VaultRoom).cracking:
				text = (n as VaultRoom).hack_chip()
	if text == hack_text:
		return
	hack_text = text
	if _hack_panel == null:
		return
	_hack_panel.visible = text != ""
	_hack_label.text = text


## The chip hugs its text (right-aligned under the objective) but never gets
## wider than the top-right box; longer lines wrap. An autowrapped label has
## no width of its own, so give it the text width, capped to the box.
func _fit_lift_label() -> void:
	var box := _lift_panel.get_parent() as Control
	var sb := _lift_panel.get_theme_stylebox("panel")
	var cap := (box.custom_minimum_size.x if box.custom_minimum_size.x > 0.0 else box.size.x) - sb.get_minimum_size().x
	var font := _lift_label.get_theme_font("font")
	var fs := _lift_label.get_theme_font_size("font_size")
	var want := 0.0
	for line in lift_text.split("\n"):
		want = maxf(want, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
	_lift_label.custom_minimum_size.x = ceilf(minf(want + 2.0, cap))


func _draw() -> void:
	var show_hold := progress > 0.0
	var show_flash := _flash > 0.0 and _flash_frac > 0.0
	if not show_hold and not show_flash:
		return
	var c := size * 0.5
	draw_arc(c, RING_R, 0.0, TAU, 64, C_TRACK, RING_W + 4.0, true)
	if show_hold:
		draw_arc(c, RING_R, -PI * 0.5, -PI * 0.5 + TAU * progress, 64, C_HOLD, RING_W, true)
	else:
		var on := int(_flash * 6.0) % 2 == 0
		var col := Color(C_BAD, minf(1.0, _flash * 2.0)) if on else Color(C_AMBER, 0.6 * minf(1.0, _flash * 2.0))
		draw_arc(c, RING_R, -PI * 0.5, -PI * 0.5 + TAU * _flash_frac, 64, col, RING_W, true)
