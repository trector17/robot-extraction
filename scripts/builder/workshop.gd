class_name Workshop
extends RefCounted
## Garage workshop logic: repair, break down, fuse, refine, fabricate and
## research. Pure rules on top of GameState; the garage UI calls these.
## Every action returns "" on success or a player-facing error message, and
## saves the game when it succeeds.
##
## Repair, refine and fuse cost Scrap plus Credits (C76: recurring Credit
## sinks, tuned in data/workshop.json by tier). Fabricate, research and
## break down stay Scrap only. Refining to Refined+ rolls affixes and the
## affix reroll costs Scrap plus Credits too (C77, data/workshop.json reroll).

const MAX_STARS := 3
const DATA_PATH := "res://data/workshop.json"
static var _data: Dictionary = {}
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


static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(DATA_PATH, FileAccess.READ)
		if f == null:
			push_error("Workshop: cannot open %s" % DATA_PATH)
			return {}
		var d: Variant = JSON.parse_string(f.get_as_text())
		if typeof(d) == TYPE_DICTIONARY:
			_data = d
	return _data


## Credits for `table` (repair_full | refine_to | fuse) at tier index `t`.
static func _cr_table(table: String, t: int) -> int:
	var tab: Dictionary = (data().get("credits", {}) as Dictionary).get(table, {})
	return int(tab.get(PartDB.TIER_NAMES[clampi(t, 0, PartDB.TIER_NAMES.size() - 1)], 0))


static func credits() -> int:
	return HubState.balance("credits")


## "" when the pilot has `scrap` Scrap and `cr` Credits, else a clear
## message naming what is short ("Need 40 Scrap + 25 Cr to refine: short 12 Cr.").
static func short_message(verb: String, scrap: int, cr: int) -> String:
	var short: Array[String] = []
	if GameState.scrap < scrap:
		short.append("%d Scrap" % (scrap - GameState.scrap))
	if credits() < cr:
		short.append("%d Cr" % (cr - credits()))
	if short.is_empty():
		return ""
	return "Need %s to %s: short %s." % [cost_text(scrap, cr), verb, " and ".join(short)]


static func can_pay(scrap: int, cr: int) -> bool:
	return GameState.scrap >= scrap and credits() >= cr


## "40 Scrap + 25 Cr" (Credits left out when they're 0).
static func cost_text(scrap: int, cr: int) -> String:
	return "%d Scrap" % scrap if cr <= 0 else "%d Scrap + %d Cr" % [scrap, cr]


static func _pay(scrap: int, cr: int, reason: String) -> void:
	GameState.scrap -= scrap
	if cr > 0:
		HubState.change("credits", -cr, reason)


# ------------------------------------------------------------------ repair
static func repair_cost(uid: String) -> int:
	var inst := GameState.get_instance(uid)
	if inst.is_empty():
		return 0
	if not is_upgradable(inst):
		return 0
	var missing := 1.0 - float(inst["condition"])
	return int(ceil(missing * (10.0 + 15.0 * (_tier(inst) + int(inst["refine"])))))


## Credit part of a repair (C76): a share of the tier's full-repair price.
static func repair_credits(uid: String) -> int:
	var inst := GameState.get_instance(uid)
	if inst.is_empty() or not is_upgradable(inst):
		return 0
	var missing := clampf(1.0 - float(inst["condition"]), 0.0, 1.0)
	return int(ceil(missing * _cr_table("repair_full", _tier(inst) + int(inst["refine"])) - 0.0001))


static func repair(uid: String) -> String:
	var inst := GameState.get_instance(uid)
	if inst.is_empty():
		return "Part not found."
	if float(inst["condition"]) >= 0.999 or not is_upgradable(inst):
		return "Already in perfect condition."
	var c := repair_cost(uid)
	var cr := repair_credits(uid)
	var why := short_message("repair", c, cr)
	if why != "":
		return why
	_pay(c, cr, "workshop_repair")
	inst["condition"] = 1.0
	GameState.save_game()
	return ""


