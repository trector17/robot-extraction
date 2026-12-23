class_name Minimap
extends Control
## Sensor-overlay minimap for a deployment run.
##
## Corner map: a 220 px square under the HUD's top-right block. It is
## centred on the player and turns with the camera (forward = up). Full
## map: press M (action `toggle_map`) for a north-up view of the whole map
## with districts, extracts, a legend, weather and alert level.
##
## Static layers (zone tint, roads, buildings, cover, the Red Yard wall) are
## rasterised once into an ImageTexture at ~1.5 m per pixel. Moving things
## (extracts, bots, wrecks, containers, pickups) are drawn live from groups.
## Everything is defensive: missing world_info keys, empty groups and freed
## nodes are skipped quietly.

const CORNER_SIZE := 220.0
const CORNER_MARGIN := 16.0            # from the left and bottom screen edges (playtest 12/18)
const CORNER_RADIUS_M := 90.0          # metres from centre to the square's edge
const METRES_PER_PIXEL := 1.5          # static texture resolution
const SCANNER_RANGE := 70.0            # enemies, * weather.scanner_mult
const RIVAL_RANGE := 45.0              # rivals, * weather.scanner_mult
const CONTAINER_RANGE := 50.0
const LEGEND_ROW_H := 20.0             # C103: tactical-map legend row height
const SWEEP_PERIOD := 2.4              # seconds per scanner revolution

const C_CYAN := Color(0.6, 1.0, 1.0)
const C_GREEN := Color(0.5, 1.0, 0.5)
const C_FRAME := Color(0.45, 0.95, 1.0, 0.85)
const C_BG := Color(0.02, 0.05, 0.06, 0.82)
const C_OUTER := Color(0.10, 0.15, 0.13)
const C_RED_ZONE := Color(0.24, 0.07, 0.07)
const C_ROAD := Color(0.30, 0.33, 0.30)
const C_BUILDING := Color(0.38, 0.50, 0.52)
const C_BUILDING_RED := Color(0.52, 0.30, 0.28)
const C_BUILDING_EDGE := Color(0.62, 0.85, 0.88)
const C_OBSTACLE := Color(0.22, 0.27, 0.25)
const C_VOID := Color(0.05, 0.06, 0.06)
const C_CLIFF := Color(0.32, 0.36, 0.33)
const C_WATER := Color(0.16, 0.36, 0.5)
const C_SLAG := Color(0.95, 0.42, 0.1)
const C_HILL := Color(0.2, 0.26, 0.2)
const C_BRIDGE := Color(0.55, 0.52, 0.42)
const C_WALL := Color(1.0, 0.30, 0.25)
const C_GATE := Color(1.0, 0.75, 0.25)
const C_ENEMY := Color(1.0, 0.25, 0.2)
const C_RIVAL := Color(1.0, 0.3, 1.0)
const C_WRECK := Color(1.0, 0.9, 0.25)
const C_MY_WRECK := Color(0.3, 0.95, 1.0)   # C57: your lost bot from an earlier run
const C_CONTAINER := Color(0.95, 0.95, 0.95)
const C_SEARCHED := Color(0.5, 0.5, 0.5)
const C_PICKUP := Color(0.3, 1.0, 1.0)
const C_CRATE := Color(1.0, 0.65, 0.15)
const CRATE_RANGE := 160.0  # locked crates broadcast a beacon (loot: crate pings)
const C_PLAYER := Color(0.6, 1.0, 0.7)
const C_EX_OPEN := Color(0.2, 1.0, 0.4)
const C_EX_CALLING := Color(1.0, 0.65, 0.1)
const C_EX_IDLE := Color(0.55, 0.2, 0.18)
const C_EX_CLOSING := Color(1.0, 0.8, 0.15)   # raid clock: beacon going dark soon
const C_EX_CLOSED := Color(0.45, 0.45, 0.48)  # raid clock: beacon dark for the rest of the raid
const C_EX_LOCKED := Color(0.3, 0.75, 1.0)    # C47: hack / toll / crate-only exit still locked

const PIN_COLOR := Color("ffb442")
var pinned: ExtractPoint
var world: Node3D = null
var map_id: String = ""
var _one_way: bool = true
var half_size: float = 240.0
var full_open: bool = false

var _info: Dictionary = {}
var _tex: ImageTexture = null
var _tex_px: int = 0
var _red_bounds: Rect2 = Rect2()      # x/z rect of the Red Yard, size 0 if none
var _gates: Array = []                # Array of Vector2 (x, z)
var _gate_width: float = 9.0
var _time: float = 0.0
var _font: Font = null

var _corner: Control
var _full: Control
var _chrome: Control          # static corner chrome (frame, ticks, labels), redrawn only on change

# Corner-map caches. The blip / extract SETS are rescanned every CACHE_INTERVAL
# seconds; positions are re-read from the cached nodes every frame, so the
# markers still move smoothly. Containers never move, so their positions are
# cached and the 600+ node scan becomes a cheap distance test.
const CACHE_INTERVAL_MS := 90
const CONTAINER_REBUILD_MS := 1000
var _cache_ms: int = -1000000
var _blip_cache: Array = []
var _ext_cache: Array = []
var _zone_name: String = ""
var _zone_is_red: bool = false
var _cont_nodes: Array = []
var _cont_pos: PackedVector2Array = PackedVector2Array()
var _cont_count: int = -1
var _cont_ms: int = -1000000


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ensure_action()
	_font = ThemeDB.fallback_font

	_corner = Control.new()
	_corner.name = "Corner"
	_corner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_corner.clip_contents = true
	_corner.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_corner.offset_left = CORNER_MARGIN
	_corner.offset_right = CORNER_MARGIN + CORNER_SIZE
	_corner.offset_top = -CORNER_MARGIN - CORNER_SIZE
	_corner.offset_bottom = -CORNER_MARGIN
	_corner.draw.connect(func() -> void: _draw_corner(_corner))
	add_child(_corner)

	_chrome = Control.new()
	_chrome.name = "Chrome"
	_chrome.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chrome.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_chrome.draw.connect(func() -> void: _draw_corner_chrome(_chrome))
	_chrome.resized.connect(_chrome.queue_redraw)
	_chrome.visibility_changed.connect(_chrome.queue_redraw)
	_corner.add_child(_chrome)

	_full = Control.new()
	_full.name = "FullMap"
	_full.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_full.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_full.visible = false
	_full.draw.connect(func() -> void: _draw_full(_full))
	add_child(_full)


static func _ensure_action() -> void:
	if not InputMap.has_action("cycle_beacon"):
		InputMap.add_action("cycle_beacon")
		var pin := InputEventKey.new()
		pin.physical_keycode = KEY_B
		InputMap.action_add_event("cycle_beacon", pin)
	if InputMap.has_action("toggle_map"):
		return
	InputMap.add_action("toggle_map")
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_M
	InputMap.action_add_event("toggle_map", ev)


func bind(p_world: Node3D) -> void:
	world = p_world
	map_id = String(_wget("map_id", MapDB.default_map()))
	var info: Variant = _wget("world_info", {})
	_info = info if info is Dictionary else {}
	var m := MapDB.get_map(map_id)
	half_size = float(m.get("half_size", 240.0))
	# The map can be bigger than the data says if WorldGen put things further out.
	for b in _arr("buildings"):
		if b is Dictionary and b.get("center") is Vector3:
			var c: Vector3 = b["center"]
			half_size = maxf(half_size, maxf(absf(c.x), absf(c.z)) + 4.0)
	var red := MapDB.zone(map_id, "red")
	_one_way = bool(red.get("one_way", true))
	var bounds: Dictionary = red.get("bounds", {})
	if bounds.has("x") and bounds.has("z"):
		var bx: Array = bounds["x"]
		var bz: Array = bounds["z"]
		_red_bounds = Rect2(float(bx[0]), float(bz[0]), float(bx[1]) - float(bx[0]), float(bz[1]) - float(bz[0]))
	else:
		_red_bounds = Rect2()
	_gates.clear()
	for g in red.get("gates", []):
		if g is Array and g.size() >= 2:
			_gates.append(Vector2(float(g[0]), float(g[1])))
	_gate_width = float(red.get("gate_width", 9.0))
	_build_texture()
	invalidate_cache()
	queue_redraw_all()


