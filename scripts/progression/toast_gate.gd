class_name ToastGate
extends RefCounted
## Keeps pilot toasts (LevelToast, MilestoneToast) off the run-end screens.
## DeployWorld calls hold(self) when a run ends; from then on cards wait here
## and play in the mech bay, once that world has left the tree. Pilot level
## cards are dropped instead: LevelUpScreen shows those after the debrief.

static var _owner_id: int = 0   # instance id of the world holding the gate (0 = open)
static var _waiting: Array = []


static func is_held() -> bool:
	return _owner_id != 0


## Holds every toast until `owner` leaves the tree. Cards already on screen
## are put away too and finish their time later.
static func hold(owner: Node) -> void:
	if owner == null or not owner.is_inside_tree() or _owner_id == owner.get_instance_id():
		return
	_owner_id = owner.get_instance_id()
	owner.tree_exited.connect(_release.bind(_owner_id), CONNECT_ONE_SHOT)
	for t in owner.get_tree().get_nodes_in_group(LevelToast.GROUP):
		t.get_parent().remove_child(t)
		_waiting.append(t)


## Shows a toast now (deferred), or once the gate opens.
static func add(t: CanvasLayer) -> void:
	(func() -> void: _place(t)).call_deferred()


static func _place(t: CanvasLayer) -> void:
	if not is_instance_valid(t):
		return
	var tree := Engine.get_main_loop() as SceneTree
	if is_held():
		_waiting.append(t)
	elif tree != null and tree.root != null:
		tree.root.add_child(t)
	else:
		t.free()


static func _release(id: int) -> void:
	if id != _owner_id:
		return
	_owner_id = 0
	var list := _waiting
	_waiting = []
	for t in list:
		if is_instance_valid(t):
			add(t)
