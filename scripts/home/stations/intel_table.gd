class_name HomeIntelTable
extends Node3D
## Home INTEL TABLE (scripts/home/stations/intel_table.gd): a holo-table
## showing the next deployment's map as a glowing miniature, the weather
## forecast and ONE marked crate location. Information only (no stats).
##
## The intel is stored in HomeBase.state()["intel"]:
##   {day: "YYYY-MM-DD", run: GameState.runs when made, map: map id,
##    weather: pattern id, weather_name, weather_desc,
##    crate_pos: [x, z] (map metres), crate_zone: "red"/"outer", crate_near: name}
## It refreshes once per day, or after a run (GameState.runs changed), or
## when the deploy map changes. Reading it inside the deployment is the
## deployment's job (key "intel").

const PLATE := 1.5            # holo map edge length (m)
const PLATE_Y := 1.12         # holo map height above the floor
const CODEX_POS := Vector3(-2.2, 0, -0.15)   # C92 parts codex pillar (table space)
const CODEX_YAW := 0.42

var slot: HomeStationSlot
var hub: Hub
var holo_root: Node3D
var crate_marker: Node3D
var weather_root: Node3D
var title_label: Label3D
var rating_label: Label3D   # C42: "RATING 6 / REC 10 · ENTRY 120 Cr" under the title
var forecast_label: Label3D
var crate_label: Label3D
var crate_click: HubClickable
var weather_click: HubClickable
var interact: HubInteractable
var cond_board: Node3D           # C61: per-map yard conditions board (right of the plate)
var cond_rows: Array = []        # C61: [{map, label: Label3D, click: HubClickable, cond}]
var codex: HomePartsCodex       # C92: parts codex projector beside the table
var intel: Dictionary = {}
var _holo_mat: StandardMaterial3D
var _t: float = 0.0
var _shown_key: String = ""


static func build(p_slot: HomeStationSlot, _level: int) -> void:
	var t := HomeIntelTable.new()
	t.name = "IntelTable"
	t.slot = p_slot
	t.hub = p_slot.hub
	p_slot.content.add_child(t)


# ------------------------------------------------------------------ intel
## The forecast patterns for a map (maps.<id>.weather merged over the
## Weather defaults, same rule as Weather._merge_cfg).
static func patterns_for(map_id: String) -> Dictionary:
	var pats: Dictionary = (Weather.DEFAULTS["patterns"] as Dictionary).duplicate(true)
	var over: Variant = MapDB.get_map(map_id).get("weather", {})
	if over is Dictionary and (over as Dictionary).get("patterns") is Dictionary:
		var mine: Dictionary = {}
		var op: Dictionary = (over as Dictionary)["patterns"]
		for pid in op:
			var base: Dictionary = (pats.get(pid, {}) as Dictionary).duplicate()
			base.merge(op[pid], true)
			mine[pid] = base
		if not mine.is_empty():
			pats = mine
	return pats


static func _weighted(pats: Dictionary, rng: RandomNumberGenerator) -> String:
	var total := 0.0
	for id in pats:
		total += maxf(0.0, float((pats[id] as Dictionary).get("weight", 1.0)))
	var r := rng.randf() * total
	for id in pats:
		r -= maxf(0.0, float((pats[id] as Dictionary).get("weight", 1.0)))
		if r <= 0.0:
			return String(id)
	return String(pats.keys()[-1]) if not pats.is_empty() else "clear"


## Makes fresh intel for a map (weather forecast + one marked crate).
## C61: the weather is the per-run forecast (YardConditions.weather_for), so
## it matches the conditions board and the yard; `runs` defaults to the next run.
static func generate(map_id: String, rng: RandomNumberGenerator, runs: int = -1) -> Dictionary:
	var pats := patterns_for(map_id)
	var wid := YardConditions.weather_for(map_id, runs)
	var p: Dictionary = pats.get(wid, {})
	var m := MapDB.get_map(map_id)
	var half := float(m.get("half_size", 200))
	var spawns: Array = []
	var zone_of := "outer"
	var red: Dictionary = (m.get("zones", {}) as Dictionary).get("red", {})
	if red.get("crate_spawns") is Array:
		spawns = red["crate_spawns"]
		zone_of = "red"
	var pos := Vector2.ZERO
	if not spawns.is_empty():
		var s: Array = spawns[rng.randi_range(0, spawns.size() - 1)]
		pos = Vector2(float(s[0]), float(s[1]))
	else:
		pos = Vector2(rng.randf_range(-half * 0.8, half * 0.8), rng.randf_range(-half * 0.8, half * 0.8))
	var near := ""
	var best := INF
	for e in MapDB.extracts(map_id):
		var ep: Array = (e as Dictionary).get("pos", [0, 0])
		var d := pos.distance_to(Vector2(float(ep[0]), float(ep[1])))
		if d < best:
			best = d
			near = String((e as Dictionary).get("name", ""))
	return {"map": map_id, "weather": wid, "weather_name": String(p.get("name", wid.capitalize())),
		"weather_desc": String(p.get("description", "")), "crate_pos": [pos.x, pos.y], "crate_zone": zone_of, "crate_near": near}