## Forces the corner map to rescan its blips and extracts on the next draw.
func invalidate_cache() -> void:
	_cache_ms = -1000000
	_cont_count = -1


func queue_redraw_all() -> void:
	if _corner:
		_corner.queue_redraw()
	if _full and _full.visible:
		_full.queue_redraw()


func set_full_open(open: bool) -> void:
	full_open = open
	invalidate_cache()
	if _full:
		_full.visible = open
		_full.queue_redraw()
	if _corner:
		_corner.visible = not open


## This is a bearing, not pathfinding. Special exits retain their locks.
## Let the pilot compare a distant free pad against a nearer toll or hack.
func cycle_exit(points: Array[ExtractPoint], zone: String) -> void:
	var after := pinned == null
	for point in points:
		if point == pinned:
			after = true
		elif after and eligible(point, zone):
			pinned = point
			return
	pinned = null


static func eligible(point: ExtractPoint, zone: String) -> bool:
	return is_instance_valid(point) and point.zone == zone and not point.is_closed() and not point.too_late()


func _process(delta: float) -> void:
	_time += delta
	var modal := _hud_modal_open()
	# Polled (not _input) so it works for keys, remaps and Input.action_press.
	# M does nothing while the inventory or loot window is up (C16).
	if Input.is_action_just_pressed("toggle_map") and not modal:
		set_full_open(not full_open)
	if is_instance_valid(world) and world is DeployWorld:
		var yard := world as DeployWorld
		if not eligible(pinned, yard.player_zone):
			pinned = null
		if full_open and not modal and Input.is_action_just_pressed("cycle_beacon"):
			cycle_exit(yard.extract_points, yard.player_zone)
			SoundKit.ui("confirm")
	if modal and full_open:
		set_full_open(false)
	if _corner:
		# C16: the corner map sits under the inventory and loot windows
		# (they are on the HUD layer below this one, so hide it instead).
		_corner.visible = not full_open and not modal
	queue_redraw_all()


## The HUD (CanvasLayer 1) that owns the objective block and the
## inventory / loot windows, or null (tests, no deployment).
func _hud() -> Node:
	var h: Variant = _wget("hud", null)
	return h if h is Node and is_instance_valid(h) else null


func _hud_modal_open() -> bool:
	var h := _hud()
	return h != null and h.has_method("modal_open") and bool(h.call("modal_open"))


# ---------------------------------------------------------------- helpers

func _wget(prop: String, default: Variant = null) -> Variant:
	if world == null or not is_instance_valid(world):
		return default
	var v: Variant = world.get(prop)
	return default if v == null else v


func _arr(key: String) -> Array:
	var v: Variant = _info.get(key, [])
	return v if v is Array else []


static func _prop(n: Object, prop: String, default: Variant = null) -> Variant:
	var v: Variant = n.get(prop)
	return default if v == null else v


