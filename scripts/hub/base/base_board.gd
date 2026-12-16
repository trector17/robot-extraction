class_name HubBaseBoard
extends Node3D
## The run board on the west wall: last run report, lifetime totals, a list
## of recent runs as lit text and a small bar chart of recent hauls (green =
## extracted, red = link severed). Walk up and press E to focus on it; hover
## a bar for that run's report.
##
## GameState only keeps the last report, so the board keeps its own short
## history in HubState.flags["base_run_log"]: each time the hub is built after
## a new run, that run's report is appended.

const POS := Vector3(-13.6, 0, 16.4)   # z 13.7..19.1: fully on the wall, clear of the hangar gap (z 21+)
const LOG_KEY := "base_run_log"
const SEEN_KEY := "base_runs_seen"
const LOG_MAX := 10
const BOARD_W := 5.2
const BOARD_H := 2.8
const CHART_W := 2.0
const CHART_H := 0.9

var hub: Hub
var face: Node3D
var title: Label3D
var totals: Label3D
var report: Label3D
var recent: Label3D
var chart: Node3D
var bars: Array[HubClickable] = []
var ticker: Label3D
var _scan_mat: StandardMaterial3D
var _scan: MeshInstance3D
var _t: float = 0.0


func setup(p_hub: Hub, _room: Node3D) -> void:
	hub = p_hub
	position = POS
	rotation.y = PI / 2   # face +X (into the room)
	record_new_runs()
	# Frame, dark glass face, header strip.
	RobotBuilder.add_box(self, Vector3(BOARD_W + 0.24, BOARD_H + 0.24, 0.1), Vector3(0, 2.3, -0.05), Color(0.1, 0.11, 0.13))
	RobotBuilder.add_box(self, Vector3(BOARD_W, BOARD_H, 0.04), Vector3(0, 2.3, 0.02), Color(0.03, 0.04, 0.06))
	HubFX.box(self, Vector3(BOARD_W, 0.025, 0.05), Vector3(0, 2.3 + BOARD_H / 2 - 0.36, 0.04), HubUI.CYAN.darkened(0.2), 1.2)
	HubFX.box(self, Vector3(0.02, BOARD_H - 0.5, 0.05), Vector3(0.35, 2.3 - 0.2, 0.04), HubUI.CYAN.darkened(0.5), 0.8)
	face = Node3D.new()
	face.position = Vector3(0, 2.3, 0.06)
	add_child(face)
	var top := BOARD_H / 2
	var left := -BOARD_W / 2 + 0.15
	title = _text(Vector3(left, top - 0.08, 0), "", HubUI.CYAN, 52)
	totals = _text(Vector3(left, top - 0.48, 0), "", Color.WHITE, 34)
	report = _text(Vector3(left, top - 0.82, 0), "", Color(0.9, 0.92, 0.95), 28)
	report.width = 900
	report.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	recent = _text(Vector3(0.5, top - 0.48, 0), "", Color(0.8, 0.9, 1.0), 26)
	chart = Node3D.new()
	chart.position = Vector3(0.5 + 0.05, -top + 0.25, 0)
	face.add_child(chart)
	ticker = _text(Vector3(left, -top + 0.17, 0), "", HubUI.DIM, 22)
	# A slow scanline sweeping down the glass.
	_scan_mat = HubBaseKit.unlit(Color(0.4, 0.9, 1.0, 0.06))
	_scan = HubBaseKit.quad(face, Vector2(BOARD_W, 0.06), Vector3(0, 0, 0.005), _scan_mat)
	refresh()
	var it := HubInteractable.make("Read the run board", start, 2.6)
	it.position = Vector3(0, 0, 1.6)
	add_child(it)


func _text(pos: Vector3, s: String, c: Color, size: int) -> Label3D:
	var l := HubBaseKit.label(face, pos, s, c, size, 0.0025)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	return l


## Appends GameState's latest run to the board's history if it is new.
static func record_new_runs() -> void:
	var seen := int(HubState.flags.get(SEEN_KEY, 0))
	if GameState.runs <= seen:
		if GameState.runs < seen:
			HubState.flags[SEEN_KEY] = GameState.runs   # new game
		return
	var log: Array = HubState.flags.get(LOG_KEY, [])
	var rep := GameState.last_report
	log.append({"n": GameState.runs, "ok": rep.contains("EXTRACTED"), "scrap": haul_scrap(rep), "report": rep})
	while log.size() > LOG_MAX:
		log.remove_at(0)
	HubState.flags[LOG_KEY] = log
	HubState.flags[SEEN_KEY] = GameState.runs
	HubState.save_game()