## Current intel, regenerated if it's a new day, a run happened since, or
## the deploy map changed. `day`/`runs` override today / GameState.runs (tests).
static func ensure_intel(day: String = "", runs: int = -1, rng: RandomNumberGenerator = null) -> Dictionary:
	var st := HomeBase.state()
	if day == "":
		day = HomeKit.today()
	if runs < 0:
		runs = GameState.runs
	var map_id := GameState.current_deploy_map()
	var cur: Variant = st.get("intel", {})
	if cur is Dictionary and String((cur as Dictionary).get("day", "")) == day and int((cur as Dictionary).get("run", -1)) == runs \
			and String((cur as Dictionary).get("map", "")) == map_id:
		# C61: intel cached before the seeded forecast keeps its old random
		# weather; correct it in place (the marked crate stays).
		var wid := YardConditions.weather_for(map_id, runs)
		if String((cur as Dictionary).get("weather", "")) != wid:
			var p: Dictionary = patterns_for(map_id).get(wid, {})
			(cur as Dictionary)["weather"] = wid
			(cur as Dictionary)["weather_name"] = String(p.get("name", wid.capitalize()))
			(cur as Dictionary)["weather_desc"] = String(p.get("description", ""))
			_save_hub()
		return cur
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	var fresh := generate(map_id, rng, runs)
	fresh["day"] = day
	fresh["run"] = runs
	st["intel"] = fresh
	_save_hub()
	return fresh


static func _save_hub() -> void:
	var hs := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("/root/HubState")
	if hs:
		hs.call("save_game")


static func grid_ref(map_id: String, pos: Vector2) -> String:
	var half := float(MapDB.get_map(map_id).get("half_size", 200))
	var col := clampi(int((pos.x + half) / (2.0 * half) * 8.0), 0, 7)
	var row := clampi(int((pos.y + half) / (2.0 * half) * 8.0), 0, 7)
	return "%s%d" % [char(65 + col), row + 1]


# ------------------------------------------------------------------ build
func _ready() -> void:
	HomeKit.collider(self, Vector3(2.0, 1.0, 1.5), Vector3(0, 0.5, 0))
	_build_table()
	holo_root = Node3D.new()
	holo_root.name = "Holo"
	holo_root.position = Vector3(0, PLATE_Y, 0)
	add_child(holo_root)
	_holo_mat = HomeKit.holo(Color(0.3, 0.85, 1.0), 0.5)
	title_label = HomeKit.label(self, Vector3(0, PLATE_Y + 0.62, -0.72), "", Color(0.6, 0.95, 1.0), 40, 0.0022)
	rating_label = HomeKit.label(self, Vector3(0, PLATE_Y + 0.5, -0.72), "", Color(0.6, 0.95, 1.0), 30, 0.0019)
	HomeKit.plaque(self, slot, Vector3(0.7, 0.62, 0.72), Vector3(-0.35, 0, 0))
	interact = HubInteractable.make("Study the intel table", start, 2.0)
	interact.position = Vector3(0, 1.0, 1.1)
	add_child(interact)
	# C92: the parts codex stands at the table's left end, turned toward the room.
	codex = HomePartsCodex.new()
	codex.hub = hub
	codex.position = CODEX_POS
	codex.rotation.y = CODEX_YAW
	add_child(codex)
	refresh()


