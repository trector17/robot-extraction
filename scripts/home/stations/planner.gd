class_name HomePlanner
extends Node3D
## Home BASE PLANNER (scripts/home/stations/planner.gd): a tablet on the
## north wall. E lifts the camera into an overhead view of the whole Base
## (the roof fades away); every decor socket shows as a glowing ring with
## its name and current item. Click a ring to cycle its options (right
## click goes back; "Empty" is one of them). Two rows of holo swatches pick
## the wall and floor colours. Everything persists through HomeBase.
## set_decor / set_theme and HomeDecor rebuilds the items in place.

signal planning_changed(on: bool)

## Which side of its ring a socket's label sits (-1 north / above, 1 south /
## below). Default: wall items above (toward the wall), floor items below.
const LABEL_SIDE := {"poster_west": 1, "plant_window": -1, "plant_ne": 1}
const VIEW_EYE := Vector3(0.0, 24.5, 24.25)
const VIEW_AT := Vector3(0.0, 0.0, 24.0)
const SWATCH_Y := 3.6
const SWATCH_X0 := -6.6
const WALL_ROW_Z := 16.3
const FLOOR_ROW_Z := 17.4

var slot: HomeStationSlot
var hub: Hub
var planning: bool = false
var markers: Node3D
var marker_clicks: Dictionary = {}     # socket -> HubClickable
var marker_labels: Dictionary = {}     # socket -> Label3D
var swatch_clicks: Array[HubClickable] = []
var screen_mat: StandardMaterial3D
var interact: HubInteractable
var _hidden: Array[Node3D] = []
var _ring_mats: Dictionary = {}
var _t: float = 0.0


static func build(p_slot: HomeStationSlot, _level: int) -> void:
	var p := HomePlanner.new()
	p.name = "Planner"
	p.slot = p_slot
	p.hub = p_slot.hub
	p_slot.content.add_child(p)


func _ready() -> void:
	_build_tablet()
	interact = HubInteractable.make("Plan your base (decorate)", start, 1.8)
	interact.position = Vector3(0, 1.0, 0.9)
	add_child(interact)
	HomeBase.events.changed.connect(_on_changed)


func _exit_tree() -> void:
	if HomeBase.events.changed.is_connected(_on_changed):
		HomeBase.events.changed.disconnect(_on_changed)
	if planning:
		_leave()


func _build_tablet() -> void:
	var cy := 1.5
	var cz := 0.06
	# Wall mount, rounded bezel, screen with a mini floor plan, a stylus in its clip.
	HomeKit.box(self, Vector3(0.3, 0.3, 0.04), Vector3(0, cy, 0.02), HomeKit.metal("dark"))
	HomeKit.box(self, Vector3(0.92, 0.64, 0.05), Vector3(0, cy, cz), HomeKit.paint(Color(0.1, 0.11, 0.13), 0.25), Vector3.ZERO, 0.025)
	screen_mat = StandardMaterial3D.new()
	screen_mat.albedo_texture = plan_texture()
	screen_mat.emission_enabled = true
	screen_mat.emission_texture = screen_mat.albedo_texture
	screen_mat.emission_energy_multiplier = 1.4
	var scr := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.82, 0.54)
	scr.mesh = q
	scr.position = Vector3(0, cy, cz + 0.027)
	scr.material_override = screen_mat
	add_child(scr)
	HomeKit.label(self, Vector3(0, cy + 0.36, cz + 0.03), "BASE PLANNER", Color(0.6, 0.95, 1.0), 28, 0.0016)
	HomeKit.sphere(self, 0.012, Vector3(0.38, cy - 0.29, cz + 0.03), HomeKit.glow(Color(0.3, 1.0, 0.5), 3.0))
	HomeKit.box(self, Vector3(0.06, 0.02, 0.03), Vector3(0.5, cy - 0.15, cz), HomeKit.metal("dark"))
	HomeKit.cyl(self, 0.008, 0.32, Vector3(0.5, cy - 0.02, cz + 0.015), HomeKit.chrome())
	HomeKit.cone(self, 0.008, 0.001, 0.03, Vector3(0.5, cy - 0.195, cz + 0.015), HomeKit.metal("dark"), Vector3(PI, 0, 0))
	# Cable down to a floor outlet.
	HomeKit.strut(self, Vector3(-0.3, cy - 0.32, 0.03), Vector3(-0.3, 0.15, 0.03), 0.015, HomeKit.rubber())
	HomeKit.box(self, Vector3(0.12, 0.12, 0.03), Vector3(-0.3, 0.12, 0.02), HomeKit.paint(Color(0.85, 0.85, 0.82), 0.5))
	var tab_click := HubClickable.make(self, Vector3(0.92, 0.64, 0.08), Vector3(0, cy, cz), "Base planner", func(_b: int, _p: Vector3) -> void: start())
	tab_click.enabled = true


