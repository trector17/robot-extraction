class_name HomeDecor
extends Node3D
## The Base's decor: fixed SOCKETS (rug spots, wall poster spots, lamp
## spots, plant spots, a trophy shelf) whose item comes from
## HomeBase.decor(socket), plus the wall / floor colour theme from
## HomeBase.theme("wall"/"floor"). Rebuilds itself whenever those change.
## The Base Planner (scripts/home/stations/planner.gd) shows the sockets as
## glowing markers from an overhead camera and cycles them.
##
##   HomeDecor.cycle("rug_center")          -> next option, saved
##   HomeDecor.set_wall("navy") / set_floor("sand")
##   decor.apply_theme()                     -> recolours the Base shell

## Sockets: kind, world position (floor point, or wall face for posters /
## shelf), yaw (item faces local +Z), and a short label.
const SOCKETS := {
	"rug_lounge": {"kind": "rug", "pos": Vector3(-9.5, 0, 33.3), "rot": 0.0, "label": "Lounge rug"},
	"rug_center": {"kind": "rug", "pos": Vector3(0.0, 0, 28.8), "rot": 0.0, "label": "Centre rug"},
	"poster_south": {"kind": "poster", "pos": Vector3(-5.0, 2.3, 35.8), "rot": PI, "label": "South wall poster"},
	"poster_east": {"kind": "poster", "pos": Vector3(13.8, 2.3, 25.0), "rot": -PI / 2, "label": "East wall poster"},
	"poster_west": {"kind": "poster", "pos": Vector3(-13.8, 2.4, 14.8), "rot": PI / 2, "label": "West wall poster"},
	"lamp_lounge": {"kind": "lamp", "pos": Vector3(-7.6, 0, 35.3), "rot": PI, "label": "Lounge lamp"},
	"lamp_east": {"kind": "lamp", "pos": Vector3(13.0, 0, 27.4), "rot": -PI / 2, "label": "East lamp"},
	"plant_ne": {"kind": "plant", "pos": Vector3(12.9, 0, 13.0), "rot": 0.0, "label": "Corner plant"},
	"plant_sw": {"kind": "plant", "pos": Vector3(-12.9, 0, 35.0), "rot": 0.0, "label": "Lounge plant"},
	"plant_window": {"kind": "plant", "pos": Vector3(-12.0, 0, 12.9), "rot": 0.0, "label": "Window plant"},
	"trophy_shelf": {"kind": "shelf", "pos": Vector3(13.8, 1.6, 21.6), "rot": -PI / 2, "label": "Trophy shelf"},
}
## What a new base shows before you change anything.
const DEFAULTS := {"rug_lounge": "kilim", "plant_ne": "fern", "trophy_shelf": "cups"}

const WALL_COLORS := {
	"steel": Color(0.18, 0.19, 0.22), "navy": Color(0.13, 0.17, 0.28), "olive": Color(0.22, 0.24, 0.15),
	"rust": Color(0.34, 0.17, 0.12), "cream": Color(0.55, 0.52, 0.44), "plum": Color(0.26, 0.15, 0.26),
}
const WALL_ORDER: Array[String] = ["steel", "navy", "olive", "rust", "cream", "plum"]
const FLOOR_COLORS := {
	"concrete": Color(0.24, 0.24, 0.26), "slate": Color(0.15, 0.17, 0.21), "sand": Color(0.42, 0.36, 0.28),
	"teal": Color(0.13, 0.26, 0.27), "brick": Color(0.36, 0.2, 0.17),
}
const FLOOR_ORDER: Array[String] = ["concrete", "slate", "sand", "teal", "brick"]
const FLOOR_BASE := Color(0.24, 0.24, 0.26)   # base_room's floor colour (to find it)

var hub: Hub
var room: Node3D
var roots: Dictionary = {}          # socket -> Node3D (holds the current item)
var _sig: String = ""
var _wall_mats: Array[StandardMaterial3D] = []
var _floor_mats: Array[StandardMaterial3D] = []