func _build_table() -> void:
	var dark := HomeKit.paint(Color(0.12, 0.13, 0.16), 0.35)
	var steel := HomeKit.metal("steel")
	# Octagonal pedestal and plinth.
	HomeKit.cyl(self, 0.75, 0.08, Vector3(0, 0.04, 0), HomeKit.metal("dark"), Vector3.ZERO, 8)
	HomeKit.cone(self, 0.42, 0.3, 0.75, Vector3(0, 0.45, 0), dark, Vector3.ZERO, 8)
	for i in 8:
		var a := (float(i) + 0.5) / 8.0 * TAU
		HomeKit.box(self, Vector3(0.025, 0.6, 0.012), Vector3(cos(a) * 0.36, 0.45, sin(a) * 0.36), HomeKit.glow(Color(0.25, 0.75, 1.0), 1.2), Vector3(0, -a + PI / 2, 0.16))
	# Table top: thick slab with a bevelled steel rim and a glowing inner ring.
	HomeKit.box(self, Vector3(2.0, 0.1, 1.5), Vector3(0, 0.88, 0), dark, Vector3.ZERO, 0.03)
	HomeKit.box(self, Vector3(2.06, 0.04, 1.56), Vector3(0, 0.94, 0), steel, Vector3.ZERO, 0.015)
	HomeKit.box(self, Vector3(1.66, 0.012, 1.3), Vector3(0, 0.962, 0), HomeKit.paint(Color(0.04, 0.06, 0.09), 0.15))
	for z in [-0.66, 0.66]:
		HomeKit.box(self, Vector3(1.66, 0.008, 0.015), Vector3(0, 0.966, z), HomeKit.glow(Color(0.3, 0.85, 1.0), 2.0))
	for x in [-0.84, 0.84]:
		HomeKit.box(self, Vector3(0.015, 0.008, 1.3), Vector3(x, 0.966, 0), HomeKit.glow(Color(0.3, 0.85, 1.0), 2.0))
	# Projector lens array in the middle and corner emitters.
	HomeKit.cyl(self, 0.12, 0.02, Vector3(0, 0.975, 0), HomeKit.metal("gun"))
	HomeKit.cyl(self, 0.07, 0.012, Vector3(0, 0.99, 0), HomeKit.glass(Color(0.4, 0.9, 1.0, 0.6)))
	for x in [-0.9, 0.9]:
		for z in [-0.68, 0.68]:
			HomeKit.cyl(self, 0.03, 0.04, Vector3(x, 0.98, z), HomeKit.metal("gun"))
			HomeKit.sphere(self, 0.016, Vector3(x, 1.0, z), HomeKit.glow(Color(0.4, 0.9, 1.0), 3.0))
	# Control strip on the near edge (buttons + a small readout).
	HomeKit.box(self, Vector3(0.6, 0.03, 0.12), Vector3(-0.5, 0.95, 0.7), HomeKit.metal("gun"))
	var bcol := [Color(1, 0.3, 0.2), Color(1, 0.8, 0.2), Color(0.3, 1, 0.5), Color(0.3, 0.8, 1)]
	for i in 4:
		HomeKit.cyl(self, 0.018, 0.015, Vector3(-0.72 + i * 0.07, 0.97, 0.7), HomeKit.glow(bcol[i], 1.5))
	HomeKit.box(self, Vector3(0.18, 0.005, 0.07), Vector3(-0.32, 0.967, 0.7), HomeKit.glow(Color(0.3, 1.0, 0.6), 0.8))


