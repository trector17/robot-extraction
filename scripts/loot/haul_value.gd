class_name HaulValue
extends RefCounted
## What a run is worth and what it risks, in Credits (C29, playtest N6/N7).
## One price for every part copy: VendorLogic.instance_price (what
## Gearhead's pays in person, C40), and Loot.item_sell_value for valuables,
## so the in-run "Haul ~N Cr", the gate's and LINK IN's "At stake" and the
## loot window's per-cell values all agree with the hub counter.
## Stripped "plain" parts have no condition yet (the stash rolls it on
## extract), so they are priced at the middle of GameState.SALVAGE_CONDITION:
## hence the "~".

## Same tier and within this relative difference in the headline stat:
## two parts count as level (see compare).
const LEVEL_BAND := 0.03
## The stat that says "better" per part type (chips: tier only).
const HEADLINE := {"weapon": "dps", "chassis": "health", "head": "health", "legs": "speed", "core": "output"}


## Credits for one part copy (0 for junk, the junk bot's own parts or unknown ids).
static func part_value(inst: Dictionary) -> int:
	if inst.is_empty() or bool(inst.get(FieldSwap.JUNK_MARK, false)):
		return 0
	var i := inst
	if bool(inst.get("plain", false)):
		i = inst.duplicate()
		i["condition"] = (GameState.SALVAGE_CONDITION.x + GameState.SALVAGE_CONDITION.y) * 0.5
	return VendorLogic.instance_price(i)


## Credits for one grid entry (InvItems): a part (plus anything in its
## hold when `with_hold`), a valuable stack; attachments and tools are 0.
static func entry_value(e: Dictionary, with_hold: bool = false) -> int:
	match String(e.get("kind", "")):
		"part":
			var inst: Dictionary = e["ref"] if e.get("ref") is Dictionary else {}
			var v := part_value(inst) if not inst.is_empty() else VendorLogic.sell_price(String(e.get("id", "")))
			if with_hold and Holds.is_container(inst):
				for he in Holds.entries(inst):
					v += entry_value(he, true)
			return v
		"item":
			return Loot.item_sell_value(String(e.get("id", ""))) * int(e.get("count", 1))
	return 0


## Credits per grid cell the entry takes (0 = not worth showing).
static func per_cell(e: Dictionary) -> int:
	var v := entry_value(e)
	if v <= 0:
		return 0
	var sz: Vector2i = e.get("size", Vector2i.ONE)
	return int(round(float(v) / float(maxi(1, sz.x * sz.y))))


## What the haul in the bag would fetch at Gearhead's: looted parts (not
## your own parts carried after a field swap), what's in their holds, and
## valuables. Found parts you are wearing count too.
static func haul(p: PlayerRobot) -> int:
	if p == null:
		return 0
	var total := 0
	for e in p.cargo_entries():
		total += _found_value(p, e)
	for slot in p.part_instances:
		var inst: Dictionary = p.part_instances[slot]
		if not _own(p, inst) and GameState.get_instance(String(inst.get("uid", ""))).is_empty():
			total += part_value(inst)
	return total


## A bag entry's haul value: a part counts only if it was found this run,
## but a chassis hold is always searched, whoever owns the chassis (your own
## field-swapped frame can carry found loot; a found frame can carry your
## own field-swapped parts), and each part inside is judged on its own.
static func _found_value(p: PlayerRobot, e: Dictionary) -> int:
	if String(e.get("kind", "")) != "part":
		return entry_value(e)
	var inst: Variant = e.get("ref")
	var v := 0 if _own(p, inst) else entry_value(e)
	if Holds.is_container(inst):
		for he in Holds.entries(inst):
			v += _found_value(p, he)
	return v


static func _own(p: PlayerRobot, inst: Variant) -> bool:
	if not (inst is Dictionary):
		return false
	var d: Dictionary = inst
	return bool(d.get(FieldSwap.JUNK_MARK, false)) or p.field_owned.has(String(d.get("uid", "")))


