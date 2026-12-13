class_name RankUpBanner
extends CanvasLayer
## Fame rank-up banner (playtest 2 ECON-5): a centred card like the pilot
## level-up one ("NEURAL LINK UPGRADED / PILOT LEVEL 2") that names the new
## rank and lists everything it opened. Several ranks crossed at once (a big
## raid or Ring purse) list every unlock on one card. Fades out on its own;
## no input, so it never blocks the hub.

const PilotStyle := preload("res://scripts/progression/pilot_style.gd")
const SECONDS := 7.0
const WIDTH := 640.0

var from_rank: int = 0
var to_rank: int = 1
var lines: Array[String] = []
var panel: PanelContainer


static func make(from_r: int, to_r: int) -> RankUpBanner:
	var b := RankUpBanner.new()
	b.from_rank = from_r
	b.to_rank = to_r
	b.lines = FameRank.unlock_lines(from_r, to_r)
	return b


func _ready() -> void:
	layer = 60
	var col := FameRank.color(to_rank).lerp(Color.WHITE, 0.2)
	panel = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", PilotStyle.box(Color(0.06, 0.06, 0.09, 0.95), col, 2, 6, 18))
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.offset_left = -WIDTH * 0.5
	panel.offset_right = WIDTH * 0.5
	panel.offset_top = 70
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(v)
	var ranks_up := to_rank - from_rank
	var top := PilotStyle.label("FAME RANK UP" + ("  x%d" % ranks_up if ranks_up > 1 else ""), 14, PilotStyle.TEXT_DIM)
	top.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(top)
	var big := PilotStyle.label("%s RANK" % FameRank.rank_name(to_rank).to_upper(), 34, col)
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(big)
	if not lines.is_empty():
		var opened := PilotStyle.label("NOW OPEN", 13, PilotStyle.TEXT_DIM)
		opened.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(opened)
	for ln in lines:
		var l := PilotStyle.label(ln if ln.begins_with("+") else "+  " + ln, 17, PilotStyle.TEXT)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(WIDTH - 40.0, 0)
		v.add_child(l)
	var foot := PilotStyle.label(FameRank.progress_text(), 13, PilotStyle.TEXT_DIM)
	foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(foot)
	panel.modulate.a = 0.0
	panel.pivot_offset = Vector2(WIDTH * 0.5, 60)
	panel.scale = Vector2(0.9, 0.9)
	var tw := create_tween()
	tw.tween_property(panel, "modulate:a", 1.0, 0.25)
	tw.parallel().tween_property(panel, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(SECONDS)
	tw.tween_property(panel, "modulate:a", 0.0, 0.6)
	tw.tween_callback(queue_free)


## Every line on the card, top to bottom (tests).
func text() -> String:
	var out: Array[String] = []
	if panel:
		for c in panel.get_child(0).get_children():
			if c is Label:
				out.append((c as Label).text)
	return "\n".join(out)
