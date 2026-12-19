class_name HoldStock
extends RefCounted
## Stacks inside chassis holds (Holds), at any nesting depth: finding and
## spending items, topping up part-filled stacks while looting, and unpacking
## every hold when a run ends or a chassis is shipped home.
##
## "Run" holds belong to chassis in the robot's cargo bag; "home" holds to
## chassis in the stash. A chassis packed for a run must be empty
## (LoadoutBag), so nothing is ever in both.


## Every chassis with something inside among `insts`, outermost first.
static func containers(insts: Array) -> Array:
	var out: Array = []
	var queue: Array = insts.duplicate()
	while not queue.is_empty():
		var inst: Variant = queue.pop_front()
		if Holds.is_empty(inst):
			continue
		out.append(inst)
		queue.append_array(Holds.data_of(inst)["parts"])
	return out


## The robot of the run in progress, or null (at home, before it spawns).
static func run_player() -> PlayerRobot:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return null
	for n in tree.get_nodes_in_group("yard"):
		var p: Variant = n.get("player")
		if not n.is_queued_for_deletion() and is_instance_valid(p) and p is PlayerRobot:
			return p
	return null


static func run_containers() -> Array:
	var p := run_player()
	return containers(p.cargo_instances) if p != null else []


static func home_containers() -> Array:
	return containers(GameState.inventory)


static func count(boxes: Array, item_id: String) -> int:
	var n := 0
	for c in boxes:
		n += int((Holds.data_of(c)["items"] as Dictionary).get(item_id, 0))
	return n


## Takes one of an item out of the first hold that has it.
static func spend(boxes: Array, item_id: String) -> bool:
	for c in boxes:
		var items: Dictionary = Holds.data_of(c)["items"]
		var have := int(items.get(item_id, 0))
		if have <= 0:
			continue
		if have > 1:
			items[item_id] = have - 1
		else:
			items.erase(item_id)
			Holds._tidy(c)
		return true
	return false


# ------------------------------------------------------------ looting
## Puts up to `n` of an item in the robot's cargo: the part-filled stack in
## the bag first, then part-filled stacks in carried holds, then (with
## `new_cells`) free bag cells. Returns {total, hold, where}: how many went
## in, how many of those into holds, and the name of the last chassis used.
static func take_item(p: PlayerRobot, item_id: String, n: int, new_cells: bool = true) -> Dictionary:
	var per := InvItems.stack_size(item_id)
	var to_bag := mini(n, _stack_room(int(LootVault.run_items.get(item_id, 0)), per))
	var left := n - to_bag
	var in_holds := 0
	var where := ""
	for c in containers(p.cargo_instances):
		var items: Dictionary = Holds.data_of(c)["items"]
		var k := mini(left, _stack_room(int(items.get(item_id, 0)), per))
		if k > 0:
			items[item_id] = int(items[item_id]) + k
			left -= k
			in_holds += k
			where = PartDB.part_name(String(c["id"]))
	if new_cells:
		to_bag = p.stowable_items(item_id, to_bag + left)
	if to_bag > 0:
		LootVault.run_add_item(item_id, to_bag)
	return {"total": to_bag + in_holds, "hold": in_holds, "where": where}


## Room left in the last, part-filled stack (0 with no stack).
static func _stack_room(have: int, per: int) -> int:
	return (per - have % per) % per


# ------------------------------------------------------------ unpacking
## Empties a chassis and every chassis inside it.
## Returns {items: {id: n}, atts: [...], parts: [...]}.
static func drain(container: Dictionary) -> Dictionary:
	var out := {"items": {}, "atts": [], "parts": []}
	for c in containers([container]):
		var hd := Holds.data_of(c)
		for id in hd["items"]:
			out["items"][id] = int((out["items"] as Dictionary).get(id, 0)) + int(hd["items"][id])
		(out["atts"] as Array).append_array(hd["atts"])
		(out["parts"] as Array).append_array(hd["parts"])
		(c as Dictionary).erase("hold")
	return out


## Extract: everything inside the chassis in the bag becomes ordinary haul
## (the bag's size no longer matters), so banking, the debrief and the report
## each see it once. Call before the haul is read; a second call does nothing.
static func unpack_haul(p: PlayerRobot) -> void:
	p.cargo_entries()  # pads cargo_instances to match cargo_parts
	for inst in p.cargo_instances.duplicate():
		var got := drain(inst)
		for id in got["items"]:
			LootVault.run_add_item(String(id), int(got["items"][id]))
		p.cargo_attachments.append_array(got["atts"])
		for part in got["parts"]:
			p.cargo_parts.append(String(part["id"]))
			p.cargo_instances.append(part)
	# A worn chassis is the cargo bag and holds nothing itself; if an older
	# save left something in it, that goes to the stash.
	for worn in p.part_instances.values():
		if not Holds.is_empty(worn):
			bank(drain(worn))


## Puts drained contents in the stash for good: found mods are secured and
## stripped parts roll their salvage condition.
static func bank(got: Dictionary) -> void:
	for id in got["items"]:
		LootVault.add_item(String(id), int(got["items"][id]))
	for a in got["atts"]:
		GameState.add_attachment(a)
	for part in got["parts"]:
		if bool(part.get("plain", false)):
			part.erase("plain")
			part["condition"] = randf_range(GameState.SALVAGE_CONDITION.x, GameState.SALVAGE_CONDITION.y)
		FieldSwap._secure_mods(part)
		GameState.add_part(part)