static func _xz(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


func _player() -> Node3D:
	var p: Variant = _wget("player", null)
	if p is Node3D and is_instance_valid(p):
		return p
	return null


func _player_pos() -> Vector2:
	var p := _player()
	if p == null:
		return Vector2.ZERO
	return _xz(p.global_position) if p.is_inside_tree() else _xz(p.position)


func _player_yaw() -> float:
	var p := _player()
	if p == null:
		return 0.0
	var y: Variant = p.get("yaw")
	return float(y) if y != null else p.rotation.y


func _scanner_mult() -> float:
	var sm := 1.0
	var w: Variant = _wget("weather", null)
	if w is Object and is_instance_valid(w):
		var m: Variant = w.get("scanner_mult")
		if m != null:
			sm = clampf(float(m), 0.05, 3.0)
	var ev: Variant = _wget("events", null)  # events: magnetic storms jam the scanner
	if ev is Object and is_instance_valid(ev) and ev.has_method("scanner_mult_at"):
		sm = clampf(sm * float(ev.scanner_mult_at(_player_pos())), 0.05, 3.0)
	# Robot builder: head/chassis scanner tradeoffs (and a destroyed head).
	var me: Variant = _player()
	if me is Object and is_instance_valid(me) and (me as Object).has_method("sensor_mult"):
		sm = clampf(sm * float(me.sensor_mult()), 0.05, 4.0)
	return sm * Perks.mult("scanner_range")  # progression: Long Scanner


## Position of a node on the ground plane, or null if it cannot be used.
static func _node_xz(n: Variant) -> Variant:
	if not (n is Node3D) or not is_instance_valid(n) or (n as Node).is_queued_for_deletion():
		return null
	var n3 := n as Node3D
	return _xz(n3.global_position) if n3.is_inside_tree() else _xz(n3.position)


func _group(g: String) -> Array:
	if not is_inside_tree():
		return []
	return get_tree().get_nodes_in_group(g)


## World XZ offset from the player -> minimap pixels relative to the centre,
## rotated so the player's forward points up (-y). Forward for yaw y is
## (-sin y, -cos y) on XZ, which this maps to (0, -dist).
static func world_to_minimap(rel_xz: Vector2, yaw: float, px_per_m: float) -> Vector2:
	return rel_xz.rotated(yaw) * px_per_m


## Same mapping on absolute world positions, for callers that have Vector3s.
static func world_point_to_minimap(world_pos: Vector3, player_pos: Vector3, yaw: float, px_per_m: float) -> Vector2:
	return world_to_minimap(Vector2(world_pos.x - player_pos.x, world_pos.z - player_pos.z), yaw, px_per_m)


# ---------------------------------------------------------------- static texture

func _build_texture() -> void:
	_tex_px = clampi(int(ceil(half_size * 2.0 / METRES_PER_PIXEL)), 16, 1024)
	var img := Image.create(_tex_px, _tex_px, false, Image.FORMAT_RGBA8)
	img.fill(C_OUTER)
	# Faint grid every 40 m.
	var step := int(round(40.0 / _mpp()))
	if step > 2:
		for i in range(0, _tex_px, step):
			for j in _tex_px:
				img.set_pixel(i, j, C_OUTER.lightened(0.06))
				img.set_pixel(j, i, C_OUTER.lightened(0.06))
	if _red_bounds.size != Vector2.ZERO:
		var r0 := _w2t(_red_bounds.position)
		var r1 := _w2t(_red_bounds.end)
		img.fill_rect(Rect2i(Vector2i(r0), Vector2i(r1 - r0)).intersection(Rect2i(0, 0, _tex_px, _tex_px)), C_RED_ZONE)
	_raster_outline(img)
	for h in _arr("hills"):
		if h is Dictionary and h.get("pos") is Vector3:
			_raster_disc(img, _xz(h["pos"]), float(h.get("radius", 10.0)), C_HILL)
			_raster_disc(img, _xz(h["pos"]), float(h.get("radius", 10.0)) * 0.5, C_HILL.lightened(0.12))
	for cr in _arr("craters"):  # biomes: lunar crater rims (scripts/deploy/moon_features.gd)
		if cr is Dictionary and cr.get("pos") is Vector3:
			_raster_disc(img, _xz(cr["pos"]), float(cr.get("r_out", 20.0)), C_HILL.lightened(0.1))
			_raster_disc(img, _xz(cr["pos"]), float(cr.get("r_in", 12.0)), C_OUTER.darkened(0.25))
	for o in _arr("obstacles"):
		if o is Dictionary and o.get("pos") is Vector3:
			_raster_disc(img, _xz(o["pos"]), maxf(float(o.get("radius", 1.0)), 0.8), C_OBSTACLE)
	for r in _arr("roads"):
		if r is Dictionary and r.get("from") is Vector3 and r.get("to") is Vector3:
			_raster_segment(img, _xz(r["from"]), _xz(r["to"]), float(r.get("width", 6.0)) * 0.5, C_ROAD)
	for w in _arr("water"):
		if not (w is Dictionary):
			continue
		var pts: Array = w.get("points", [])
		var col := Biome.water_color(String(w.get("style", "")), C_SLAG if String(w.get("style", "")) == "slag" else C_WATER)  # biomes: chasms / rilles read black
		for i in range(0, pts.size() - 1, 2):
			var j := mini(i + 2, pts.size() - 1)
			_raster_segment(img, _xz(pts[i]), _xz(pts[j]), float(w.get("width", 10.0)) * 0.5, col)
	for br in _arr("bridges"):
		if br is Dictionary and br.get("pos") is Vector3 and br.get("dir") is Vector3:
			var c := _xz(br["pos"])
			var d := _xz(br["dir"]).normalized() * float(br.get("length", 20.0)) * 0.5
			_raster_segment(img, c - d, c + d, float(br.get("width", 10.0)) * 0.5, C_BRIDGE)
	for b in _arr("buildings"):
		if b is Dictionary and b.get("center") is Vector3 and b.get("size") is Vector3:
			var red := String(b.get("zone", "outer")) == "red"
			_raster_building(img, b["center"], b["size"], float(b.get("rot", 0.0)), C_BUILDING_RED if red else C_BUILDING)
	if _red_bounds.size != Vector2.ZERO:
		var z := _red_bounds.end.y
		var x := _red_bounds.position.x
		while x <= _red_bounds.end.x:
			var in_gate := false
			for g in _gates:
				if absf(x - (g as Vector2).x) < _gate_width * 0.5:
					in_gate = true
			_raster_disc(img, Vector2(x, z), 1.0, C_GATE if in_gate else C_WALL)
			x += _mpp() * 0.5
	_tex = ImageTexture.create_from_image(img)


## Freeform maps: blank out everything past the cliffs, with a lit edge.
func _raster_outline(img: Image) -> void:
	var o: Variant = _info.get("outline") if _info is Dictionary else null
	if not (o is Dictionary) or (o as Dictionary).is_empty():
		return
	var info: Dictionary = _info
	for ty in _tex_px:
		for tx in _tex_px:
			var w := _t2w(Vector2(tx + 0.5, ty + 0.5))
			var p := Vector3(w.x, 0, w.y)
			if TerrainFeatures.in_void(info, p):
				img.set_pixel(tx, ty, C_CLIFF if not TerrainFeatures.in_void(info, p, -_mpp() * 2.0) else C_VOID)


func _mpp() -> float:
	return half_size * 2.0 / float(_tex_px)


func _w2t(p: Vector2) -> Vector2:
	return (p + Vector2(half_size, half_size)) / _mpp()


func _t2w(p: Vector2) -> Vector2:
	return p * _mpp() - Vector2(half_size, half_size)


func _raster_box(img: Image, lo: Vector2, hi: Vector2, test: Callable, col: Color) -> void:
	var a := _w2t(lo).floor()
	var b := _w2t(hi).ceil()
	for ty in range(maxi(int(a.y), 0), mini(int(b.y) + 1, _tex_px)):
		for tx in range(maxi(int(a.x), 0), mini(int(b.x) + 1, _tex_px)):
			if test.call(_t2w(Vector2(tx + 0.5, ty + 0.5))):
				img.set_pixel(tx, ty, col)


func _raster_disc(img: Image, c: Vector2, r: float, col: Color) -> void:
	var rr := maxf(r, _mpp() * 0.5)
	_raster_box(img, c - Vector2(rr, rr), c + Vector2(rr, rr), func(p: Vector2) -> bool: return p.distance_to(c) <= rr, col)


func _raster_segment(img: Image, a: Vector2, b: Vector2, hw: float, col: Color) -> void:
	var lo := Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(hw, hw)
	var hi := Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(hw, hw)
	_raster_box(img, lo, hi, func(p: Vector2) -> bool:
		return Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p) <= hw, col)


func _raster_building(img: Image, center: Vector3, size: Vector3, rot: float, col: Color) -> void:
	var c := _xz(center)
	var hx := absf(size.x) * 0.5
	var hz := absf(size.z) * 0.5
	var ext := Vector2(hx, hz).length()
	var cs := cos(rot)
	var sn := sin(rot)
	var edge := C_BUILDING_EDGE.lerp(col, 0.4)
	var m := _mpp()
	var a := _w2t(c - Vector2(ext, ext)).floor()
	var b := _w2t(c + Vector2(ext, ext)).ceil()
	for ty in range(maxi(int(a.y), 0), mini(int(b.y) + 1, _tex_px)):
		for tx in range(maxi(int(a.x), 0), mini(int(b.x) + 1, _tex_px)):
			var d := _t2w(Vector2(tx + 0.5, ty + 0.5)) - c
			# Inverse of Basis(UP, rot) on the XZ plane.
			var lx := absf(d.x * cs - d.y * sn)
			var lz := absf(d.x * sn + d.y * cs)
			if lx <= hx and lz <= hz:
				var on_edge := lx > hx - m or lz > hz - m
				img.set_pixel(tx, ty, edge if on_edge else col)


# ---------------------------------------------------------------- live data

func _extract_color(state: String) -> Color:
	match state:
		"open":
			return C_EX_OPEN
		"calling":
			return C_EX_CALLING.lerp(Color.WHITE, 0.5 * (0.5 + 0.5 * sin(_time * 8.0)))
		"closing":
			return C_EX_CLOSING.lerp(Color.WHITE, 0.45 * (0.5 + 0.5 * sin(_time * 7.0)))
		"closed":
			return C_EX_CLOSED
		"locked":
			return C_EX_LOCKED
		_:
			return C_EX_IDLE


## Collects every live blip as {"pos": Vector2 world xz, "kind": String, ...}.
## `limit_to_scanner` applies the scanner ranges (always true for enemies).
func _blips(full: bool) -> Array:
	return _scan_blips(full, false)


## Rebuilds the container position cache when the group changed size (or every
## second, to catch swaps and moved containers).
func _refresh_containers() -> void:
	var now := Time.get_ticks_msec()
	var count := get_tree().get_node_count_in_group("loot_containers") if is_inside_tree() else 0
	if count == _cont_count and now - _cont_ms < CONTAINER_REBUILD_MS:
		return
	_cont_count = count
	_cont_ms = now
	_cont_nodes = []
	var pos := PackedVector2Array()
	for n in _group("loot_containers"):
		var p: Variant = _node_xz(n)
		if p != null:
			_cont_nodes.append(n)
			pos.append(p)
	_cont_pos = pos


