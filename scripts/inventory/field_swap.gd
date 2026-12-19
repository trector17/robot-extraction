class_name FieldSwap
extends RefCounted
## Mid-run part swaps from the cargo bag (Tab inventory): drop a carried part
## on a slot row and the robot wears it at once; the part it was wearing goes
## into the bag.
##
## Ownership stays simple: GameState is never touched during a run.
##  - One of your own stash parts taken off goes into the bag as a COPY
##    (same uid, tracked in PlayerRobot.field_owned). Whatever happens to the
##    copy mid-run (mods moved, loot put in its hold) only reaches the stash
##    on extract.
##  - Extract: found parts you are wearing join the stash and stay fitted.
##    Your own parts write their mods back to the stash record and are never
##    banked twice; loot inside your own chassis's hold banks. Your own part
##    dropped or left in the world is gone.
##  - Link severed: as if you never swapped. Found parts you were wearing,
##    and anything stowed in your own swapped-off chassis, are lost; your own
##    parts come home under the map's normal rule, because the deployment
##    rules look at the build you deployed.
##  - Junkyard bot parts (instances marked "junk_bot") are never banked.
## swap_arms() is the one exception to "GameState is never touched": it also
## trades the stash build's arm slots (and their Recall Tags), so extract,
## death losses and a crash record all read the arms the way you wear them.
## A destroyed part that gets replaced is left behind (no bag space); if it
## was yours it is still in the stash. A damaged part taken off keeps its
## health for when it goes back on (PlayerRobot.field_hp).

const ARMS: Array[String] = ["weapon_l", "weapon_r"]
const JUNK_MARK := "junk_bot"

## Log line of the last successful wear(), for the UI.
static var last_message: String = ""
## True after wear() refused a found part only because it needs jury-rigging
## (one tier over): calling again with jury = true fits it.
static var jury_offer: bool = false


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
## A found part one tier over your assembly is only worn jury-rigged when
## `jury` is true; otherwise the tier reason comes back and `jury_offer`
## is set, so the UI can ask for a second click (like the mech bay).
static func wear(p: PlayerRobot, key: String, slot: String = "", jury: bool = false) -> String:
	jury_offer = false
	var e := CargoOps.entry(p, key)
	if e.is_empty() or String(e["kind"]) != "part":
		return "Pick up a part from the bag first."
	var id := String(e["id"])
	var inst: Dictionary = e["ref"]
	var uid := String(inst.get("uid", ""))
	var pname := PartDB.part_name(id)
	var ptype := String(PartDB.get_part(id).get("slot", ""))
	if slot == "":
		slot = slot_for(p, id)
	if slot == "" or String(PartDB.SLOT_TYPES.get(slot, "")) != ptype:
		return "%s doesn't fit the %s slot." % [pname, String(PartDB.SLOT_LABELS.get(slot, slot)).to_lower()]
	if not Holds.is_empty(inst):
		return "Empty the %s's hold first." % pname
	var jury_now := false
	# Your own parts taken off mid-run were fitted at deploy: no new tier
	# check. Packed spares (C84) never were, so they are checked like loot.
	var fitted_before := p.field_owned.has(uid) and not p.field_packed.has(uid)
	if not fitted_before and not bool(inst.get(JUNK_MARK, false)) and not p.is_junk:
		var ptier := int(PartDB.get_part(id).get("tier", 1))
		var why := HomeBase.tier_block_reason(ptier)
		if why != "":
			# One tier over: wear it jury-rigged (affixes off, condition
			# capped; BuildStats.effective_part reads the flag). Further: no.
			if not HomeBase.can_jury_rig(ptier):
				return "Too far over your assembly to jury-rig. " + why
			if not jury:
				jury_offer = true
				return why
			if not bool(inst.get("jury", false)):
				var short := HomeBase.jury_pay_block(ptier)
				if short != "":
					return short
			jury_now = true

	var old_id := String(p.loadout.get(slot, ""))
	var old_inst: Dictionary = p.part_instances.get(slot, {})
	var old_destroyed := p.parts.has(slot) and bool(p.parts[slot]["destroyed"])
	var old_ratio := 1.0
	if p.parts.has(slot):
		old_ratio = clampf(float(p.parts[slot]["hp"]) / maxf(1.0, float(p.parts[slot]["max_hp"])), 0.0, 1.0)
	var new_lo := p.loadout.duplicate()
	new_lo[slot] = id
	var new_insts := p.part_instances.duplicate()
	new_insts[slot] = inst
	var had_jury := inst.has("jury")
	if jury_now:
		inst["jury"] = true

	# Bag after the swap: the new part leaves, the old one goes in, and the
	# bag resizes to the new build's cargo (chassis, cargo chips, set
	# bonuses). Everything must still fit.
	var snap := CargoOps.snapshot(p)
	var owned_snap := p.field_owned.duplicate()
	var cap_before := p.cargo_capacity
	CargoOps.take_out(p, key)
	p.field_owned.erase(uid)
	p.cargo_capacity = int(GameState.compute_stats(new_lo, new_insts).get("cargo", p.cargo_capacity)) + Perks.cargo_bonus()  # progression: Cargo Lattice
	var err := ""
	var out_uid := ""
	if old_id != "" and not old_destroyed:
		var out_inst: Dictionary
		var mine := false
		if old_inst.is_empty():
			out_inst = LootInteract.plain_instance(old_id)  # junkyard bot part
			out_inst[JUNK_MARK] = true
		else:
			mine = not GameState.get_instance(String(old_inst.get("uid", ""))).is_empty()
			out_inst = old_inst.duplicate(true) if mine else old_inst
		out_uid = String(out_inst["uid"])
		err = CargoOps.put_in(p, {"kind": "part", "id": old_id, "ref": out_inst, "size": InvItems.part_size(old_id)})
		if err == "" and mine:
			p.field_owned[out_uid] = true
	if err == "" and not p.cargo_bag().overflow.is_empty():
		err = "No room in the bag for that swap. Drop something first."
	if err != "":
		if jury_now and not had_jury:
			inst.erase("jury")
		CargoOps.restore(p, snap)
		p.field_owned = owned_snap
		p.cargo_capacity = cap_before
		if err == "No room in the bag." and old_id != "":
			err = "No room in the bag for your %s. Drop something first." % PartDB.part_name(old_id)
		return err

	if jury_now and not had_jury:
		HomeBase.pay_jury(int(PartDB.get_part(id).get("tier", 1)), pname)  # C123: paid once the swap holds
	if out_uid != "":
		p.field_hp[out_uid] = old_ratio
	var ratios := {}
	if p.field_hp.has(uid):
		ratios[slot] = float(p.field_hp[uid])
		p.field_hp.erase(uid)
	p.refit(new_lo, new_insts, ratios)
	p.cargo_layout = p.cargo_bag().layout_dict()
	last_message = "Now wearing %s (%s)." % [pname, String(PartDB.SLOT_LABELS[slot]).to_lower()]
	if jury_now:
		var paid := HomeBase.jury_cost(int(PartDB.get_part(id).get("tier", 1))) if not had_jury else {}
		last_message = "Jury-rigged %s (%s)%s: affixes off, condition capped at %d%%." % [pname, String(PartDB.SLOT_LABELS[slot]).to_lower(),
			" for %s" % HomeBase.cost_text(paid) if not paid.is_empty() else "", int(HomeBase.JURY_CONDITION_CAP * 100.0)]
	if old_id != "":
		last_message += " %s %s." % [PartDB.part_name(old_id), "was destroyed and is left behind" if old_destroyed else "is in the bag"]
	p._log(last_message)
	return ""


