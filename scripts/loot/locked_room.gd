class_name LockedRoom
extends Node3D
## A sealed building: steel shutters drop over every door gap, its indoor
## containers roll the room's table (cap = room tier) and one of them is
## swapped for a strongroom chest. The right key lifts the shutters.
##
## Tier rooms open with any key of opens_tier >= tier (the weakest fitting
## key is spent). Quest rooms open only with their named key.
## Data: data/loot/treasure.json "rooms". Placement: DeployWorld.

signal unlocked(room: LockedRoom)

const GROUP := "locked_rooms"
const UNLOCK_TIME := 1.6
const DOOR_RANGE := 3.6
const SHUTTER_H := 4.2

var tier: int = 1
var room_name: String = "Locked Room"
var quest_id: String = ""
var key_id: String = ""          # quest rooms only
var lore: String = ""
var table_id: String = "room_t1"
var chest_table: String = "room_chest_t1"
var map_id: String = ""
var zone: String = ""
var building: Dictionary = {}
var is_open: bool = false
var doors: Array = []            # Door nodes
var containers: Array = []       # LootContainer nodes inside


## Builds a room for a WorldGen building dict ({center, size, rot, doors, ...}).
static func create(b: Dictionary, p_tier: int, def: Dictionary, p_map: String, p_zone: String) -> LockedRoom:
	var r := LockedRoom.new()
	r.building = b
	r.tier = p_tier
	r.map_id = p_map
	r.zone = p_zone
	r.room_name = String(def.get("name", "Locked Room"))
	r.table_id = String(def.get("table", "room_t%d" % p_tier))
	r.chest_table = String(def.get("chest", "room_chest_t%d" % p_tier))
	r.quest_id = String(def.get("quest", ""))
	r.key_id = String(def.get("key", ""))
	r.lore = String(def.get("lore", ""))
	r.name = "LockedRoom_" + r.room_name.replace(" ", "")
	return r


func _ready() -> void:
	add_to_group(GROUP)
	global_position = building.get("center", Vector3.ZERO)
	for dp in building.get("doors", []):
		_add_door(dp)


func color() -> Color:
	return Loot.tier_color(tier)


func is_quest() -> bool:
	return quest_id != ""


## Point inside the building footprint (with a small margin)?
func contains_point(p: Vector3, margin: float = 0.2) -> bool:
	var c: Vector3 = building.get("center", Vector3.ZERO)
	var size: Vector3 = building.get("size", Vector3.ONE)
	var local := (p - c).rotated(Vector3.UP, -float(building.get("rot", 0.0)))
	return absf(local.x) < size.x * 0.5 - margin and absf(local.z) < size.z * 0.5 - margin


## Seals the containers inside, retables them, and swaps one for the chest.
## Returns the chest (or null). Call after the containers are in the tree.
func claim_containers(all: Array) -> LootContainer:
	var chest: LootContainer = null
	for n in all:
		var c := n as LootContainer
		if c == null or not is_instance_valid(c) or not contains_point(c.global_position):
			continue
		if chest == null:
			chest = LootContainer.create("strongroom_chest", map_id, zone, c.loot_seed ^ 0x5eed)
			chest.table_id = chest_table
			chest.display_name = "%s Chest" % room_name
			chest.cap_override = tier  # before add_child: its model reads the tier on enter
			c.get_parent().add_child(chest)
			chest.global_position = c.global_position
			chest.rotation = c.rotation
			c.queue_free()
			c = chest
		else:
			c.table_id = table_id
			c.display_name = "%s %s" % [room_name.get_slice(" ", room_name.get_slice_count(" ") - 1), c.display_name]
		c.cap_override = tier
		c.sealed = true
		if c.is_inside_tree():
			c.call("_refresh_label")
		containers.append(c)
	return chest


# ------------------------------------------------------------- unlocking
## Key id that would open this room right now ("" if none held).
func usable_key() -> String:
	if is_quest():
		return key_id if Keyring.count(key_id) > 0 else ""
	return Keyring.key_for_tier(tier)


func needed_key_name() -> String:
	if is_quest():
		return Loot.item_name(key_id)
	return Keyring.key_name_for_tier(tier) + (" or better" if tier < 5 else "")


func unlock(player: Node = null) -> bool:
	if is_open:
		return false
	var k := usable_key()
	if k == "" or not Keyring.consume(k):
		return false
	is_open = true
	for c in containers:
		if is_instance_valid(c):
			(c as LootContainer).sealed = false
	for d in doors:
		(d as Door).open()
	var hs := get_node_or_null("/root/HubState")
	if hs:
		hs.call("bump_stat", "rooms_opened")
		if is_quest():
			hs.call("bump_stat", "quest_rooms")
	if player and player.has_method("_log"):
		player.call("_log", "Unlocked the %s with a %s." % [room_name, Loot.item_name(k)])
		if lore != "":
			player.call("_log", lore)
	get_tree().call_group("yard", "on_loot_noise", global_position, 0.35)
	unlocked.emit(self)
	return true


# ----------------------------------------------------------------- doors
func _add_door(world_pos: Vector3) -> void:
	var c: Vector3 = building.get("center", Vector3.ZERO)
	var size: Vector3 = building.get("size", Vector3.ONE)
	var rot := float(building.get("rot", 0.0))
	var local := (world_pos - c).rotated(Vector3.UP, -rot)
	# Which wall: the face the door is closest to.
	var dx := absf(absf(local.x) - size.x * 0.5)
	var dz := absf(absf(local.z) - size.z * 0.5)
	var outward := Vector3(signf(local.x), 0, 0) if dx < dz else Vector3(0, 0, signf(local.z))
	var d := Door.new()
	d.room = self
	add_child(d)
	d.global_position = Vector3(world_pos.x, 0, world_pos.z)
	# Door faces outward; its local +Z points out of the building.
	var out_w := outward.rotated(Vector3.UP, rot)
	d.rotation.y = atan2(out_w.x, out_w.z)
	d.build(color())
	doors.append(d)