## `fast` uses the cached container positions (corner map only). Every blip
## carries its source "node" so the corner map can follow it between scans.
func _scan_blips(full: bool, fast: bool) -> Array:
	var out: Array = []
	var pp := _player_pos()
	var sm := _scanner_mult()
	var me := _player()
	for n in _group("pickups"):
		var p: Variant = _node_xz(n)
		if p != null and (full or pp.distance_to(p) < CORNER_RADIUS_M * 1.5):
			out.append({"pos": p, "kind": "pickup", "node": n})
	if fast:
		_refresh_containers()
		var r2 := CONTAINER_RANGE * CONTAINER_RANGE
		for i in _cont_pos.size():
			if pp.distance_squared_to(_cont_pos[i]) > r2:
				continue
			var n: Variant = _cont_nodes[i]
			var p: Variant = _node_xz(n)
			if p != null and pp.distance_to(p) <= CONTAINER_RANGE:
				out.append({"pos": p, "kind": "container", "searched": bool(_prop(n, "is_searched", false)), "node": n})
	else:
		for n in _group("loot_containers"):
			var p: Variant = _node_xz(n)
			if p != null and pp.distance_to(p) <= CONTAINER_RANGE:
				out.append({"pos": p, "kind": "container", "searched": bool(_prop(n, "is_searched", false)), "node": n})
	for n in _group("locked_crates"):
		var p: Variant = _node_xz(n)
		if p != null and not bool(_prop(n, "carried", false)) and (full or pp.distance_to(p) <= CRATE_RANGE):
			out.append({"pos": p, "kind": "crate", "node": n})
	# Treasure (loot thread): mapped dig sites always, locked rooms nearby.
	for n in _group("dig_sites"):
		var p: Variant = _node_xz(n)
		if p != null and bool(_prop(n, "map_item", "") != "") and not bool(_prop(n, "is_dug", false)):
			out.append({"pos": p, "kind": "dig", "node": n, "col": Loot.tier_color(int(_prop(n, "tier", 2)))})
	for n in _group("locked_rooms"):
		var p: Variant = _node_xz(n)
		if p != null and not bool(_prop(n, "is_open", false)) and (full or pp.distance_to(p) <= CRATE_RANGE):
			out.append({"pos": p, "kind": "room", "node": n, "col": Loot.tier_color(int(_prop(n, "tier", 1)))})
	for n in _group("wrecks"):
		var p: Variant = _node_xz(n)
		if p == null or n == me:
			continue
		var sal: Variant = _prop(n, "salvage", [])
		var stashed: Variant = _prop(n, "stash", [])  # Tyler 12/18: loot stashed in a wreck
		var has_loot := (sal is Array and not (sal as Array).is_empty()) or int(_prop(n, "salvage_scrap", 0)) > 0 or (stashed is Array and not (stashed as Array).is_empty())
		if has_loot and (n as Node).is_in_group(WreckRecovery.GROUP):
			out.append({"pos": p, "kind": "my_wreck", "node": n})  # C57: always on the map, any range
		elif has_loot:
			out.append({"pos": p, "kind": "wreck", "node": n})
	for n in _group("enemies"):
		var p: Variant = _node_xz(n)
		if p == null or n == me or bool(_prop(n, "dead", false)) or (n as Node).is_in_group("rivals"):
			continue
		if pp.distance_to(p) <= SCANNER_RANGE * sm or CoreAbility.is_pinged(n):  # abilities: Echo Ping
			out.append({"pos": p, "kind": "enemy", "node": n})
	for n in _group("rivals"):
		var p: Variant = _node_xz(n)
		if p == null or n == me or bool(_prop(n, "dead", false)):
			continue
		if pp.distance_to(p) <= RIVAL_RANGE * sm or bool(_prop(n, "revealed", false)) or CoreAbility.is_pinged(n):  # abilities: Echo Ping
			out.append({"pos": p, "kind": "rival", "node": n})
	return out


func _raid_clock() -> RaidClock:
	var rc: Variant = _wget("raid_clock", null)
	return rc as RaidClock if is_instance_valid(rc) and rc is RaidClock else null


## Corner-map views of _blips(false) / _extracts(): the sets are rescanned every
## CACHE_INTERVAL_MS, but each marker's position is re-read every call.
func _refresh_caches() -> void:
	var now := Time.get_ticks_msec()
	if now - _cache_ms < CACHE_INTERVAL_MS:
		return
	_cache_ms = now
	_blip_cache = _scan_blips(false, true)
	_ext_cache = _extracts()
	var pp := _player_pos()
	var zone := _player_zone(pp)
	var zname := String(MapDB.zone(map_id, zone).get("name", zone.capitalize())).to_upper()
	if zname != _zone_name or (zone == "red") != _zone_is_red:
		_zone_name = zname
		_zone_is_red = zone == "red"
		if _chrome:
			_chrome.queue_redraw()


func _live_blips() -> Array:
	_refresh_caches()
	var out: Array = []
	for b in _blip_cache:
		var p: Variant = _node_xz(b["node"])
		if p == null:
			continue
		b["pos"] = p
		out.append(b)
	return out


func _live_extracts() -> Array:
	_refresh_caches()
	var out: Array = []
	for e in _ext_cache:
		var p: Variant = _node_xz(e["node"])
		if p == null:
			continue
		e["pos"] = p
		out.append(e)
	return out


func _extracts() -> Array:
	var out: Array = []
	var rc := _raid_clock()
	for n in _group("extracts"):
		var p: Variant = _node_xz(n)
		if p == null:
			continue
		var st := String(_prop(n, "state", "open"))
		var cin := float(_prop(n, "closes_in", -1.0))
		if st == "open" and cin >= 0.0:
			st = "closing"  # raid clock
		out.append({"node": n, "pos": p, "pinned": n == pinned, "state": st, "closes_in": cin, "dark_at": rc.close_at(n) if rc != null else -1.0,  # C121
			"name": String(_prop(n, "display_name", "Extract")),
			"timer": float(_prop(n, "timer", 0.0)), "late": n.has_method("too_late") and bool(n.call("too_late")), "mode": String(_prop(n, "mode", "fixed")),
			"lock": String(n.call("lock_label")) if st == "locked" and n.has_method("lock_label") else "",
			"kind": String(_prop(n, "kind", ""))})  # Tyler 12/16: "crate" = crate lift (own icon)
	return out


## C103 (H49): one shape per marker class, so the map reads without colour:
## enemy = dot, rival = triangle, wreck = X, your wreck = ringed X,
## container = small square, loose part = small diamond, dig site = star,
## locked room = keyhole box, locked crate = hexagon with a lock bar.
func _draw_blip(c: CanvasItem, at: Vector2, b: Dictionary, s: float) -> void:
	match String(b["kind"]):
		"enemy":
			c.draw_circle(at, 3.6 * s, Color(0, 0, 0, 0.6))
			c.draw_circle(at, 2.8 * s, C_ENEMY)
		"rival":
			var r := 5.0 * s
			var pts := PackedVector2Array([at + Vector2(0, -r), at + Vector2(r * 0.9, r * 0.7), at + Vector2(-r * 0.9, r * 0.7)])
			c.draw_colored_polygon(pts, C_RIVAL)
			pts.append(pts[0])
			c.draw_polyline(pts, Color(0, 0, 0, 0.7), 1.0)
		"wreck":
			var r := 3.2 * s
			c.draw_line(at + Vector2(-r, -r), at + Vector2(r, r), C_WRECK, 2.0)
			c.draw_line(at + Vector2(-r, r), at + Vector2(r, -r), C_WRECK, 2.0)
		"my_wreck":  # C57: cyan ring with a cross
			var r := 5.0 * s
			c.draw_circle(at, r + 1.5, Color(0, 0, 0, 0.7))
			c.draw_arc(at, r, 0, TAU, 20, C_MY_WRECK, 2.0)
			c.draw_line(at + Vector2(-r, -r) * 0.55, at + Vector2(r, r) * 0.55, C_MY_WRECK, 2.2)
			c.draw_line(at + Vector2(-r, r) * 0.55, at + Vector2(r, -r) * 0.55, C_MY_WRECK, 2.2)
			var pulse := fmod(_time * 0.8, 1.0)
			c.draw_arc(at, r + pulse * 8.0 * s, 0, TAU, 24, Color(C_MY_WRECK, 1.0 - pulse), 1.2)
		"container":
			var r := 2.2 * s
			c.draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), C_SEARCHED if b.get("searched", false) else C_CONTAINER)
		"pickup":
			var r := 3.0 * s
			var pts := PackedVector2Array([at + Vector2(0, -r), at + Vector2(r, 0), at + Vector2(0, r), at + Vector2(-r, 0)])
			c.draw_colored_polygon(pts, C_PICKUP)
		"dig":
			var col: Color = b.get("col", Color.RED)
			var pts := _star(at, 5.0 * s, 2.0 * s)
			c.draw_colored_polygon(pts, col)
			pts.append(pts[0])
			c.draw_polyline(pts, Color(0, 0, 0, 0.8), 1.0)
		"room":
			var r := 3.6 * s
			var col: Color = b.get("col", Color.WHITE)
			c.draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), Color(0, 0, 0, 0.7))
			c.draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), col, false, 2.0)
			c.draw_circle(at + Vector2(0, -r * 0.2), r * 0.35, col)
		"crate":
			var r := 4.6 * s
			var hex := PackedVector2Array()
			for k in 6:
				hex.append(at + Vector2.from_angle(PI / 6.0 + k * PI / 3.0) * r)
			c.draw_colored_polygon(hex, Color(0, 0, 0, 0.75))
			var inner := PackedVector2Array()
			for k in 6:
				inner.append(at + Vector2.from_angle(PI / 6.0 + k * PI / 3.0) * r * 0.72)
			c.draw_colored_polygon(inner, C_CRATE)
			c.draw_line(at + Vector2(-r * 0.4, 0), at + Vector2(r * 0.4, 0), Color(0, 0, 0, 0.85), 1.5)