## Trades the two worn arms mid-run (either may be empty). Each weapon keeps
## its instance, mods, health / destroyed state, cooldown and bloom. Returns
## "" or an error.
static func swap_arms(p: PlayerRobot) -> String:
	if p == null or p.dead or p.linked_out:
		return "The robot is down."
	var l := String(p.loadout.get("weapon_l", ""))
	var r := String(p.loadout.get("weapon_r", ""))
	if l == "" and r == "":
		return "No weapons fitted to swap."
	p.release_all_weapons()
	var new_lo := p.loadout.duplicate()
	new_lo["weapon_l"] = r
	new_lo["weapon_r"] = l
	var new_insts := p.part_instances.duplicate()
	new_insts.erase("weapon_l")
	new_insts.erase("weapon_r")
	if p.part_instances.has("weapon_r"):
		new_insts["weapon_l"] = p.part_instances["weapon_r"]
	if p.part_instances.has("weapon_l"):
		new_insts["weapon_r"] = p.part_instances["weapon_l"]
	if not p.is_junk and not GameState.deploying_junk:
		GameState.swap_arms()
	p.refit(new_lo, new_insts, {}, {"weapon_l": "weapon_r", "weapon_r": "weapon_l"})
	last_message = "Swapped arms: %s on the left, %s on the right." % [PartDB.part_name(r) if r != "" else "nothing", PartDB.part_name(l) if l != "" else "nothing"]
	p._log(last_message)
	return ""