## Rebuilds the holo map if the intel changed.
func refresh() -> void:
	intel = ensure_intel()
	_refresh_rating()
	var key := "%s|%s|%s|%s|%s|%s" % [intel.get("map", ""), intel.get("weather", ""), str(intel.get("crate_pos", [])), intel.get("day", ""), GameState.runs, GameState.current_deploy_map()]
	if key == _shown_key:
		return
	_shown_key = key
	for c in holo_root.get_children():
		c.queue_free()
	var map_id := String(intel.get("map", MapDB.default_map()))
	var m := MapDB.get_map(map_id)
	var half := float(m.get("half_size", 200))
	var k := PLATE / (2.0 * half)
	# Map plate (procedural texture) + beam cone from the projector.
	var plate := MeshInstance3D.new()
	var q := PlaneMesh.new()
	q.size = Vector2(PLATE, PLATE)
	plate.mesh = q
	var pm := HomeKit.holo(Color(0.35, 0.85, 1.0), 0.85)
	pm.albedo_texture = map_texture(map_id)
	plate.material_override = pm
	holo_root.add_child(plate)
	var beam := HomeKit.cone(holo_root, 0.06, PLATE * 0.6, PLATE_Y - 1.0, Vector3(0, -(PLATE_Y - 1.0) / 2, 0), HomeKit.holo(Color(0.3, 0.8, 1.0), 0.05), Vector3.ZERO, 4)
	beam.rotation.y = PI / 4
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Miniature buildings (one MultiMesh of holo boxes, seeded by map).
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(map_id)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	mm.mesh = bm
	mm.instance_count = 70
	for i in mm.instance_count:
		var p := Vector3(rng.randf_range(-0.68, 0.68), 0, rng.randf_range(-0.68, 0.68))
		var s := Vector3(rng.randf_range(0.03, 0.09), rng.randf_range(0.015, 0.11), rng.randf_range(0.03, 0.08))
		p.y = s.y / 2
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, rng.randf() * 0.3).scaled(s), p))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = HomeKit.holo(Color(0.35, 0.8, 1.0), 0.28)
	holo_root.add_child(mmi)
	# Red zone wall + gates.
	var red: Dictionary = (m.get("zones", {}) as Dictionary).get("red", {})
	var bz: Array = (red.get("bounds", {}) as Dictionary).get("z", [])
	if bz.size() == 2:
		var edge := float(bz[1]) * k
		HomeKit.box(holo_root, Vector3(PLATE, 0.05, 0.008), Vector3(0, 0.025, edge), HomeKit.holo(Color(1.0, 0.3, 0.25), 0.7))
		HomeKit.label(holo_root, Vector3(-PLATE / 2 + 0.16, 0.06, edge - 0.06), "RED YARD", Color(1, 0.45, 0.35), 22, 0.0013, Vector3(-PI / 2, 0, 0))
	# Extraction points: little pylons. C47: only this run's live exits;
	# special exits glow in their kind's colour with a name tag.
	for e in ExitPlan.live_extracts(map_id):
		var ep: Array = (e as Dictionary).get("pos", [0, 0])
		var pp := Vector3(float(ep[0]) * k, 0, float(ep[1]) * k)
		var ekind := String((e as Dictionary).get("kind", ""))
		var ecol := Color(0.4, 1.0, 0.55) if String((e as Dictionary).get("zone", "")) == "outer" else Color(1.0, 0.55, 0.3)
		if ekind != "":
			ecol = ExtractPoint.KIND_COL.get(ekind, ecol)
		HomeKit.cyl(holo_root, 0.012, 0.12, pp + Vector3(0, 0.06, 0), HomeKit.holo(ecol, 0.9), Vector3.ZERO, 6)
		HomeKit.torus(holo_root, 0.02, 0.03, pp + Vector3(0, 0.004, 0), HomeKit.holo(ecol, 0.8))
		if String((e as Dictionary).get("zone", "")) != "red":
			var tag := HomeKit.label(holo_root, pp + Vector3(0, 0.16, 0), String((e as Dictionary).get("name", "")).to_upper() + ("" if ekind == "" else "\n" + ekind.to_upper()), ecol, 18, 0.0013)
			tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	# Spawn chevron.
	var sp: Array = m.get("spawn", [0, 0])
	var spp := Vector3(float(sp[0]) * k, 0.02, float(sp[1]) * k)
	HomeKit.cone(holo_root, 0.03, 0.0, 0.06, spp, HomeKit.holo(Color(0.4, 1.0, 0.55), 0.9), Vector3(-PI / 2, 0, 0), 3)
	# The marked crate: a spinning diamond over a beam.
	var cp: Array = intel.get("crate_pos", [0, 0])
	var cpos := Vector3(float(cp[0]) * k, 0, float(cp[1]) * k)
	crate_marker = Node3D.new()
	crate_marker.position = cpos
	holo_root.add_child(crate_marker)
	var gold := HomeKit.own_glow(Color(1.0, 0.8, 0.3), 3.0)
	HomeKit.cyl(crate_marker, 0.006, 0.4, Vector3(0, 0.2, 0), HomeKit.holo(Color(1.0, 0.8, 0.3), 0.6), Vector3.ZERO, 6)
	var dia := HomeKit.cone(crate_marker, 0.045, 0.0, 0.06, Vector3(0, 0.45, 0), gold, Vector3.ZERO, 4)
	dia.name = "Diamond"
	var dia2 := HomeKit.cone(crate_marker, 0.045, 0.0, 0.06, Vector3(0, 0.39, 0), gold, Vector3(PI, 0, 0), 4)
	dia2.name = "Diamond2"
	HomeKit.torus(crate_marker, 0.04, 0.05, Vector3(0, 0.005, 0), HomeKit.holo(Color(1.0, 0.8, 0.3), 0.9))
	HomeKit.box(crate_marker, Vector3(0.04, 0.03, 0.03), Vector3(0, 0.015, 0), gold)
	crate_click = HubClickable.make(crate_marker, Vector3(0.14, 0.5, 0.14), Vector3(0, 0.25, 0), _crate_text(), func(_b: int, _p: Vector3) -> void:
		if hub:
			hub.announce(_crate_text(), 3.0, Color(1.0, 0.85, 0.4)))
	crate_label = HomeKit.label(crate_marker, Vector3(0, 0.56, 0), "MARKED CRATE  %s" % grid_ref(map_id, Vector2(float(cp[0]), float(cp[1]))), Color(1.0, 0.85, 0.4), 26, 0.0016)
	crate_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	crate_label.no_depth_test = true
	# Weather: a floating icon at the left corner of the table.
	weather_root = Node3D.new()
	weather_root.position = Vector3(-0.98, 0.18, 0.35)
	holo_root.add_child(weather_root)
	_build_weather_icon(String(intel.get("weather", "clear")))
	weather_click = HubClickable.make(weather_root, Vector3(0.36, 0.32, 0.36), Vector3(0, 0.05, 0), "Forecast: %s" % String(intel.get("weather_name", "")), func(_b: int, _p: Vector3) -> void:
		if hub:
			hub.announce("%s. %s" % [String(intel.get("weather_name", "")), String(intel.get("weather_desc", ""))], 3.5, Color(0.7, 0.9, 1.0)))
	title_label.text = "NEXT DEPLOYMENT: %s\n%s" % [String(m.get("name", map_id)).to_upper(), ExitPlan.briefing_line(map_id)]  # C47
	forecast_label = HomeKit.label(weather_root, Vector3(0, -0.12, 0.1), "FORECAST\n%s" % String(intel.get("weather_name", "")).to_upper(), Color(0.85, 0.95, 1.0), 26, 0.0016)
	forecast_label.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_build_conditions_board(map_id)


