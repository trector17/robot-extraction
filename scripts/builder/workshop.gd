class_name Workshop
extends RefCounted
## Garage workshop logic: repair, break down, fuse, refine, fabricate and
## research. Pure rules on top of GameState; the garage UI calls these.
## Every action returns "" on success or a player-facing error message, and
## saves the game when it succeeds.
##
## Costs are Scrap for now. When the economy adds Credits, repair and
## research should take both (design doc: Economy).

const MAX_STARS := 3
const MAX_REFINE := 2
const FUSE_COUNT := 3


static func _part(inst: Dictionary) -> Dictionary:
	return PartDB.get_part(String(inst.get("id", "")))


static func _tier(inst: Dictionary) -> int:
	return int(_part(inst).get("tier", 0))


## AI chips have only mods (no scaled stats), so they don't wear, and
## repair, fuse and refine would spend Scrap for nothing.
static func is_upgradable(inst: Dictionary) -> bool:
	var p := _part(inst)
	return not p.is_empty() and String(p.get("slot", "")) != "chip" and not bool(p.get("junk", false))


# ------------------------------------------------------------------ repair
static func repair_cost(uid: String) -> int:
	var inst := GameState.get_instance(uid)
	if inst.is_empty():
		return 0
	if not is_upgradable(inst):
		return 0
	var missing := 1.0 - float(inst["condition"])
	return int(ceil(missing * (10.0 + 15.0 * (_tier(inst) + int(inst["refine"])))))


static func repair(uid: String) -> String:
	var inst := GameState.get_instance(uid)
	if inst.is_empty():
		return "Part not found."
	if float(inst["condition"]) >= 0.999 or not is_upgradable(inst):
		return "Already in perfect condition."
	var c := repair_cost(uid)
	if GameState.scrap < c:
		return "Need %d Scrap to repair (you have %d)." % [c, GameState.scrap]
	GameState.scrap -= c
	inst["condition"] = 1.0
	GameState.save_game()
	return ""


## Repairs every equipped part you can afford, cheapest first. Returns Scrap spent.
static func repair_all_equipped() -> int:
	var spent := 0
	var uids: Array = []
	for inst in GameState.equipped_instances().values():
		uids.append(String(inst["uid"]))
	uids.sort_custom(func(a: String, b: String) -> bool: return repair_cost(a) < repair_cost(b))
	for uid in uids:
		var c := repair_cost(uid)
		if c > 0 and repair(uid) == "":
			spent += c
	return spent


# -------------------------------------------------------------- field patch
## Free basic repair so a broke pilot can't get stuck with worn-out parts
## (playtest 2 NEWBIE-1). It lifts every fitted part below FIELD_PATCH_LEVEL
## back up to it, at no cost, but only while you can't afford the full
## repair of your fitted parts. Above 50% you still pay Scrap as usual.
const FIELD_PATCH_LEVEL := 0.5


## Fitted parts the patch would lift: [uid].
static func field_patch_targets() -> Array:
	var out: Array = []
	for inst in GameState.equipped_instances().values():
		if is_upgradable(inst) and float(inst["condition"]) < FIELD_PATCH_LEVEL - 0.001:
			out.append(String(inst["uid"]))
	return out


static func equipped_repair_total() -> int:
	var c := 0
	for inst in GameState.equipped_instances().values():
		c += repair_cost(String(inst["uid"]))
	return c


## "" when the free patch can be used now, else why not.
static func field_patch_block() -> String:
	if field_patch_targets().is_empty():
		return "No fitted part is below %d%%." % int(FIELD_PATCH_LEVEL * 100.0)
	if GameState.scrap >= equipped_repair_total():
		return "You can afford a full repair (%d Scrap), so the free field patch isn't needed." % equipped_repair_total()
	return ""


## Applies the free patch. Returns "" or the reason it can't.
static func field_patch() -> String:
	var why := field_patch_block()
	if why != "":
		return why
	for uid in field_patch_targets():
		GameState.get_instance(String(uid))["condition"] = FIELD_PATCH_LEVEL
	GameState.save_game()
	return ""


# --------------------------------------------------------------- breakdown
static func breakdown_value(uid: String) -> int:
	var inst := GameState.get_instance(uid)
	if inst.is_empty() or bool(_part(inst).get("junk", false)):
		return 0
	# One break-down price everywhere (playtest M-22): see Loot.instance_scrap_value.
	return Loot.instance_scrap_value(inst)


static func breakdown(uid: String) -> String:
	var inst := GameState.get_instance(uid)
	if inst.is_empty():
		return "Part not found."
	if GameState.is_equipped(uid):
		return "Unequip it first."
	if GameState.is_stored(uid):
		return GameState.stored_why(uid)
	if GameState.is_locked(uid):
		return GameState.LOCKED_WHY
	GameState.scrap += breakdown_value(uid)
	GameState.remove_part(uid)
	GameState.save_game()
	return ""


# -------------------------------------------------------------------- fuse
## Instances that could be fused with `uid`: same part, same star level,
## not equipped (the target itself may be equipped).
static func fuse_partners(uid: String) -> Array[String]:
	var out: Array[String] = []
	var inst := GameState.get_instance(uid)
	if inst.is_empty():
		return out
	for other in GameState.instances_of(String(inst["id"])):
		var ou := String(other["uid"])
		if ou != uid and int(other["stars"]) == int(inst["stars"]) and not GameState.is_in_use(ou) and not GameState.is_locked(ou):
			out.append(ou)
	# Use unrefined copies first so refine Scrap isn't burned, then the cheapest.
	out.sort_custom(func(a: String, b: String) -> bool:
		var ra := int(GameState.get_instance(a)["refine"])
		var rb := int(GameState.get_instance(b)["refine"])
		return ra < rb if ra != rb else breakdown_value(a) < breakdown_value(b))
	return out