## Credits spent by the last repair_all_equipped call (C76).
static var last_repair_all_credits: int = 0


## Repairs every equipped part you can afford, cheapest first. Returns Scrap
## spent; the Credits spent are in last_repair_all_credits.
static func repair_all_equipped() -> int:
	var spent := 0
	last_repair_all_credits = 0
	var uids: Array = []
	for inst in GameState.equipped_instances().values():
		uids.append(String(inst["uid"]))
	uids.sort_custom(func(a: String, b: String) -> bool: return repair_cost(a) < repair_cost(b))
	for uid in uids:
		var c := repair_cost(uid)
		var cr := repair_credits(uid)
		if c > 0 and repair(uid) == "":
			spent += c
			last_repair_all_credits += cr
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


static func equipped_repair_credits() -> int:
	var c := 0
	for inst in GameState.equipped_instances().values():
		c += repair_credits(String(inst["uid"]))
	return c


## "" when the free patch can be used now, else why not.
static func field_patch_block() -> String:
	if field_patch_targets().is_empty():
		return "No fitted part is below %d%%." % int(FIELD_PATCH_LEVEL * 100.0)
	if can_pay(equipped_repair_total(), equipped_repair_credits()):
		return "You can afford a full repair (%s), so the free field patch isn't needed." % cost_text(equipped_repair_total(), equipped_repair_credits())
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


## Typed salvage paid by the last successful breakdown ({item id: n}, C80).
static var last_salvage: Dictionary = {}


static func breakdown(uid: String) -> String:
	var inst := GameState.get_instance(uid)
	if inst.is_empty():
		return "Part not found."
	if GameState.is_equipped(uid):
		return "Unequip it first."
	if GameState.is_locked(uid):
		return GameState.LOCKED_WHY
	GameState.scrap += breakdown_value(uid)
	# C80: family parts also pay their typed salvage (Ion Coils, Piston Rods...).
	last_salvage = Salvage.yield_for(inst)
	Salvage.grant(last_salvage)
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
		if ou != uid and int(other["stars"]) == int(inst["stars"]) and not GameState.is_equipped(ou) and not GameState.is_locked(ou):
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


static func fuse_credits(uid: String) -> int:
	var inst := GameState.get_instance(uid)
	return 0 if inst.is_empty() else _cr_table("fuse", _tier(inst)) * (int(inst["stars"]) + 1)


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
	var cr := fuse_credits(uid)
	var why := short_message("fuse", c, cr)
	if why != "":
		return why
	_pay(c, cr, "workshop_fuse")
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


## Credits to refine `uid` one step: priced by the tier it becomes.
static func refine_credits(uid: String) -> int:
	var inst := GameState.get_instance(uid)
	return 0 if inst.is_empty() else _cr_table("refine_to", _tier(inst) + int(inst["refine"]) + 1)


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
	var cr := refine_credits(uid)
	var why := short_message("refine", c, cr)
	if why != "":
		return why
	_pay(c, cr, "workshop_refine")
	inst["refine"] = int(inst["refine"]) + 1
	last_affix_note = _refine_affix(inst)
	GameState.save_game()
	return ""


# ----------------------------------------------------------------- affixes
## C77 (H21): refining rolls affixes, and the Affixes tab rerolls one.
## Player-facing note from the last refine or reroll ("New affix: Cooled -18% heat").
static var last_affix_note: String = ""
static var _rng: RandomNumberGenerator = null


## The RNG for affix rolls. Tests may seed it.
static func rng() -> RandomNumberGenerator:
	if _rng == null:
		_rng = RandomNumberGenerator.new()
		_rng.randomize()
	return _rng


## Affix count a copy should have at its effective tier (loot.json tiers[].affixes).
static func affix_target(inst: Dictionary) -> int:
	return int(Loot.tier_info(Loot.effective_tier(inst)).get("affixes", 0))


