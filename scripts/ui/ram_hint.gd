extends Control
## C73: HUD hint for the shoulder ram (scripts/combat/shoulder_ram.gd).
## Once both arms are destroyed a small sensor-style plate sits under the
## crosshair: "ARMS LOST" and the fire keys that now ram, with a ready bar
## that refills over the ram cooldown. Logs one warning line the moment the
## second arm goes, and plays a clank when a ram connects.
##
## Hud.bind() calls RamHint.attach(hud). Read-only: never changes game state.

const ShoulderRam := preload("res://scripts/combat/shoulder_ram.gd")
const ControlHintsScript := preload("res://scripts/ui/control_hints.gd")
const PadInputScript := preload("res://scripts/input/pad_input.gd")

const WARN := Color(1.0, 0.55, 0.22)
const READY := Color(1.0, 0.86, 0.35)
const PLATE_W := 300.0
const PLATE_H := 64.0
const PLATE_OFFSET_Y := 104.0  # px below screen centre
const LOG_LINE := "Both arms lost: fire to shoulder-ram."

var hud: Node
var plate: PanelContainer
var title: Label
var keys: Label
var bar: ProgressBar
var shown: bool = false      # plate is up (both arms gone, bot alive)
var announced: bool = false  # log line sent this run
var _ram: Node = null
## Testing / screenshots: force pad (true) or keyboard (false) key labels.
var force_pad: Variant = null


static func attach(h: Node) -> Control:
	var n: Control = load("res://scripts/ui/ram_hint.gd").new()
	n.name = "RamHint"
	n.hud = h
	h.add_child(n)
	return n


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate = PanelContainer.new()
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.05, 0.03, 0.72)
	sb.border_color = WARN
	sb.set_border_width_all(1)
	sb.border_width_left = 4
	sb.set_corner_radius_all(2)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 5
	sb.content_margin_bottom = 6
	plate.add_theme_stylebox_override("panel", sb)
	plate.custom_minimum_size = Vector2(PLATE_W, PLATE_H)
	add_child(plate)
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 2)
	plate.add_child(col)
	title = _label("ARMS LOST  ·  SHOULDER RAM", 15, WARN)
	col.add_child(title)
	keys = _label("", 19, READY)
	col.add_child(keys)
	bar = ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 5)
	bar.max_value = 1.0
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.2, 0.12, 0.08, 0.9)
	var fg := StyleBoxFlat.new()
	fg.bg_color = READY
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fg)
	col.add_child(bar)
	plate.visible = false


func _label(text: String, size: int, c: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", c)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 5)
	A11y.scale_text(l)
	return l


func _player() -> Robot:
	return hud.get("player") as Robot if hud else null


func _pad() -> bool:
	return bool(force_pad) if force_pad != null else PadInputScript.using_gamepad


## "[LMB] / [RMB] to ram" (or the pad triggers).
func keys_text() -> String:
	var pad := _pad()
	return "[%s] / [%s]  to ram" % [ControlHintsScript.key_for("fire_left", pad), ControlHintsScript.key_for("fire_right", pad)]


func _process(_delta: float) -> void:
	var p := _player()
	var want := p != null and is_instance_valid(p) and not p.dead and ShoulderRam.arms_gone(p) \
		and not (hud.has_method("modal_open") and bool(hud.call("modal_open")))
	if want and not announced:
		announced = true
		if hud.has_method("log_msg"):
			hud.call("log_msg", LOG_LINE, "warn")
	shown = want
	plate.visible = want
	if not want:
		return
	_hook_ram(p)
	# Centred under the crosshair, clear of the interact prompt line.
	var vp := get_viewport().get_visible_rect().size
	plate.position = Vector2(vp.x * 0.5 - plate.size.x * 0.5, vp.y * 0.5 + PLATE_OFFSET_Y)
	keys.text = keys_text()
	var r := 1.0
	if _ram != null:
		r = float(_ram.call("ready_ratio"))
	bar.value = r
	var ready := r >= 1.0 and p.can_act() and not p.is_venting()
	keys.modulate = Color(1, 1, 1) if ready else Color(0.6, 0.6, 0.6)
	title.text = "ARMS LOST  ·  SHOULDER RAM" if ready else "ARMS LOST  ·  RAM RECHARGING"


func _hook_ram(p: Robot) -> void:
	if _ram != null and is_instance_valid(_ram):
		return
	if not p.has_method("shoulder_ram"):
		return
	_ram = p.call("shoulder_ram")
	_ram.connect("rammed", _on_rammed)


func _on_rammed(target: Robot, _amount: float) -> void:
	var fx: Variant = hud.get("fx") if hud else null
	if fx == null or not is_instance_valid(target):
		return
	var sfx: Variant = fx.get("sfx")
	if sfx != null:
		sfx.play_3d("clank", target.chest_point(), 2.0, 0.6)
