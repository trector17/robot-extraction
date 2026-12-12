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
			var drop_inst := {} if bool(inst.get("plain", false)) and Attachments.mods_of(inst).is_empty() else inst
			p.get_tree().call_group("yard", "spawn_part_pickup", id, pos, drop_inst)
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
		var eq := GameState.equipped_instances()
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
		var insts := GameState.equipped_instances().duplicate()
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