static func _star(at: Vector2, outer: float, inner: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for k in 8:
		var rr := outer if k % 2 == 0 else inner
		pts.append(at + Vector2.from_angle(-PI * 0.5 + k * PI / 4.0) * rr)
	return pts


func _bearing(c: CanvasItem, from: Vector2, at: Vector2) -> void:
	if from.distance_to(at) > 20:
		c.draw_dashed_line(from, at, PIN_COLOR, 2.5, 7.0, true, true)
	c.draw_arc(at, 12, 0, TAU, 32, PIN_COLOR, 2.5, true)


func _draw_extract(c: CanvasItem, at: Vector2, e: Dictionary, s: float) -> void:
	var col := _extract_color(String(e["state"]))
	var r := 6.0 * s
	if String(e.get("kind", "")) == "crate" and e["state"] != "closed":
		_draw_crate_lift(c, at, String(e["state"]) == "open", s)
		return
	if e["state"] == "calling":
		var ring := fmod(_time * 1.2, 1.0)
		c.draw_arc(at, r + ring * 10.0 * s, 0, TAU, 24, Color(col, 1.0 - ring), 1.5)
	c.draw_circle(at, r + 1.5, Color(0, 0, 0, 0.6))
	c.draw_arc(at, r, 0, TAU, 20, col, 2.0)
	if e["state"] == "closed":  # raid clock: dark beacon, crossed out
		c.draw_line(at + Vector2(-r * 0.6, -r * 0.6), at + Vector2(r * 0.6, r * 0.6), col, 2.0)
		c.draw_line(at + Vector2(-r * 0.6, r * 0.6), at + Vector2(r * 0.6, -r * 0.6), col, 2.0)
		return
	if e["state"] == "closing":
		var ring := fmod(_time * 1.6, 1.0)
		c.draw_arc(at, r + (1.0 - ring) * 9.0 * s, 0, TAU, 24, Color(col, ring), 1.5)
	# C103: the glyph inside the ring says the state, not just the colour.
	match String(e["state"]):
		"idle":  # Red Yard call-in lift: an up chevron
			c.draw_polyline(PackedVector2Array([at + Vector2(-r * 0.5, r * 0.25), at + Vector2(0, -r * 0.35), at + Vector2(r * 0.5, r * 0.25)]), col, 2.0)
		"locked":  # hack / toll / crate-only: a padlock
			c.draw_arc(at + Vector2(0, -r * 0.1), r * 0.3, PI, TAU, 8, col, 1.5)
			c.draw_rect(Rect2(at + Vector2(-r * 0.42, -r * 0.1), Vector2(r * 0.84, r * 0.6)), col)
		"calling":  # flare up: a filled dot
			c.draw_circle(at, r * 0.4, col)
		_:
			c.draw_line(at + Vector2(0, -r * 0.55), at + Vector2(0, r * 0.55), col, 2.0)
			c.draw_line(at + Vector2(-r * 0.55, 0), at + Vector2(r * 0.55, 0), col, 2.0)


## Tyler 12/16: crate lift pad: a violet crate with strapping and an up arrow.
const C_CRATE_LIFT := Color(0.85, 0.45, 1.0)


func _draw_crate_lift(c: CanvasItem, at: Vector2, lifting: bool, s: float) -> void:
	var r := 7.0 * s
	var col := C_CRATE_LIFT.lerp(Color.WHITE, 0.4 * (0.5 + 0.5 * sin(_time * 8.0))) if lifting else C_CRATE_LIFT
	c.draw_rect(Rect2(at - Vector2(r, r) - Vector2(2, 2), Vector2(r, r) * 2.0 + Vector2(4, 4)), Color(0, 0, 0, 0.65))
	c.draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), Color(col, 0.35))
	c.draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), col, false, 2.0)
	c.draw_line(at + Vector2(-r, 0), at + Vector2(r, 0), col, 1.5)
	var tip := at + Vector2(0, -r * 0.8)
	c.draw_line(at + Vector2(0, r * 0.7), tip, Color.WHITE, 2.0)
	c.draw_line(tip, tip + Vector2(-r * 0.4, r * 0.4), Color.WHITE, 2.0)
	c.draw_line(tip, tip + Vector2(r * 0.4, r * 0.4), Color.WHITE, 2.0)


func _draw_player_arrow(c: CanvasItem, at: Vector2, angle: float, s: float) -> void:
	var pts := PackedVector2Array([Vector2(0, -9), Vector2(6, 6), Vector2(0, 3), Vector2(-6, 6)])
	var t := Transform2D(angle, Vector2(s, s), 0.0, at)
	var tp := t * pts
	c.draw_colored_polygon(tp, C_PLAYER)
	tp.append(tp[0])
	c.draw_polyline(tp, Color(0, 0, 0, 0.9), 1.5)


func _text(c: CanvasItem, pos: Vector2, s: String, size: int, col: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0) -> void:
	if _font == null:
		return
	size = UiFont.size(size)  # C125: "90m" / zone name were 11-12 px
	c.draw_string_outline(_font, pos, s, align, width, size, 4, Color(0, 0, 0, 0.9))
	c.draw_string(_font, pos, s, align, width, size, col)


# ---------------------------------------------------------------- corner map

