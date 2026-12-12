class_name LevelToast
extends CanvasLayer
## "PILOT LEVEL 7" toast. Added to the scene tree root so it survives the
## scene swap from a run back to the mech bay. Fades out on its own.

const PilotStyle := preload("res://scripts/progression/pilot_style.gd")
const SECONDS := 4.5
const GROUP := "level_toasts"

var level: int = 1


static func show_level(lv: int) -> LevelToast:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	var t := LevelToast.new()
	t.level = lv
	var stacked := tree.get_nodes_in_group(GROUP).size()
	tree.root.add_child.call_deferred(t)
	t.set_meta("stack", stacked)
	return t


func _ready() -> void:
	add_to_group(GROUP)
	layer = 60
	var stack := int(get_meta("stack", 0))
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", PilotStyle.box(Color(0.09, 0.07, 0.04, 0.95), PilotStyle.ACCENT, 2, 6, 16))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.custom_minimum_size = Vector2(420, 0)
	p.anchor_left = 0.5
	p.anchor_right = 0.5
	p.offset_left = -210
	p.offset_right = 210
	p.offset_top = 70 + stack * 96
	p.offset_bottom = p.offset_top + 90
	add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	p.add_child(v)
	var top := PilotStyle.label("NEURAL LINK UPGRADED", 13, PilotStyle.TEXT_DIM)
	top.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(top)
	var big := PilotStyle.label("PILOT LEVEL %d" % level, 30, PilotStyle.ACCENT)
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(big)
	var sub := PilotStyle.label("+1 perk point  ·  open PILOT to spend it", 14, PilotStyle.TEXT)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	p.modulate.a = 0.0
	p.scale = Vector2(0.9, 0.9)
	p.pivot_offset = Vector2(210, 40)
	var tw := create_tween()
	tw.tween_property(p, "modulate:a", 1.0, 0.25)
	tw.parallel().tween_property(p, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(SECONDS)
	tw.tween_property(p, "modulate:a", 0.0, 0.6)
	tw.tween_callback(queue_free)