## One steel shutter in a door gap. Also the interaction point.
class Door extends StaticBody3D:
	var room: LockedRoom
	var shutter: Node3D
	var light: MeshInstance3D
	var sign_label: Label3D
	var _blink := 0.0

	func _ready() -> void:
		add_to_group(LootInteract.INTERACT_GROUP)
		collision_layer = 1
		collision_mask = 0

	func build(col: Color) -> void:
		shutter = Node3D.new()
		add_child(shutter)
		var steel := Color(0.34, 0.35, 0.37)
		var dark := Color(0.16, 0.16, 0.18)
		# Shutter slats with ribs, a hazard band, and a tier-coloured trim.
		_box(shutter, Vector3(4.4, LockedRoom.SHUTTER_H, 0.18), Vector3(0, LockedRoom.SHUTTER_H * 0.5, 0), steel)
		for i in 9:
			_box(shutter, Vector3(4.42, 0.06, 0.24), Vector3(0, 0.3 + i * 0.46, 0), dark)
		for i in 8:
			var stripe := Color(0.95, 0.75, 0.1) if i % 2 == 0 else Color(0.08, 0.08, 0.08)
			_box(shutter, Vector3(0.55, 0.35, 0.22), Vector3(-1.925 + i * 0.55, 0.18, 0.01), stripe)
		_box(shutter, Vector3(4.5, 0.12, 0.26), Vector3(0, LockedRoom.SHUTTER_H - 0.06, 0), col, true)
		for sx in [-2.25, 2.25]:
			_box(shutter, Vector3(0.1, LockedRoom.SHUTTER_H, 0.26), Vector3(sx, LockedRoom.SHUTTER_H * 0.5, 0), col.darkened(0.3))
		# Keypad / lock box on the outside face.
		_box(self, Vector3(0.42, 0.6, 0.16), Vector3(1.55, 1.35, 0.2), Color(0.12, 0.12, 0.13))
		light = _box(self, Vector3(0.22, 0.12, 0.05), Vector3(1.55, 1.52, 0.29), col, true)
		for k in 3:
			_box(self, Vector3(0.08, 0.06, 0.04), Vector3(1.47 + k * 0.08, 1.25, 0.29), Color(0.5, 0.5, 0.5))
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(4.4, LockedRoom.SHUTTER_H, 0.5)
		cs.shape = bs
		cs.position = Vector3(0, LockedRoom.SHUTTER_H * 0.5, 0)
		cs.name = "Block"
		add_child(cs)
		sign_label = Label3D.new()
		sign_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sign_label.font_size = 36
		sign_label.outline_size = 10
		sign_label.pixel_size = 0.006
		sign_label.modulate = col.lightened(0.2)
		sign_label.position = Vector3(0, 2.9, 0.8)
		sign_label.no_depth_test = true
		sign_label.render_priority = 2
		sign_label.text = "SEALED · %s\n%s" % [room.room_name.to_upper(), room.needed_key_name()]
		sign_label.visible = false
		add_child(sign_label)

	func _process(delta: float) -> void:
		if room == null or room.is_open:
			return
		_blink += delta
		if light:
			light.visible = fmod(_blink, 1.2) < 0.85
		var p := get_viewport().get_camera_3d()
		if p and sign_label:
			sign_label.visible = p.global_position.distance_to(global_position) < 22.0

	func open() -> void:
		var cs := get_node_or_null("Block") as CollisionShape3D
		if cs:
			cs.set_deferred("disabled", true)
		if sign_label:
			sign_label.visible = false
		if light:
			light.visible = true
			(light.material_override as StandardMaterial3D).albedo_color = Color(0.3, 1.0, 0.4)
			(light.material_override as StandardMaterial3D).emission = Color(0.3, 1.0, 0.4)
		remove_from_group(LootInteract.INTERACT_GROUP)
		if is_inside_tree():
			var tw := create_tween()
			tw.tween_property(shutter, "position:y", LockedRoom.SHUTTER_H - 0.35, 1.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
		else:
			shutter.position.y = LockedRoom.SHUTTER_H - 0.35

	# -- LootInteract interface
	func interact_available(_player: Node) -> bool:
		return room != null and not room.is_open

	func interact_range() -> float:
		return LockedRoom.DOOR_RANGE

	func interact_time(_player: Node) -> float:
		return LockedRoom.UNLOCK_TIME if room.usable_key() != "" else -1.0

	func interact_prompt(_player: Node) -> String:
		var k := room.usable_key()
		if k == "":
			return "Sealed: %s. Needs %s" % [room.room_name, room.needed_key_name()]
		return "Hold [E] to unlock %s with %s" % [room.room_name, Loot.item_name(k)]

	func interact_verb() -> String:
		return "Unlocking %s" % room.room_name

	func interact_noise() -> float:
		return 0.2

	func interact_complete(player: Node) -> void:
		room.unlock(player)

	func _box(parent: Node3D, size: Vector3, pos: Vector3, col: Color, glow: bool = false) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.metallic = 0.6
		m.roughness = 0.45
		if glow:
			m.emission_enabled = true
			m.emission = col
			m.emission_energy_multiplier = 1.6
		mi.material_override = m
		mi.position = pos
		parent.add_child(mi)
		return mi