func _draw_corner(c: Control) -> void:
	var sz := c.size
	var centre := sz * 0.5
	var ppm := (sz.x * 0.5) / CORNER_RADIUS_M
	var yaw := _player_yaw()
	var pp := _player_pos()
	var sm := _scanner_mult()

	c.draw_rect(Rect2(Vector2.ZERO, sz), C_BG)
	if _tex:
		var k := ppm * _mpp()
		var xf := Transform2D(yaw, Vector2(k, k), 0.0, centre) * Transform2D(0.0, -_w2t(pp))
		c.draw_set_transform_matrix(xf)
		c.draw_texture(_tex, Vector2.ZERO, Color(1, 1, 1, 0.95))
		c.draw_set_transform_matrix(Transform2D.IDENTITY)

	_draw_hot_zone(c, func(wp: Vector2) -> Vector2: return centre + world_to_minimap(wp - pp, yaw, ppm), ppm, Rect2(Vector2(6, 6), sz - Vector2(12, 12)), false)  # Tyler 12/18

	# Scanner range ring + sweep.
	var scan_r := SCANNER_RANGE * sm * ppm
	c.draw_arc(centre, scan_r, 0, TAU, 48, Color(C_CYAN, 0.25), 1.0)
	var sweep := fmod(_time / SWEEP_PERIOD, 1.0) * TAU - PI * 0.5
	for i in 10:
		var a0 := sweep - i * 0.06
		var a1 := a0 - 0.06
		var wedge := PackedVector2Array([centre, centre + Vector2.from_angle(a0) * scan_r, centre + Vector2.from_angle(a1) * scan_r])
		c.draw_colored_polygon(wedge, Color(C_CYAN, 0.11 * (1.0 - i / 10.0)))
	c.draw_line(centre, centre + Vector2.from_angle(sweep) * scan_r, Color(C_CYAN, 0.6), 1.5)

	for e in _live_extracts():
		var at := centre + world_to_minimap(e["pos"] - pp, yaw, ppm)
		var inside := Rect2(Vector2(6, 6), sz - Vector2(12, 12))
		if not inside.has_point(at):
			# Pin off-map extracts to the rim so the player can steer to them.
			at = _clamp_to_rect(centre, at, inside)
		if e.get("pinned", false):
			_bearing(c, centre, at)
		_draw_extract(c, at, e, 0.8)
	_draw_events(c, func(wp: Vector2) -> Vector2: return centre + world_to_minimap(wp - pp, yaw, ppm), ppm, Rect2(Vector2(6, 6), sz - Vector2(12, 12)), false)  # events:

	var flicker := sm < 0.7
	var rng_seed := int(_time * 12.0)
	for b in _live_blips():
		if flicker and (hash(rng_seed + int(b["pos"].x * 7.0)) % 5 == 0):
			continue  # storm interference drops blips
		var at := centre + world_to_minimap(b["pos"] - pp, yaw, ppm)
		if b["kind"] == "my_wreck":  # C57: pinned to the rim like an exit
			at = _clamp_to_rect(centre, at, Rect2(Vector2(6, 6), sz - Vector2(12, 12)))
		_draw_blip(c, at, b, 1.0)

	_draw_player_arrow(c, centre, 0.0, 1.15)

	if flicker:
		_draw_noise(c, sz, 1.0 - sm / 0.7)

	# North marker on the rim.
	var north := Vector2(0, -1).rotated(yaw)
	var npos := _clamp_to_rect(centre, centre + north * sz.x, Rect2(Vector2(10, 12), sz - Vector2(20, 24)))
	c.draw_circle(npos, 8.0, Color(0, 0, 0, 0.75))
	_text(c, npos + Vector2(-5, 5), "N", 14, Color(1.0, 0.85, 0.4))

	# Frame, ticks and labels: static, so they live on the Chrome child and are
	# redrawn only when the zone or size changes. Other canvases draw them inline.
	if c != _corner or _chrome == null:
		_draw_corner_chrome(c)


## The static top layer of the corner map: frame, corner ticks, zone name and
## range label. Draws from the cached zone (refreshed with the blip scan).
func _draw_corner_chrome(c: Control) -> void:
	var sz := c.size
	c.draw_rect(Rect2(Vector2(1, 1), sz - Vector2(2, 2)), C_FRAME, false, 2.0)
	var t := 14.0
	for corner in [Vector2.ZERO, Vector2(sz.x, 0), Vector2(0, sz.y), sz]:
		var dx := t if corner.x == 0 else -t
		var dy := t if corner.y == 0 else -t
		c.draw_line(corner, corner + Vector2(dx, 0), C_CYAN, 4.0)
		c.draw_line(corner, corner + Vector2(0, dy), C_CYAN, 4.0)
	if _zone_name == "":
		var zone := _player_zone(_player_pos())
		_zone_name = String(MapDB.zone(map_id, zone).get("name", zone.capitalize())).to_upper()
		_zone_is_red = zone == "red"
	_text(c, Vector2(8, sz.y - 8), _zone_name, 12, C_WALL if _zone_is_red else C_GREEN)
	_text(c, Vector2(0, sz.y - 8), "%dm" % int(CORNER_RADIUS_M), 11, Color(C_CYAN, 0.8), HORIZONTAL_ALIGNMENT_RIGHT, sz.x - 8)


# Tyler 12/18 ("hot zones should be marked on the map"): while the yard is
# HOT, a translucent orange disc where the alert came from
# (EnemyDirector.hot_zone_area), with a label. On the corner map an off-map
# hot zone pins a small tag to the rim, like an exit.
const C_HOT := Color(1.0, 0.42, 0.12)


## The live HOT ZONE ({"pos": Vector2, "radius": m}) or {} while cold.
func hot_zone_area() -> Dictionary:
	var d: Variant = _wget("director", null)
	if d is Object and is_instance_valid(d) and (d as Object).has_method("hot_zone_area"):
		var a: Variant = d.call("hot_zone_area")
		if a is Dictionary:
			return a
	return {}


func _draw_hot_zone(c: CanvasItem, to_screen: Callable, ppm: float, clip: Rect2, full: bool) -> void:
	var hz := hot_zone_area()
	if hz.is_empty():
		return
	var at: Vector2 = to_screen.call(hz["pos"])
	var r := float(hz["radius"]) * ppm
	var pulse := 0.6 if A11y.steady() else 0.5 + 0.5 * sin(_time * 3.0)
	c.draw_circle(at, r, Color(C_HOT, 0.10 + 0.06 * pulse))
	c.draw_arc(at, r, 0, TAU, 48, Color(C_HOT, 0.75), 2.0)
	c.draw_arc(at, r - 3.0, 0, TAU, 48, Color(C_HOT, 0.25 + 0.2 * pulse), 1.0)
	if full:
		_text(c, at + Vector2(-90, -r - 6.0), "HOT ZONE", 14, C_HOT, HORIZONTAL_ALIGNMENT_CENTER, 180)
		return
	var tag := at
	if not clip.grow(-10.0).has_point(at):
		var centre := clip.get_center()
		if centre.distance_to(at) <= r:
			return  # we are inside it: the disc already fills the map
		tag = _clamp_to_rect(centre, at, clip.grow(-10.0))
	c.draw_circle(tag, 9.0, Color(0, 0, 0, 0.7))
	c.draw_arc(tag, 9.0, 0, TAU, 20, C_HOT, 2.0)
	# a small flame: the HOT ZONE glyph
	c.draw_colored_polygon(PackedVector2Array([tag + Vector2(0, -6), tag + Vector2(4.5, 3), tag + Vector2(0, 5.5), tag + Vector2(-4.5, 3)]), C_HOT)
	c.draw_circle(tag + Vector2(0, 2.2), 2.0, Color(1.0, 0.85, 0.3))


# events: raid event markers (scripts/events/raid_events.gd draws them)
func _draw_events(c: CanvasItem, to_screen: Callable, ppm: float, clip: Rect2, full: bool) -> void:
	var ev: Variant = _wget("events", null)
	if ev is Object and is_instance_valid(ev) and ev.has_method("draw_minimap"):
		ev.draw_minimap(c, to_screen, ppm, clip, full)


static func _clamp_to_rect(from: Vector2, to: Vector2, r: Rect2) -> Vector2:
	if r.has_point(to):
		return to
	var d := to - from
	var t := 1.0
	if d.x > 0.0:
		t = minf(t, (r.end.x - from.x) / d.x)
	elif d.x < 0.0:
		t = minf(t, (r.position.x - from.x) / d.x)
	if d.y > 0.0:
		t = minf(t, (r.end.y - from.y) / d.y)
	elif d.y < 0.0:
		t = minf(t, (r.position.y - from.y) / d.y)
	return from + d * maxf(t, 0.0)