# ------------------------------------------------------- C61 conditions
const BOARD_W := 0.66
const ROW_H := 0.19


static func cond_color(c: Dictionary) -> Color:
	return Color.from_string(String(c.get("color", "#8fb8c8")), Color(0.56, 0.72, 0.78))


## Holo board projected from a small emitter at the right end of the table:
## one row per map with this run's forecast and yard condition (C61). The
## next deployment's row is marked. Click a row for the full description.
func _build_conditions_board(cur_map: String) -> void:
	cond_rows.clear()
	var rows := YardConditions.board()
	cond_board = Node3D.new()
	cond_board.name = "ConditionsBoard"
	cond_board.position = Vector3(1.08, 0.22, 0.12)
	cond_board.rotation = Vector3(-0.22, -0.62, 0)
	holo_root.add_child(cond_board)
	var h := 0.16 + ROW_H * rows.size()
	var cyan := Color(0.35, 0.85, 1.0)
	# Emitter on the table top + faint beam up to the board.
	var em_pos := Vector3(0.93, 0.965 - PLATE_Y, 0.3)
	HomeKit.cyl(holo_root, 0.045, 0.03, em_pos, HomeKit.metal("gun"), Vector3.ZERO, 8)
	HomeKit.cyl(holo_root, 0.03, 0.012, em_pos + Vector3(0, 0.02, 0), HomeKit.glass(Color(0.4, 0.9, 1.0, 0.6)), Vector3.ZERO, 12)
	var bottom := cond_board.position + Vector3(0, -h + 0.08, 0)
	var beam := HomeKit.cone(holo_root, 0.025, 0.2, bottom.y - em_pos.y, (em_pos + Vector3(bottom.x, bottom.y, em_pos.z)) / 2, HomeKit.holo(cyan, 0.05), Vector3.ZERO, 4)
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Backing glass with a bright frame and corner ticks.
	HomeKit.box(cond_board, Vector3(BOARD_W, h, 0.006), Vector3(0, -h / 2 + 0.08, 0), HomeKit.holo(Color(0.1, 0.3, 0.45), 0.35))
	var frame := HomeKit.holo(cyan, 0.85)
	for y in [0.08, 0.08 - h]:
		HomeKit.box(cond_board, Vector3(BOARD_W + 0.02, 0.008, 0.01), Vector3(0, y, 0.004), frame)
	for x in [-BOARD_W / 2 - 0.006, BOARD_W / 2 + 0.006]:
		HomeKit.box(cond_board, Vector3(0.008, h, 0.01), Vector3(x, 0.08 - h / 2, 0.004), frame)
	HomeKit.box(cond_board, Vector3(BOARD_W - 0.04, 0.004, 0.008), Vector3(0, 0.0, 0.006), HomeKit.holo(cyan, 0.5))
	HomeKit.label(cond_board, Vector3(0, 0.04, 0.01), "YARD CONDITIONS  ·  RUN %d" % (GameState.runs + 1), Color(0.6, 0.95, 1.0), 26, 0.0015)
	for i in rows.size():
		var r: Dictionary = rows[i]
		var c: Dictionary = r["cond"]
		var col := cond_color(c)
		var mine := String(r["map"]) == cur_map
		var y := -0.045 - ROW_H * i - ROW_H / 2 + 0.03
		var row := Node3D.new()
		row.name = "Row_%s" % String(r["map"])
		row.position = Vector3(0, y, 0.01)
		cond_board.add_child(row)
		if mine:  # next deployment: lit strip + arrow
			HomeKit.box(row, Vector3(BOARD_W - 0.03, ROW_H - 0.02, 0.003), Vector3(0, 0, -0.002), HomeKit.holo(col, 0.16))
			HomeKit.cone(row, 0.018, 0.0, 0.03, Vector3(-BOARD_W / 2 - 0.035, 0, 0), HomeKit.holo(col, 0.95), Vector3(0, 0, -PI / 2), 3)
		var emblem := Node3D.new()
		emblem.position = Vector3(-BOARD_W / 2 + 0.07, 0, 0.02)
		row.add_child(emblem)
		_build_cond_emblem(emblem, String(c.get("id", "quiet")), col)
		var locked := not GameState.map_unlocked(String(r["map"]))
		var head := "%s%s  ·  %s" % [String(r["name"]).to_upper(), "  (LOCKED)" if locked else "", String(r["weather_name"]).to_upper()]
		var lab := HomeKit.label(row, Vector3(-BOARD_W / 2 + 0.14, 0.045, 0.01), head, Color(0.85, 0.95, 1.0) if not locked else Color(0.6, 0.68, 0.75), 22, 0.0014)
		lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		var sub := HomeKit.label(row, Vector3(-BOARD_W / 2 + 0.14, -0.025, 0.01), "%s\n%s" % [String(c.get("name", "")).to_upper(), String(c.get("short", ""))], col.lightened(0.2), 20, 0.0014)
		sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		sub.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		sub.position.y += 0.03
		var text := "%s: %s forecast. %s - %s" % [String(r["name"]), String(r["weather_name"]), String(c.get("name", "")), String(c.get("description", ""))]
		var click := HubClickable.make(row, Vector3(BOARD_W, ROW_H - 0.01, 0.04), Vector3.ZERO, "%s: %s" % [String(r["name"]), String(c.get("name", ""))], func(_b: int, _p: Vector3) -> void:
			if hub:
				hub.announce(text, 4.0, col.lightened(0.3)))
		cond_rows.append({"map": String(r["map"]), "label": sub, "click": click, "cond": c, "text": text})