func setup(p_hub: Hub, p_room: Node3D) -> void:
	hub = p_hub
	room = p_room
	for id in SOCKETS:
		var s: Dictionary = SOCKETS[id]
		var n := Node3D.new()
		n.name = "Socket_" + String(id)
		n.position = s["pos"]
		n.rotation.y = float(s["rot"])
		add_child(n)
		roots[id] = n
	HomeBase.events.changed.connect(refresh)
	refresh.call_deferred()


func _exit_tree() -> void:
	if HomeBase.events.changed.is_connected(refresh):
		HomeBase.events.changed.disconnect(refresh)


# ---------------------------------------------------------------- rules
static func kind_of(socket: String) -> String:
	return String((SOCKETS.get(socket, {}) as Dictionary).get("kind", ""))


static func options(socket: String) -> Array:
	return HomeDecorItems.OPTIONS.get(kind_of(socket), [""])


## The item in a socket (saved choice, else the default).
static func item(socket: String) -> String:
	return HomeBase.decor(socket, String(DEFAULTS.get(socket, "")))


## Sets the next (dir = 1) or previous (-1) option for a socket. Returns it.
static func cycle(socket: String, dir: int = 1) -> String:
	var opts := options(socket)
	if opts.is_empty():
		return ""
	var i := opts.find(item(socket))
	var nxt := String(opts[posmod(i + dir, opts.size())])
	HomeBase.set_decor(socket, nxt)
	return nxt


static func wall() -> String:
	var w := HomeBase.theme("wall", "steel")
	return w if WALL_COLORS.has(w) else "steel"


static func floor_name() -> String:
	var f := HomeBase.theme("floor", "concrete")
	return f if FLOOR_COLORS.has(f) else "concrete"


static func set_wall(name: String) -> void:
	if WALL_COLORS.has(name):
		HomeBase.set_theme("wall", name)


static func set_floor(name: String) -> void:
	if FLOOR_COLORS.has(name):
		HomeBase.set_theme("floor", name)


static func signature() -> String:
	var bits: Array[String] = [wall(), floor_name()]
	for id in SOCKETS:
		bits.append(item(String(id)))
	return "|".join(bits)


# --------------------------------------------------------------- build
## Rebuilds items + theme if the decor changed since last time.
func refresh() -> void:
	var sig := signature()
	if sig == _sig:
		return
	_sig = sig
	for id in SOCKETS:
		var root: Node3D = roots[id]
		var want := item(String(id))
		var cur := root.get_child(0) if root.get_child_count() > 0 else null
		if cur and String(cur.get_meta("opt", "~")) == want:
			continue
		for c in root.get_children():
			c.free()
		var it := HomeDecorItems.build(kind_of(String(id)), want)
		it.set_meta("opt", want)
		root.add_child(it)
	apply_theme()


## Recolours the Base walls and floor with the theme swatches.
func apply_theme() -> void:
	if room == null:
		return
	if _wall_mats.is_empty():
		_find_shell()
	var wc: Color = WALL_COLORS[wall()]
	var fc: Color = FLOOR_COLORS[floor_name()]
	for m in _wall_mats:
		m.albedo_color = wc
	for m in _floor_mats:
		m.albedo_color = fc


## Finds the room's wall boxes and floor slab by their base colour (set by
## RobotBuilder in base_room._build_shell) and gives them their own materials.
func _find_shell() -> void:
	for c in room.get_children():
		var mi: MeshInstance3D = null
		if c is StaticBody3D:
			for k in c.get_children():
				if k is MeshInstance3D:
					mi = k
		elif c is MeshInstance3D:
			mi = c
		if mi == null or not mi.has_meta("base_color"):
			continue
		var bc: Color = mi.get_meta("base_color")
		var is_wall := c is StaticBody3D and bc.is_equal_approx(HubBaseRoom.WALL)
		var is_floor := c is MeshInstance3D and bc.is_equal_approx(FLOOR_BASE) and (c as MeshInstance3D).position.y < 0.05
		if not (is_wall or is_floor):
			continue
		var m := (mi.material_override as StandardMaterial3D)
		if m == null:
			continue
		m = m.duplicate() as StandardMaterial3D
		mi.material_override = m
		if is_wall:
			mi.add_to_group("base_wall")
			_wall_mats.append(m)
		else:
			mi.add_to_group("base_floor")
			_floor_mats.append(m)