func _draw_noise(c: CanvasItem, sz: Vector2, amount: float) -> void:
	var n := int(6 + amount * 22)
	var base := int(_time * 20.0)
	for i in n:
		var h := hash(base * 131 + i * 17)
		var y := float(h % 1000) / 1000.0 * sz.y
		var w := float((h >> 10) % 1000) / 1000.0 * sz.x * 0.6 + 10.0
		var x := float((h >> 20) % 1000) / 1000.0 * (sz.x - w)
		c.draw_rect(Rect2(x, y, w, 1.0 + float(h % 3)), Color(0.8, 1.0, 1.0, 0.08 + 0.25 * amount))
	_text(c, Vector2(0, 26), "SIGNAL DEGRADED", 11, Color(1.0, 0.6, 0.3, 0.6 + 0.4 * sin(_time * 9.0)), HORIZONTAL_ALIGNMENT_CENTER, sz.x)


# ---------------------------------------------------------------- full map

func _draw_full(c: Control) -> void:
	var vs := c.size
	c.draw_rect(Rect2(Vector2.ZERO, vs), Color(0, 0.02, 0.03, 0.55))
	var panel := Rect2(vs * 0.1, vs * 0.8)
	c.draw_rect(panel, Color(0.01, 0.04, 0.05, 0.92))
	c.draw_rect(panel, C_FRAME, false, 2.0)

	var legend_w := 240.0
	var map_side := minf(panel.size.x - legend_w - 90.0, panel.size.y - 64.0)
	var map_rect := Rect2(panel.position + Vector2(24, 44), Vector2(map_side, map_side))
	var ppm := map_side / (half_size * 2.0)
	var to_screen := func(w: Vector2) -> Vector2:
		return map_rect.position + (w + Vector2(half_size, half_size)) * ppm

	var mname := String(MapDB.get_map(map_id).get("name", map_id.capitalize()))
	_text(c, panel.position + Vector2(24, 30), "TACTICAL MAP  //  %s" % mname.to_upper(), 20, C_CYAN)
	_text(c, panel.position + Vector2(0, 30), ("[B] cycle exit   /   " + (pinned.display_name if is_instance_valid(pinned) else "Nearest") + "       [M] close"), 16, Color(0.8, 0.8, 0.8), HORIZONTAL_ALIGNMENT_RIGHT, panel.size.x - 24)

	if _tex:
		c.draw_texture_rect(_tex, map_rect, false)
	c.draw_rect(map_rect, Color(C_CYAN, 0.6), false, 1.5)
	# Grid labels every 80 m.
	var g := -half_size
	while g <= half_size + 0.1:
		var sx: Vector2 = to_screen.call(Vector2(g, -half_size))
		var sy: Vector2 = to_screen.call(Vector2(-half_size, g))
		c.draw_line(sx, sx + Vector2(0, -4), Color(C_CYAN, 0.5), 1.0)
		c.draw_line(sy, sy + Vector2(-4, 0), Color(C_CYAN, 0.5), 1.0)
		g += 80.0

	if _red_bounds.size != Vector2.ZERO:
		var rz: Vector2 = to_screen.call(_red_bounds.position)
		_text(c, rz + Vector2(6, 16), "RED YARD  //  PVP", 13, Color(C_WALL, 0.9))

	# Only district names and the drop zone; props (cranes, stacks) clutter.
	var district_names: Array = []
	for dd in MapDB.get_map(map_id).get("districts", []):
		district_names.append(String(dd.get("name", "")).to_upper())
	district_names.append("DROP ZONE")
	for l in _arr("landmarks"):
		if l is Dictionary and l.get("pos") is Vector3 and (district_names.size() <= 1 or district_names.has(String(l.get("name", "")).to_upper())):
			var at: Vector2 = to_screen.call(_xz(l["pos"]))
			var red := String(l.get("zone", "outer")) == "red"
			_text(c, at + Vector2(-100, 4), String(l.get("name", "")).to_upper(), 13,
				Color(1.0, 0.7, 0.65) if red else Color(0.85, 1.0, 0.9, 0.9), HORIZONTAL_ALIGNMENT_CENTER, 200)

	_draw_hot_zone(c, to_screen, ppm, map_rect, true)  # Tyler 12/18
	var pp := _player_pos()
	var sm := _scanner_mult()
	var me: Vector2 = to_screen.call(pp)
	c.draw_arc(me, SCANNER_RANGE * sm * ppm, 0, TAU, 48, Color(C_CYAN, 0.35), 1.0)
	for b in _blips(true):
		_draw_blip(c, to_screen.call(b["pos"]), b, 0.9)
		if b["kind"] == "my_wreck":  # C57
			_text(c, to_screen.call(b["pos"]) + Vector2(10, -6), "YOUR WRECK", 13, C_MY_WRECK)

	var ex_lines: Array = []
	for e in _extracts():
		var at: Vector2 = to_screen.call(e["pos"])
		if e.get("pinned", false):
			_bearing(c, me, at)
		_draw_extract(c, at, e, 1.0)
		var ename := String(e["name"])
		if String(e.get("kind", "")) == "crate":  # Tyler 12/16
			ename = "CRATE LIFT · " + ename
		if float(e.get("dark_at", -1.0)) >= 0.0 and String(e["state"]) != "closed":  # C121: close time on the marker
			ename += " · dark at %s" % RaidClock.fmt(float(e["dark_at"]))
		if at.x > map_rect.end.x - 90.0:
			_text(c, at + Vector2(-210, -8), ename, 13, _extract_color(String(e["state"])), HORIZONTAL_ALIGNMENT_RIGHT, 200)
		else:
			_text(c, at + Vector2(10, -6), ename, 13, _extract_color(String(e["state"])))
		ex_lines.append(e)

	_draw_events(c, to_screen, ppm, map_rect, true)  # events:

	# Player arrow: north-up, so the arrow angle is the forward direction.
	_draw_player_arrow(c, me, -_player_yaw(), 1.2)

	# Side panel: legend, extracts, conditions.
	var x := map_rect.end.x + 60.0
	var y := map_rect.position.y + 4.0
	var side_w := panel.end.x - x - 24.0
	y = _draw_legend(c, Vector2(x, y), side_w)
	y += 10.0

	_text(c, Vector2(x, y + 12), "EXTRACTS", 15, C_CYAN)
	var rc := _raid_clock()
	if rc != null:  # raid clock: time left beside the header
		var rcol := C_ENEMY if rc.remaining <= rc.final_warning_seconds or rc.outer_open_count() == 0 else C_CYAN
		_text(c, Vector2(x, y + 12), "RAID %s" % RaidClock.fmt(rc.remaining), 15, rcol, HORIZONTAL_ALIGNMENT_RIGHT, minf(side_w, 300.0))
	y += 24.0
	if ex_lines.is_empty():
		_text(c, Vector2(x, y + 12), "none detected", 13, Color(0.7, 0.7, 0.7))
		y += 20.0
	for e in ex_lines:
		var st := String(e["state"])
		var label := "OPEN"
		if st == "calling":
			label = "CALLED %ds" % ceili(float(e["timer"]))
		elif st == "open" and String(e["mode"]) == "call_in":
			label = "OPEN %ds" % ceili(float(e["timer"]))
		elif st == "idle":
			label = "TOO LATE" if e.get("late", false) else "CALL IN"
		elif st == "closing":
			label = "CLOSES %s" % RaidClock.fmt(float(e["closes_in"]))
		elif st == "closed":
			label = "DARK"
		elif String(e.get("kind", "")) == "crate":  # Tyler 12/16: crate lift
			label = "CRATE LIFT" + (" · LIFTING" if st == "open" else "")
		elif st == "locked":  # C47: special exit
			label = String(e.get("lock", "LOCKED")) + ("" if float(e["closes_in"]) < 0.0 else " · CLOSES %s" % RaidClock.fmt(float(e["closes_in"])))
		_text(c, Vector2(x, y + 12), String(e["name"]), 13, Color(0.9, 0.95, 0.95))
		_text(c, Vector2(x, y + 12), label, 13, _extract_color(st), HORIZONTAL_ALIGNMENT_RIGHT, minf(side_w, 300.0))
		y += 20.0
		var dl := dark_line(e, rc)  # C121 (playtest 2, RAID-4): when each beacon goes dark
		if dl != "":
			_text(c, Vector2(x + 10, y + 9), dl, 11, Color(C_EX_CALLING, 0.9) if st == "closing" else Color(0.7, 0.78, 0.8))
			y += 15.0
	y += 10.0

	_text(c, Vector2(x, y + 12), "CONDITIONS", 15, C_CYAN)
	y += 24.0
	var w: Variant = _wget("weather", null)
	if w is Object and is_instance_valid(w):
		var wname: Variant = w.get("display_name")
		_text(c, Vector2(x, y + 12), "Weather: %s" % (String(wname) if wname != null else "?"), 13, Color(0.9, 0.95, 0.95))
		y += 20.0
		var hr: Variant = w.get("hour")
		if hr != null:
			var h := fposmod(float(hr), 24.0)
			_text(c, Vector2(x, y + 12), "Time of day: %02d:%02d" % [int(h), int(fmod(h, 1.0) * 60.0)], 13, Color(0.9, 0.95, 0.95))
			y += 20.0
	_text(c, Vector2(x, y + 12), "Scanner: %d m (%d%%)" % [int(SCANNER_RANGE * sm), int(round(sm * 100.0))], 13,
		Color(1.0, 0.6, 0.3) if sm < 0.7 else Color(0.9, 0.95, 0.95))
	y += 20.0
	var d: Variant = _wget("director", null)
	if d is Object and is_instance_valid(d):
		var al: Variant = d.get("alert")
		if al != null:
			var a := float(al)
			var acol := C_GREEN if a < 30.0 else (C_EX_CALLING if a < 70.0 else C_ENEMY)
			_text(c, Vector2(x, y + 12), "Alert: %d" % int(a), 13, acol)
			y += 20.0
	var zone := _player_zone(pp)
	_text(c, Vector2(x, y + 12), "You: %s  (%d, %d)" % [String(MapDB.zone(map_id, zone).get("name", zone)), int(pp.x), int(pp.y)], 13, C_PLAYER)


