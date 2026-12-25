class_name VaultRoom
extends LockedRoom
## The Vault Works vault: a strongroom behind a round door, opened with a code.
## Tyler 12-25: "a real accessible vault that requires a code which can be found
## as a lootable pickup during raid. The code should be punched in".
##
## Every raid has its own four digits. They are written on a code slip that
## turns up in ordinary containers (slip_for). Punched into the keypad beside
## the door (vault_keypad.gd) they open it, and the robot drives in: one
## strongroom chest at the back and a lesser container on each side.
##
## Data: data/loot/vault_works.json. Built by rustfield_districts.gd in place
## of the plain vault_lock model, on the deep plot Sites.VAULT. Models from
## tools/blender/build_vault.py; docs/vault.md.
## Coordinates below: metres, origin on the ground in the plane of the door,
## +Z out of the front. The vault_lock pieces are drawn at SCALE, sunk by SINK.

signal wrong_code(tries: int)

const ART := "res://art/rustfield/"
const SUFFIXES := ["", "_lod1", "_lod2"]
const RANGES := [0.0, 23.0, 63.0, 162.0]      # as rustfield_art.gd
const ITEM := "vault_code"
const SCALE := 1.25
const SINK := 0.40
const ORIGIN := Vector3(0.75, 0.0, -1.4)      # in the site's frame
const HINGE := Vector3(1.62, 0.0, 0.42) * SCALE
const SWING := deg_to_rad(97.0)
const SILL := 0.40                            # floor of the strongroom
const HALF := 3.10                            # inside: half width, back and front, ceiling
const BACK := -7.25
const FRONT := -1.28
const CEILING := 4.90
const LOCK_AT := Vector3(-2.44, 1.62, 1.02)
const CHEST_AT := Vector3(0, SILL, -5.75)
const SIDE_AT := Vector3(2.25, SILL, -3.7)
const DOOR_BOX := AABB(Vector3(-3.95, 0.08, -0.12), Vector3(3.85, 3.95, 0.9))   # from the hinge
const RAMP := 1.5
const LAMPS := [Vector3(0, 4.72, -2.9), Vector3(0, 4.72, -5.5)]
## Solid parts: [position, size]. The doorway is open from sill to crown.
const WALLS := [
	[Vector3(-3.10, 0.0, -7.25), Vector3(6.20, SILL, 5.97)],     # floor
	[Vector3(-1.78, 0.0, -1.28), Vector3(3.56, SILL, 1.78)],     # sill
	[Vector3(-3.55, 0.0, -7.60), Vector3(0.45, 5.60, 7.00)],     # left, right, back, roof
	[Vector3(3.10, 0.0, -7.60), Vector3(0.45, 5.60, 7.00)],
	[Vector3(-3.10, 0.0, -7.60), Vector3(6.20, 5.60, 0.35)],
	[Vector3(-3.10, CEILING, -7.25), Vector3(6.20, 0.70, 6.65)],
	[Vector3(-3.10, 0.0, -1.28), Vector3(1.32, 4.90, 2.18)],     # front, left and right of the door
	[Vector3(1.78, 0.0, -1.28), Vector3(1.32, 4.90, 2.18)],
	[Vector3(-1.78, 4.25, -1.28), Vector3(3.56, 0.68, 2.18)],    # crown: the tallest build is 3.65 m
	[Vector3(-3.10, SILL, -7.25), Vector3(6.20, 3.6, 0.56)],     # shelves along the back
	[Vector3(-3.10, SILL, -7.0), Vector3(0.36, 3.6, 5.70)],      # deposit boxes left and right
	[Vector3(2.74, SILL, -7.0), Vector3(0.36, 3.6, 5.70)],
]

static var _here := -1     # the art and data are in this build: unknown, no, yes

var code := ""
var tries := 0
var locked_left := 0.0
var chest: LootContainer
var keypad: VaultKeypad
var lock: Lock

var _cfg := {}
var _seed := 0
var _searched := 0         # containers looked through without the code in hand
var _told := false
var _look_in := 0.0
var _hinge: Node3D
var _levels: Array[MeshInstance3D] = []       # frame and door, in the district's paint
var _inside: Array[Node3D] = []
var _door_shape: CollisionShape3D
var _ramp_shape: CollisionShape3D
var _ramp: Node3D


