extends RefCounted
## Pure helpers for the mech bay UI (no nodes): which slot a part goes to,
## stash filtering/sorting, and "what if I equipped this" build previews.

const SORTS: Array[String] = ["tier", "condition", "name", "type"]
const SORT_LABELS := {"tier": "Tier", "condition": "Condition", "name": "Name", "type": "Type"}
const FILTERS: Array[String] = ["all", "chassis", "head", "legs", "weapon", "core", "chip", "locked"]
const FILTER_LABELS := {"all": "All", "chassis": "Chassis", "head": "Head", "legs": "Legs", "weapon": "Weapon", "core": "Core", "chip": "Chip", "locked": "Can't fit"}


static func part_type_of(uid: String) -> String:
	var inst := Holds.instance_anywhere(uid)  # a part in a chassis hold still has a type (C37)
	return String(PartDB.get_part(String(inst.get("id", ""))).get("slot", ""))


## Slot a stash part should go into. Weapons: the selected arm, else an
## empty arm, else the left arm. Other types have exactly one slot.
static func target_slot(uid: String, selected_slot: String) -> String:
	var ptype := part_type_of(uid)
	if ptype == "":
		return ""
	if ptype == "weapon":
		if selected_slot in ["weapon_l", "weapon_r"]:
			return selected_slot
		var where := GameState.equipped_slot(uid)
		if where in ["weapon_l", "weapon_r"]:
			return where  # already fitted: clicking it again must not move it
		for arm in ["weapon_l", "weapon_r"]:
			if String(GameState.equipped.get(arm, "")) == "" and where != arm:
				return arm
		return "weapon_l"
	for slot in PartDB.SLOTS:
		if String(PartDB.SLOT_TYPES[slot]) == ptype:
			return slot
	return ""


## Stash instances matching a type filter ("all" or a part type), sorted.
## Parts on a robot (active or stored) aren't in the stash; `with_fitted` adds
## the active robot's, for the workshop.
static func stash(filter: String, sort: String, with_fitted: bool = false) -> Array:
	var out: Array = []
	for inst in GameState.inventory:
		var p := PartDB.get_part(String(inst["id"]))
		var uid := String(inst["uid"])
		if p.is_empty() or GameState.is_stored(uid) or (not with_fitted and GameState.is_equipped(uid)):
			continue
		if filter == "locked":
			# "Can't fit yet": over your assembly tier and not fitted (jury-rigged ones are fitted).
			if not HomeBase.is_tier_locked(int(p.get("tier", 0))) or GameState.is_equipped(uid):
				continue
		elif filter != "all" and String(p.get("slot", "")) != filter:
			continue
		out.append(inst)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _less(a, b, sort))
	return out


## Parts inside stashed chassis holds matching a type filter, sorted (C37).
## The stash panel lists them after the loose parts, marked "in hold".
static func held(filter: String, sort: String) -> Array:
	var out: Array = []
	for h in Holds.held_parts():
		var inst: Dictionary = h["part"]
		var p := PartDB.get_part(String(inst.get("id", "")))
		if p.is_empty() or String(inst.get("uid", "")) == "":
			continue
		if filter == "locked":
			if not HomeBase.is_tier_locked(int(p.get("tier", 0))):
				continue
		elif filter != "all" and String(p.get("slot", "")) != filter:
			continue
		out.append(inst)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _less(a, b, sort))
	return out


## C21: `fresh` (sorted instances) rearranged so uids already in `prev` keep
## their old relative order. New uids go right after their predecessor in the
## fresh sort (or first); uids no longer present just drop out.
static func keep_order(fresh: Array, prev: Array[String]) -> Array:
	var rank := {}
	for i in prev.size():
		rank[prev[i]] = i
	var known: Array = []
	for inst in fresh:
		if rank.has(String(inst["uid"])):
			known.append(inst)
	known.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(rank[String(a["uid"])]) < int(rank[String(b["uid"])]))
	var out: Array = known
	var last := ""
	for inst in fresh:
		var uid := String(inst["uid"])
		if not rank.has(uid):
			var at := 0
			if last != "":
				for j in out.size():
					if String(out[j]["uid"]) == last:
						at = j + 1
						break
			out.insert(at, inst)
		last = uid
	return out


static func _type_index(inst: Dictionary) -> int:
	return PartDB.PART_TYPES.find(String(PartDB.get_part(String(inst["id"])).get("slot", "")))