## Call at the end of a run, before the haul is read (CargoOps.on_run_end,
## haul_for_finish, finish_run). See the class comment for the rules.
static func settle(p: PlayerRobot, extracted: bool) -> void:
	if p == null:
		return
	if extracted:
		HoldStock.unpack_haul(p)  # loot inside carried chassis comes home loose
	var seen := {}
	# Your own parts and junkyard parts are never part of the haul: pull them
	# out of the bag and out of any chassis hold in the bag.
	for i in range(p.cargo_instances.size() - 1, -1, -1):
		var ci: Dictionary = p.cargo_instances[i]
		if Holds.is_container(ci) and not Holds.is_empty(ci):
			for he in Holds.entries(ci):
				if String(he["kind"]) == "part" and _is_reserved(p, he["ref"]):
					var taken := Holds.take(ci, String(he["key"]))
					_settle_reserved(p, taken.get("ref", {}), extracted, seen)
		if _is_reserved(p, ci):
			p.cargo_parts.remove_at(i)
			p.cargo_instances.remove_at(i)
			p.cargo_layout.erase(String(ci.get("uid", "")))
			_settle_reserved(p, ci, extracted, seen)
	if extracted:
		# Your own parts that are neither worn nor carried were dropped or
		# left in a container: they stay in the yard.
		var worn := {}
		for inst in p.part_instances.values():
			worn[String((inst as Dictionary).get("uid", ""))] = true
		for uid in p.field_owned:
			if not seen.has(uid) and not worn.has(uid) and not GameState.get_instance(String(uid)).is_empty():
				GameState.remove_part(String(uid), false)
	p.field_owned.clear()
	p.field_packed.clear()
	p.field_hp.clear()
	if not extracted:
		if not p.is_junk:
			p.loadout = GameState.active_loadout().duplicate()  # death rules use the deployed build
		return
	var junk := p.is_junk or GameState.deploying_junk
	# Parts fitted jury-rigged (over-tier) before settling keep that
	# authorisation when they are re-fitted below: moving them between
	# slots clears the flag and the tier gate would refuse them otherwise.
	var was_jury := {}
	for inst in GameState.inventory:
		if bool(inst.get("jury", false)):
			was_jury[String(inst["uid"])] = true
	for slot in PartDB.SLOTS:
		var w: Dictionary = p.part_instances.get(slot, {})
		if w.is_empty() or bool(w.get(JUNK_MARK, false)):
			continue
		var uid := String(w.get("uid", ""))
		var rec := GameState.get_instance(uid)
		if not rec.is_empty():
			if not is_same(rec, w):
				_write_back(rec, w)  # your own part, worn again from a bag copy
			if not junk and String(GameState.equipped.get(slot, "")) != uid:
				GameState.equip(slot, uid, was_jury.has(uid) or bool(w.get("jury", false)), false)
			continue
		if bool(w.get("plain", false)):
			w.erase("plain")
			w["condition"] = randf_range(GameState.SALVAGE_CONDITION.x, GameState.SALVAGE_CONDITION.y)
		_secure_mods(w)
		uid = GameState.add_part(w)
		if not junk and uid != "":
			GameState.equip(slot, uid, bool(w.get("jury", false)), false)  # worn jury-rigged in the field (paid then)


## C59 Courier Uplink: a found chassis is shipped home mid-run. Your own
## (and junkyard) parts in its hold are pulled out and settled as on
## extract: an owned part keeps its stash record (mods written back, its
## own hold banked) and is no longer tracked as a field copy, so it is
## neither duplicated with a fresh uid nor removed at extract.
static func settle_hold(p: PlayerRobot, container: Dictionary) -> void:
	if p == null or not Holds.is_container(container) or Holds.is_empty(container):
		return
	var seen := {}
	for he in Holds.entries(container):
		if String(he["kind"]) == "part" and _is_reserved(p, he["ref"]):
			var taken := Holds.take(container, String(he["key"]))
			_settle_reserved(p, taken.get("ref", {}), true, seen)
	for uid in seen:
		p.field_owned.erase(uid)
		p.field_hp.erase(uid)


static func _is_reserved(p: PlayerRobot, inst: Variant) -> bool:
	if not (inst is Dictionary):
		return false
	var d: Dictionary = inst
	return bool(d.get(JUNK_MARK, false)) or p.field_owned.has(String(d.get("uid", "")))


## A bag copy of your own part (or a junk part) leaving the haul.
static func _settle_reserved(p: PlayerRobot, copy: Variant, extracted: bool, seen: Dictionary) -> void:
	if not (copy is Dictionary):
		return
	var c: Dictionary = copy
	var uid := String(c.get("uid", ""))
	seen[uid] = true
	if not extracted:
		return  # severed: the copy (and anything stowed in it) is lost
	if not Holds.is_empty(c):
		Holds.secure(c)
		Holds.dump_to_stash(c)  # loot carried home inside your own chassis
	if bool(c.get(JUNK_MARK, false)):
		return
	var rec := GameState.get_instance(uid)
	if not rec.is_empty():
		_write_back(rec, c)


## Copies the mods of a bag copy back onto your stash record (extract).
static func _write_back(rec: Dictionary, copy: Dictionary) -> void:
	_secure_mods(copy)
	rec["mods"] = Attachments.mods_of(copy).duplicate(true)


static func _secure_mods(inst: Dictionary) -> void:
	var m := Attachments.mods_of(inst)
	for socket in m:
		var a: Dictionary = m[socket]
		a.erase("found")
		if GameState._att_uid_num(String(a.get("uid", ""))) <= 0:
			a["uid"] = GameState.claim_att_uid()
