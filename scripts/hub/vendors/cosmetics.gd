class_name VendorCosmetics
extends RefCounted
## Which pilot cosmetics are unlocked. Stored in
## HubState.flags["cosmetics_unlocked"] = {"headset": [0,1], "visor": [...], "jacket": [...]}.
## Defaults (always unlocked): the first 2 headsets, first 4 visor colours,
## first 4 jacket colours, and every body type and skin tone.
## Other modules (e.g. character creation) can call is_unlocked() to grey
## out locked options.

const KINDS: Array[String] = ["headset", "visor", "jacket"]
const DEFAULT_COUNTS := {"headset": 2, "visor": 4, "jacket": 4}


static func option_count(kind: String) -> int:
	match kind:
		"headset": return HubState.HEADSET_STYLES.size()
		"visor": return HubState.VISOR_COLORS.size()
		"jacket": return HubState.JACKET_COLORS.size()
		"body": return HubState.BODY_TYPES.size()
		"skin": return HubState.SKIN_TONES.size()
	return 0


static func default_count(kind: String) -> int:
	var d: Dictionary = VendorLogic.data().get("cosmetic_defaults", DEFAULT_COUNTS)
	return int(d.get(kind, DEFAULT_COUNTS.get(kind, 0)))


static func _store() -> Dictionary:
	var st: Variant = HubState.flags.get("cosmetics_unlocked", null)
	if typeof(st) != TYPE_DICTIONARY:
		st = {}
		for k in KINDS:
			var arr: Array = []
			for i in default_count(k):
				arr.append(i)
			st[k] = arr
		HubState.flags["cosmetics_unlocked"] = st
	return st


static func is_unlocked(kind: String, index: int) -> bool:
	if kind == "body" or kind == "skin":
		return index >= 0 and index < option_count(kind)
	if index < 0 or index >= option_count(kind):
		return false
	if index < default_count(kind):
		return true
	var list: Array = _store().get(kind, [])
	for v in list:
		if int(v) == index:
			return true
	return false


## Marks a cosmetic unlocked (no payment; see buy()). Saves HubState.
static func unlock(kind: String, index: int) -> void:
	if not KINDS.has(kind) or index < 0 or index >= option_count(kind) or is_unlocked(kind, index):
		return
	var st := _store()
	var list: Array = st.get(kind, [])
	list.append(index)
	st[kind] = list
	HubState.save_game()


## {"credits": n} or {"rank": n} (Fame rank); empty if free/default.
static func cost(kind: String, index: int) -> Dictionary:
	if index < default_count(kind):
		return {}
	var costs: Dictionary = VendorLogic.data().get("cosmetic_costs", {})
	var per: Dictionary = costs.get(kind, {})
	var c: Variant = per.get(str(index), null)
	if typeof(c) == TYPE_DICTIONARY:
		return c
	return {"credits": 250}


static func cost_text(kind: String, index: int) -> String:
	var c := cost(kind, index)
	if c.is_empty():
		return "Free"
	if c.has("rank"):
		return "%s rank" % FameRank.rank_name(int(c["rank"]))
	return HubUI.money(int(c.get("credits", 0)))


## "" if the pilot's Fame rank allows this cosmetic, else the rank it needs.
static func rank_lock(kind: String, index: int) -> String:
	var c := cost(kind, index)
	if c.has("rank") and FameRank.rank() < int(c["rank"]):
		return "%s rank" % FameRank.rank_name(int(c["rank"]))
	return ""


## Pays for and unlocks a cosmetic. Returns true on success.
static func buy(kind: String, index: int) -> bool:
	if is_unlocked(kind, index) or not KINDS.has(kind) or index >= option_count(kind):
		return false
	# Fame is a rank you keep (D6): rank cosmetics are free once you reach it.
	if rank_lock(kind, index) != "":
		return false
	var price := int(cost(kind, index).get("credits", 0))
	if price > 0 and not HubState.change("credits", -price, "tailor_unlock"):
		return false
	unlock(kind, index)
	HubState.bump_stat("tailor_unlocks")
	return true


## Puts an unlocked cosmetic on the pilot (merges into the profile).
static func apply(kind: String, index: int) -> bool:
	if not is_unlocked(kind, index):
		return false
	HubState.set_profile({kind: index})
	return true


static func option_name(kind: String, index: int) -> String:
	match kind:
		"headset": return HubState.HEADSET_STYLES[index]
		"visor": return ["Cyan", "Red", "Lime", "Gold", "Violet", "White", "Amber", "Cobalt"][index % 8]
		"jacket": return ["Rust Orange", "Navy", "Crimson", "Forest", "Charcoal", "Bone", "Plum", "Mustard"][index % 8]
	return "#%d" % index


static func option_color(kind: String, index: int) -> Color:
	match kind:
		"visor": return HubState.VISOR_COLORS[index]
		"jacket": return HubState.JACKET_COLORS[index]
		"headset": return HubState.visor_color()
	return Color(0.75, 0.75, 0.8)