static func _less(a: Dictionary, b: Dictionary, sort: String) -> bool:
	# Equipped parts always float to the top so the current build is easy to find.
	var ea := GameState.is_equipped(String(a["uid"]))
	var eb := GameState.is_equipped(String(b["uid"]))
	if ea != eb:
		return ea
	var ta := int(PartDB.get_part(String(a["id"])).get("tier", 0)) + int(a.get("refine", 0))
	var tb := int(PartDB.get_part(String(b["id"])).get("tier", 0)) + int(b.get("refine", 0))
	var na := PartDB.part_name(String(a["id"]))
	var nb := PartDB.part_name(String(b["id"]))
	var ca := float(a.get("condition", 1.0))
	var cb := float(b.get("condition", 1.0))
	match sort:
		"condition":
			if not is_equal_approx(ca, cb):
				return ca < cb
		"name":
			if na != nb:
				return na < nb
		"type":
			var ya := _type_index(a)
			var yb := _type_index(b)
			if ya != yb:
				return ya < yb
		_:
			if ta != tb:
				return ta > tb
			var sa := int(a.get("stars", 0))
			var sb := int(b.get("stars", 0))
			if sa != sb:
				return sa > sb
	if na != nb:
		return na < nb
	if not is_equal_approx(ca, cb):
		return ca > cb
	return String(a["uid"]) < String(b["uid"])


## Stats of the current build.
static func current_stats() -> Dictionary:
	return GameState.compute_stats(GameState.loadout, GameState.equipped_instances())


## Where the red Power pill should send the player (playtest 2 SCREEN-5).
## {"slot": "core"} when a stash or held core would cover the draw (or power is fine).
## Otherwise {"slot": <hungriest fitted part's slot>, "name", "power"}, so the
## click points at the part to swap instead of a core list with no fix in it.
static func power_fix() -> Dictionary:
	var s := current_stats()
	var draw := float(s.get("power_draw", 0))
	if draw <= float(s.get("power_output", 0)) or String(GameState.loadout.get("core", "")) == "":
		return {"slot": "core"}
	# Spare cores in the stash or inside a stashed chassis hold (the stash
	# panel lists and fits both).
	var spares: Array = GameState.inventory.duplicate()
	for h in Holds.held_parts():
		spares.append(h["part"])
	for inst in spares:
		var uid := String(inst.get("uid", ""))
		var p := PartDB.get_part(String(inst.get("id", "")))
		if String(p.get("slot", "")) != "core" or GameState.is_equipped(uid):
			continue
		var t := int(p.get("tier", 0))
		if HomeBase.is_tier_locked(t) and not HomeBase.can_jury_rig(t):
			continue
		if float(preview_stats("core", uid).get("power_output", 0)) >= draw:
			return {"slot": "core"}
	var parts: Dictionary = s.get("part_data", {})
	var best := ""
	var best_pw := 0.0
	for slot in PartDB.SLOTS:
		if slot == "core" or not parts.has(slot):
			continue
		var pw := float((parts[slot] as Dictionary).get("power", 0))
		if pw > best_pw:
			best = slot
			best_pw = pw
	if best == "":
		return {"slot": "core"}
	return {"slot": best, "name": String((parts[best] as Dictionary).get("name", "")), "power": int(best_pw)}


## Stats of the build with `uid` fitted into `slot` (moving it if it is
## already fitted elsewhere). uid "" previews clearing the slot.
static func preview_stats(slot: String, uid: String) -> Dictionary:
	var lo: Dictionary = GameState.loadout.duplicate()
	var insts: Dictionary = GameState.equipped_instances().duplicate()
	if uid != "":
		var from := GameState.equipped_slot(uid)
		var arms := ["weapon_l", "weapon_r"]
		if from != "" and from != slot and from in arms and slot in arms and insts.has(slot):
			# Arm to occupied arm swaps (garage.equip_part): the displaced weapon moves over.
			lo[from] = String(lo.get(slot, ""))
			insts[from] = insts[slot]
		elif from != "":
			lo[from] = ""
			insts.erase(from)
		var inst := Holds.instance_anywhere(uid)
		lo[slot] = String(inst.get("id", ""))
		insts[slot] = inst
		var t := int(PartDB.get_part(lo[slot]).get("tier", 0))
		if from == "" and HomeBase.can_jury_rig(t):
			# A click fits it jury-rigged: preview the penalised stats.
			insts[slot] = inst.duplicate(true)
			insts[slot]["jury"] = true
	else:
		lo[slot] = ""
		insts.erase(slot)
	return GameState.compute_stats(lo, insts)


## Effective part data (all bonuses) for an owned instance.
static func effective(uid: String) -> Dictionary:
	var inst := GameState.get_instance(uid)
	if inst.is_empty():
		return {}
	return BuildStats.effective_part(String(inst["id"]), inst)


static func total_repair_cost_equipped() -> int:
	var c := 0
	for inst in GameState.equipped_instances().values():
		c += Workshop.repair_cost(String(inst["uid"]))
	return c