## Scrap figure from a run report ("... and 42 Scrap.").
static func haul_scrap(rep: String) -> int:
	var re := RegEx.new()
	re.compile("(\\d+) Scrap")
	var m := re.search(rep)
	return int(m.get_string(1)) if m else 0


static func run_log() -> Array:
	return HubState.flags.get(LOG_KEY, [])


## Redraws every line and the bar chart from current data.
func refresh() -> void:
	title.text = "RUN BOARD   PILOT %s" % String(HubState.profile.get("callsign", "")).to_upper()
	var rate := 0 if GameState.runs == 0 else int(round(100.0 * GameState.extracts / GameState.runs))
	totals.text = "RUNS %d    EXTRACTS %d (%d%%)    SCRAP %d    BANKED %d" % [GameState.runs, GameState.extracts, rate, GameState.scrap, GameState.scrap_banked]
	report.text = "LAST RUN\n" + (GameState.last_report if GameState.last_report != "" else "No runs yet. Sit in the link rig to deploy.")
	report.modulate = HubUI.GOOD if GameState.last_report.contains("EXTRACTED") else (HubUI.BAD if GameState.last_report != "" else Color(0.85, 0.88, 0.92))
	var log := run_log()
	var lines: Array[String] = ["RECENT RUNS"]
	for i in range(log.size() - 1, maxi(-1, log.size() - 6), -1):
		var e: Dictionary = log[i]
		lines.append("#%-3d %s  %4d scrap" % [int(e.get("n", 0)), "EXTRACT" if bool(e.get("ok", false)) else "SEVERED", int(e.get("scrap", 0))])
	if log.is_empty():
		lines.append("(none yet)")
	recent.text = "\n".join(lines)
	ticker.text = "link rig ready   //   %d rig links   //   coffee: %d cups" % [int(HubState.stats.get("rig_links", 0)), int(HubState.stats.get("base_coffee", 0))]
	_build_chart(log)


func _build_chart(log: Array) -> void:
	for c in chart.get_children():
		c.queue_free()
	bars.clear()
	HubFX.box(chart, Vector3(CHART_W, 0.012, 0.01), Vector3(CHART_W / 2, 0, 0), Color(0.5, 0.6, 0.7), 0.6)
	HubBaseKit.label(chart, Vector3(0, CHART_H + 0.08, 0), "HAULS", HubUI.DIM, 22, 0.0025).horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	var shown := log.slice(maxi(0, log.size() - 8))
	var top := 1
	for e in shown:
		top = maxi(top, int((e as Dictionary).get("scrap", 0)))
	var slot_w := CHART_W / 8.0
	for i in shown.size():
		var e: Dictionary = shown[i]
		var ok := bool(e.get("ok", false))
		var v := int(e.get("scrap", 0))
		var h := maxf(0.03, CHART_H * float(v) / float(top)) if ok else 0.05
		var x := slot_w * (i + 0.5)
		var col := HubUI.GOOD if ok else HubUI.BAD
		var bar := HubFX.box(chart, Vector3(slot_w * 0.62, h, 0.03), Vector3(x, h / 2 + 0.01, 0.01), col.darkened(0.25), 0.8)
		HubBaseKit.label(chart, Vector3(x, h + 0.06, 0.02), str(v) if ok else "x", col.lightened(0.3), 20, 0.0025)
		var c := HubClickable.make(chart, Vector3(slot_w * 0.9, CHART_H + 0.1, 0.1), Vector3(x, CHART_H / 2, 0.04),
			"Run #%d: %s" % [int(e.get("n", 0)), String(e.get("report", ""))])
		c.highlight = bar
		bars.append(c)


func start() -> void:
	if hub.is_focused():
		return
	refresh()
	hub.focus_view(self, Hub.view(to_global(Vector3(0, 2.3, 3.3)), to_global(Vector3(0, 2.3, 0))), "Hover a bar for that run   Esc  back", Callable(), 0.9)


func _process(delta: float) -> void:
	_t += delta
	var y := BOARD_H / 2 - fmod(_t * 0.35, BOARD_H)
	_scan.position.y = y
