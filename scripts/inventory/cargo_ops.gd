class_name CargoOps
extends RefCounted
## Mid-run inventory actions on the player's robot: moving things in the
## cargo grid, dropping them, mounting attachments from the bag onto parts
## (equipped or carried) and taking them off again, and banking or losing
## run-found attachments when the run ends.
##
## Rule: anything picked up this run is "found" until you extract. A found
## attachment mounted on an equipped part is still lost if the link is
## severed, so mounting can't be used to sneak loot home.


## Moves a bag entry to a cell. Returns "" or an error.
static func move(p: PlayerRobot, key: String, cell: Vector2i, rot: bool) -> String:
	var bag := p.cargo_bag()
	if not bag.has(key):
		return "That isn't in the bag."
	if not bag.place(key, cell.x, cell.y, rot):
		return "It doesn't fit there."
	p.cargo_layout = bag.layout_dict()
	return ""


static func entry(p: PlayerRobot, key: String) -> Dictionary:
	for e in p.cargo_entries():
		if String(e["key"]) == key:
			return e
	return {}


## Bag state, to undo a failed move exactly (same entries, same spots).
static func snapshot(p: PlayerRobot) -> Dictionary:
	return {"parts": p.cargo_parts.duplicate(), "insts": p.cargo_instances.duplicate(),
		"atts": p.cargo_attachments.duplicate(), "items": LootVault.run_items.duplicate(),
		"layout": p.cargo_layout.duplicate(true)}


static func restore(p: PlayerRobot, snap: Dictionary) -> void:
	if snap.is_empty():
		return
	p.cargo_parts = snap["parts"]
	p.cargo_instances = snap["insts"]
	p.cargo_attachments = snap["atts"]
	LootVault.run_items.clear()
	LootVault.run_items.merge(snap["items"])
	p.cargo_layout = snap["layout"]


## Moves a bag entry into a chassis hold. Bag and hold unchanged on error.
static func bag_to_hold(p: PlayerRobot, key: String, container: Dictionary, cell: Vector2i = Vector2i(-1, -1), rot: bool = false) -> String:
	var e := entry(p, key)
	if e.is_empty():
		return "That isn't in the bag."
	var why := Holds.accept_error(container, e)
	if why != "":
		return why
	var snap := snapshot(p)
	var payload := take_out(p, key)
	var err := Holds.put(container, payload, cell, rot)
	if err != "":
		restore(p, snap)
	return err


## Moves a hold entry into the bag. Bag and hold unchanged on error.
static func hold_to_bag(p: PlayerRobot, container: Dictionary, key: String, cell: Vector2i = Vector2i(-1, -1), rot: bool = false) -> String:
	var hsnap := Holds.snapshot(container)
	var payload := Holds.take(container, key)
	if payload.is_empty():
		return "That isn't in the hold."
	var err := put_in(p, payload, cell, rot)
	if err != "":
		Holds.restore(container, hsnap)
	return err


## Takes an entry out of the bag (to move it into a chassis hold). Returns
## the payload {kind, id, ref, count, size} or {}.
static func take_out(p: PlayerRobot, key: String) -> Dictionary:
	var e := entry(p, key)
	if e.is_empty():
		return {}
	match String(e["kind"]):
		"part":
			var i := int(e["index"])
			p.cargo_parts.remove_at(i)
			p.cargo_instances.remove_at(i)
		"item":
			var iid := String(e["id"])
			var left := int(LootVault.run_items.get(iid, 0)) - int(e.get("count", 1))
			if left > 0:
				LootVault.run_items[iid] = left
			else:
				LootVault.run_items.erase(iid)
		"attachment":
			p.cargo_attachments.erase(e["ref"])
	p.cargo_layout.erase(key)
	return e


