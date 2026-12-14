class_name LoadoutBag
extends RefCounted
## C84 pre-run loadout bag. In the mech bay the pilot packs spare stash parts
## (a spare weapon, a spare core, a chip...) into the cargo bag before LINK
## IN. They ride in the bag as your own parts (FieldSwap.field_owned), so a
## packed spare can be worn mid-run from Tab. Rules, like the gadget belt:
##  - Extract: packed parts you still carry come home (mods written back);
##    ones you dropped stay in the yard (FieldSwap.settle).
##  - Link severed (death, quit, crash on relaunch): every packed part that
##    rode along leaves the stash, mods and all. The carried list is saved
##    in GameState.active_run["packed"] so a crash settles the same way.
##  - Junkyard bot runs leave the bag at home: they risk nothing.
## Packed parts may use at most `loadout_bag_share` of the bag's cells
## (data/inventory.json) so there is always room for loot.
## The list is GameState.packed_bag (stash uids, saved) and stays packed
## between runs; equipping, selling or losing a part unpacks it.


## Packed stash uids that are still valid (owned, not fitted, not junk).
static func packed() -> Array:
	var out: Array = []
	for u in GameState.packed_bag:
		var uid := String(u)
		if not out.has(uid) and _packable_inst(uid) == "":
			out.append(uid)
	if out.size() != GameState.packed_bag.size():
		GameState.packed_bag = out.duplicate()
	return out


static func is_packed(uid: String) -> bool:
	return packed().has(uid)


## Cargo grid the deployed build will have (same math as PlayerRobot).
static func dims() -> Vector2i:
	var stats := GameState.compute_stats(GameState.loadout, GameState.equipped_instances())
	return InvItems.cargo_dims(int(stats.get("cargo", 6)) + Perks.cargo_bonus())


static func share() -> float:
	return clampf(InvItems.num("loadout_bag_share", 0.5), 0.0, 1.0)


## Cells packed parts may use: share of the bag, at least one part's worth.
static func cell_cap() -> int:
	var d := dims()
	return int(floor(float(d.x * d.y) * share()))


static func entries(uids: Variant = null) -> Array:
	var out: Array = []
	for uid in (uids as Array if uids is Array else packed()):
		var inst := GameState.get_instance(String(uid))
		if inst.is_empty():
			continue
		out.append({"key": String(uid), "kind": "part", "id": String(inst["id"]), "size": InvItems.part_size(String(inst["id"])), "ref": inst})
	return out


## The packed parts laid out in the deployed build's cargo grid.
static func bag(uids: Variant = null) -> GridBag:
	var d := dims()
	return GridBag.build(d.x, d.y, entries(uids), {})


static func used_cells(uids: Variant = null) -> int:
	var n := 0
	for e in entries(uids):
		var s: Vector2i = e["size"]
		n += s.x * s.y
	return n


## Credits the packed parts are worth (Gearhead's prices, like the haul).
static func value(uids: Variant = null) -> int:
	var v := 0
	for e in entries(uids):
		v += HaulValue.part_value(e["ref"])
	return v


static func _packable_inst(uid: String) -> String:
	var inst := GameState.get_instance(uid)
	if inst.is_empty():
		return "That part isn't in your stash."
	if GameState.is_equipped(uid):
		return "%s is fitted. Only spare stash parts go in the bag." % PartDB.part_name(String(inst["id"]))
	if PartDB.is_junk(String(inst["id"])) or bool(inst.get(FieldSwap.JUNK_MARK, false)):
		return "Junk parts stay in the yard."
	if Holds.is_container(inst) and not Holds.is_empty(inst):
		return "Empty the %s's hold first." % PartDB.part_name(String(inst["id"]))
	return ""


## Why `uid` can't be packed now, or "".
static func pack_block(uid: String) -> String:
	var why := _packable_inst(uid)
	if why != "":
		return why
	var cur := packed()
	if cur.has(uid):
		return ""
	var next := cur.duplicate()
	next.append(uid)
	if used_cells(next) > cell_cap():
		return "Bag limit: packed spares may fill %d of %d cells (the rest is kept for loot)." % [cell_cap(), dims().x * dims().y]
	if not bag(next).overflow.is_empty():
		return "No room in the bag for that shape."
	return ""


## Packs a stash part. Returns "" or why not.
static func pack(uid: String) -> String:
	var why := pack_block(uid)
	if why != "":
		return why
	if not GameState.packed_bag.has(uid):
		GameState.packed_bag.append(uid)
		GameState.save_game()
	return ""


static func unpack(uid: String) -> void:
	if GameState.packed_bag.has(uid):
		GameState.packed_bag.erase(uid)
		GameState.save_game()


