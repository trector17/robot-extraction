class_name FieldSwap
extends RefCounted
## Mid-run part swaps from the cargo bag (Tab inventory): drop a carried part
## on a slot row and the robot wears it at once; the part it was wearing goes
## into the bag.
##
## Ownership stays simple: GameState.equipped is never touched during a run.
##  - Extract: found parts you are wearing join the stash and stay fitted.
##    Your own parts you took off are already in the stash (just unfitted),
##    so they are never banked twice.
##  - Link severed: as if you never swapped. Found parts you were wearing are
##    lost with the haul; your own parts come home under the map's normal
##    rule (Outer Yard: recovered and worn; Red Yard: the fitted ones may be
##    lost), because the deployment rules look at the build you deployed.
## A destroyed part that gets replaced is left behind (it doesn't take bag
## space); if it was yours it is still in the stash.

const ARMS: Array[String] = ["weapon_l", "weapon_r"]


## Slot a bag part goes to: `want` if it fits, else (weapons) an empty arm,
## else the left arm. "" if the part fits nowhere.
static func slot_for(p: PlayerRobot, id: String, want: String = "") -> String:
	var ptype := String(PartDB.get_part(id).get("slot", ""))
	if ptype == "":
		return ""
	if want != "" and String(PartDB.SLOT_TYPES.get(want, "")) == ptype:
		return want
	if ptype == "weapon":
		for arm in ARMS:
			if String(p.loadout.get(arm, "")) == "":
				return arm
		return "weapon_l"
	for slot in PartDB.SLOTS:
		if String(PartDB.SLOT_TYPES[slot]) == ptype:
			return slot
	return ""


## Wears the bag part `key` in `slot` ("" = pick one). The worn part goes
## into the bag. Returns "" or an error (bag and robot unchanged on error).
static func wear(p: PlayerRobot, key: String, slot: String = "") -> String:
	var e := CargoOps.entry(p, key)
	if e.is_empty() or String(e["kind"]) != "part":
		return "Pick up a part from the bag first."
	var id := String(e["id"])
	var inst: Dictionary = e["ref"]
	var pname := PartDB.part_name(id)
	var ptype := String(PartDB.get_part(id).get("slot", ""))
	if slot == "":
		slot = slot_for(p, id)
	if slot == "" or String(PartDB.SLOT_TYPES.get(slot, "")) != ptype:
		return "%s doesn't fit the %s slot." % [pname, String(PartDB.SLOT_LABELS.get(slot, slot)).to_lower()]
	if not Holds.is_empty(inst):
		return "Empty the %s's hold first." % pname
	var owned := p.field_owned.has(String(inst.get("uid", "")))
	if not owned and not p.is_junk:
		var why := HomeBase.tier_block_reason(int(PartDB.get_part(id).get("tier", 1)))
		if why != "":
			return why

	var old_id := String(p.loadout.get(slot, ""))
	var old_inst: Dictionary = p.part_instances.get(slot, {})
	var old_destroyed := p.parts.has(slot) and bool(p.parts[slot]["destroyed"])
	var new_lo := p.loadout.duplicate()
	new_lo[slot] = id
	var new_insts := p.part_instances.duplicate()
	new_insts[slot] = inst

	# Bag after the swap: the new part leaves, the old one goes in, and a
	# chassis swap changes the bag size. Everything must still fit.
	var snap := CargoOps.snapshot(p)
	var owned_snap := p.field_owned.duplicate()
	var cap_before := p.cargo_capacity
	CargoOps.take_out(p, key)
	p.field_owned.erase(String(inst.get("uid", "")))
	if slot == "chassis":
		p.cargo_capacity = int(GameState.compute_stats(new_lo, new_insts).get("cargo", p.cargo_capacity)) + Perks.cargo_bonus()  # progression: Cargo Lattice
	var err := ""
	if old_id != "" and not old_destroyed:
		var out_inst := old_inst
		var tag := ""
		if old_inst.is_empty():
			out_inst = LootInteract.plain_instance(old_id)  # junkyard bot part
			tag = "junk"
		elif not GameState.get_instance(String(old_inst.get("uid", ""))).is_empty():
			tag = "stash"
		err = CargoOps.put_in(p, {"kind": "part", "id": old_id, "ref": out_inst, "size": InvItems.part_size(old_id)})
		if err == "" and tag != "":
			p.field_owned[String(out_inst["uid"])] = tag
	if err == "" and not p.cargo_bag().overflow.is_empty():
		err = "No room in the bag."
	if err != "":
		CargoOps.restore(p, snap)
		p.field_owned = owned_snap
		p.cargo_capacity = cap_before
		if err == "No room in the bag.":
			err = "No room in the bag for your %s. Drop something first." % PartDB.part_name(old_id) if old_id != "" else err
		return err

	p.refit(new_lo, new_insts)
	p.cargo_layout = p.cargo_bag().layout_dict()
	var msg := "Now wearing %s (%s)." % [pname, String(PartDB.SLOT_LABELS[slot]).to_lower()]
	if old_id != "":
		msg += " %s %s." % [PartDB.part_name(old_id), "left behind (destroyed)" if old_destroyed else "is in the bag"]
	p._log(msg)
	return ""


## Call at the end of a run, before the haul is read (CargoOps.on_run_end,
## haul_for_finish, finish_run). See the class comment for the rules.
static func settle(p: PlayerRobot, extracted: bool) -> void:
	if p == null:
		return
	# Your own parts in the bag are never part of the haul.
	for i in range(p.cargo_instances.size() - 1, -1, -1):
		var uid := String((p.cargo_instances[i] as Dictionary).get("uid", ""))
		if p.field_owned.has(uid):
			if extracted:
				_secure_mods(p.cargo_instances[i])
			p.cargo_parts.remove_at(i)
			p.cargo_instances.remove_at(i)
			p.cargo_layout.erase(uid)
	p.field_owned.clear()
	if not extracted:
		if not p.is_junk:
			p.loadout = GameState.active_loadout().duplicate()  # death rules use the deployed build
		return
	var junk := p.is_junk or GameState.deploying_junk
	# Arms first-come: equip() moves a part that is already fitted elsewhere.
	for slot in PartDB.SLOTS:
		var worn: Dictionary = p.part_instances.get(slot, {})
		if worn.is_empty():
			continue
		var uid := String(worn.get("uid", ""))
		var mine := not GameState.get_instance(uid).is_empty()
		if not junk and mine and String(GameState.equipped.get(slot, "")) == uid:
			continue
		if not mine:
			if bool(worn.get("plain", false)):
				worn.erase("plain")
				worn["condition"] = randf_range(GameState.SALVAGE_CONDITION.x, GameState.SALVAGE_CONDITION.y)
			_secure_mods(worn)
			uid = GameState.add_part(worn)
		if not junk and uid != "":
			GameState.equip(slot, uid)


static func _secure_mods(inst: Dictionary) -> void:
	var m := Attachments.mods_of(inst)
	for socket in m:
		var a: Dictionary = m[socket]
		a.erase("found")
		if GameState._att_uid_num(String(a.get("uid", ""))) <= 0:
			a["uid"] = GameState.claim_att_uid()