## The tablet's screen: a tiny blueprint of the Base with the station bays.
static func plan_texture() -> ImageTexture:
	var w := 164
	var h := 108
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	img.fill(Color(0.04, 0.12, 0.2))
	for y in h:
		for x in w:
			if x % 12 == 0 or y % 12 == 0:
				img.set_pixel(x, y, Color(0.08, 0.2, 0.3))
	var rect: Rect2 = Hub.ZONES["base"]
	var sx := (w - 16) / rect.size.x
	var sz := (h - 16) / rect.size.y
	var to_px := func(p: Vector3) -> Vector2i:
		return Vector2i(8 + int((p.x - rect.position.x) * sx), 8 + int((p.z - rect.position.y) * sz))
	var line := Color(0.55, 0.9, 1.0)
	img.fill_rect(Rect2i(8, 8, w - 16, 2), line)
	img.fill_rect(Rect2i(8, h - 10, w - 16, 2), line)
	img.fill_rect(Rect2i(8, 8, 2, h - 16), line)
	img.fill_rect(Rect2i(w - 10, 8, 2, h - 16), line)
	for id in HomeQuarters.BAYS:
		var b: Dictionary = HomeQuarters.BAYS[id]
		var p: Vector2i = to_px.call(b["pos"])
		var sz3: Vector3 = b["size"]
		var r := Rect2i(p.x - int(sz3.x * sx / 2), p.y - int(sz3.z * sz / 2), maxi(3, int(sz3.x * sx)), maxi(3, int(sz3.z * sz)))
		img.fill_rect(r, Color(1.0, 0.7, 0.3))
	for id in HomeDecor.SOCKETS:
		var p2: Vector2i = to_px.call(HomeDecor.SOCKETS[id]["pos"])
		img.fill_rect(Rect2i(p2.x - 1, p2.y - 1, 3, 3), Color(0.4, 1.0, 0.6))
	return ImageTexture.create_from_image(img)


func _decor() -> HomeDecor:
	var n: Node = self
	while n and not (n is HomeQuarters):
		n = n.get_parent()
	return (n as HomeQuarters).decor if n else null


func _room() -> Node3D:
	var n: Node = self
	while n and not (n is HubBaseRoom):
		n = n.get_parent()
	return n as Node3D


# ---------------------------------------------------------------- planning
## E: overhead camera, roof hidden, sockets + swatches shown.
func start() -> void:
	if hub == null or (hub.is_focused() and hub.focus_owner != self):
		return
	planning = true
	_hide_roof(true)
	_build_markers()
	hub.focus_view(self, Hub.view(VIEW_EYE, VIEW_AT),
		"Click a ring to change it (right-click: back)   Click a swatch for walls / floor   W walls   F floor   Esc done", _on_exit, 1.0)
	planning_changed.emit(true)


func _on_exit() -> void:
	_leave()


func _leave() -> void:
	planning = false
	_hide_roof(false)
	if markers and is_instance_valid(markers):
		markers.queue_free()
	markers = null
	marker_clicks.clear()
	marker_labels.clear()
	swatch_clicks.clear()
	planning_changed.emit(false)