## Credits of fitted parts a death in `zone` would take from the deployed
## build (GameState.loadout, the build the death rules use), after the
## zone's Recall Tags plus spare tags, exactly as RunGuard.death_losses picks.
static func fitted_at_stake(map_id: String, zone: String) -> int:
	var rules: Dictionary = MapDB.death_rules(map_id, zone).duplicate()
	if not bool(rules.get("lose_equipped", false)):
		return 0
	rules["recall_tags"] = int(rules.get("recall_tags", 0)) + RunGuard.spare_tags()
	var insts := GameState.equipped_instances()
	var total := 0
	for c in MapDB.equipped_losses(rules, GameState.loadout, GameState.active_recall_slots()):
		total += part_value(insts.get(String(c["slot"]), {}))
	return total


## Everything a Red Yard death would cost right now: "~1,450 Cr".
static func red_stake(map_id: String, p: PlayerRobot, junk: bool) -> int:
	return haul(p) + (0 if junk else fitted_at_stake(map_id, "red"))


## HUD cargo block: "Haul ~320 Cr".
## Cached on what the bot carries and wears (holds' contents included):
## the HUD asks every frame.
static func haul_text(p: PlayerRobot) -> String:
	var worn: Array = p.part_instances.values().map(func(i: Dictionary) -> String: return String(i.get("uid", "")))
	var holds: Array = []  # carried chassis holds: stripping into one must refresh the line
	for inst in p.cargo_instances:
		if inst is Dictionary and (inst as Dictionary).get("hold") is Dictionary:
			holds.append((inst as Dictionary)["hold"])
	var sig := hash([p.get_instance_id(), p.cargo_parts, p.cargo_instances.size(), p.cargo_layout.size(), LootVault.run_items, p.field_owned.keys(), worn, holds])
	if sig != _sig:
		_sig = sig
		_text = "Haul ~%s Cr" % cr(haul(p))
	return _text


static var _sig: int = 0
static var _text: String = ""


## Gate prompt / banner line: "At stake: ~1,450 Cr (haul ~320 + fitted 1,130)".
## A junkyard bot only risks its haul: "At stake: ~320 Cr (haul only: junk parts are safe)" (C126).
static func gate_line(map_id: String, p: PlayerRobot, junk: bool) -> String:
	var h := haul(p)
	if junk:
		return "At stake: ~%s Cr (haul only: junk parts are safe)" % cr(h)
	var f := fitted_at_stake(map_id, "red")
	var k := LoadoutBag.at_stake(false)  # C84: packed spares go with a sever too
	if k > 0:
		return "At stake: ~%s Cr (haul ~%s + packed %s + fitted %s)" % [cr(h + k + f), cr(h), cr(k), cr(f)]
	return "At stake: ~%s Cr (haul ~%s + fitted %s)" % [cr(h + f), cr(h), cr(f)]


## LINK IN line in the mech bay: [text, tooltip]. Outer Yard deaths only
## cost the haul (parts come home worn); the Red Yard takes fitted parts.
static func link_in_line(map_id: String) -> Array:
	var has_red := not MapDB.zone(map_id, "red").is_empty()
	var f := fitted_at_stake(map_id, "red") if has_red else 0
	var k := LoadoutBag.at_stake(false)  # C84: the packed loadout bag is lost on any death
	var bag_tip := "\nPacked bag: %s Cr of spares (%s), lost on any death." % [cr(k), LoadoutBag.names_text()] if k > 0 else ""
	if f <= 0 and k <= 0:
		return ["At stake: only the haul", "Dying loses what you loot this run; your fitted parts come home worn."]
	if f <= 0:
		return ["At stake: %s Cr packed + the haul" % cr(k),
			"Dying loses what you loot this run and your packed bag; fitted parts come home worn." + bag_tip]
	var head := "At stake: %s Cr packed + %s Cr fitted in the Red Yard" % [cr(k), cr(f)] if k > 0 else "At stake: %s Cr fitted in the Red Yard" % cr(f)
	return [head,
		"Outer Yard death: you lose the haul%s, fitted parts come home worn.\nRed Yard death: you also lose %s Cr of fitted parts (Gearhead's prices), after Recall Tags." % [" and the packed bag" if k > 0 else " only", cr(f)] + bag_tip]


