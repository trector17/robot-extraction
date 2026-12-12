class_name LootContainer
extends Node3D
## A searchable loot container in the world (bag, box, locker, safe, ...).
## Look and timings come from data/loot.json "containers". The player holds
## [E] for search_time; loot is rolled lazily when the search completes,
## from an RNG seeded with `seed`, so the same seed gives the same loot.
## Anything the player could not take stays in `contents` and can be taken
## by searching again (instant).
##
##   var c := LootContainer.create("locker", "rustfield", "outer", 1234)
##   add_child(c)

signal searched(container: LootContainer)

const GROUP := "loot_containers"
const NO_COLLISION_KINDS: Array[String] = ["bag", "duffel"]

var kind: String = "box"
var display_name: String = "Container"
var map_id: String = ""
var zone: String = ""
var loot_seed: int = 0
var search_time: float = 1.0
var noise: float = 0.05
var table_id: String = ""
## Locked rooms roll with cap = room tier (-1 = the zone cap).
var cap_override: int = -1
## True while the container sits behind a sealed LockedRoom door.
var sealed: bool = false
var size: Vector3 = Vector3.ONE
var color: Color = Color(0.5, 0.5, 0.5)
## True once searched. (Named is_searched because `searched` is the signal.)
var is_searched: bool = false
## Drops still inside after a search (same format as Loot.roll).
var contents: Array = []

var _rolled: bool = false
var _prefilled: bool = false
var _visual: Node3D
var _label: Label3D
var _blinkers: Array[MeshInstance3D] = []
var _blink_t: float = 0.0


## Builds a container of `kind` (key of loot.json "containers").
## loot_seed 0 picks a random seed.
static func create(p_kind: String, p_map_id: String = "", p_zone: String = "", p_seed: int = 0) -> LootContainer:
	var c := LootContainer.new()
	c.kind = p_kind
	c.map_id = p_map_id
	c.zone = p_zone
	c.loot_seed = p_seed if p_seed != 0 else (randi() | 1)
	var info := Loot.container_info(p_kind)
	c.display_name = String(info.get("name", p_kind.capitalize()))
	c.search_time = float(info.get("search_time", 1.5))
	c.noise = float(info.get("noise", 0.05))
	c.table_id = String(info.get("table", "c_box"))
	var s: Array = info.get("size", [0.7, 0.5, 0.7])
	c.size = Vector3(float(s[0]), float(s[1]), float(s[2]))
	var col: Array = info.get("color", [0.5, 0.5, 0.5])
	c.color = Color(float(col[0]), float(col[1]), float(col[2]))
	c.name = "Loot_" + p_kind
	return c


## Fills the container with fixed drops instead of rolling a table
## (wreck loot bags). Call before or after add_child.
func prefill(drops: Array) -> void:
	contents = drops.duplicate(true)
	_rolled = true
	_prefilled = true
	if is_inside_tree():
		_refresh_label()


func has_loot() -> bool:
	return not _rolled or not contents.is_empty()


## Seconds the player must hold [E]: full time on the first search, instant
## when taking leftovers.
func current_search_time() -> float:
	return 0.0 if is_searched else search_time


## Rolls (once) and returns the contents. Called on search completion.
func roll_contents() -> Array:
	if not _rolled:
		_rolled = true
		var rng := RandomNumberGenerator.new()
		rng.seed = loot_seed
		contents = Loot.roll(table_id, rng, map_id, zone, cap_override)
		# Attachments (data/attachments.json): rolled after the table so
		# table results don't change.
		contents.append_array(Attachments.roll_bonus(kind, zone, rng))
	return contents


## Completes a search: rolls loot, marks searched, emits `searched`.
## Returns the drops; the caller hands back what it could not take with
## keep_leftovers().
func complete_search() -> Array:
	var drops := roll_contents().duplicate(true)
	contents.clear()
	var first := not is_searched
	is_searched = true
	_refresh_label()
	if first:
		searched.emit(self)
	return drops


func keep_leftovers(drops: Array) -> void:
	contents = drops.duplicate(true)
	_refresh_label()


func prompt_name() -> String:
	return display_name


# ------------------------------------------------------------------ visuals
func _ready() -> void:
	add_to_group(GROUP)
	_build_visual()
	_refresh_label()