func _hide_roof(on: bool) -> void:
	if on:
		_hidden.clear()
		var room := _room()
		if room == null:
			return
		for c in room.get_children():
			if c is MeshInstance3D and (c as MeshInstance3D).position.y > 5.5 and (c as MeshInstance3D).visible:
				(c as MeshInstance3D).visible = false
				_hidden.append(c)
	else:
		for n in _hidden:
			if is_instance_valid(n):
				n.visible = true
		_hidden.clear()


func _build_markers() -> void:
	if markers and is_instance_valid(markers):
		markers.queue_free()
	markers = Node3D.new()
	markers.name = "PlanMarkers"
	markers.top_level = true
	add_child(markers)
	markers.global_transform = Transform3D.IDENTITY
	marker_clicks.clear()
	marker_labels.clear()
	for id in HomeDecor.SOCKETS:
		_add_marker(String(id))
	_build_swatches()


## Floor point in front of a socket (wall sockets project into the room).
static func marker_point(socket: String) -> Vector3:
	var s: Dictionary = HomeDecor.SOCKETS[socket]
	var p: Vector3 = s["pos"]
	var kind := String(s["kind"])
	if kind == "poster" or kind == "shelf":
		var fwd := Basis(Vector3.UP, float(s["rot"])) * Vector3(0, 0, 1)
		p += fwd * 0.9
	return Vector3(p.x, 0.0, p.z)


func _kind_color(kind: String) -> Color:
	return {"rug": Color(1.0, 0.6, 0.3), "poster": Color(0.5, 0.8, 1.0), "lamp": Color(1.0, 0.9, 0.4),
		"plant": Color(0.45, 1.0, 0.5), "shelf": Color(0.95, 0.5, 1.0)}.get(kind, Color.WHITE)


func _add_marker(id: String) -> void:
	var s: Dictionary = HomeDecor.SOCKETS[id]
	var kind := String(s["kind"])
	var p := marker_point(id)
	var col := _kind_color(kind)
	var m := Node3D.new()
	m.position = p
	markers.add_child(m)
	var mat: StandardMaterial3D = _ring_mats.get(kind)
	if mat == null:
		mat = HomeKit.own_glow(col, 2.5)
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ring_mats[kind] = mat
	var ring := HomeKit.torus(m, 0.42, 0.52, Vector3(0, 0.12, 0), mat)
	HomeKit.cyl(m, 0.42, 0.02, Vector3(0, 0.1, 0), HomeKit.holo(col, 0.12), Vector3.ZERO, 24)
	var side := -1.0 if kind == "poster" or kind == "shelf" else 1.0
	side = float(LABEL_SIDE.get(id, side))
	var lbl := HomeKit.label(m, Vector3(0, 0.3, 0.95 * side), "", col.lightened(0.3), 56, 0.0085, Vector3(-PI / 2, 0, 0))
	lbl.no_depth_test = true
	lbl.outline_size = 12
	marker_labels[id] = lbl
	var c := HubClickable.make(m, Vector3(1.2, 1.0, 1.2), Vector3(0, 0.5, 0), "", func(b: int, _p: Vector3) -> void:
		cycle_socket(id, -1 if b == MOUSE_BUTTON_RIGHT else 1))
	c.highlight = ring
	c.payload = id
	marker_clicks[id] = c
	_update_marker(id)


func _update_marker(id: String) -> void:
	var opt := HomeDecor.item(id)
	var s: Dictionary = HomeDecor.SOCKETS[id]
	if marker_labels.has(id):
		(marker_labels[id] as Label3D).text = "%s\n%s" % [String(s["label"]).to_upper(), HomeDecorItems.option_name(opt)]
	if marker_clicks.has(id):
		var opts := HomeDecor.options(id)
		var nxt := String(opts[posmod(opts.find(opt) + 1, opts.size())])
		(marker_clicks[id] as HubClickable).tooltip = "%s: %s  (click: %s)" % [String(s["label"]), HomeDecorItems.option_name(opt), HomeDecorItems.option_name(nxt)]