## Puts a payload (from take_out or Holds.take) into the bag, at a cell or
## in the first free spot. Returns "" or an error (bag unchanged on error).
static func put_in(p: PlayerRobot, e: Dictionary, cell: Vector2i = Vector2i(-1, -1), rot: bool = false) -> String:
	if cell != Vector2i(-1, -1) and String(e.get("kind", "")) == "item" \
			and InvItems.item_cells_needed(String(e["id"]), int(LootVault.run_items.get(String(e["id"]), 0)), int(e.get("count", 1))) == 0:
		cell = Vector2i(-1, -1)  # tops up a stack already in the bag
	if cell != Vector2i(-1, -1) and not p.cargo_bag().can_place(e.get("size", Vector2i.ONE), cell.x, cell.y, rot):
		return "It doesn't fit there."
	var lay_before := p.cargo_layout.duplicate()
	var new_key := ""
	var undo := Callable()
	match String(e.get("kind", "")):
		"part":
			var inst: Dictionary = e["ref"] if e.get("ref") is Dictionary and not (e["ref"] as Dictionary).is_empty() else LootInteract.plain_instance(String(e["id"]))
			if String(inst.get("uid", "")) == "":
				inst["uid"] = Loot.new_uid()
			p.cargo_parts.append(String(e["id"]))
			p.cargo_instances.append(inst)
			new_key = String(inst["uid"])
			undo = func() -> void:
				p.cargo_parts.remove_at(p.cargo_parts.size() - 1)
				p.cargo_instances.remove_at(p.cargo_instances.size() - 1)
		"item":
			var iid := String(e["id"])
			var n := int(e.get("count", 1))
			var have := int(LootVault.run_items.get(iid, 0))
			var per := InvItems.stack_size(iid)
			LootVault.run_items[iid] = have + n
			if InvItems.item_cells_needed(iid, have, n) > 0:
				new_key = "item:%s:%d" % [iid, int(ceil(float(have) / per))]
			undo = func() -> void:
				if have > 0:
					LootVault.run_items[iid] = have
				else:
					LootVault.run_items.erase(iid)
		"attachment":
			var a: Dictionary = e["ref"]
			p.cargo_attachments.append(a)
			new_key = String(a.get("uid", ""))
			undo = func() -> void: p.cargo_attachments.erase(a)
		_:
			return "That can't go in the bag."
	if cell != Vector2i(-1, -1) and new_key != "":
		p.cargo_layout[new_key] = [cell.x, cell.y, rot]
	var bag := p.cargo_bag()
	if not bag.overflow.is_empty() or (cell != Vector2i(-1, -1) and new_key != "" and bag.has(new_key) and bag.rect_of(new_key).position != cell):
		undo.call()
		p.cargo_layout = lay_before
		return "It doesn't fit there." if cell != Vector2i(-1, -1) else "No room in the bag."
	if String(e.get("kind", "")) == "part":
		p.note_codex_find(String(e["id"]), p.cargo_instances[-1])  # C92: e.g. a find carried out of a looted hold
	return ""


## Drops a bag entry. Parts land on the ground as pickups; valuables and
## attachments are left behind (gone). Returns a log line or "" on failure.
static func drop(p: PlayerRobot, key: String) -> String:
	var e := entry(p, key)
	if e.is_empty():
		return ""
	var msg := ""
	match String(e["kind"]):
		"part":
			var i := int(e["index"])
			var id := String(p.cargo_parts[i])
			var inst: Dictionary = p.cargo_instances[i]
			p.cargo_parts.remove_at(i)
			p.cargo_instances.remove_at(i)
			var fwd := -p.global_transform.basis.z
			fwd.y = 0.0
			var pos := p.global_position + (fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD) * 1.8
			# The pickup keeps the instance (plain ones too): its uid stops the
			# codex counting a re-pickup as a new find (C92).
			p.get_tree().call_group("yard", "spawn_part_pickup", id, pos, inst)
			msg = "Dropped %s." % PartDB.part_name(id)
		"item":
			var iid := String(e["id"])
			var left := int(LootVault.run_items.get(iid, 0)) - int(e.get("count", 1))
			if left > 0:
				LootVault.run_items[iid] = left
			else:
				LootVault.run_items.erase(iid)
			msg = "Left %dx %s behind." % [int(e.get("count", 1)), Loot.item_name(iid)]
		"attachment":
			p.cargo_attachments.erase(e["ref"])
			msg = "Left %s behind." % Attachments.att_name(String(e["id"]))
	p.cargo_layout.erase(key)
	p._log(msg)
	return msg


## Part instances that can take mods right now: slot -> instance for the
## equipped build (none on a junkyard bot) plus "cargo:<key>" for carried parts.
static func moddable_parts(p: PlayerRobot) -> Dictionary:
	var out := {}
	if not p.is_junk:
		var eq := p.part_instances  # worn instances (field swaps included)
		for slot in PartDB.SLOTS:
			if eq.has(slot) and not Attachments.sockets_for(String(eq[slot]["id"])).is_empty():
				out[slot] = eq[slot]
	for e in p.cargo_entries():
		if String(e["kind"]) == "part" and not Attachments.sockets_for(String(e["id"])).is_empty():
			out["cargo:" + String(e["key"])] = e["ref"]
	return out


