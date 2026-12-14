class_name LevelToast
extends CanvasLayer
## "PILOT LEVEL 7" toast (and "SYNC RANK 4" past Lv30, C91). Added to the scene tree root so it survives the
## scene swap from a run back to the mech bay. Fades out on its own.

const PilotStyle := preload("res://scripts/progression/pilot_style.gd")
const SECONDS := 4.5
const GROUP := "level_toasts"

var level: int = 1
## C91: > 0 makes this a Link Sync rank toast (ranks = how many were gained).
var sync_rank: int = 0
var sync_gained: int = 1


static func show_level(lv: int) -> LevelToast:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	var t := LevelToast.new()
	t.level = lv
	tree.root.add_child.call_deferred(t)
	return t


## "LINK SYNC RANK 4" toast (C91) for the post-Lv30 track.
static func show_sync(r: int, gained: int = 1) -> LevelToast:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	var t := LevelToast.new()
	t.level = Progression.max_level()
	t.sync_rank = r
	t.sync_gained = maxi(1, gained)
	tree.root.add_child.call_deferred(t)
	return t


func _ready() -> void:
	# Pick the stack row here, once the toast is actually in the tree: several
	# toasts from one award are added deferred, so counting the group back in
	# show_level() saw none of them and stacked them all on row 0.
	var used := {}
	for n in get_tree().get_nodes_in_group(GROUP):
		if n != self:
			used[int(n.get_meta("stack", 0))] = true
	var stack := 0
	while used.has(stack):
		stack += 1
	set_meta("stack", stack)
	add_to_group(GROUP)
	layer = 60
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", PilotStyle.box(Color(0.09, 0.07, 0.04, 0.95), PilotStyle.ACCENT, 2, 6, 16))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.custom_minimum_size = Vector2(420, 0)
	p.anchor_left = 0.5
	p.anchor_right = 0.5
	p.offset_left = -210
	p.offset_right = 210
	p.offset_top = 70 + stack * 150
	p.offset_bottom = p.offset_top + 90  # grows with the unlock lines
	add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	p.add_child(v)
	if sync_rank > 0:
		_build_sync(v)
		_animate(p)
		return
	var top := PilotStyle.label("NEURAL LINK UPGRADED", 13, PilotStyle.TEXT_DIM)
	top.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(top)
	var big := PilotStyle.label("PILOT LEVEL %d" % level, 30, PilotStyle.ACCENT)
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(big)
	var pts := LevelRewards.points_at(level)
	var sub := PilotStyle.label("+%d perk point%s  ·  open PILOT to spend it" % [pts, "" if pts == 1 else "s"], 14, PilotStyle.TEXT)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	# C43: what this level opened, and what the next one brings.
	var got: Array[String] = []
	for r in LevelRewards.at(level):
		if String(r["kind"]) != "perk_point":
			got.append(String(r["name"]))
	if not got.is_empty():
		var ul := PilotStyle.label("UNLOCKED  " + "  ·  ".join(got), 14, PilotStyle.GOOD)
		ul.name = "Unlocked"
		ul.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ul.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(ul)
	var nxt := LevelRewards.upcoming(level, 1)
	if not nxt.is_empty():
		var nl := PilotStyle.label("NEXT  " + LevelRewards.line(nxt[0]), 12, PilotStyle.TEXT_DIM)
		nl.name = "Next"
		nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(nl)
	_animate(p)


func _animate(p: Control) -> void:
	p.modulate.a = 0.0
	p.scale = Vector2(0.9, 0.9)
	p.pivot_offset = Vector2(210, 50)
	var tw := create_tween()
	tw.tween_property(p, "modulate:a", 1.0, 0.25)
	tw.parallel().tween_property(p, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(SECONDS)
	tw.tween_property(p, "modulate:a", 0.0, 0.6)
	tw.tween_callback(queue_free)


## Body of a Link Sync toast: tier-coloured rank, any perk point and the
## cosmetics the rank(s) opened, then the next Sync reward.
func _build_sync(v: VBoxContainer) -> void:
	var col := LinkSync.tier_color(sync_rank)
	(get_child(0) as PanelContainer).add_theme_stylebox_override("panel", PilotStyle.box(Color(0.07, 0.06, 0.1, 0.95), col, 2, 6, 16))
	var top := PilotStyle.label("LINK SYNC  ·  %s TIER" % String(LinkSync.tier(sync_rank).get("name", "")).to_upper(), 13, PilotStyle.TEXT_DIM)
	top.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(top)
	var big := PilotStyle.label("SYNC RANK %d" % sync_rank, 30, col)
	big.name = "SyncRank"
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(big)
	var pts := 0
	var got: Array[String] = []
	for r in range(sync_rank - sync_gained + 1, sync_rank + 1):
		pts += LinkSync.points_at(r)
		for x in LinkSync.at(r):
			if String(x["kind"]) != "perk_point":
				got.append(String(x["name"]))
	var sub_txt := ("+%d perk point%s  ·  open PILOT to spend it" % [pts, "" if pts == 1 else "s"]) if pts > 0 else "XP past Lv%d keeps building your Sync" % Progression.max_level()
	var sub := PilotStyle.label(sub_txt, 14, PilotStyle.TEXT)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	if not got.is_empty():
		var ul := PilotStyle.label("UNLOCKED  " + "  ·  ".join(got), 14, PilotStyle.GOOD)
		ul.name = "Unlocked"
		ul.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ul.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(ul)
	var nxt := LinkSync.upcoming(sync_rank, 1)
	if not nxt.is_empty():
		var nl := PilotStyle.label("NEXT  " + LinkSync.line(nxt[0]), 12, PilotStyle.TEXT_DIM)
		nl.name = "Next"
		nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(nl)
