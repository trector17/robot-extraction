class_name DigSite
extends Node3D
## Buried treasure. A mound of disturbed earth that only a robot with a
## digging arm (Digging.dig_speed > 0) can dig up. Mapped sites come from a
## treasure map, show an X on the minimap, and spend the map when dug.
## Unmapped caches are faint and only show up close.
##
## Data: data/loot/treasure.json "dig". Placement: DeployWorld.

signal dug(site: DigSite, drops: Array)

const GROUP := "dig_sites"
const RANGE := 3.4

var table_id: String = "dig_cache"
var map_item: String = ""        # treasure map id ("" = unmapped cache)
var tier: int = 1
var map_id: String = ""
var zone: String = ""
var loot_seed: int = 1
var is_dug: bool = false
var _mound: Node3D
var _marker: Node3D
var _label: Label3D
var _t: float = 0.0


static func create(p_table: String, p_tier: int, p_map_item: String, p_map: String, p_zone: String, p_seed: int) -> DigSite:
	var s := DigSite.new()
	s.table_id = p_table
	s.tier = p_tier
	s.map_item = p_map_item
	s.map_id = p_map
	s.zone = p_zone
	s.loot_seed = p_seed if p_seed != 0 else (randi() | 1)
	s.name = "DigSite"
	return s


func is_mapped() -> bool:
	return map_item != ""


func display_name() -> String:
	return "Marked Dig Site" if is_mapped() else "Disturbed Earth"


func _ready() -> void:
	add_to_group(GROUP)
	add_to_group(LootInteract.INTERACT_GROUP)
	_build()


func _build() -> void:
	var earth := Color(0.33, 0.25, 0.17)
	_mound = Node3D.new()
	add_child(_mound)
	# A low mound of heaped soil with clods and a few stones.
	var rng := RandomNumberGenerator.new()
	rng.seed = loot_seed
	_blob(_mound, Vector3(0, 0.02, 0), Vector3(2.4, 0.38, 2.0), earth)
	for i in 7:
		var a := rng.randf() * TAU
		var r := rng.randf_range(0.6, 1.3)
		var s := rng.randf_range(0.25, 0.5)
		_blob(_mound, Vector3(cos(a) * r, 0.05, sin(a) * r), Vector3(s, s * 0.5, s * 0.8), earth.darkened(rng.randf_range(0.0, 0.25)))
	for i in 4:
		var a := rng.randf() * TAU
		_blob(_mound, Vector3(cos(a) * 0.9, 0.1, sin(a) * 0.8), Vector3(0.18, 0.14, 0.16), Color(0.45, 0.44, 0.42))
	if is_mapped():
		# A surveyor's stake with a tier-coloured flag, and a painted X.
		_marker = Node3D.new()
		add_child(_marker)
		var col := Loot.tier_color(tier)
		_bar(_marker, Vector3(0, 0.75, 0), Vector3(0.07, 1.5, 0.07), Color(0.55, 0.42, 0.25))
		_bar(_marker, Vector3(0.22, 1.32, 0), Vector3(0.42, 0.26, 0.02), col, true)
		for ang in [PI / 4, -PI / 4]:
			var x := _bar(_mound, Vector3(0, 0.22, 0), Vector3(1.5, 0.03, 0.18), Color(0.9, 0.15, 0.1), true)
			x.rotation.y = ang
		_label = Label3D.new()
		_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_label.font_size = 32
		_label.outline_size = 8
		_label.pixel_size = 0.006
		_label.modulate = col.lightened(0.25)
		_label.position = Vector3(0, 2.1, 0)
		_label.no_depth_test = true
		_label.text = "X MARKS THE SPOT\n%s" % Loot.item_name(map_item)
		add_child(_label)


func _process(delta: float) -> void:
	_t += delta
	if _marker and not is_dug:
		_marker.rotation.z = sin(_t * 2.0) * 0.04
	if not is_mapped() and _mound and not is_dug:
		var c2 := get_viewport().get_camera_3d()
		_mound.visible = c2 != null and c2.global_position.distance_to(global_position) < float(Digging.config().get("reveal_range", 22.0)) + 8.0
	if _label:
		var cam := get_viewport().get_camera_3d()
		_label.visible = not is_dug and cam != null and cam.global_position.distance_to(global_position) < 30.0


## Seconds to dig with the robot's best digging gear (-1 = can't).
func dig_time(robot: Robot) -> float:
	var sp := Digging.dig_speed(robot)
	if sp <= 0.0:
		return -1.0
	return float(Digging.config().get("dig_time", 6.0)) / sp


## Rolls the cache (cap = map tier for mapped sites, zone cap otherwise).
func roll() -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = loot_seed
	return Loot.roll(table_id, rng, map_id, zone, tier if is_mapped() else -1)


## Digs it up: spends the map, flattens the mound, returns the drops.
func dig_up() -> Array:
	if is_dug:
		return []
	is_dug = true
	if is_mapped():
		Keyring.consume(map_item)
	var drops := roll()
	remove_from_group(LootInteract.INTERACT_GROUP)
	if _mound:
		_mound.scale = Vector3(1.2, 0.25, 1.2)
	if _marker:
		_marker.rotation.z = 1.2
	var hs := get_node_or_null("/root/HubState")
	if hs:
		hs.call("bump_stat", "treasure_dug")
	dug.emit(self, drops)
	return drops


# -- LootInteract interface
func interact_available(_player: Node) -> bool:
	return not is_dug

func interact_range() -> float:
	return RANGE

func interact_time(player: Node) -> float:
	return dig_time(player as Robot)

func interact_prompt(player: Node) -> String:
	if dig_time(player as Robot) < 0.0:
		return "%s: something is buried here. Needs %s" % [display_name(), Digging.gear_hint()]
	return "Hold [E] to dig up the %s" % display_name().to_lower()

func interact_verb() -> String:
	return "Digging"

func interact_noise() -> float:
	return float(Digging.config().get("noise", 0.45))

func interact_complete(player: Node) -> void:
	var p := player as PlayerRobot
	var drops := dig_up()
	if p == null:
		return
	p._log("Dug up a buried cache%s." % (" from %s" % Loot.item_name(map_item) if is_mapped() else ""))
	if drops.is_empty():
		p._log("Just rocks and an old boot.")
		return
	var left := LootInteract.give_drops(p, drops, self)
	if not left.is_empty():
		# What doesn't fit stays in the hole as a cache to come back to.
		var c := LootContainer.create("buried_cache", map_id, zone, loot_seed)
		get_parent().add_child(c)
		c.global_position = global_position + Vector3(1.4, 0, 0)
		c.prefill(left)


func _blob(parent: Node3D, pos: Vector3, size: Vector3, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 10
	sm.rings = 5
	mi.mesh = sm
	mi.scale = size
	mi.position = pos
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 1.0
	mi.material_override = m
	parent.add_child(mi)
	return mi


func _bar(parent: Node3D, pos: Vector3, size: Vector3, col: Color, glow: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	if glow:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = 1.2
	mi.material_override = m
	parent.add_child(mi)
	return mi
