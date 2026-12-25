class_name VaultRoom
extends LockedRoom
## The Vault Works vault: a round door that really opens onto a strongroom.
## Tyler 12-24: "lets make this vault actually do something".
##
## A key of exactly the vault's tier opens it at once and quietly. Without one
## the robot clamps a cracker onto the lock and has to stay close while it
## works: the noise raises the alert and calls every bot in earshot. Behind the
## door stands one strongroom chest, rolled by the locked-room rules.
##
## Data: data/loot/vault_works.json. Built by rustfield_districts.gd in place
## of the plain vault_lock model; models from tools/blender/build_vault.py.
## Coordinates below are those of the vault_lock model: +Z out of the front.

signal cracking_changed(on: bool)

const ART := "res://art/rustfield/"
const SUFFIXES := ["", "_lod1", "_lod2"]
const RANGES := [0.0, 23.0, 63.0, 154.0]      # as rustfield_art.gd
const HINGE := Vector3(1.62, 0.0, 0.42)
const SWING := deg_to_rad(97.0)               # any wider and it hits the hazard post
const CHAMBER := Vector3(0, 0, -1.6)          # middle of the room, this node's origin
const CHAMBER_SIZE := Vector3(3.86, 4.0, 2.1)
const LOCK_AT := Vector3(0, 1.98, 1.1)
const CHEST_AT := Vector3(0, 0.26, -1.0)
const DOOR_BOX := AABB(Vector3(-3.17, 0.45, -0.1), Vector3(3.1, 3.1, 0.72))   # from the hinge
## Solid parts: [position, size]. The doorway is open from sill to crown.
const WALLS := [
	[Vector3(-2.4, 0.0, -1.12), Vector3(4.8, 0.28, 2.16)],       # base slab
	[Vector3(-2.4, 0.28, -0.62), Vector3(0.98, 3.98, 1.34)],     # left and right of the door
	[Vector3(1.42, 0.28, -0.62), Vector3(0.98, 3.98, 1.34)],
	[Vector3(-1.42, 0.28, -0.62), Vector3(2.84, 0.28, 0.98)],    # sill
	[Vector3(-1.42, 3.42, -0.62), Vector3(2.84, 0.84, 1.34)],    # crown
	[Vector3(-2.75, 0.0, -2.74), Vector3(0.82, 4.3, 2.12)],      # strongroom walls and roof
	[Vector3(1.93, 0.0, -2.74), Vector3(0.82, 4.3, 2.12)],
	[Vector3(-1.93, 0.0, -2.74), Vector3(3.86, 4.3, 0.14)],
	[Vector3(-1.93, 3.98, -2.6), Vector3(3.86, 0.32, 1.98)],
]

var hack_seconds := 35.0
var hack_range := 12.0
var hack_progress := 0.0
var cracking := false
var chest: LootContainer
var lock: Lock

var _cfg := {}
var _seed := 0
var _near := true          # the robot is close enough for the cracker to run
var _noise_in := 0.0
var _door: Node3D
var _door_levels: Array[MeshInstance3D] = []
var _frame_levels: Array[MeshInstance3D] = []
var _inside: Array[Node3D] = []
var _door_shape: CollisionShape3D
var _cracker: Node3D
var _lamp: MeshInstance3D


static func available() -> bool:
	for part in ["vault_frame", "vault_door"]:
		for suffix: String in SUFFIXES:
			var path: String = ART + part + suffix + ".glb"
			if FileAccess.file_exists("res://project.godot") and not FileAccess.file_exists(path):
				return false
			if not ResourceLoader.exists(path):
				return false
	return WorldProps.has("vault_room") and WorldProps.has("vault_bolts") and not Loot.section("vault_works").is_empty()


## `frame` is where the vault_lock model would stand in the world, `lock_art`
## that model's entry in RustfieldArt.parts: its materials are used again.
static func build(parent: Node3D, frame: Transform3D, lock_art: Dictionary, map: String) -> VaultRoom:
	var v := VaultRoom.new()
	v._cfg = Loot.section("vault_works")
	v.map_id = map
	v.zone = MapDB.zone_at(map, frame.origin)
	v.tier = int((v._cfg.get("tiers", {}) as Dictionary).get(v.zone, 3))
	v.room_name = String(v._cfg.get("name", "Vault"))
	v.chest_table = String(v._cfg.get("chest", "room_chest_t%d" % v.tier))
	v.hack_seconds = float(v._cfg.get("hack_seconds", 35.0))
	v.hack_range = float(v._cfg.get("hack_range", 12.0))
	v.name = "VaultRoom"
	v._seed = hash(Vector2i(frame.origin.x, frame.origin.z)) | 1
	v.building = {"center": frame * CHAMBER, "size": CHAMBER_SIZE, "rot": frame.basis.get_euler().y,
		"zone": v.zone, "district": "Vault Works", "doors": [frame * LOCK_AT]}
	v._model(lock_art)
	v._solid()
	v.transform = parent.transform.affine_inverse() * frame * Transform3D(Basis(), CHAMBER)
	parent.add_child(v)
	return v