## After a refine: add affixes up to the new tier's count; if the part
## already has that many, upgrade its weakest roll instead. Returns a note.
static func _refine_affix(inst: Dictionary) -> String:
	var target := affix_target(inst)
	if target <= 0:
		return ""
	var id := String(inst["id"])
	var afx: Array = (inst.get("affixes", []) as Array).duplicate(true)
	var added: Array[String] = []
	while afx.size() < target:
		var af := Loot.roll_one_affix(id, rng(), afx)
		if af.is_empty():
			break
		afx.append(af)
		added.append(Loot.describe_affix(af))
	inst["affixes"] = afx
	if not added.is_empty():
		return "New affix: %s." % ", ".join(added)
	var wi := -1
	for i in afx.size():
		var q := Loot.affix_quality(afx[i])
		if q < 0.999 and (wi < 0 or q < Loot.affix_quality(afx[wi])):
			wi = i
	if wi < 0:
		return ""
	var before := Loot.describe_affix(afx[wi])
	var min_q := float((data().get("refine_affix", {}) as Dictionary).get("upgrade_min_q", 0.5))
	var q0 := maxf(Loot.affix_quality(afx[wi]), min_q)
	afx[wi] = {"id": String(afx[wi]["id"]), "value": Loot.roll_affix_value(String(afx[wi]["id"]), rng(), q0)}
	inst["affixes"] = afx
	return "Affix upgraded: %s → %s." % [before, Loot.describe_affix(afx[wi])]


## Any non-junk part with at least one affix can be rerolled (heads and AI
## chips included: rerolling doesn't touch condition).
static func can_reroll(uid: String) -> bool:
	var inst := GameState.get_instance(uid)
	if inst.is_empty() or _part(inst).is_empty() or bool(_part(inst).get("junk", false)):
		return false
	return not (inst.get("affixes", []) as Array).is_empty()


static func _reroll_price(uid: String, table: String) -> int:
	var inst := GameState.get_instance(uid)
	if inst.is_empty():
		return 0
	var rr: Dictionary = data().get("reroll", {})
	var tab: Dictionary = rr.get(table, {})
	var tname := PartDB.TIER_NAMES[clampi(Loot.effective_tier(inst), 0, PartDB.TIER_NAMES.size() - 1)]
	var base := float(tab.get(tname, tab.get("Refined", 0)))
	return int(round(base * (1.0 + float(rr.get("growth", 0.5)) * int(inst.get("rerolls", 0)))))


static func reroll_cost(uid: String) -> int:
	return _reroll_price(uid, "scrap")


static func reroll_credits(uid: String) -> int:
	return _reroll_price(uid, "credits")


## Rerolls affix number `index` of `uid` into a fresh affix (any type that
## fits and isn't already on the part, its own type included). The other
## affixes stay as they are.
static func reroll_affix(uid: String, index: int) -> String:
	var inst := GameState.get_instance(uid)
	if inst.is_empty():
		return "Part not found."
	if not can_reroll(uid):
		return "This part has no affixes to reroll."
	var afx: Array = (inst["affixes"] as Array).duplicate(true)
	if index < 0 or index >= afx.size():
		return "No such affix."
	var c := reroll_cost(uid)
	var cr := reroll_credits(uid)
	var why := short_message("reroll", c, cr)
	if why != "":
		return why
	var others := afx.duplicate()
	others.remove_at(index)
	var af := Loot.roll_one_affix(String(inst["id"]), rng(), others)
	if af.is_empty():
		return "No affix fits this part."
	_pay(c, cr, "workshop_reroll")
	var before := Loot.describe_affix(afx[index])
	afx[index] = af
	inst["affixes"] = afx
	inst["rerolls"] = int(inst.get("rerolls", 0)) + 1
	last_affix_note = "%s → %s." % [before, Loot.describe_affix(af)]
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