func _build_visual() -> void:
	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)
	var h := size.y
	RobotBuilder.add_box(_visual, size, Vector3(0, h * 0.5, 0), color)
	var dark := color.darkened(0.45)
	var light := color.lightened(0.3)
	match kind:
		"bag", "duffel":
			# strap across the top and a pocket on the side
			RobotBuilder.add_box(_visual, Vector3(size.x * 0.12, 0.05, size.z * 1.05), Vector3(-size.x * 0.25, h + 0.01, 0), dark)
			RobotBuilder.add_box(_visual, Vector3(size.x * 0.12, 0.05, size.z * 1.05), Vector3(size.x * 0.25, h + 0.01, 0), dark)
			RobotBuilder.add_box(_visual, Vector3(size.x * 0.6, 0.08, 0.06), Vector3(0, h + 0.12, 0), dark)
			RobotBuilder.add_box(_visual, Vector3(size.x * 0.4, h * 0.5, 0.06), Vector3(0, h * 0.4, size.z * 0.5 + 0.03), light)
		"box":
			# tape strip and a darker flap seam
			RobotBuilder.add_box(_visual, Vector3(0.12, 0.02, size.z + 0.02), Vector3(0, h + 0.005, 0), Color(0.8, 0.75, 0.55))
			RobotBuilder.add_box(_visual, Vector3(size.x + 0.02, 0.02, 0.03), Vector3(0, h + 0.005, 0), dark)
		"crate":
			# slats and corner posts
			for y in [0.25, 0.75]:
				RobotBuilder.add_box(_visual, Vector3(size.x + 0.04, 0.08, size.z + 0.04), Vector3(0, h * y, 0), dark)
			for sx in [-1, 1]:
				for sz in [-1, 1]:
					RobotBuilder.add_box(_visual, Vector3(0.1, h + 0.02, 0.1), Vector3(sx * size.x * 0.48, h * 0.5, sz * size.z * 0.48), dark)
		"toolbox":
			RobotBuilder.add_box(_visual, Vector3(size.x * 0.5, 0.06, 0.06), Vector3(0, h + 0.12, 0), Color(0.15, 0.15, 0.15))
			RobotBuilder.add_box(_visual, Vector3(0.05, 0.12, 0.05), Vector3(-size.x * 0.25, h + 0.06, 0), Color(0.15, 0.15, 0.15))
			RobotBuilder.add_box(_visual, Vector3(0.05, 0.12, 0.05), Vector3(size.x * 0.25, h + 0.06, 0), Color(0.15, 0.15, 0.15))
			RobotBuilder.add_box(_visual, Vector3(0.1, 0.06, 0.02), Vector3(0, h * 0.75, size.z * 0.5 + 0.01), Color(0.8, 0.8, 0.8))
		"locker":
			# door split line, vents and a handle
			RobotBuilder.add_box(_visual, Vector3(0.02, h * 0.95, 0.02), Vector3(0, h * 0.5, size.z * 0.5 + 0.01), dark)
			for i in 3:
				RobotBuilder.add_box(_visual, Vector3(size.x * 0.35, 0.03, 0.02), Vector3(-size.x * 0.22, h * (0.82 + i * 0.04), size.z * 0.5 + 0.01), dark)
				RobotBuilder.add_box(_visual, Vector3(size.x * 0.35, 0.03, 0.02), Vector3(size.x * 0.22, h * (0.82 + i * 0.04), size.z * 0.5 + 0.01), dark)
			RobotBuilder.add_box(_visual, Vector3(0.04, 0.18, 0.05), Vector3(size.x * 0.08, h * 0.5, size.z * 0.5 + 0.03), light)
		"server_rack":
			# drive bays and a blinking LED strip
			for i in 6:
				RobotBuilder.add_box(_visual, Vector3(size.x * 0.85, 0.04, 0.02), Vector3(0, h * (0.12 + i * 0.14), size.z * 0.5 + 0.01), Color(0.25, 0.25, 0.28))
				var led := RobotBuilder.add_box(_visual, Vector3(0.05, 0.05, 0.03), Vector3(size.x * 0.32, h * (0.17 + i * 0.14), size.z * 0.5 + 0.02), Color(0.2, 1.0, 0.4), true)
				_blinkers.append(led)
		"safe":
			# heavy door, dial and handle
			RobotBuilder.add_box(_visual, Vector3(size.x * 0.8, h * 0.8, 0.05), Vector3(0, h * 0.5, size.z * 0.5 + 0.025), color.lightened(0.1))
			RobotBuilder.add_cylinder(_visual, 0.1, 0.06, Vector3(-size.x * 0.12, h * 0.55, size.z * 0.5 + 0.08), Vector3(PI * 0.5, 0, 0), Color(0.75, 0.7, 0.55))
			RobotBuilder.add_box(_visual, Vector3(0.04, 0.2, 0.05), Vector3(size.x * 0.22, h * 0.5, size.z * 0.5 + 0.08), Color(0.7, 0.7, 0.7))
		"scrap_heap":
			# lumpy pile of junk
			var r := RandomNumberGenerator.new()
			r.seed = loot_seed
			for i in 5:
				var s := Vector3(r.randf_range(0.3, 0.7), r.randf_range(0.2, 0.4), r.randf_range(0.3, 0.6))
				var b := RobotBuilder.add_box(_visual, s, Vector3(r.randf_range(-0.4, 0.4) * size.x, h + s.y * 0.3, r.randf_range(-0.4, 0.4) * size.z), color.lerp(Color(0.5, 0.3, 0.2), r.randf()))
				b.rotation = Vector3(r.randf_range(-0.4, 0.4), r.randf_range(0, TAU), r.randf_range(-0.4, 0.4))

	if kind not in NO_COLLISION_KINDS:
		var sb := StaticBody3D.new()
		sb.collision_layer = 1
		sb.collision_mask = 0
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		cs.shape = bs
		cs.position = Vector3(0, h * 0.5, 0)
		sb.add_child(cs)
		add_child(sb)

	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.pixel_size = 0.006
	_label.font_size = 36
	_label.outline_size = 8
	_label.no_depth_test = false
	_label.position = Vector3(0, h + 0.55, 0)
	add_child(_label)


func _refresh_label() -> void:
	if _label == null:
		return
	if not is_searched:
		_label.text = display_name
		_label.modulate = Color(1.0, 0.92, 0.7)
		return
	if contents.is_empty():
		_label.text = "%s\n(empty)" % display_name
		_label.modulate = Color(0.55, 0.55, 0.55)
		return
	var lines: Array[String] = [display_name]
	for d in contents:
		lines.append(Loot.describe_drop(d))
	_label.text = "\n".join(lines)
	_label.modulate = Color(0.7, 0.7, 0.7)


func _process(delta: float) -> void:
	if _blinkers.is_empty():
		return
	_blink_t += delta
	for i in _blinkers.size():
		var on := fmod(_blink_t * (1.3 + i * 0.37) + i * 0.5, 1.0) < 0.6
		var m := _blinkers[i].material_override as StandardMaterial3D
		m.emission_energy_multiplier = 3.0 if on else 0.2
