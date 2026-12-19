class_name RaidCleanup
extends RefCounted
## Tyler 12/18: once a loot container or a fallen robot's wreck is empty
## (looted, stripped or shredded, and nothing stashed in it), it leaves the
## raid: it sinks into the ground, its floating label and map marker go and
## it can't be interacted with any more.
##
## The node is retired rather than freed (events, rivals and the director may
## still hold a reference to it): it leaves its groups ("wrecks" /
## loot_containers, which the minimap, compass and Interact read), its label
## and colliders switch off, and after the sink it is hidden and stops
## processing.
##
## Never touched: the pilot's own bot, the recoverable lost wreck (C57, it
## has its own RECOVERED plate), and anything a loot window has open
## (LOOTING_META) - that one is checked again when the window closes.

const CLEARED_META := "raid_cleared"
## Set by LootScreen while its window shows this source.
const LOOTING_META := "loot_window_open"
const SINK_TIME := 0.9
const SINK_DEPTH := 1.4


## True when `n` has nothing left in it for anyone.
static func is_empty(n: Node) -> bool:
	if n is LootContainer:
		var c := n as LootContainer
		return c.is_searched and not c.has_loot()
	if n is Robot:
		var r := n as Robot
		return r.dead and r.salvage.is_empty() and r.stash.is_empty() and r.salvage_scrap <= 0
	return false


## True when `n` is the kind of thing that gets cleared away when empty.
static func applies_to(n: Node) -> bool:
	if n == null or not is_instance_valid(n) or not n.is_inside_tree():
		return false
	if n.has_meta(CLEARED_META) or n.has_meta(LOOTING_META):
		return false
	if n is LootContainer:
		return n.is_in_group(LootContainer.GROUP) and not (n as LootContainer).sealed
	if n is Robot:
		var r := n as Robot
		return r.dead and r.team != "player" and r.is_in_group("wrecks") and not r.is_in_group(WreckRecovery.GROUP)
	return false


## Checks at the end of this frame (so a loot window opening this frame on
## a just-searched, empty container still gets to show it).
static func request(n: Node) -> void:
	if n != null and is_instance_valid(n) and n.is_inside_tree():
		Callable(RaidCleanup, "_try_clear_id").call_deferred(n.get_instance_id())


## Deferred entry point: the node may have been freed by the time it runs,
## so it travels as an instance id rather than a typed Node.
static func _try_clear_id(id: int) -> void:
	var n := instance_from_id(id) as Node
	if n != null and is_instance_valid(n):
		try_clear(n)


## Retires `n` if it applies and is empty. Returns true if it did.
static func try_clear(n: Node) -> bool:
	if not applies_to(n) or not is_empty(n):
		return false
	retire(n as Node3D)
	return true


static func is_cleared(n: Node) -> bool:
	return n != null and is_instance_valid(n) and n.has_meta(CLEARED_META)


static func retire(n: Node3D) -> void:
	n.set_meta(CLEARED_META, true)
	if n is LootContainer:
		n.remove_from_group(LootContainer.GROUP)
		for sb in n.find_children("*", "CollisionObject3D", true, false):
			(sb as CollisionObject3D).collision_layer = 0
	else:
		n.remove_from_group("wrecks")
		var r := n as Robot
		r.set_physics_process(false)  # no gravity / floor push-back while it sinks
		r.collision_mask = 0
		for a in r.hitboxes:
			if is_instance_valid(a):
				a.collision_layer = 0
	for l in n.find_children("*", "Label3D", true, false):
		(l as Label3D).visible = false
	var tw := n.get_tree().create_tween()
	tw.tween_property(n, "global_position:y", n.global_position.y - SINK_DEPTH, SINK_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void:
		if is_instance_valid(n):
			n.visible = false
			n.process_mode = Node.PROCESS_MODE_DISABLED)