func _build_swatches() -> void:
	swatch_clicks.clear()
	_swatch_row("WALLS", HomeDecor.WALL_ORDER, HomeDecor.WALL_COLORS, WALL_ROW_Z, true)
	_swatch_row("FLOOR", HomeDecor.FLOOR_ORDER, HomeDecor.FLOOR_COLORS, FLOOR_ROW_Z, false)


func _swatch_row(title: String, order: Array[String], cols: Dictionary, z: float, is_wall: bool) -> void:
	var lbl := HomeKit.label(markers, Vector3(SWATCH_X0 - 0.1, SWATCH_Y, z), title, Color(0.8, 0.95, 1.0), 56, 0.0085, Vector3(-PI / 2, 0, 0))
	lbl.no_depth_test = true
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var cur := HomeDecor.wall() if is_wall else HomeDecor.floor_name()
	for i in order.size():
		var nm := order[i]
		var pos := Vector3(SWATCH_X0 + 0.45 + i * 0.85, SWATCH_Y, z)
		var tile := HomeKit.box(markers, Vector3(0.7, 0.05, 0.7), pos, HomeKit.own_glow(cols[nm], 0.5))
		HomeKit.box(markers, Vector3(0.78, 0.03, 0.78), pos - Vector3(0, 0.02, 0), HomeKit.glow(Color(1, 1, 1), 2.5) if nm == cur else HomeKit.metal("dark"))
		var c := HubClickable.make(markers, Vector3(0.78, 0.3, 0.78), pos, "%s: %s" % ["Walls" if is_wall else "Floor", nm.capitalize()],
			func(_b: int, _p: Vector3) -> void:
				if is_wall:
					HomeDecor.set_wall(nm)
				else:
					HomeDecor.set_floor(nm)
				_rebuild_swatches())
		c.highlight = tile
		c.payload = nm
		swatch_clicks.append(c)


func _rebuild_swatches() -> void:
	if not planning:
		return
	_build_markers()


## Cycles a socket's item (dir 1 next / -1 previous). Returns the new item.
func cycle_socket(id: String, dir: int = 1) -> String:
	var opt := HomeDecor.cycle(id, dir)
	_update_marker(id)
	if marker_clicks.has(id):
		var m := (marker_clicks[id] as Node3D).get_parent() as Node3D
		var pulse := m.create_tween()
		pulse.tween_property(m, "scale", Vector3(1.25, 1.25, 1.25), 0.08)
		pulse.tween_property(m, "scale", Vector3.ONE, 0.15)
	if hub:
		hub.announce("%s: %s" % [String(HomeDecor.SOCKETS[id]["label"]), HomeDecorItems.option_name(opt)], 1.6, HubUI.CYAN)
	return opt


func _on_changed() -> void:
	if planning:
		for id in marker_labels:
			_update_marker(String(id))


func _unhandled_input(event: InputEvent) -> void:
	if hub == null or hub.focus_owner != self or not (event is InputEventKey) or not event.pressed or event.is_echo():
		return
	var k := (event as InputEventKey).keycode
	if k == KEY_W:
		get_viewport().set_input_as_handled()
		var i := HomeDecor.WALL_ORDER.find(HomeDecor.wall())
		HomeDecor.set_wall(HomeDecor.WALL_ORDER[posmod(i + 1, HomeDecor.WALL_ORDER.size())])
		_rebuild_swatches()
	elif k == KEY_F:
		get_viewport().set_input_as_handled()
		var j := HomeDecor.FLOOR_ORDER.find(HomeDecor.floor_name())
		HomeDecor.set_floor(HomeDecor.FLOOR_ORDER[posmod(j + 1, HomeDecor.FLOOR_ORDER.size())])
		_rebuild_swatches()


func _process(delta: float) -> void:
	_t += delta
	if planning:
		for k in _ring_mats:
			(_ring_mats[k] as StandardMaterial3D).emission_energy_multiplier = 2.0 + 1.0 * sin(_t * 4.0)
