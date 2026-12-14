class_name MilestoneToast
extends CanvasLayer
## "MILESTONE  Boss Slayer II  ·  new title" card (C89). Added to the tree
## root like LevelToast (survives the run -> mech bay swap) and stacks with
## level toasts (same group). One award shows its medal, goal and title; a
## burst (several at once, e.g. an old save's first check) shows one card
## with a row of medals and a count.

const PilotStyle := preload("res://scripts/progression/pilot_style.gd")
const SECONDS := 4.5

var awards: Array = []


static func show_awards(list: Array) -> MilestoneToast:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null or list.is_empty():
		return null
	var t := MilestoneToast.new()
	t.awards = list
	tree.root.add_child.call_deferred(t)
	return t


func _ready() -> void:
	var used := {}
	for n in get_tree().get_nodes_in_group(LevelToast.GROUP):
		if n != self:
			used[int(n.get_meta("stack", 0))] = true
	var stack := 0
	while used.has(stack):
		stack += 1
	set_meta("stack", stack)
	add_to_group(LevelToast.GROUP)
	layer = 60
	var best := 0
	for a in awards:
		best = maxi(best, int(a["tier"]))
	var col := Milestones.tier_color(best)
	var p := PanelContainer.new()
	p.name = "Card"
	p.add_theme_stylebox_override("panel", PilotStyle.box(Color(0.06, 0.065, 0.08, 0.96), col, 2, 6, 14))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.anchor_left = 0.5
	p.anchor_right = 0.5
	p.offset_left = -230
	p.offset_right = 230
	p.offset_top = 70 + stack * 150
	p.offset_bottom = p.offset_top + 90
	add_child(p)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	p.add_child(h)
	var medals := HBoxContainer.new()
	medals.add_theme_constant_override("separation", -14)
	for i in mini(awards.size(), 5):
		medals.add_child(MilestoneMedal.new(int(awards[i]["tier"]), 64.0 if awards.size() == 1 else 46.0))
	medals.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(medals)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(v)
	if awards.size() == 1:
		var a: Dictionary = awards[0]
		var id := String(a["id"])
		var t := int(a["tier"])
		v.add_child(PilotStyle.label("MILESTONE  ·  %s %s" % [Milestones.tier_metal(t).to_upper(), Milestones.tier_name(t)], 12, col))
		var big := PilotStyle.label("%s %s" % [String(a["name"]), Milestones.tier_name(t)], 24, PilotStyle.TEXT)
		big.name = "Big"
		v.add_child(big)
		v.add_child(PilotStyle.label(Milestones.goal_text(id, t), 13, PilotStyle.TEXT_DIM))
		var tl := PilotStyle.label("NEW TITLE  \"%s\"" % String(a["title"]), 14, PilotStyle.GOOD)
		tl.name = "Title"
		v.add_child(tl)
	else:
		v.add_child(PilotStyle.label("MILESTONES REACHED", 12, col))
		var big := PilotStyle.label("%d new milestones" % awards.size(), 24, PilotStyle.TEXT)
		big.name = "Big"
		v.add_child(big)
		var tl := PilotStyle.label("%d new titles  ·  PILOT > MILESTONES" % awards.size(), 14, PilotStyle.GOOD)
		tl.name = "Title"
		v.add_child(tl)
	p.modulate.a = 0.0
	p.pivot_offset = Vector2(230, 45)
	p.scale = Vector2(0.9, 0.9)
	var tw := create_tween()
	tw.tween_property(p, "modulate:a", 1.0, 0.25)
	tw.parallel().tween_property(p, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(SECONDS)
	tw.tween_property(p, "modulate:a", 0.0, 0.6)
	tw.tween_callback(queue_free)
	var sk := get_node_or_null("/root/SoundKit")
	if sk and sk.has_method("ui"):
		sk.call("ui", "confirm")
