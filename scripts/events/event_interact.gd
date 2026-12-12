class_name EventInteract
extends Node
## The player's hands for raid event objects (supply pods, terminals). Added
## by RaidEvents as a child of the PlayerRobot, so it runs right after the
## robot's own interact step each physics frame and can take over the prompt
## when an event object is the closest thing. Holding interact (E / gamepad
## A) fills ev_hold_time(); taking damage resets the hold.
##
## Interactables join group "event_interactables" and implement:
##   ev_can_interact(player) -> bool, ev_position() -> Vector3,
##   ev_range() -> float, ev_hold_time() -> float,
##   ev_prompt(progress) -> String, ev_progress(progress), ev_interact(player)

const GROUP := "event_interactables"

var player: PlayerRobot
var progress: float = 0.0
var target: Node = null
## Set when the target changes while interact is still held (e.g. a door the
## player was unlocking just opened): the hold must be released before it can
## start on this event object, so a held E never rolls into a hack or pod.
var _need_release := false


func _ready() -> void:
	player = get_parent() as PlayerRobot
	if player:
		player.damaged.connect(func(_s: String, _a: Robot) -> void: _reset_progress())


func _physics_process(delta: float) -> void:
	if player == null or player.dead:
		_reset()
		return
	if not player.controls_enabled or not player.can_act():
		# A stagger or a short controls lock breaks the hold but keeps the
		# target, so an E still held afterwards isn't read as a stale press
		# on a "new" target (which would demand a release first).
		_reset_progress()
		return
	var t := nearest()
	if t != target:
		_reset()
		target = t
		_need_release = Input.is_action_pressed("interact")
	if _need_release and not Input.is_action_pressed("interact"):
		_need_release = false
	if t == null:
		return
	var p := String(t.call("ev_prompt", progress))
	if p == "":
		return
	if not bool(t.call("ev_can_interact", player)):
		player.prompt_text = p
		return
	# Loot or a wreck strictly closer than this wins (the robot already set
	# its prompt this frame).
	if player.prompt_text != "" and _loot_closer(t):
		_reset()
		return
	var need := float(t.call("ev_hold_time"))
	var held := Input.is_action_pressed("interact") and player.input_active() and not _need_release
	if held:
		progress += delta
		if player.loot_interact:
			player.loot_interact.progress = 0.0
		player.strip_progress = 0.0
		t.call("ev_progress", progress)
		if progress >= need:
			var done := t
			_reset()
			done.call("ev_interact", player)
			return
	elif progress > 0.0:
		_reset()
	player.prompt_text = String(t.call("ev_prompt", progress))


func nearest() -> Node:
	var best: Node = null
	var bd := INF
	var pp := player.global_position
	for n in player.get_tree().get_nodes_in_group(GROUP):
		if not is_instance_valid(n) or not n.has_method("ev_position"):
			continue
		var p: Vector3 = n.call("ev_position")
		var d := Vector2(p.x - pp.x, p.z - pp.z).length()
		if d < float(n.call("ev_range")) and d < bd:
			bd = d
			best = n
	return best


func _loot_closer(t: Node) -> bool:
	var p: Vector3 = t.call("ev_position")
	var pp := player.global_position
	var my_d := Vector2(p.x - pp.x, p.z - pp.z).length()
	for g in ["loot_containers", "locked_crates", "pickups"]:
		for n in player.get_tree().get_nodes_in_group(g):
			var n3 := n as Node3D
			if n3 == null:
				continue
			if g == "loot_containers" and n3.has_method("has_loot") and not n3.call("has_loot"):
				continue
			var d := Vector2(n3.global_position.x - pp.x, n3.global_position.z - pp.z).length()
			if d < my_d - 0.3 and d < 3.5:
				return true
	# Locked-room doors and dig sites (LootInteract's duck-typed group) that are
	# usable and closer win too, so a nearby raid terminal can't hijack E.
	for n in player.get_tree().get_nodes_in_group("loot_interactables"):
		var o := n as Node3D
		if o == null or not o.has_method("interact_available") or not o.call("interact_available", player):
			continue
		var d := Vector2(o.global_position.x - pp.x, o.global_position.z - pp.z).length()
		if d < my_d - 0.3 and d < float(o.call("interact_range")):
			return true
	# A wreck with parts left to strip (in the robot's strip range) that is
	# closer wins too, so holding E strips it instead of resetting the strip.
	for n in player.get_tree().get_nodes_in_group("wrecks"):
		var r := n as Robot
		if r == null or r == player or r.salvage.is_empty():
			continue
		var d := Vector2(r.global_position.x - pp.x, r.global_position.z - pp.z).length()
		if d < my_d - 0.3 and r.global_position.distance_to(pp) < PlayerRobot.STRIP_RANGE:
			return true
	return false


## Damage breaks the hold but keeps the target, so the player can keep
## holding E to start again without re-pressing.
func _reset_progress() -> void:
	if target and is_instance_valid(target) and progress > 0.0:
		target.call("ev_progress", 0.0)
	progress = 0.0


func _reset() -> void:
	if target and is_instance_valid(target) and progress > 0.0:
		target.call("ev_progress", 0.0)
	progress = 0.0
	target = null