## C103 (H49 + playtest SMELTER-5 / REDYARD-12): every marker the maps can
## show, as [group, kind, label]. group "blip" draws with _draw_blip,
## "extract" with _draw_extract (kind = state), "event" with
## EventMarkers.draw_icon, "wall" is the Red Yard wall line.
func legend_rows() -> Array:
	var rows: Array = [
		["blip", "enemy", "Rogue bot (scanner)"], ["blip", "rival", "Rival pilot"],
		["blip", "wreck", "Wreck with salvage"], ["blip", "my_wreck", "Your lost bot (recover it)"],
		["blip", "container", "Container"], ["blip", "pickup", "Loose part"],
		["blip", "crate", "Locked crate (carry out)"], ["blip", "room", "Locked room (key)"],
		["blip", "dig", "Dig site (treasure map)"],
		["event", "terminal", "Hack terminal"], ["event", "uplink", "Courier Uplink (ship home)"],
		["event", "drop", "Last Lift / supply drop"],
		["extract", "open", "Extract (open)"], ["extract", "idle", "Red Yard lift (call in)"],
		["extract", "calling", "Extract called (hold out)"]]
	if _raid_clock() != null:
		rows.append(["extract", "closing", "Extract closing soon"])
		rows.append(["extract", "closed", "Extract dark (closed)"])
	rows.append(["extract", "locked", "Exit: hack / toll / crate lift"])
	rows.append(["wall", "wall", "Red Yard wall / one-way gate" if _one_way else "Red Yard wall / gate"])
	rows.append(["hot", "hot", "Hot zone (high alert pays more)"])  # Tyler 12/18
	return rows


## Two legend columns when the side panel is wide enough (it is at 16:9).
static func legend_columns(width: float) -> int:
	return 2 if width >= 420.0 else 1


## Height of the LEGEND block (header + rows) for a side panel `width` wide.
func legend_height(width: float) -> float:
	return 26.0 + ceili(legend_rows().size() / float(legend_columns(width))) * LEGEND_ROW_H


## Draws the LEGEND block at `at` in two columns when there is room; returns
## the y under it.
func _draw_legend(c: CanvasItem, at: Vector2, width: float) -> float:
	_text(c, at + Vector2(0, 12), "LEGEND", 15, C_CYAN)
	var rows := legend_rows()
	var cols := legend_columns(width)
	var col_w := width / cols
	var per_col := ceili(rows.size() / float(cols))
	var row_h := LEGEND_ROW_H
	var y0 := at.y + 26.0
	var txt := Color(0.9, 0.95, 0.95)
	for i in rows.size():
		var row: Array = rows[i]
		var p := Vector2(at.x + (i / per_col) * col_w, y0 + (i % per_col) * row_h)
		var ic := p + Vector2(8, 7)
		match String(row[0]):
			"blip":
				_draw_blip(c, ic, {"kind": row[1], "searched": false, "col": Color(1.0, 0.55, 0.1)}, 1.1)
			"extract":
				_draw_extract(c, ic, {"state": row[1]}, 0.8)
			"event":
				var ecol := Color(0.35, 0.9, 1.0)  # terminals take their type colour; the shape says "terminal"
				if row[1] == "uplink":
					ecol = Color(0.4, 0.85, 1.0)
				elif row[1] == "drop":
					ecol = Color(0.35, 1.0, 0.75)
				EventMarkers.draw_icon(c, ic, String(row[1]), ecol, _time, 0.9)
			"wall":
				c.draw_line(p + Vector2(0, 7), p + Vector2(16, 7), C_WALL, 3.0)
			"hot":
				c.draw_circle(ic, 7.0, Color(C_HOT, 0.25))
				c.draw_arc(ic, 7.0, 0, TAU, 20, C_HOT, 2.0)
		_text(c, p + Vector2(22, 12), String(row[2]), 13, txt)
	return y0 + per_col * row_h


## C121: the line under a beacon in the EXTRACTS list: "dark at RAID 15:00
## (in 5:12)", "" for exits the raid clock doesn't close or once it is dark.
static func dark_line(e: Dictionary, rc: RaidClock) -> String:
	var at := float(e.get("dark_at", -1.0))
	if rc == null or at < 0.0 or String(e.get("state", "")) == "closed":
		return ""
	return "dark at RAID %s (in %s)" % [RaidClock.fmt(at), RaidClock.fmt(maxf(0.0, rc.remaining - at))]


## The zone the run rules use (DeployWorld.run_zone: the Red Yard gate mouth
## is still the Outer Yard until you commit), so the map agrees with the HUD,
## the quit confirm and the death rule.
func _player_zone(pp: Vector2) -> String:
	if map_id == "":
		return "outer"
	var pos := Vector3(pp.x, 0, pp.y)
	if world and is_instance_valid(world) and world.has_method("run_zone"):
		return String(world.call("run_zone", pos))
	return MapDB.zone_at(map_id, pos)