## Mounts a bag attachment (by bag key) on a part instance. `equipped` true
## refreshes the robot's live stats. Returns "" or an error.
static func mount_from_bag(p: PlayerRobot, att_key: String, part_inst: Dictionary, socket: String, equipped: bool) -> String:
	var e := entry(p, att_key)
	if e.is_empty() or String(e["kind"]) != "attachment":
		return "Pick an attachment from the bag."
	var att: Dictionary = e["ref"]
	var err := Attachments.mount(part_inst, socket, att)
	if err != "":
		return err
	p.cargo_attachments.erase(att)
	p.cargo_layout.erase(att_key)
	if bool(part_inst.get("plain", false)):
		# A stripped part with a mod on it keeps its own record from now on.
		part_inst.erase("plain")
		part_inst["condition"] = randf_range(GameState.SALVAGE_CONDITION.x, GameState.SALVAGE_CONDITION.y)
	if equipped:
		p.refresh_build_stats()
	p._log("Mounted %s on %s." % [Attachments.att_name(String(att["id"])), PartDB.part_name(String(part_inst["id"]))])
	return ""


## Takes a mounted attachment off a part and puts it in the bag.
static func unmount_to_bag(p: PlayerRobot, part_inst: Dictionary, socket: String, equipped: bool) -> String:
	var mods := Attachments.mods_of(part_inst)
	if not mods.has(socket):
		return "Nothing in that socket."
	var att: Dictionary = mods[socket]
	var size := InvItems.attachment_size(String(att["id"]))
	# Taking off a cargo mod shrinks the bag: everything must still fit.
	var cargo_after := p.cargo_capacity
	if equipped:
		var probe := part_inst.duplicate(true)
		Attachments.unmount(probe, socket)
		var insts := p.part_instances.duplicate()
		for s in insts:
			if insts[s] == part_inst:
				insts[s] = probe
		# Same capacity as PlayerRobot.refresh_build_stats(): build cargo plus
		# the Cargo Lattice perk.
		var bonus := Perks.cargo_bonus()  # progression: Cargo Lattice
		cargo_after = int(GameState.compute_stats(p.loadout, insts).get("cargo", p.cargo_capacity - bonus)) + bonus
	var d := InvItems.cargo_dims(cargo_after)
	var entries := p.cargo_entries()
	entries.append({"key": String(att["uid"]), "size": size})
	var bag := GridBag.build(d.x, d.y, entries, p.cargo_layout)
	if not bag.overflow.is_empty():
		return "No room in the bag for %s. Drop something first." % Attachments.att_name(String(att["id"]))
	Attachments.unmount(part_inst, socket)
	att["found"] = true  # loose in the bag now: lost if the link is severed
	p.cargo_attachments.append(att)
	if equipped:
		p.refresh_build_stats()
	p.cargo_layout = bag.layout_dict()
	p._log("Took %s off %s." % [Attachments.att_name(String(att["id"])), PartDB.part_name(String(part_inst["id"]))])
	return ""


## Call right before GameState.finish_run. Extracted: bag attachments go to
## the stash and found mods on equipped / carried parts are secured.
## Severed: found mods on equipped parts are lost with the haul.
static func on_run_end(p: PlayerRobot, extracted: bool) -> void:
	if p == null:
		return
	var eq := {} if p.is_junk else GameState.equipped_instances()
	for slot in eq:
		var inst: Dictionary = eq[slot]
		var mods := Attachments.mods_of(inst).duplicate()
		for socket in mods.keys():
			var a: Dictionary = mods[socket]
			if not bool(a.get("found", false)):
				continue
			if extracted:
				a.erase("found")
				if GameState._att_uid_num(String(a.get("uid", ""))) <= 0:
					a["uid"] = GameState.claim_att_uid()
			else:
				mods.erase(socket)
		inst["mods"] = mods
	if extracted:
		HoldStock.unpack_haul(p)  # already done by FieldSwap.settle in a real run
		for a in p.cargo_attachments:
			GameState.add_attachment(a)
		for inst in p.cargo_instances:
			var m := Attachments.mods_of(inst)
			for socket in m:
				var a2: Dictionary = m[socket]
				a2.erase("found")
				if GameState._att_uid_num(String(a2.get("uid", ""))) <= 0:
					a2["uid"] = GameState.claim_att_uid()
	p.cargo_attachments.clear()
