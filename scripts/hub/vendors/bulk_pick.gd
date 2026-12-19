class_name BulkPick
extends RefCounted
## C81 bulk sell / recycle: picks several part copies at once by a rule
## (pure logic, no nodes) for Gearhead's SELL mat, the home Recycler and the
## garage Workshop's Break down tab.
##
## Rules never pick a protected copy: equipped, locked (C40) or bolted into
## a build saved in a Robot Storage bay. Hand-picked bundles may hold a
## stored-build part, but warnings() then names it so the venue can ask for
## a second confirm. Tuning: data/hub/vendors.json "bulk_sell".


static func cfg() -> Dictionary:
	return VendorLogic.data().get("bulk_sell", {})


## Tier caps the TIER button cycles through (tier indices, low to high).
static func tier_caps() -> Array[int]:
	var out: Array[int] = []
	for n in cfg().get("tier_caps", ["Scrap", "Standard", "Refined"]):
		var i := PartDB.TIER_NAMES.find(String(n))
		if i >= 0:
			out.append(i)
	if out.is_empty():
		out.append(1)
	return out


static func _tier_cfg(key: String, fallback: String) -> int:
	var i := PartDB.TIER_NAMES.find(String(cfg().get(key, fallback)))
	return i if i >= 0 else PartDB.TIER_NAMES.find(fallback)


## "" if no rule may pick this copy, else why ("Equipped", "Locked",
## "Stored build N", "Not owned").
static func protect_reason(uid: String) -> String:
	if GameState.get_instance(uid).is_empty():
		return "Not owned"
	if GameState.is_equipped(uid):
		return "Equipped"
	if GameState.is_locked(uid):
		return "Locked"
	var bay := HomeRecycler.stored_in_bay(uid)
	if bay >= 0:
		return "Stored build %d" % (bay + 1)
	return ""


## Ranks copies of one part: effective tier, stars, affixes, condition.
static func rank(inst: Dictionary) -> float:
	return Loot.effective_tier(inst) * 10000.0 + int(inst.get("stars", 0)) * 1000.0 \
		+ (inst.get("affixes", []) as Array).size() * 100.0 + clampf(float(inst.get("condition", 1.0)), 0.0, 1.0) * 10.0


## part id -> uid of your best copy of it (fitted and locked copies count).
static func best_copies() -> Dictionary:
	var best: Dictionary = {}
	for inst in GameState.inventory:
		var id := String(inst["id"])
		if not best.has(id) or rank(inst) > rank(GameState.get_instance(String(best[id]))):
			best[id] = String(inst["uid"])
	return best


## Every copy a rule could pick, given the venue's `ok` filter
## (func(uid) -> bool, e.g. "Gearhead's would buy it").
static func _pickable(ok: Callable) -> Array[String]:
	var out: Array[String] = []
	for inst in GameState.inventory:
		var uid := String(inst["uid"])
		if protect_reason(uid) == "" and (not ok.is_valid() or bool(ok.call(uid))):
			out.append(uid)
	return out


## "Extras": every copy except the best one of each part (and anything
## fitted, locked or in a stored build).
static func extras(ok: Callable = Callable()) -> Array[String]:
	var best := best_copies()
	var out: Array[String] = []
	for uid in _pickable(ok):
		if String(best.get(String(GameState.get_instance(uid)["id"]), "")) != uid:
			out.append(uid)
	return out


## Every pickable copy at or below effective tier `max_tier`.
static func at_or_below(max_tier: int, ok: Callable = Callable()) -> Array[String]:
	var out: Array[String] = []
	for uid in _pickable(ok):
		if Loot.effective_tier(GameState.get_instance(uid)) <= max_tier:
			out.append(uid)
	return out


## Total of `value` (func(inst) -> int) over the bundle.
static func total(uids: Array, value: Callable) -> int:
	var s := 0
	for uid in uids:
		var inst := GameState.get_instance(String(uid))
		if not inst.is_empty():
			s += int(value.call(inst))
	return s


## Reasons to double-check a bundle before it goes: parts from a stored
## build, Elite-or-better copies (data warn_tier), and the last copy you own of a
## Refined-or-better part. [] = nothing to warn about.
static func warnings(uids: Array) -> Array[String]:
	var out: Array[String] = []
	var warn_t := _tier_cfg("warn_tier", "Legendary")
	var last_t := _tier_cfg("warn_last_copy_tier", "Refined")
	var going: Dictionary = {}   # id -> copies in the bundle
	var top: Dictionary = {}     # id -> best effective tier among those copies
	for uid in uids:
		var inst := GameState.get_instance(String(uid))
		if inst.is_empty():
			continue
		var id := String(inst["id"])
		going[id] = int(going.get(id, 0)) + 1
		top[id] = maxi(int(top.get(id, -1)), Loot.effective_tier(inst))
		var bay := HomeRecycler.stored_in_bay(String(uid))
		if bay >= 0:
			out.append("%s is in the build stored in bay %d" % [PartDB.part_name(id), bay + 1])
		elif Loot.effective_tier(inst) >= warn_t:
			out.append("%s is %s" % [PartDB.part_name(id), PartDB.TIER_NAMES[Loot.effective_tier(inst)]])
	for id in going:
		if int(going[id]) >= GameState.owned(String(id)) and int(top[id]) >= last_t:
			out.append("it's your last %s" % PartDB.part_name(String(id)))
	return out


## One line for a keeper / announcer: "a, b and 2 more".
static func warning_line(w: Array, show: int = 2) -> String:
	if w.is_empty():
		return ""
	var head := w.slice(0, show)
	var s := ", ".join(head)
	if w.size() > show:
		s += " and %d more" % (w.size() - show)
	return s