## Small holo emblem per condition (about 8 cm): gives each one a shape,
## not just a colour.
func _build_cond_emblem(r: Node3D, id: String, col: Color) -> void:
	var m := HomeKit.holo(col, 0.85)
	var faint := HomeKit.holo(col, 0.4)
	HomeKit.torus(r, 0.046, 0.052, Vector3.ZERO, faint, Vector3(PI / 2, 0, 0))
	match id:
		"scrap_rush":  # a cog over a heap of plates
			HomeKit.torus(r, 0.016, 0.03, Vector3(0, 0.008, 0), m, Vector3(PI / 2, 0, 0))
			for i in 6:
				var a := float(i) / 6.0 * TAU
				HomeKit.box(r, Vector3(0.01, 0.012, 0.008), Vector3(cos(a) * 0.034, 0.008 + sin(a) * 0.034, 0), m, Vector3(0, 0, a))
			HomeKit.box(r, Vector3(0.06, 0.008, 0.008), Vector3(0, -0.032, 0), faint, Vector3(0, 0, 0.12))
		"heavy_patrols":  # stacked chevrons
			for i in 3:
				var yy := -0.022 + i * 0.02
				HomeKit.box(r, Vector3(0.032, 0.008, 0.006), Vector3(-0.012, yy, 0), m, Vector3(0, 0, 0.6))
				HomeKit.box(r, Vector3(0.032, 0.008, 0.006), Vector3(0.012, yy, 0), m, Vector3(0, 0, -0.6))
		"blackout":  # crescent moon + a dead bulb
			HomeKit.sphere(r, 0.026, Vector3(-0.004, 0.004, 0), m)
			HomeKit.sphere(r, 0.024, Vector3(0.01, 0.012, 0.012), HomeKit.holo(Color(0.04, 0.05, 0.1), 0.95))
			HomeKit.box(r, Vector3(0.05, 0.005, 0.005), Vector3(0, -0.03, 0), faint, Vector3(0, 0, 0.7))
		"lift_strike":  # lift platform crossed out
			HomeKit.box(r, Vector3(0.05, 0.008, 0.008), Vector3(0, -0.02, 0), m)
			HomeKit.box(r, Vector3(0.006, 0.04, 0.006), Vector3(-0.02, 0.0, 0), faint)
			HomeKit.box(r, Vector3(0.006, 0.04, 0.006), Vector3(0.02, 0.0, 0), faint)
			HomeKit.box(r, Vector3(0.07, 0.008, 0.008), Vector3.ZERO, HomeKit.holo(Color(1.0, 0.3, 0.2), 0.95), Vector3(0, 0, 0.78))
			HomeKit.box(r, Vector3(0.07, 0.008, 0.008), Vector3.ZERO, HomeKit.holo(Color(1.0, 0.3, 0.2), 0.95), Vector3(0, 0, -0.78))
		"bounty_season":  # crosshair with a centre pip
			HomeKit.torus(r, 0.02, 0.026, Vector3.ZERO, m, Vector3(PI / 2, 0, 0))
			for a in [0.0, PI / 2, PI, PI * 1.5]:
				HomeKit.box(r, Vector3(0.016, 0.005, 0.005), Vector3(cos(a) * 0.034, sin(a) * 0.034, 0), m, Vector3(0, 0, a))
			HomeKit.sphere(r, 0.006, Vector3.ZERO, m)
		_:  # quiet: a level line
			HomeKit.box(r, Vector3(0.05, 0.006, 0.006), Vector3.ZERO, m)
			HomeKit.sphere(r, 0.008, Vector3.ZERO, m)