func _ready() -> void:
	super()
	lock = Lock.new()
	lock.vault = self
	lock.position = LOCK_AT - CHAMBER
	add_child(lock)
	chest = LootContainer.create("strongroom_chest", map_id, zone, _seed)
	chest.table_id = chest_table
	chest.display_name = "Vault Chest"
	chest.cap_override = tier
	chest.room_tier = tier
	chest.room_chest = true
	chest.sealed = true
	chest.extra_reach = 0.8   # it stands behind the frame of the door
	add_child(chest)
	chest.position = CHEST_AT - CHAMBER
	containers.append(chest)
	_inside.append(chest)
	_show_inside(false)
	set_process(false)


## The shutters of an ordinary locked room have no place here.
func _add_door(_world_pos: Vector3) -> void:
	pass


# ------------------------------------------------------------------ model
func _model(lock_art: Dictionary) -> void:
	_door = Node3D.new()
	_door.name = "Door"
	_door.position = HINGE - CHAMBER
	add_child(_door)
	for level in SUFFIXES.size():
		var source: Mesh = lock_art.levels[level].mesh
		_frame_levels.append(_part("vault_frame", level, source, self, -CHAMBER))
		_door_levels.append(_part("vault_door", level, source, _door, Vector3.ZERO))
		_inside.append(_baked("vault_bolts", level, _door, Vector3.ZERO))
		_inside.append(_baked("vault_room", level, self, -CHAMBER))
	_lamp = MeshInstance3D.new()
	_lamp.name = "LockLight"
	var bulb := SphereMesh.new()
	bulb.radius = 0.035
	bulb.height = 0.07
	bulb.radial_segments = 10
	bulb.rings = 5
	_lamp.mesh = bulb
	_lamp.material_override = StandardMaterial3D.new()
	(_lamp.material_override as StandardMaterial3D).emission_enabled = true
	_lamp.position = Vector3(1.95, 2.62, 0.80) - CHAMBER
	_lamp.set_meta("no_auto_surface", true)
	add_child(_lamp)
	_light_color(Color(1.0, 0.25, 0.15))