static func available() -> bool:
	if _here < 0:
		_here = int(_complete())
	return _here == 1


static func _complete() -> bool:
	for part in ["vault_frame", "vault_door"]:
		for suffix: String in SUFFIXES:
			var path: String = ART + part + suffix + ".glb"
			if FileAccess.file_exists("res://project.godot") and not FileAccess.file_exists(path):
				return false
			if not ResourceLoader.exists(path):
				return false
	for stem in ["vault_bolts", "vault_ring", "vault_bank", "vault_rack_a", "vault_rack_b"]:
		if not WorldProps.has(stem):
			return false
	return not Loot.section("vault_works").is_empty()


## Where the vault_lock model would stand in the site, with the size it has here.
static func lock_pose() -> Transform3D:
	return Transform3D(Basis().scaled(Vector3.ONE * SCALE), ORIGIN - Vector3(0, SINK, 0))


## `site` is the frame of the Vault Works plot, `lock_art` the entry of the
## vault_lock model in RustfieldArt.parts: its materials are used again.
static func build(parent: Node3D, site: Transform3D, lock_art: Dictionary, map: String) -> VaultRoom:
	var v := VaultRoom.new()
	var frame := site * Transform3D(Basis(), ORIGIN)
	v._cfg = Loot.section("vault_works")
	v.map_id = map
	v.zone = MapDB.zone_at(map, frame.origin)
	v.tier = int((v._cfg.get("tiers", {}) as Dictionary).get(v.zone, 3))
	v.room_name = String(v._cfg.get("name", "Vault"))
	v.table_id = "room_t%d" % v.tier
	v.chest_table = String(v._cfg.get("chest", "room_chest_t%d" % v.tier))
	v.name = "VaultRoom"
	v._seed = hash(Vector2i(frame.origin.x, frame.origin.z)) | 1
	var middle := Vector3(0, 0, (BACK + FRONT) * 0.5)
	v.building = {"center": frame * middle, "size": Vector3(HALF * 2.0, CEILING, FRONT - BACK),
		"rot": frame.basis.get_euler().y, "zone": v.zone, "district": "Vault Works", "doors": [frame * LOCK_AT]}
	v._model(lock_art)
	v._shell()
	v._solid()
	v.transform = parent.transform.affine_inverse() * frame
	parent.add_child(v)
	return v


func _ready() -> void:
	var own := transform
	super()
	transform = own
	_new_code()
	keypad = VaultKeypad.new()
	keypad.position = LOCK_AT
	add_child(keypad)
	keypad.code_entered.connect(try_code)
	lock = Lock.new()
	lock.vault = self
	lock.position = LOCK_AT
	add_child(lock)
	chest = _container("strongroom_chest", CHEST_AT, 0.0, chest_table, _seed)
	chest.display_name = "Vault Chest"
	chest.room_chest = true
	var kinds: Array = _cfg.get("sides", ["safe", "weapon_locker"])
	for i in mini(2, kinds.size()):
		var s := -1.0 if i == 0 else 1.0
		_container(String(kinds[i]), Vector3(SIDE_AT.x * s, SIDE_AT.y, SIDE_AT.z), -s * PI * 0.5, table_id, _seed + 11 * (i + 1))
	_show_inside(false)


func _container(kind: String, at: Vector3, turn: float, table: String, loot_seed: int) -> LootContainer:
	var c := LootContainer.create(kind, map_id, zone, loot_seed)
	c.table_id = table
	c.cap_override = tier
	c.room_tier = tier
	c.sealed = true
	add_child(c)
	c.position = at
	c.rotation.y = turn
	containers.append(c)
	_inside.append(c)
	return c


## The shutters of an ordinary locked room have no place here.
func _add_door(_world_pos: Vector3) -> void:
	pass


# ------------------------------------------------------------------- code
## Four new digits for this raid, also on the slip that carries them.
func _new_code() -> void:
	var rng := RandomNumberGenerator.new()   # not the map's: a seed must not give the code away
	rng.randomize()
	code = "%04d" % rng.randi_range(0, 9999)
	LootVault.run_items.erase(ITEM)          # last raid's slip is worthless
	var slip: Dictionary = Loot.section("items").get(ITEM, {})
	slip["name"] = "Vault Code %s" % code
	slip["desc"] = "Four digits on a torn work order: %s. Punch them in at the keypad of the round door in Vault Works, in the Red Yard. Good for this raid only." % code