## Loot vs the part fitted in its slot: 1 better, -1 worse, 0 level or not
## a part. `fitted` is slot -> instance (the bot's worn parts). A higher
## effective tier (refines count) wins; on the same tier the headline stat
## (affixes, stars and condition applied) decides. Weapons are compared with
## the weaker arm; an empty matching slot makes it better.
static func compare(e: Dictionary, fitted: Dictionary) -> int:
	if String(e.get("kind", "")) != "part" or not (e.get("ref") is Dictionary):
		return 0
	var inst: Dictionary = e["ref"]
	var id := String(e.get("id", inst.get("id", "")))
	var ptype := String(PartDB.get_part(id).get("slot", ""))
	if ptype == "" or PartDB.is_junk(id):
		return 0
	var worst := {}
	for slot in PartDB.SLOTS:
		if String(PartDB.SLOT_TYPES.get(slot, "")) != ptype:
			continue
		var cur: Dictionary = fitted.get(slot, {})
		if cur.is_empty():
			return 1
		if worst.is_empty() or _rank(cur, worst) < 0:
			worst = cur
	return 0 if worst.is_empty() else _rank(inst, worst)


static func _rank(a: Dictionary, b: Dictionary) -> int:
	var t := signi(Loot.effective_tier(a) - Loot.effective_tier(b))
	if t != 0:
		return t
	var sa := score(a)
	var sb := score(b)
	if absf(sa - sb) <= LEVEL_BAND * maxf(absf(sa), absf(sb)):
		return 0
	return 1 if sa > sb else -1


## Headline stat of a copy (affixes, refine, stars, condition applied);
## 0 for parts with no headline stat (chips: tier alone decides).
static func score(inst: Dictionary) -> float:
	var id := String(inst.get("id", ""))
	var i := inst
	if bool(inst.get("plain", false)):
		i = inst.duplicate()
		i["condition"] = (GameState.SALVAGE_CONDITION.x + GameState.SALVAGE_CONDITION.y) * 0.5
	var p := BuildStats.effective_part(id, i)
	match String(HEADLINE.get(String(p.get("slot", "")), "")):
		"dps":
			return float(p.get("damage", 0)) * float(p.get("fire_rate", 0)) * float(p.get("pellets", 1))
		"":
			return 0.0
		var k:
			return float(p.get(k, 0))
	return 0.0


## Loot window details line: "Worth 240 Cr (60 Cr/cell) · BETTER than your fitted Buzz Saw".
static func detail_line(e: Dictionary, fitted: Dictionary) -> String:
	var v := entry_value(e)
	if v <= 0 and String(e.get("kind", "")) != "part":
		return ""
	var s := "Worth %s Cr (%s Cr/cell)" % [cr(v), cr(per_cell(e))]
	var c := compare(e, fitted)
	if c != 0:
		s += " · %s than your fitted %s" % ["BETTER" if c > 0 else "WORSE", _fitted_name(e, fitted)]
	return s


static func _fitted_name(e: Dictionary, fitted: Dictionary) -> String:
	var ptype := String(PartDB.get_part(String(e.get("id", ""))).get("slot", ""))
	var names: Array = []
	for slot in PartDB.SLOTS:
		if String(PartDB.SLOT_TYPES.get(slot, "")) == ptype:
			var cur: Dictionary = fitted.get(slot, {})
			names.append(PartDB.part_name(String(cur.get("id", ""))) if not cur.is_empty() else "(empty %s)" % String(PartDB.SLOT_LABELS.get(slot, slot)).to_lower())
	return " / ".join(names)


## 1234567 -> "1,234,567".
static func cr(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return ("-" if n < 0 else "") + s + out