## Build rating vs the map's recommendation, coloured like the mech bay map
## card, plus the entry fee (C42). Cheap, so it runs on every refresh.
func _refresh_rating() -> void:
	if rating_label == null:
		return
	var map_id := String(intel.get("map", MapDB.default_map()))
	var rating := MapAccess.build_rating()
	var rec := MapAccess.recommended_rating(map_id)
	var fee := MapAccess.entry_fee(map_id)
	rating_label.text = "RATING %d / REC %d%s" % [rating, rec, "  ·  ENTRY %d Cr" % fee if fee > 0 else ""]
	rating_label.modulate = MapAccess.band_color(MapAccess.rating_band(rating, rec)).lightened(0.15)


func _crate_text() -> String:
	var cp: Array = intel.get("crate_pos", [0, 0])
	var map_id := String(intel.get("map", ""))
	var near := String(intel.get("crate_near", ""))
	return "Marked crate: grid %s in the %s%s" % [grid_ref(map_id, Vector2(float(cp[0]), float(cp[1]))),
		"Red Yard" if String(intel.get("crate_zone", "")) == "red" else "outer yard", (", near %s" % near) if near != "" else ""]


## Procedural map plate: grid, terrain contours, red yard tint, gate gaps.
static func map_texture(map_id: String) -> ImageTexture:
	var s := 256
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var m := MapDB.get_map(map_id)
	var half := float(m.get("half_size", 200))
	var red: Dictionary = (m.get("zones", {}) as Dictionary).get("red", {})
	var bz: Array = (red.get("bounds", {}) as Dictionary).get("z", [])
	var red_edge := float(bz[1]) if bz.size() == 2 else -INF
	var n := FastNoiseLite.new()
	n.seed = hash(map_id)
	n.frequency = 0.012
	for y in s:
		var wz := (float(y) / s * 2.0 - 1.0) * half
		for x in s:
			var v := n.get_noise_2d(x, y)
			var contour := absf(fmod(v * 6.0 + 6.0, 1.0) - 0.5) < 0.05
			var a := 0.12 + (0.25 if contour else 0.0)
			if x % 32 == 0 or y % 32 == 0:
				a = 0.45
			var c := Color(0.35, 0.85, 1.0, a)
			if wz < red_edge:
				c = c.lerp(Color(1.0, 0.3, 0.25, a + 0.08), 0.65)
			if x < 2 or y < 2 or x > s - 3 or y > s - 3:
				c = Color(0.5, 0.95, 1.0, 0.9)
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _build_weather_icon(id: String) -> void:
	var cloud := HomeKit.holo(Color(0.8, 0.9, 1.0), 0.55)
	var sun := HomeKit.holo(Color(1.0, 0.85, 0.35), 0.8)
	var r := weather_root
	match id:
		"clear", "heat_haze":
			HomeKit.sphere(r, 0.07, Vector3(0, 0.08, 0), sun)
			for i in 8:
				var a := float(i) / 8.0 * TAU
				HomeKit.strut(r, Vector3(cos(a) * 0.1, 0.08 + sin(a) * 0.1, 0), Vector3(cos(a) * 0.15, 0.08 + sin(a) * 0.15, 0), 0.012, sun)
		"fog", "smog":
			for i in 4:
				HomeKit.box(r, Vector3(0.28 - i * 0.03, 0.012, 0.012), Vector3(0.02 * (i % 2), 0.02 + i * 0.045, 0), cloud)
		"dust_storm", "ash_fall":
			for i in 3:
				HomeKit.torus(r, 0.05 + i * 0.03, 0.06 + i * 0.03, Vector3(0, 0.04 + i * 0.05, 0), HomeKit.holo(Color(1.0, 0.75, 0.45), 0.5), Vector3(0, 0, 0.2))
		_:
			# Cloud (overcast / rain / storm / acid rain).
			for p in [Vector3(-0.06, 0.1, 0), Vector3(0.0, 0.13, 0), Vector3(0.07, 0.1, 0), Vector3(0.0, 0.08, 0.02)]:
				HomeKit.sphere(r, 0.06, p, cloud)
			if id in ["rain", "acid_rain", "thunderstorm"]:
				var rc := Color(0.5, 1.0, 0.4) if id == "acid_rain" else Color(0.5, 0.8, 1.0)
				for i in 5:
					HomeKit.strut(r, Vector3(-0.08 + i * 0.04, 0.04, 0), Vector3(-0.09 + i * 0.04, -0.04, 0), 0.006, HomeKit.holo(rc, 0.8))
			if id == "thunderstorm":
				HomeKit.strut(r, Vector3(0.02, 0.05, 0.02), Vector3(-0.02, -0.01, 0.02), 0.015, sun)
				HomeKit.strut(r, Vector3(-0.02, -0.01, 0.02), Vector3(0.02, -0.06, 0.02), 0.015, sun)


# ---------------------------------------------------------------- focus
func start() -> void:
	if hub == null or hub.is_focused():
		return
	refresh()
	hub.focus_view(self, Hub.view(to_global(Vector3(0, 2.35, 1.55)), to_global(Vector3(0, PLATE_Y, -0.05))),
		"Click the crate marker or the forecast   Esc  back", Callable(), 0.8)


func _process(delta: float) -> void:
	_t += delta
	if crate_marker and is_instance_valid(crate_marker):
		var d := crate_marker.get_node_or_null("Diamond") as Node3D
		var d2 := crate_marker.get_node_or_null("Diamond2") as Node3D
		if d and d2:
			d.rotation.y = _t * 2.0
			d2.rotation.y = _t * 2.0
			var bob := 0.02 * sin(_t * 3.0)
			d.position.y = 0.45 + bob
			d2.position.y = 0.39 + bob
	if weather_root:
		weather_root.rotation.y = sin(_t * 0.7) * 0.4