## Does the robot carry the slip?
static func slip_held() -> bool:
	return int(LootVault.run_items.get(ITEM, 0)) > 0


## What a searched container adds to its loot: the slip, or nothing. The
## chance grows towards the vault, and a robot that keeps searching always
## finds it (LootContainer.roll_contents).
static func slip_for(c: LootContainer) -> Array:
	if not c.is_inside_tree():
		return []
	for n in c.get_tree().get_nodes_in_group(GROUP):
		if n is VaultRoom:
			return (n as VaultRoom)._slip(c)
	return []


func _slip(c: LootContainer) -> Array:
	if is_open or slip_held() or c.room_tier > 0:
		return []
	_searched += 1
	var chance: Dictionary = _cfg.get("slip_chance", {})
	var p := float(chance.get(c.zone, 0.05))
	if c.global_position.distance_to(global_position) < float(_cfg.get("near_radius", 60.0)):
		p = maxf(p, float(chance.get("near", 0.3)))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([c.loot_seed, code])
	if rng.randf() >= p and _searched < int(_cfg.get("sure_after", 14)):
		return []
	_searched = 0
	return [{"kind": "item", "id": ITEM}]


func usable_key() -> String:
	return ""


func needed_key_name() -> String:
	return "the vault code"


func unlock(_player: Node = null) -> bool:
	return false                              # keys do nothing here


func use_keypad(robot: PlayerRobot) -> void:
	if not is_open and locked_left <= 0.0:
		keypad.open_for(robot, code if slip_held() else "")


func try_code(digits: String) -> bool:
	if is_open or locked_left > 0.0:
		return false
	if digits == code:
		LootVault.run_items.erase(ITEM)
		keypad.say("OPEN", VaultKeypad.GREEN, 1.0)
		_open()
		return true
	tries += 1
	wrong_code.emit(tries)
	SoundKit.cue_at("deny", lock, 0.0, 40.0)
	if tries % maxi(1, int(_cfg.get("tries", 3))) == 0:
		locked_left = float(_cfg.get("lockout_seconds", 20.0))
		keypad.close()
		keypad.say("LOCKED OUT", VaultKeypad.RED, locked_left)
		var world := _world()
		if world and world.has_method("add_alert"):
			world.call("add_alert", float(_cfg.get("lockout_alert", 12.0)), "vault alarm")
		get_tree().call_group("yard", "on_loot_noise", lock.global_position, float(_cfg.get("lockout_noise", 0.5)))
		_say("Wrong code. The vault keypad locked for %d seconds and set off the alarm." % int(locked_left))
	else:
		keypad.say("WRONG CODE", VaultKeypad.RED, 1.1)
	return false


func _process(delta: float) -> void:
	locked_left = maxf(0.0, locked_left - delta)
	if _told or is_open:
		return
	_look_in -= delta
	if _look_in <= 0.0:
		_look_in = 0.4
		if slip_held():
			_told = true
			_say("You found the vault code: %s. Punch it in at the round door in Vault Works." % code)