func _part(stem: String, level: int, source: Mesh, parent: Node3D, at: Vector3) -> MeshInstance3D:
	var scene := (load(ART + stem + String(SUFFIXES[level]) + ".glb") as PackedScene).instantiate()
	var mesh: Mesh = (scene.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh.duplicate()
	scene.free()
	for i in mesh.get_surface_count():
		var paint := String(mesh.surface_get_material(i).resource_name)
		for j in source.get_surface_count():
			if String(source.surface_get_material(j).resource_name) == paint:
				mesh.surface_set_material(i, source.surface_get_material(j))
	return _place(stem, mesh, level, parent, at)


func _baked(stem: String, level: int, parent: Node3D, at: Vector3) -> MeshInstance3D:
	var mi := _place(stem, WorldProps.mesh(stem, level), level, parent, at)
	mi.material_override = WorldProps.material(stem)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _place(stem: String, mesh: Mesh, level: int, parent: Node3D, at: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "%s%d" % [stem.to_pascal_case(), level]
	mi.mesh = mesh
	mi.position = at
	mi.visibility_range_begin = RANGES[level]
	mi.visibility_range_end = RANGES[level + 1]
	mi.set_meta("no_auto_surface", true)
	if level == 2:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## Same paint as the rest of the district. RustfieldPalette knows the vault by
## its old name and wants a node that holds nothing but the model's levels.
func paint(palette: RefCounted, choice: String) -> void:
	for mi: MeshInstance3D in _frame_levels + _door_levels:
		palette.call("_apply_level", mi, "vault_works", "vault_lock", choice)


func _solid() -> void:
	var body := StaticBody3D.new()
	body.name = "Walls"
	body.collision_mask = 0
	add_child(body)
	for row: Array in WALLS:
		var box := BoxShape3D.new()
		box.size = row[1]
		var shape := CollisionShape3D.new()
		shape.shape = box
		shape.position = (row[0] as Vector3) + (row[1] as Vector3) * 0.5 - CHAMBER
		body.add_child(shape)
	var leaf := StaticBody3D.new()
	leaf.name = "Leaf"
	leaf.collision_mask = 0
	_door.add_child(leaf)
	_door_shape = CollisionShape3D.new()
	var slab := BoxShape3D.new()
	slab.size = DOOR_BOX.size
	_door_shape.shape = slab
	_door_shape.position = DOOR_BOX.get_center()
	leaf.add_child(_door_shape)


func _show_inside(on: bool) -> void:
	for n in _inside:
		n.visible = on


func _light_color(c: Color) -> void:
	var m := _lamp.material_override as StandardMaterial3D
	m.albedo_color = c
	m.emission = c
	m.emission_energy_multiplier = 2.4


# --------------------------------------------------------------- cracking
func needs_text() -> String:
	return "%s opens it quietly" % needed_key_name()


func start_cracking() -> void:
	if is_open or cracking:
		return
	cracking = true
	_near = true
	_noise_in = 0.0
	set_process(true)
	_clamp_on()
	_light_color(Color(1.0, 0.7, 0.2))
	SoundKit.cue_at("part_fit", lock, -2.0, 40.0)
	_say("Cracker clamped onto the vault. Stay within %d m until it is through. Every bot nearby can hear it." % int(hack_range))
	cracking_changed.emit(true)


## The cracker: a drill on three clamps over the hand wheel, spinning while it works.
func _clamp_on() -> void:
	const SAFETY := Color(0.93, 0.50, 0.08)
	_cracker = Node3D.new()
	_cracker.name = "Cracker"
	_cracker.position = Vector3(0, 1.985, 1.24) - CHAMBER
	add_child(_cracker)
	var flat := Vector3(PI / 2, 0, 0)
	RobotBuilder.add_rod(_cracker, 0.20, 0.26, Vector3.ZERO, flat, SAFETY)
	RobotBuilder.add_rod(_cracker, 0.215, 0.05, Vector3(0, 0, 0.08), flat, Color(0.12, 0.12, 0.13))
	RobotBuilder.add_rod(_cracker, 0.09, 0.42, Vector3(0, 0, -0.18), flat, Color(0.62, 0.64, 0.67))
	for i in 3:
		var a := TAU * i / 3.0 + PI / 2
		var ray := Vector3(cos(a), sin(a), 0)
		RobotBuilder.add_strut(_cracker, ray * 0.16, ray * 0.50, 0.085, SAFETY)
		RobotBuilder.add_strut(_cracker, ray * 0.48 + Vector3(0, 0, 0.03), ray * 0.52 + Vector3(0, 0, -0.34), 0.075, Color(0.62, 0.64, 0.67))
	var spark := OmniLight3D.new()
	spark.light_color = Color(1.0, 0.62, 0.25)
	spark.light_energy = 1.2
	spark.omni_range = 2.6
	spark.position = Vector3(0, 0.25, 0.75)
	_cracker.add_child(spark)


func _process(delta: float) -> void:
	if not cracking or is_open:
		return
	var world := _world()
	var robot := world.get("player") as Node3D if world else null
	var near := robot != null and is_instance_valid(robot) and not bool(robot.get("dead")) \
		and Vector2(robot.global_position.x - lock.global_position.x, robot.global_position.z - lock.global_position.z).length() <= hack_range
	if near != _near:
		_near = near
		_say("The cracker is running again." if near else "The cracker stopped: get back within %d m of the vault." % int(hack_range))
	if near:
		crack(delta, world)


## One step of the cracker; tests call it directly.
func crack(delta: float, world: Node = null) -> void:
	if is_open or not cracking:
		return
	hack_progress = minf(hack_progress + delta, hack_seconds)
	_cracker.rotation.z -= delta * 9.0
	_light_color(Color(1.0, 0.7, 0.2) if fmod(hack_progress, 0.6) < 0.3 else Color(0.35, 0.2, 0.05))
	_noise_in -= delta
	if _noise_in <= 0.0:
		_noise_in = float(_cfg.get("noise_every", 7.0))
		get_tree().call_group("yard", "on_loot_noise", lock.global_position, float(_cfg.get("noise", 0.3)))
		SoundKit.cue_at("dig", lock, -6.0, 40.0)
	if world and world.has_method("add_alert"):
		world.call("add_alert", float(_cfg.get("alert_per_second", 1.2)) * delta, "")
	if hack_progress >= hack_seconds:
		if world and world.has_method("add_alert"):
			world.call("add_alert", float(_cfg.get("alert_done", 10.0)), "vault cracked")
		_open("The vault is open. Every bot nearby heard it.")


## Text for the HUD's hack chip (ExtractFeedback), "" when there is nothing to show.
func hack_chip() -> String:
	if not cracking or is_open:
		return ""
	var pct := int(hack_progress / maxf(hack_seconds, 0.01) * 100.0)
	return "CRACKING VAULT  %d%%" % pct if _near else "CRACKER STOPPED  %d%%  GO BACK" % pct


# ---------------------------------------------------------------- opening
## With a key. The cracker path ends in _open() too.
func unlock(_player: Node = null) -> bool:
	if is_open:
		return false
	var k := usable_key()
	if k == "" or not Keyring.consume(k):
		return false
	get_tree().call_group("yard", "on_loot_noise", global_position, 0.12)
	_open("Opened the vault with a %s." % Loot.item_name(k))
	return true


func _open(message: String) -> void:
	is_open = true
	var was := cracking
	cracking = false
	set_process(false)
	if _cracker:
		_cracker.queue_free()
	chest.sealed = false
	_show_inside(true)
	_light_color(Color(0.3, 1.0, 0.4))
	lock.remove_from_group(LootInteract.INTERACT_GROUP)
	var hs := get_node_or_null("/root/HubState")
	if hs:
		hs.call("bump_stat", "rooms_opened")
	_say(message)
	SoundKit.cue_at("gate_unseal", lock, 0.0, 60.0)
	var glow := OmniLight3D.new()
	glow.name = "Glow"
	glow.light_color = Color(1.0, 0.82, 0.55)
	glow.light_energy = 0.0
	glow.omni_range = 4.2
	glow.position = Vector3(0, 3.3, -1.3) - CHAMBER
	add_child(glow)
	_door_shape.set_deferred("disabled", true)
	var tw := create_tween()
	tw.tween_property(glow, "light_energy", 2.2, 1.2)
	tw.parallel().tween_property(_door, "position", HINGE - CHAMBER + Vector3(0, 0, 0.10), 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(_door, "rotation:y", SWING, 3.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(_door_stands)
	if was:
		cracking_changed.emit(false)
	unlocked.emit(self)


## The open leaf is solid again as soon as nobody stands in it.
func _door_stands() -> void:
	if not is_inside_tree():
		return
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _door_shape.shape
	q.transform = _door_shape.global_transform
	for hit in get_world_3d().direct_space_state.intersect_shape(q, 16):
		if hit.collider is CharacterBody3D:
			get_tree().create_timer(0.5).timeout.connect(_door_stands)
			return
	_door_shape.set_deferred("disabled", false)


func _world() -> Node:
	return get_tree().get_first_node_in_group("yard") if is_inside_tree() else null


func _say(line: String) -> void:
	var w := _world()
	if w and w.has_method("log_msg"):
		w.call("log_msg", line)


## What the player presses [E] on (LootInteract's duck-typed interface).
class Lock extends Node3D:
	const RANGE := 3.4
	var vault: VaultRoom

	func _ready() -> void:
		name = "Lock"
		add_to_group(LootInteract.INTERACT_GROUP)

	func interact_available(_player: Node) -> bool:
		return not vault.is_open and not vault.cracking

	func interact_range() -> float:
		return RANGE

	func interact_time(_player: Node) -> float:
		return LockedRoom.UNLOCK_TIME

	func interact_prompt(_player: Node) -> String:
		var k := vault.usable_key()
		if k != "":
			return "Hold [E] to open the vault with %s" % Loot.item_name(k)
		return "Hold [E] to crack the vault: stay close for %d s, it's loud (%s)" % [int(vault.hack_seconds), vault.needs_text()]

	func interact_verb() -> String:
		return "Unlocking the vault" if vault.usable_key() != "" else "Clamping on the cracker"

	func interact_noise() -> float:
		return 0.1

	func interact_complete(player: Node) -> void:
		if vault.usable_key() != "":
			vault.unlock(player)
		else:
			vault.start_cracking()
