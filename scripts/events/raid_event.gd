class_name RaidEvent
extends Node3D
## Base class for one live raid event. The RaidEvents director creates it,
## adds it under the DeployWorld and calls begin() once, then tick(delta)
## every frame until it resolves with complete() or fail(). Subclasses keep
## their per-frame work cheap and must resolve sensibly when the player is
## far away (timers, kinematic movement, rival claims).

signal resolved(event: RaidEvent, success: bool)

var id: String = ""
var display_name: String = "Event"
var cfg: Dictionary = {}
var zone: String = "outer"
var director: Node            # RaidEvents
var world: Node3D             # DeployWorld (or a test stand-in)
var rng := RandomNumberGenerator.new()
var state: String = "active"  # active | completed | failed
var age: float = 0.0
var result_text: String = ""
var site: Vector3 = Vector3.ZERO   # where the event is marked on the map
var late_run: bool = false         # C63: started from a late-run slot (RaidEventDB.late_schedule)


func setup(p_id: String, p_cfg: Dictionary, p_zone: String, p_director: Node, p_world: Node3D, seed: int) -> void:
	id = p_id
	cfg = p_cfg
	zone = p_zone
	director = p_director
	world = p_world
	rng.seed = seed
	display_name = String(cfg.get("name", id.capitalize()))
	name = "Event_" + id


## Build nodes and announce. Return false if the event cannot run here (no
## valid spot); the director then drops it quietly.
func begin() -> bool:
	return true


func tick(_delta: float) -> void:
	pass


func is_active() -> bool:
	return state == "active"


## Minimap / tactical map markers: [{pos: Vector2 (x, z), kind, color, label, radius, pin}]
func markers() -> Array:
	return []


## One short line for the HUD objective box.
func objective() -> String:
	return ""


## The minimap scanner multiplier this event applies at a world position.
func scanner_mult_at(_pos: Vector2) -> float:
	return 1.0


func complete(text: String) -> void:
	if state != "active":
		return
	state = "completed"
	result_text = text
	resolved.emit(self, true)


func fail(text: String) -> void:
	if state != "active":
		return
	state = "failed"
	result_text = text
	resolved.emit(self, false)


# ------------------------------------------------------------- helpers
func player() -> Robot:
	if world == null:
		return null
	var p: Variant = world.get("player")
	return p if p is Robot and is_instance_valid(p) else null


func player_pos() -> Vector3:
	var p := player()
	return p.global_position if p else Vector3(0, 0, 1e6)


func dist_to_player(p: Vector3) -> float:
	var pp := player_pos()
	return Vector2(pp.x - p.x, pp.z - p.z).length()


func map_id() -> String:
	var m: Variant = world.get("map_id") if world else null
	return String(m) if m != null else MapDB.default_map()


func world_info() -> Dictionary:
	var wi: Variant = world.get("world_info") if world else null
	return wi if wi is Dictionary else {}


func enemy_director() -> Node:
	var d: Variant = world.get("director") if world else null
	return d if d is Node and is_instance_valid(d) else null


func log_msg(text: String) -> void:
	if director and director.has_method("log_msg"):
		director.log_msg(text)


func banner(text: String, seconds: float = 3.0) -> void:
	if director and director.has_method("banner"):
		director.banner(text, seconds)


func place_name(p: Vector3) -> String:
	var dn := RaidEventDB.district_name_at(world_info(), p)
	return dn if dn != "" else String(MapDB.zone(map_id(), MapDB.zone_at(map_id(), p)).get("name", "the yard"))


func time_left_text(seconds: float) -> String:
	var s := maxi(0, ceili(seconds))
	return "%d:%02d" % [s / 60, s % 60]


## Spawns a rogue bot of an existing roster type through the EnemyDirector
## (so it gets the brain, LOD sleep and kill alerts). Falls back to a bare
## EnemyRobot when there is no director (unit tests).
func spawn_enemy(type_id: String, pos: Vector3, overrides: Dictionary = {}) -> EnemyRobot:
	if not PartDB.enemy_types.has(type_id):
		return null
	var d := enemy_director()
	var e: EnemyRobot = null
	if d and d.has_method("_make_enemy"):
		e = d.call("_make_enemy", type_id, overrides, MapDB.zone_at(map_id(), pos), pos)
	else:
		var t: Dictionary = PartDB.enemy_types[type_id]
		e = EnemyRobot.new()
		e.display_name = String(overrides.get("name", t.get("name", type_id)))
		e.setup(t["loadout"], "enemy", false)
		e.enemy_type = type_id
		e.position = Vector3(pos.x, 0.3, pos.z)
		world.add_child(e)
		e.add_to_group("robots")
		e.target = player()
		e.player_target = e.target
	if e:
		e.set_meta("event", id)
		if world.has_method("_tag_robot"):
			world.call("_tag_robot", e)
	return e


## Wakes a bot the EnemyDirector put to sleep (it is far from the player).
func wake(r: Robot) -> void:
	var d := enemy_director()
	if d and d.has_method("_set_awake"):
		d.call("_set_awake", r, true, false)
	else:
		r.set_physics_process(true)
		r.set_process(true)