# ---------------------------------------------------------------- opening
func _open() -> void:
	is_open = true
	for c: LootContainer in containers:
		c.sealed = false
	_show_inside(true)
	keypad.set_lamp(VaultKeypad.GREEN)
	lock.remove_from_group(LootInteract.INTERACT_GROUP)
	HubState.bump_stat("rooms_opened")
	_say("The vault is open.")
	get_tree().call_group("yard", "on_loot_noise", global_position, float(_cfg.get("open_noise", 0.15)))
	SoundKit.cue_at("gate_unseal", lock, 0.0, 60.0)
	_door_shape.set_deferred("disabled", true)
	var tw := create_tween()
	tw.tween_interval(0.7)                    # the pilot sees OPEN first
	tw.tween_callback(keypad.close)
	tw.tween_property(_hinge, "position:z", HINGE.z + 0.12, 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(_hinge, "rotation:y", SWING, 3.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(_door_stands)
	tw.tween_property(_ramp, "position:z", 0.0, 0.8).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func() -> void: _ramp_shape.set_deferred("disabled", false))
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


func _show_inside(on: bool) -> void:
	for n in _inside:
		n.visible = on


# ------------------------------------------------------------------ model
func _model(lock_art: Dictionary) -> void:
	var holder := Transform3D(Basis().scaled(Vector3.ONE * SCALE), Vector3(0, -SINK, 0))
	_hinge = Node3D.new()
	_hinge.name = "Door"
	_hinge.position = HINGE
	add_child(_hinge)
	for level in SUFFIXES.size():
		var source: Mesh = lock_art.levels[level].mesh
		_levels.append(_part("vault_frame", level, source, self, holder))
		_levels.append(_part("vault_door", level, source, _hinge, holder))
		_inside.append(_baked("vault_bolts", level, _hinge, holder))
		_inside.append(_baked("vault_ring", level, self, holder))
		# Shelves along the back, deposit boxes down both sides.
		for x in [-2.05, 0.0, 2.05]:
			var mirror := Basis().scaled(Vector3(-1.0 if x > 0.0 else 1.0, 1, 1))
			_inside.append(_baked("vault_rack_a" if x == 0.0 else "vault_rack_b", level, self, Transform3D(mirror, Vector3(x, SILL, BACK + 0.02))))
		for s in [-1.0, 1.0]:
			for i in 3:
				_inside.append(_baked("vault_bank", level, self, Transform3D(Basis(Vector3.UP, -s * PI * 0.5), Vector3(s * (HALF - 0.01), SILL, -2.30 - 1.9 * i))))


func _part(stem: String, level: int, source: Mesh, parent: Node3D, at: Transform3D) -> MeshInstance3D:
	var scene := (load(ART + stem + String(SUFFIXES[level]) + ".glb") as PackedScene).instantiate()
	var mesh: Mesh = (scene.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh.duplicate()
	scene.free()
	for i in mesh.get_surface_count():
		var paint := String(mesh.surface_get_material(i).resource_name)
		for j in source.get_surface_count():
			if String(source.surface_get_material(j).resource_name) == paint:
				mesh.surface_set_material(i, source.surface_get_material(j))
	return _place(stem, mesh, level, parent, at)


func _baked(stem: String, level: int, parent: Node3D, at: Transform3D) -> MeshInstance3D:
	var mi := _place(stem, WorldProps.mesh(stem, level), level, parent, at)
	mi.material_override = WorldProps.material(stem)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _place(stem: String, mesh: Mesh, level: int, parent: Node3D, at: Transform3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "%s%d" % [stem.to_pascal_case(), level]
	mi.mesh = mesh
	mi.transform = at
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
	for mi in _levels:
		palette.call("_apply_level", mi, "vault_works", "vault_lock", choice)


# ------------------------------------------------- concrete, steel, floor
func _shell() -> void:
	var out := WorldGen._Geo.new()
	_outside(out)
	var hull := _commit(out, "Strongroom", RANGES[3])
	hull.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var inner := WorldGen._Geo.new()
	_lining(inner)
	var room := _commit(inner, "Lining", 63.0)
	room.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_inside.append(room)
	var tray := WorldGen._Geo.new()
	_ramp_plates(tray)
	_ramp = Node3D.new()
	_ramp.name = "Ramp"
	_ramp.position.z = -RAMP - 0.15           # slides out from under the sill
	add_child(_ramp)
	var plates := MeshInstance3D.new()
	plates.name = "Plates"
	plates.mesh = tray.to_mesh(func(f: String) -> Material: return SurfaceMats.family(f, false))
	plates.set_meta("no_auto_surface", true)
	plates.visibility_range_end = 63.0
	_ramp.add_child(plates)
	_inside.append(_ramp)
	var tube := StandardMaterial3D.new()
	tube.albedo_color = Color(1.0, 0.92, 0.76)
	tube.emission_enabled = true
	tube.emission = Color(1.0, 0.84, 0.58)
	tube.emission_energy_multiplier = 2.2
	for at: Vector3 in LAMPS:
		var strip := MeshInstance3D.new()
		var bar := BoxMesh.new()
		bar.size = Vector3(1.5, 0.05, 0.16)
		strip.mesh = bar
		strip.material_override = tube
		strip.position = at
		strip.set_meta("no_auto_surface", true)
		strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(strip)
		_inside.append(strip)
		var glow := OmniLight3D.new()
		glow.light_color = Color(1.0, 0.86, 0.64)
		glow.light_energy = 1.7
		glow.omni_range = 5.2
		glow.omni_attenuation = 0.8
		glow.position = at - Vector3(0, 0.55, 0)
		glow.distance_fade_enabled = true
		glow.distance_fade_begin = 30.0
		glow.distance_fade_length = 10.0
		add_child(glow)
		_inside.append(glow)


func _commit(g, label: String, reach: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = label
	mi.mesh = g.to_mesh(func(f: String) -> Material: return SurfaceMats.family(f, false))
	mi.set_meta("no_auto_surface", true)
	mi.visibility_range_end = reach
	add_child(mi)
	return mi


static func _box(g, at: Vector3, size: Vector3, color: Color, turn := 0.0) -> void:
	g.box(Transform3D(Basis(Vector3.UP, turn), at), size, color, true)


## The bunker as the street sees it: cast walls in lifts, buttresses, a heavy
## coping, a steel hood over the door and vents on the flank.
static func _outside(g) -> void:
	var stone := Color("887762")
	var iron := Color("5a564c")
	var rust := Color("86472a")
	g.use("concrete")
	for i in 4:                               # four lifts, each a little lighter
		var y := 0.70 + i * 1.40
		var tone := stone.darkened(0.22 - 0.045 * i)
		for s in [-1.0, 1.0]:
			_box(g, Vector3(s * 3.325, y, -4.1), Vector3(0.45, 1.375, 7.0), tone)
			_box(g, Vector3(s * 2.60, y, -1.0), Vector3(1.0, 1.375, 0.80), tone.darkened(0.05))
		_box(g, Vector3(0, y, -7.425), Vector3(6.20, 1.375, 0.35), tone)
		for s in [-1.0, 1.0]:                 # recessed joints between the lifts
			_box(g, Vector3(s * 3.30, y + 0.70, -4.1), Vector3(0.42, 0.05, 6.96), tone.darkened(0.45))
	_box(g, Vector3(0, 5.25, -4.1), Vector3(6.20, 0.70, 7.0), stone.darkened(0.12))
	_box(g, Vector3(0, 5.70, -4.1), Vector3(7.36, 0.24, 7.26), stone.darkened(0.02))
	_box(g, Vector3(0, 5.88, -4.1), Vector3(7.02, 0.16, 6.90), stone.darkened(0.30))
	for s in [-1.0, 1.0]:                     # buttresses with a sloped foot
		for z in [-2.6, -4.6, -6.6]:
			_box(g, Vector3(s * 3.60, 2.45, z), Vector3(0.14, 4.90, 0.50), stone.darkened(0.16))
			_box(g, Vector3(s * 3.61, 0.30, z), Vector3(0.18, 0.60, 0.62), stone.darkened(0.33))
	g.use("steel")
	_box(g, Vector3(0, 5.05, 0.35), Vector3(6.40, 0.16, 1.50), iron)
	_box(g, Vector3(0, 5.20, 1.06), Vector3(6.44, 0.30, 0.09), rust)
	for s in [-1.0, 1.0]:
		_box(g, Vector3(s * 3.12, 2.5, 0.15), Vector3(0.18, 5.0, 1.30), iron.darkened(0.25))
		for y in [0.9, 2.3, 3.7]:
			_box(g, Vector3(s * 3.16, y, 0.15), Vector3(0.20, 0.15, 1.38), rust)
	for i in 7:                               # louvres on the right flank
		_box(g, Vector3(3.60, 2.9 + i * 0.15, -3.6), Vector3(0.10, 0.05, 1.30), iron)
	_box(g, Vector3(3.57, 3.35, -3.6), Vector3(0.06, 1.24, 1.46), Color("262421"))
	for i in 9:                               # cleanout panel at the back
		_box(g, Vector3(0, 0.9 + i * 0.28, -7.62), Vector3(2.6, 0.19, 0.04), iron if i % 3 else rust)
	for z in [-2.0, -6.2]:                    # roof vents
		g.cyl(Transform3D(Basis(), Vector3(1.9, 6.22, z)), 0.30, 0.30, 0.55, iron, 14)
		g.cyl(Transform3D(Basis(), Vector3(1.9, 6.55, z)), 0.44, 0.10, 0.16, rust, 14)
	g.use("rust")                             # worn plates in front of the sill
	for i in 5:
		_box(g, Vector3(-1.9 + i * 0.95, 0.020, 2.55), Vector3(0.92, 0.036, 1.30), Color("645e51").darkened(0.10 + 0.07 * (i % 3)))
	g.use("paint")                            # the arc the door swings through
	for i in 15:
		if i % 5 == 3:
			continue
		var a := deg_to_rad(92.0 + i * 5.6)
		var p := Vector3(HINGE.x, 0.045, HINGE.z) + Vector3(cos(a), 0, sin(a)) * 4.05
		if p.z > 0.95:
			_box(g, p, Vector3(0.30, 0.008, 0.09), Color("aa7734").darkened(0.06 * (i % 4)), -a - PI * 0.5)


## Riveted steel plates on every side, ribs under the ceiling, a floor of
## tread plates, and the inner face of the front wall with its round hole.
static func _lining(g) -> void:
	var plate := Color("59605c")
	var rib := Color("3a3d3a")
	var depth := FRONT - BACK
	g.use("steel")
	for i in 6:
		for j in 6:
			_box(g, Vector3(-2.58 + i * 1.033, SILL - 0.02, BACK + (j + 0.5) * depth / 6.0),
				Vector3(1.015, 0.04, depth / 6.0 - 0.018), plate.darkened(0.16 + 0.05 * ((i * 5 + j * 3) % 4)))
	_box(g, Vector3(0, SILL - 0.06, (BACK + FRONT) * 0.5), Vector3(6.2, 0.04, depth), Color("1d1c1a"))
	g.use("paint")
	for s in [-1.0, 1.0]:                     # worn lane markings to the chest
		for j in 9:
			if (j + int(s)) % 4 != 1:
				_box(g, Vector3(s * 1.45, SILL + 0.003, -1.75 - j * 0.42), Vector3(0.09, 0.006, 0.31), Color("aa7734").darkened(0.05 * (j % 3)))
	g.use("steel")
	for s in [-1.0, 1.0]:
		_box(g, Vector3(s * (HALF - 0.015), 2.65, (BACK + FRONT) * 0.5), Vector3(0.03, 4.5, depth), plate.darkened(0.3))
	_box(g, Vector3(0, 2.65, BACK + 0.01), Vector3(6.2, 4.5, 0.02), plate.darkened(0.3))
	_box(g, Vector3(0, CEILING - 0.02, (BACK + FRONT) * 0.5), Vector3(6.2, 0.04, depth), plate.darkened(0.35))
	for j in 5:
		_box(g, Vector3(0, CEILING - 0.10, BACK + 0.6 + j * 1.2), Vector3(6.2, 0.20, 0.14), rib)
	for s in [-1.0, 1.0]:
		_box(g, Vector3(s * 2.93, 4.28, (BACK + FRONT) * 0.5), Vector3(0.34, 0.16, depth), rib)
		for j in 12:
			g.cyl(Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(s * 2.75, 4.28, BACK + 0.3 + j * 0.49)), 0.028, 0.028, 0.03, plate, 6)
	for at: Vector3 in LAMPS:
		_box(g, at + Vector3(0, 0.07, 0), Vector3(1.7, 0.09, 0.30), rib)
	g.use("rust")
	_box(g, Vector3(0, SILL + 0.025, CHEST_AT.z), Vector3(1.9, 0.05, 1.25), Color("5e4a38"))
	g.use("steel")
	# Front wall from the inside: a sheet from the hole out to the corners.
	var c := Vector2(0, 1.985 * SCALE - SINK)
	var r := 1.66 * SCALE
	const N := 64
	for i in N:
		var a0 := TAU * i / N
		var a1 := TAU * (i + 1) / N
		var p0 := c + Vector2.from_angle(a0) * r
		var p1 := c + Vector2.from_angle(a1) * r
		var q0 := _to_edge(c, a0)
		var q1 := _to_edge(c, a1)
		var tone := plate.darkened(0.26 + 0.03 * (i / 8 % 3))
		var z := FRONT
		var way := Vector3.FORWARD
		g._tri(Vector3(p0.x, p0.y, z), Vector3(q0.x, q0.y, z), Vector3(q1.x, q1.y, z), way, tone)
		g._tri(Vector3(p0.x, p0.y, z), Vector3(q1.x, q1.y, z), Vector3(p1.x, p1.y, z), way, tone)


## From the middle of the hole in direction `a` to the edge of the wall.
static func _to_edge(c: Vector2, a: float) -> Vector2:
	var d := Vector2.from_angle(a)
	var t := INF
	if absf(d.x) > 0.0001:
		t = minf(t, (HALF * signf(d.x) - c.x) / d.x)
	if absf(d.y) > 0.0001:
		t = minf(t, ((CEILING if d.y > 0.0 else SILL - 0.05) - c.y) / d.y)
	return c + d * t


## Tread over the round sill and the plate that slides out in front of it.
static func _ramp_plates(g) -> void:
	var tone := Color("6a675c")
	var tilt := atan2(SILL, RAMP)
	g.use("steel")
	_box(g, Vector3(0, SILL - 0.02, -0.40), Vector3(2.1, 0.04, 1.84), tone.darkened(0.1))
	var slope := Transform3D(Basis(Vector3.RIGHT, tilt), Vector3(0, SILL * 0.5 - 0.02, 0.50 + RAMP * 0.5))
	g.box(slope, Vector3(2.6, 0.05, RAMP + 0.06), tone, true)
	for s in [-1.0, 1.0]:
		g.box(slope.translated_local(Vector3(s * 1.27, 0.03, 0)), Vector3(0.07, 0.09, RAMP + 0.04), Color("86472a"), true)
	for i in 8:
		g.box(slope.translated_local(Vector3(0, 0.032, -0.62 + i * 0.178)), Vector3(2.4, 0.016, 0.035), tone.lightened(0.12), true)


func _solid() -> void:
	var body := StaticBody3D.new()
	body.name = "Walls"
	body.collision_mask = 0
	add_child(body)
	for row: Array in WALLS:
		_block(body, (row[0] as Vector3) + (row[1] as Vector3) * 0.5, row[1])
	_ramp_shape = _block(body, Vector3.ZERO, Vector3(3.4, 0.2, RAMP / cos(atan2(SILL, RAMP))))
	var tilt := Basis(Vector3.RIGHT, atan2(SILL, RAMP))
	_ramp_shape.transform = Transform3D(tilt, Vector3(0, SILL * 0.5, 0.50 + RAMP * 0.5) - tilt.y * 0.1)
	_ramp_shape.disabled = true
	var leaf := StaticBody3D.new()
	leaf.name = "Leaf"
	leaf.collision_mask = 0
	_hinge.add_child(leaf)
	_door_shape = _block(leaf, DOOR_BOX.get_center(), DOOR_BOX.size)


static func _block(body: StaticBody3D, at: Vector3, size: Vector3) -> CollisionShape3D:
	var box := BoxShape3D.new()
	box.size = size
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.position = at
	body.add_child(shape)
	return shape


func _world() -> Node:
	return get_tree().get_first_node_in_group("yard") if is_inside_tree() else null


func _say(line: String) -> void:
	var w := _world()
	if w and w.has_method("log_msg"):
		w.call("log_msg", line)


## What the player presses [E] on (LootInteract's duck-typed interface).
class Lock extends Node3D:
	const RANGE := 3.2
	var vault: VaultRoom

	func _ready() -> void:
		name = "Lock"
		add_to_group(LootInteract.INTERACT_GROUP)

	func interact_available(_player: Node) -> bool:
		return not vault.is_open and not vault.keypad.in_use() \
			and Time.get_ticks_msec() - vault.keypad.closed_msec > 300

	func interact_range() -> float:
		return RANGE

	func interact_time(_player: Node) -> float:
		return -1.0 if vault.locked_left > 0.0 else 0.0

	func interact_prompt(_player: Node) -> String:
		if vault.locked_left > 0.0:
			return "Keypad locked for %d s" % ceili(vault.locked_left)
		if VaultRoom.slip_held():
			return "[E] Punch in the vault code"
		return "[E] Vault keypad: the code is on a slip somewhere in this yard"

	func interact_verb() -> String:
		return "Stepping up to the keypad"

	func interact_noise() -> float:
		return 0.0

	func interact_complete(player: Node) -> void:
		vault.use_keypad(player as PlayerRobot)
