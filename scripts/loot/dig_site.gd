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
	var earth := Color(0.3, 0.22, 0.14)
	_mound = Node3D.new()
	add_child(_mound)
	var rng := RandomNumberGenerator.new()
	rng.seed = loot_seed
	# Heaped, freshly turned soil: an uneven base, overlapping lumps, darker
	# damp patches, clods, stones, roots and a few dry grass tufts.
	_blob(_mound, Vector3(0, 0.0, 0), Vector3(2.6, 0.34, 2.2), earth)
	for i in 10:
		var a := TAU * i / 10.0 + rng.randf() * 0.5
		var r := rng.randf_range(0.35, 0.9)
		var sz := rng.randf_range(0.5, 0.9)
		_blob(_mound, Vector3(cos(a) * r, 0.06, sin(a) * r), Vector3(sz, sz * 0.42, sz * 0.8), earth.darkened(rng.randf_range(-0.05, 0.22)))
	for i in 3:
		var a := rng.randf() * TAU
		_blob(_mound, Vector3(cos(a) * 0.5, 0.17, sin(a) * 0.4), Vector3(0.7, 0.05, 0.5), earth.darkened(0.4))
	for i in 9:
		var a := rng.randf() * TAU
		var r := rng.randf_range(1.0, 1.6)
		var s2 := rng.randf_range(0.1, 0.22)
		var cl := _bar(_mound, Vector3(cos(a) * r, s2 * 0.4, sin(a) * r), Vector3(s2, s2 * 0.8, s2 * 0.9), earth.darkened(rng.randf_range(0.0, 0.3)))
		cl.rotation = Vector3(rng.randf(), rng.randf() * TAU, rng.randf())
	for i in 4:
		var a := rng.randf() * TAU
		_blob(_mound, Vector3(cos(a) * 0.95, 0.08, sin(a) * 0.85), Vector3(0.22, 0.16, 0.2), Color(0.46, 0.45, 0.43).darkened(rng.randf() * 0.2))
	for i in 3:   # roots poking out
		var a := rng.randf() * TAU
		var root := _bar(_mound, Vector3(cos(a) * 0.7, 0.2, sin(a) * 0.6), Vector3(0.5, 0.035, 0.035), Color(0.36, 0.26, 0.18))
		root.rotation = Vector3(0, -a, rng.randf_range(0.2, 0.6))
	for i in 5:   # dry grass tufts at the edge
		var a := rng.randf() * TAU
		var base := Vector3(cos(a) * 1.35, 0.0, sin(a) * 1.15)
		for k in 3:
			var bl := _bar(_mound, base + Vector3(0, 0.12, 0), Vector3(0.025, 0.26, 0.01), Color(0.55, 0.5, 0.28))
			bl.rotation = Vector3(rng.randf_range(-0.4, 0.4), rng.randf() * TAU, rng.randf_range(-0.4, 0.4))
	if is_mapped():
		# Surveyor's stake with a striped post, tier-coloured pennant and a
		# string line pegged around the plot, plus a painted X on the soil.
		_marker = Node3D.new()
		add_child(_marker)
		var col := Loot.tier_color(tier)
		for k in 6:
			_bar(_marker, Vector3(0, 0.125 + k * 0.25, 0), Vector3(0.07, 0.25, 0.07), Color(0.9, 0.88, 0.82) if k % 2 == 0 else Color(0.85, 0.18, 0.12))
		_bar(_marker, Vector3(0, 1.53, 0), Vector3(0.1, 0.06, 0.1), Color(0.2, 0.2, 0.2))
		var flag := _bar(_marker, Vector3(0.24, 1.3, 0), Vector3(0.44, 0.28, 0.015), col, true)
		flag.rotation.y = 0.15
		_bar(_marker, Vector3(0.5, 1.3, 0.04), Vector3(0.1, 0.16, 0.016), col.darkened(0.3))
		var pegs := [Vector3(-1.4, 0, -1.2), Vector3(1.4, 0, -1.2), Vector3(1.4, 0, 1.2), Vector3(-1.4, 0, 1.2)]
		for i in 4:
			var pa: Vector3 = pegs[i]
			var pb: Vector3 = pegs[(i + 1) % 4]
			_bar(_mound, pa + Vector3(0, 0.15, 0), Vector3(0.04, 0.3, 0.04), Color(0.55, 0.42, 0.25))
			var mid := (pa + pb) * 0.5 + Vector3(0, 0.26, 0)
			var line := _bar(_mound, mid, Vector3(pa.distance_to(pb), 0.012, 0.012), Color(0.95, 0.8, 0.2))
			line.rotation.y = -atan2(pb.z - pa.z, pb.x - pa.x)
		for ang in [PI / 4, -PI / 4]:
			var x := _bar(_mound, Vector3(0, 0.2, 0), Vector3(1.5, 0.03, 0.2), Color(0.9, 0.15, 0.1), true)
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
		RaidLabel.attach(_label)  # raid text never swells up close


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
	SoundKit.cue_at("dig", self, -2.0, 30.0, 0.2)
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
	RareFanfare.celebrate(drops, self)  # C104
	var left := LootInteract.give_drops(p, drops, self)
	if not left.is_empty():
		# What doesn't fit stays in the hole as a cache to come back to.
		var c := LootContainer.create("buried_cache", map_id, zone, loot_seed)
		get_parent().add_child(c)
		c.global_position = global_position + Vector3(1.4, 0, 0)
		c.prefill(left)
		c.set_meta(RareFanfare.DONE_META, true)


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