static func toggle(uid: String) -> String:
	if is_packed(uid):
		unpack(uid)
		return ""
	return pack(uid)


static func clear() -> void:
	GameState.packed_bag = []
	GameState.save_game()


## Stash parts that could go in the bag (spares), best value first.
static func candidates() -> Array:
	var out: Array = []
	for inst in GameState.inventory:
		if _packable_inst(String(inst["uid"])) == "":
			out.append(inst)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return HaulValue.part_value(a) > HaulValue.part_value(b))
	return out


# ------------------------------------------------------------ the run
## Names of packed spares the last load_into() left at home (over the cell
## cap of the deployed build, or no room for the shape).
static var left_home: Array[String] = []


## Deployment: puts a copy of every packed part into the player's bag as
## your own part. Returns the uids that went along (what a sever costs).
## The cell cap is checked again against the deployed build (the chassis may
## have changed since packing): spares past it stay in the stash.
## Packed spares are also marked in PlayerRobot.field_packed: they were never
## fitted, so wearing one mid-run still goes through the assembly tier lock
## and the jury-rig cost (FieldSwap.wear).
static func load_into(p: PlayerRobot, junk: bool) -> Array:
	var carried: Array = []
	left_home = []
	if p == null or junk:
		return carried
	var cap := cell_cap()
	var used := 0
	for uid in packed():
		var inst := GameState.get_instance(String(uid))
		var size := InvItems.part_size(String(inst["id"]))
		if used + size.x * size.y > cap:
			left_home.append(PartDB.part_name(String(inst["id"])))
			continue
		var copy: Dictionary = inst.duplicate(true)
		copy.erase("jury")  # a stale stash flag is no receipt: a jury fit is paid in the field
		var err := CargoOps.put_in(p, {"kind": "part", "id": String(inst["id"]), "ref": copy, "size": size})
		if err != "":
			left_home.append(PartDB.part_name(String(inst["id"])))
			continue  # build changed shape since packing: it stays home
		used += size.x * size.y
		p.field_owned[String(uid)] = true
		p.field_packed[String(uid)] = true
		carried.append(String(uid))
	if not carried.is_empty():
		p.cargo_layout = p.cargo_bag().layout_dict()
	return carried


## Deploy log line for spares load_into() left at home ("" if none).
static func left_home_text() -> String:
	if left_home.is_empty():
		return ""
	return "Loadout bag over this build's limit (%d cells): %s stayed in the stash." % [cell_cap(), ", ".join(left_home)]


## End of a run (GameState.finish_run, after FieldSwap.settle). `carried` is
## active_run["packed"]. Returns the LAST RUN line ("" if nothing packed).
static func on_run_end(extracted: bool, junk: bool, carried: Array) -> String:
	if junk or carried.is_empty():
		return ""
	if extracted:
		var home := 0
		for uid in carried:
			if not GameState.get_instance(String(uid)).is_empty():
				home += 1
		return " Packed bag: %d of %d spare%s came home." % [home, carried.size(), "" if carried.size() == 1 else "s"]
	var lost: Array[String] = []
	for uid in carried:
		var inst := GameState.get_instance(String(uid))
		if inst.is_empty() or GameState.is_equipped(String(uid)):
			continue
		lost.append(PartDB.part_name(String(inst["id"])))
		GameState.remove_part(String(uid), false)  # lost with its mods, like the haul
		GameState.packed_bag.erase(String(uid))
	if lost.is_empty():
		return ""
	return " Packed bag lost: %s." % ", ".join(lost)


## Credits of packed parts a sever would cost now: in a run, the parts
## that rode along (GameState.active_run); in the bay, what is packed.
static func at_stake(junk: bool) -> int:
	if junk:
		return 0
	return value(GameState.active_run.get("packed", []) if GameState.in_run() else null)


## Mech bay pill: [text, tooltip, has_any].
static func pill() -> Array:
	var n := packed().size()
	var belt := GadgetStock.belt_count()
	var tip := "Loadout bag: spare stash parts packed into the cargo bag for this run (click to pack).\n"
	tip += "Packed spares can be worn mid-run from the bag (Tab). Kept if you extract, LOST if the link is severed.\n"
	tip += "Gadget belt: %d charge%s, same rule. Junkyard Bot runs leave both at home." % [belt, "" if belt == 1 else "s"]
	if n == 0:
		return [" BAG: empty ", tip, false]
	return [" BAG %d: ~%s Cr " % [n, HaulValue.cr(value())], tip + "\nPacked: %s (%d/%d cells)." % [names_text(), used_cells(), cell_cap()], true]


static func names_text() -> String:
	var names: Array[String] = []
	for e in entries():
		names.append(PartDB.part_name(String(e["id"])))
	return ", ".join(names)