static func fuse_cost(uid: String) -> int:
	var inst := GameState.get_instance(uid)
	return 0 if inst.is_empty() else 20 * (_tier(inst) + 1) * (int(inst["stars"]) + 1)


## Fuses `uid` with the two cheapest matching copies: the result keeps
## `uid`, gains a star and is fully repaired. The other two are destroyed.
static func fuse(uid: String) -> String:
	var inst := GameState.get_instance(uid)
	if inst.is_empty():
		return "Part not found."
	if not is_upgradable(inst):
		return "Junk parts and AI chips can't be fused."
	if int(inst["stars"]) >= MAX_STARS:
		return "Already at %d stars." % MAX_STARS
	var partners := fuse_partners(uid)
	if partners.size() < FUSE_COUNT - 1:
		return "Need %d more unequipped %s at %d stars." % [FUSE_COUNT - 1 - partners.size(), PartDB.part_name(String(inst["id"])), int(inst["stars"])]
	var c := fuse_cost(uid)
	if GameState.scrap < c:
		return "Need %d Scrap to fuse (you have %d)." % [c, GameState.scrap]
	GameState.scrap -= c
	for i in FUSE_COUNT - 1:
		var other := GameState.get_instance(partners[i])
		# Keep the best affixes: if a partner has more, the result inherits them.
		if (other.get("affixes", []) as Array).size() > (inst.get("affixes", []) as Array).size():
			inst["affixes"] = (other["affixes"] as Array).duplicate(true)
		# Keep the highest refine level among the fused copies.
		inst["refine"] = maxi(int(inst["refine"]), int(other["refine"]))
		GameState.remove_part(partners[i])
	inst["stars"] = int(inst["stars"]) + 1
	inst["condition"] = 1.0
	GameState.save_game()
	return ""


# ------------------------------------------------------------------ refine
static func refine_cost(uid: String) -> int:
	var inst := GameState.get_instance(uid)
	return 0 if inst.is_empty() else 50 * (_tier(inst) + int(inst["refine"]) + 1)


static func can_refine(uid: String) -> bool:
	var inst := GameState.get_instance(uid)
	if inst.is_empty() or not is_upgradable(inst):
		return false
	return int(inst["refine"]) < MAX_REFINE and _tier(inst) + int(inst["refine"]) < PartDB.TIER_NAMES.size() - 1


static func refine(uid: String) -> String:
	var inst := GameState.get_instance(uid)
	if inst.is_empty():
		return "Part not found."
	if not can_refine(uid):
		return "This part can't be refined further."
	if float(inst["condition"]) < 0.5:
		return "Repair it above 50% before refining."
	var c := refine_cost(uid)
	if GameState.scrap < c:
		return "Need %d Scrap to refine (you have %d)." % [c, GameState.scrap]
	GameState.scrap -= c
	inst["refine"] = int(inst["refine"]) + 1
	GameState.save_game()
	return ""


# --------------------------------------------------------------- fabricate
## A part can be fabricated if it has a fab_cost and either needs no
## research ("fab_research" absent) or that research is done.
static func is_recipe_unlocked(id: String) -> bool:
	var p := PartDB.get_part(id)
	if int(p.get("fab_cost", 0)) <= 0:
		return false
	var req := String(p.get("fab_research", ""))
	return req == "" or GameState.research_done.has(req)


## All fabricable part ids (unlocked or not), cheapest first.
static func recipes(include_locked: bool = true) -> Array[String]:
	var ids: Array[String] = []
	for id in PartDB.parts:
		if int(PartDB.parts[id].get("fab_cost", 0)) > 0 and (include_locked or is_recipe_unlocked(String(id))):
			ids.append(String(id))
	ids.sort_custom(func(a: String, b: String) -> bool:
		var ca := fab_cost(a)
		var cb := fab_cost(b)
		return ca < cb if ca != cb else a < b)
	return ids


static func fab_cost(id: String) -> int:
	return int(PartDB.get_part(id).get("fab_cost", 0))


static func fabricate(id: String) -> String:
	if not is_recipe_unlocked(id):
		return "Research needed before you can build %s." % PartDB.part_name(id)
	var c := fab_cost(id)
	if GameState.scrap < c:
		return "Need %d Scrap to fabricate (you have %d)." % [c, GameState.scrap]
	GameState.scrap -= c
	GameState.add_part(id)
	GameState.save_game()
	return ""


# ---------------------------------------------------------------- research
static func research_state(rid: String) -> String:
	if GameState.research_done.has(rid):
		return "done"
	var r: Dictionary = PartDB.research.get(rid, {})
	for req in r.get("requires", []):
		if not GameState.research_done.has(String(req)):
			return "locked"
	return "available"


static func do_research(rid: String) -> String:
	var r: Dictionary = PartDB.research.get(rid, {})
	if r.is_empty():
		return "Unknown research project."
	match research_state(rid):
		"done":
			return "Already researched."
		"locked":
			return "Finish the prerequisite research first."
	var c := int(r.get("cost", 0))
	if GameState.scrap < c:
		return "Need %d Scrap to research (you have %d)." % [c, GameState.scrap]
	GameState.scrap -= c
	GameState.research_done.append(rid)
	GameState.save_game()
	return ""
