class_name EnemyRobot
extends Robot
## Rogue bot body for the Outer Yard. Thin shell: physics, weapons and the
## name tag live here; all decisions are made by the brain
## (scripts/ai/ai_brain.gd): perception, roles, squads, cover, aiming.
## Uses the same parts as the player, so everything it carries is salvage.
##
## Public API kept for yard.gd / tests: target, home, state ("patrol",
## "investigate", "search", "engage", "take_cover", "flank", "retreat"),
## detect_range, aim_error_deg, alert(spread), has_line_of_sight().

const AIBrainScript := preload("res://scripts/ai/ai_brain.gd")

var target: Robot
var home: Vector3
var state: String = "patrol"
var detect_range: float = 30.0
var aim_error_deg: float = 4.0
## Optional: key into PartDB.enemy_types (else matched by display_name).
var enemy_type: String = ""
## Optional role override: skirmisher / trooper / brawler / sentinel.
var role: String = ""
var brain: RefCounted
var name_tag: Label3D


func _ready() -> void:
	add_to_group("enemies")
	home = global_position
	name_tag = Label3D.new()
	name_tag.text = display_name
	name_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_tag.pixel_size = 0.008
	name_tag.font_size = 40
	name_tag.outline_size = 8
	name_tag.modulate = Color(1.0, 0.5, 0.4)
	name_tag.position = Vector3(0, chest_height + 1.6, 0)
	add_child(name_tag)
	died.connect(func(_r: Robot) -> void: _refresh_tag())
	brain = AIBrainScript.new(self)


func _physics_process(delta: float) -> void:
	robot_tick(delta)
	if dead:
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		return
	brain.physics(delta)


func alert(spread_to_allies: bool) -> void:
	if brain:
		brain.alert(spread_to_allies)
	elif not dead:
		state = "engage"


func has_line_of_sight() -> bool:
	if target == null or not is_instance_valid(target):
		return false
	var q := PhysicsRayQueryParameters3D.create(chest_point(), target.chest_point(), 1, exclude_rids)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _on_damaged(_slot: String, attacker: Robot) -> void:
	if attacker and is_instance_valid(attacker) and attacker.team != team:
		if target == null or not is_instance_valid(target) or target.dead:
			target = attacker
	if brain:
		brain.on_damaged(_slot, attacker)
	else:
		alert(true)


func _refresh_tag() -> void:
	if name_tag == null:
		return
	if dead:
		name_tag.modulate = Color(1.0, 0.85, 0.4)
		var n := salvage.size()
		name_tag.text = "WRECK: %s\n%d part%s to strip" % [display_name, n, "" if n == 1 else "s"] if n > 0 else "WRECK: %s\n(stripped)" % display_name


func _process(_delta: float) -> void:
	if dead:
		_refresh_tag()
