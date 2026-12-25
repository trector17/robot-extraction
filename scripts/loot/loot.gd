class_name Loot
extends RefCounted
## Loot rules: rarity tiers, drop-table rolling, part instances with
## affixes, and item/crate/tool lookups. Everything is read from
## data/loot.json, and every roll takes the caller's RandomNumberGenerator,
## so the same seed always gives the same loot.
##
## Static API (no autoload needed):
##   Loot.roll(table_id, rng, map_id, zone) -> Array of drops:
##       {"kind": "part",  "instance": {uid,id,condition,stars,refine,affixes}}
##       {"kind": "scrap", "amount": int}
##       {"kind": "item",  "id": String, "amount": int}
##       {"kind": "crate", "tier": int}
##       {"kind": "gadget", "id": String, "amount": int}
##   Loot.enemy_table(enemy_type, zone) -> table id for a wreck's pockets
##   Loot.make_instance(part_id, rng, condition_source) -> part instance
##   Loot.apply_affixes(part_data, affixes) -> copy of part stats with affixes

const LOOT_PATH := "res://data/loot.json"
const MAX_TABLE_DEPTH := 4
const EXT_DIR := "res://data/loot"

## Set by the deployment before spawning, so wrecks and containers know
## which zone cap to use.
static var current_map: String = "rustfield"
static var _tier_up: float = 0.0  # set for the duration of one roll()
static var current_zone: String = "outer"
## C61 yard conditions (Scrap Rush): Scrap in every roll is scaled by this.
## DeployWorld sets it at link-in and resets it to 1.0 when the yard closes.
static var scrap_mult: float = 1.0
## Locked-room containers (LockedRoom.roll_room): scales the top table's
## rolls for one roll() (at least 1). 1.0 everywhere else.
static var rolls_mult: float = 1.0

static var _data: Dictionary = {}
static var _by_tier: Dictionary = {}   # "tier:slot" -> Array of [part_id, weight]
static var _items_by: Dictionary = {}  # "type:tier:filter" -> Array of [item_id, weight]
static var _uid_counter: int = 0
static var warnings: Array[String] = []


# ------------------------------------------------------------------ data
static func data() -> Dictionary:
	if _data.is_empty():
		reload()
	return _data


static func reload() -> void:
	_data = {}
	_by_tier.clear()
	_items_by.clear()
	var f := FileAccess.open(LOOT_PATH, FileAccess.READ)
	if f == null:
		push_error("Loot: cannot open %s" % LOOT_PATH)
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Loot: %s is not valid JSON" % LOOT_PATH)
		return
	_data = parsed
	_merge_extensions()


## Merges every data/loot/*.json into the base data (sorted by file name).
## Dict sections merge key by key; `table_additions` appends entries and
## `table_guaranteed` appends guaranteed drops to existing tables.
static func _merge_extensions() -> void:
	var dir := DirAccess.open(EXT_DIR)
	if dir == null:
		return
	var files: Array = []
	for fname in dir.get_files():
		if fname.ends_with(".json"):
			files.append(fname)
	files.sort()
	# Two passes: every file's tables merge first, then the additions, so
	# one file can extend a table another file defines (gadgets.json adds to
	# treasure.json's room chests).
	var extend: Array = []  # [fname, key, value]
	for fname in files:
		var f := FileAccess.open(EXT_DIR + "/" + String(fname), FileAccess.READ)
		if f == null:
			continue
		var ext: Variant = JSON.parse_string(f.get_as_text())
		if typeof(ext) != TYPE_DICTIONARY:
			push_error("Loot: %s/%s is not valid JSON" % [EXT_DIR, fname])
			continue
		for key in ext:
			if String(key).begins_with("_"):
				continue
			var v: Variant = ext[key]
			if key == "table_additions" or key == "table_guaranteed":
				extend.append([fname, key, v])
			elif typeof(v) == TYPE_DICTIONARY and typeof(_data.get(key)) == TYPE_DICTIONARY:
				(_data[key] as Dictionary).merge(v, true)
			else:
				_data[key] = v
	for x in extend:
		var field := "entries" if x[1] == "table_additions" else "guaranteed"
		var tables: Dictionary = _data.get("tables", {})
		for tid in x[2]:
			if not tables.has(tid):
				_warn("%s: no table '%s' to extend" % [x[0], tid])
				continue
			var arr: Array = (tables[tid] as Dictionary).get(field, [])
			arr.append_array(x[2][tid])
			tables[tid][field] = arr


static func section(key: String) -> Dictionary:
	var v: Variant = data().get(key, {})
	return v if typeof(v) == TYPE_DICTIONARY else {}


static func tier_count() -> int:
	return (data().get("tiers", []) as Array).size()


static func tier_info(tier: int) -> Dictionary:
	var tiers: Array = data().get("tiers", [])
	if tiers.is_empty():
		return {}
	return tiers[clampi(tier, 0, tiers.size() - 1)]


static func tier_name(tier: int) -> String:
	return String(tier_info(tier).get("name", "?"))


static func tier_color(tier: int) -> Color:
	var cb: Variant = A11y.palette_color(tier)  # C55: colour-blind palette
	if cb != null:
		return cb
	var c: Array = tier_info(tier).get("color", [1, 1, 1])
	return Color(float(c[0]), float(c[1]), float(c[2]))


## Glow strength for rarity effects (0 = none; Elite 0.8, Legendary 1.0, Mystic 1.4).
static func tier_glow(tier: int) -> float:
	return float(tier_info(tier).get("glow", 0.0))


static func part_tier(part_id: String) -> int:
	return int(PartDB.get_part(part_id).get("tier", 0))


static func part_color(part_id: String) -> Color:
	return tier_color(part_tier(part_id))


## THE rarity colour for one copy of a part: its effective tier (refines
## count). Every screen that paints a copy (Mech Bay build slots, inventory
## equipped list, stash grid tiles, tooltips, Salvage Bay) uses this tier.
static func instance_color(inst: Dictionary) -> Color:
	return tier_color(effective_tier(inst))


static func zone_cap(map_id: String, zone: String) -> int:
	# Deployment's MapDB is the source of truth once it exists.
	var tree := Engine.get_main_loop() as SceneTree
	if tree and tree.root.has_node("MapDB"):
		var mdb := tree.root.get_node("MapDB")
		if mdb.has_method("zone"):
			var z: Variant = mdb.call("zone", map_id, zone)
			if typeof(z) == TYPE_DICTIONARY and (z as Dictionary).has("loot_tier_cap"):
				return int(z["loot_tier_cap"])
	var zones := section("zones")
	return int(zones.get(map_id, {}).get(zone, {}).get("max_tier", tier_count() - 1))


static func item_info(id: String) -> Dictionary:
	return section("items").get(id, {})


static func item_name(id: String) -> String:
	return String(item_info(id).get("name", id))


static func crate_info(tier: int) -> Dictionary:
	return section("crates").get(str(tier), {})


## Highest crate tier in data/loot.json "crates" (5: Rust, Steel, Cipher,
## Encrypted, Null).
static func crate_tier_max() -> int:
	var m := 1
	for k in section("crates"):
		if String(k).is_valid_int():
			m = maxi(m, int(k))
	return m


## Rarity colour of a crate tier (rim, beacon, UI text): 1 green, 2 blue,
## 3 purple, 4 orange, 5 red. One source: LockedCrate.crate_color.
static func crate_color(tier: int) -> Color:
	return LockedCrate.crate_color(tier)


## Item rarity tier whose colour (and fanfare) a crate tier shares: 1 Rust ->
## 2 Standard green, 2 Steel -> 3 Refined blue, 3 Cipher -> 4 Elite purple,
## 4 Encrypted -> 5 Legendary orange, 5 Null -> 6 Mystic red.
static func crate_item_tier(crate_tier: int) -> int:
	return clampi(crate_tier + 1, 0, maxi(tier_count(), PartDB.TIER_NAMES.size()) - 1)


## Highest crate tier a zone's item tier cap lets spawn or drop. Item caps up
## to Refined (3) map 1:1 (as before Elite was added); Elite 4 -> Cipher 3,
## Legendary 5 -> Encrypted 4, Mystic 6 -> Null 5.
static func crate_cap(item_cap: int) -> int:
	return item_cap if item_cap <= PartDB.TIER_REFINED else item_cap - 1


static func crate_name(tier: int) -> String:
	return String(crate_info(tier).get("name", "Locked Crate"))


static func tool_info(id: String) -> Dictionary:
	return section("tools").get(id, {})


static func container_info(kind: String) -> Dictionary:
	return section("containers").get(kind, {})


static func enemy_table(enemy_type: String, zone: String = "", map_id: String = "") -> String:
	# A boss roster entry can name its loot table directly (b_*).
	if section("tables").has(enemy_type):
		return enemy_type
	var z := zone if zone != "" else current_zone
	var m := map_id if map_id != "" else current_map
	var all := section("enemy_tables")
	var t: Dictionary = all.get("%s:%s" % [m, z], all.get(z, all.get("outer", {})))
	return String(t.get(enemy_type, t.get("_default", "e_light")))


## Swaps a world-gen container kind for a variant (data/loot.json
## container_variants), most specific key first: map:zone, map, zone, *.
static func variant_kind(kind: String, map_id: String, zone: String, rng: RandomNumberGenerator) -> String:
	var all := section("container_variants")
	for key in ["%s:%s" % [map_id, zone], map_id, zone, "*"]:
		var v: Dictionary = all.get(key, {})
		if v.has(kind):
			var pool: Array = []
			var opts: Dictionary = v[kind]
			for k in opts:
				if container_info(String(k)).is_empty():
					continue
				pool.append([String(k), float(opts[k])])
			return String(_weighted_pick(pool, rng)) if not pool.is_empty() else kind
	return kind


## Chance (0..1) that a rolled part comes one tier higher in this zone
## (data/loot.json zones.<map>.<zone>.tier_up; still capped by max_tier).
static func tier_up_chance(map_id: String, zone: String) -> float:
	return float((section("zones").get(map_id, {}) as Dictionary).get(zone, {}).get("tier_up", 0.0))


# ------------------------------------------------------------ part pools
## Parts that can drop at a tier (non-junk, loot_weight > 0), optional slot
## filter ("weapon", "core", ...). Returns [[id, weight], ...].
## Parts with a "maps" list only drop (and only turn up on enemies) on those
## maps (More Parts: later-map exclusives), keyed by Loot.current_map.
static func parts_of_tier(tier: int, slot: String = "") -> Array:
	var key := "%d:%s:%s" % [tier, slot, current_map]
	if _by_tier.has(key):
		return _by_tier[key]
	var out: Array = []
	for id in PartDB.parts:
		var p: Dictionary = PartDB.parts[id]
		if bool(p.get("junk", false)) or bool(p.get("companion_only", false)) or int(p.get("tier", 0)) != tier:
			continue
		if not drops_on_map(p, current_map):
			continue
		if slot != "" and String(p.get("slot", "")) != slot:
			continue
		var w := float(p.get("loot_weight", 1.0))
		if w > 0.0:
			out.append([String(id), w])
	_by_tier[key] = out
	return out


## True if a part can drop on `map_id` (no "maps" list = every map).
static func drops_on_map(p: Dictionary, map_id: String) -> bool:
	var maps: Variant = p.get("maps", [])
	return not (maps is Array) or (maps as Array).is_empty() or (maps as Array).has(map_id)


## Picks a part id at the tier, falling back to lower tiers when a tier has
## no parts yet. Returns "" only if nothing at or below the tier exists.
static func pick_part(tier: int, rng: RandomNumberGenerator, slot: String = "") -> String:
	var t := tier
	while t >= 1:
		var pool := parts_of_tier(t, slot)
		if not pool.is_empty():
			if t != tier:
				_warn("no %s parts at tier %d, dropped tier %d" % [slot if slot != "" else "any", tier, t])
			return String(_weighted_pick(pool, rng))
		t -= 1
	if slot != "":
		return pick_part(tier, rng, "")
	return ""


## Items of a type ("collectible", "key", "treasure_map") at a tier that can
## roll at random. Optional filters from the entry: category, set. Treasure
## maps prefer the current map. Quest items (random: false or a quest_room)
## never roll here. Returns [[id, weight], ...].
static func items_of(type: String, tier: int, filt: Dictionary = {}) -> Array:
	var cat := String(filt.get("category", ""))
	var st := String(filt.get("set", ""))
	var key := "%s:%d:%s:%s:%s" % [type, tier, cat, st, current_map if type == "treasure_map" else ""]
	if _items_by.has(key):
		return _items_by[key]
	var out: Array = []
	var any_map: Array = []
	var all := section("items")
	for id in all:
		var it: Dictionary = all[id]
		if String(it.get("type", "")) != type or int(it.get("tier", 0)) != tier:
			continue
		if not bool(it.get("random", true)) or it.has("quest_room"):
			continue
		if cat != "" and String(it.get("category", "")) != cat:
			continue
		if st != "" and String(it.get("set", "")) != st:
			continue
		var w := float(it.get("loot_weight", 1.0))
		if type == "treasure_map":
			any_map.append([String(id), w])
			if String(it.get("map", "")) != current_map:
				continue
		out.append([String(id), w])
	if out.is_empty():
		out = any_map
	_items_by[key] = out
	return out


## Picks an item of a type at a tier, falling back to lower tiers.
static func pick_item(type: String, tier: int, rng: RandomNumberGenerator, filt: Dictionary = {}) -> String:
	var t := tier
	while t >= 1:
		var pool := items_of(type, t, filt)
		if not pool.is_empty():
			return String(_weighted_pick(pool, rng))
		t -= 1
	return ""


static func _weighted_pick(pool: Array, rng: RandomNumberGenerator) -> Variant:
	var total := 0.0
	for e in pool:
		total += float(e[1])
	var r := rng.randf() * total
	for e in pool:
		r -= float(e[1])
		if r <= 0.0:
			return e[0]
	return pool[pool.size() - 1][0]


# --------------------------------------------------------------- rolling
## cap_override >= 0 replaces the zone's tier cap (crates opened at base
## use the top tier, since their floor already gates what they hold).
static func roll(table_id: String, rng: RandomNumberGenerator, map_id: String = "", zone: String = "", cap_override: int = -1) -> Array:
	var m := map_id if map_id != "" else current_map
	var z := zone if zone != "" else current_zone
	var out: Array = []
	var cap := cap_override if cap_override >= 0 else zone_cap(m, z)
	_tier_up = tier_up_chance(m, z) if cap_override < 0 else 0.0
	_roll_into(out, table_id, rng, cap, 0, true)
	_tier_up = 0.0
	var merged := _merge(out)
	if not is_equal_approx(scrap_mult, 1.0):  # C61: Scrap Rush
		for d in merged:
			if String((d as Dictionary).get("kind", "")) == "scrap":
				d["amount"] = rush_scrap(int(d["amount"]))
	return merged


## C61 Scrap Rush: `amount` Scrap under the live scrap_mult (at least 1 when
## amount > 0). Used by roll() and by a wreck's loose scrap (Robot.die), so
## every source of yard Scrap scales once. Other multipliers (Perks, HOT ZONE)
## apply on top at pickup time.
static func rush_scrap(amount: int) -> int:
	if amount <= 0 or is_equal_approx(scrap_mult, 1.0):
		return amount
	return maxi(1, roundi(amount * scrap_mult))


static func _roll_into(out: Array, table_id: String, rng: RandomNumberGenerator, cap: int, depth: int, top: bool) -> void:
	if depth > MAX_TABLE_DEPTH:
		_warn("table nesting too deep at %s" % table_id)
		return
	var t: Dictionary = section("tables").get(table_id, {})
	if t.is_empty():
		_warn("unknown loot table '%s'" % table_id)
		return
	if t.has("cap_bonus"):  # boss tables reach one tier above the zone cap
		cap = mini(cap + int(t["cap_bonus"]), tier_count() - 1)
	if top and t.has("scrap"):
		var s: Array = t["scrap"]
		var amt := rng.randi_range(int(s[0]), int(s[1]))
		if amt > 0:
			out.append({"kind": "scrap", "amount": amt})
	for g in t.get("guaranteed", []):
		_apply_entry(out, g, rng, cap, depth)
	var entries: Array = t.get("entries", [])
	if entries.is_empty():
		return
	var pool: Array = []
	for e in entries:
		pool.append([e, float(e.get("w", 1))])
	var rolls := int(t.get("rolls", 1))
	if top and not is_equal_approx(rolls_mult, 1.0):
		rolls = maxi(1, roundi(rolls * rolls_mult))
	for i in rolls:
		_apply_entry(out, _weighted_pick(pool, rng), rng, cap, depth)


static func _apply_entry(out: Array, e: Dictionary, rng: RandomNumberGenerator, cap: int, depth: int) -> void:
	match String(e.get("kind", "none")):
		"part":
			if e.has("id"):  # a named part (boss signature drops)
				var pid := String(e["id"])
				if not PartDB.parts.has(pid):
					_warn("unknown part '%s' in a loot table" % pid)
					return
				# Above the zone cap it becomes a random part at the cap,
				# unless the entry sets ignore_cap (Red Yard boss Relics).
				if part_tier(pid) > cap and not bool(e.get("ignore_cap", false)):
					pid = pick_part(cap, rng, String(PartDB.get_part(pid).get("slot", "")))
					if pid == "":
						return
				out.append({"kind": "part", "instance": make_instance(pid, rng, String(e.get("condition", "crate")))})
				return
			var tier := int(e.get("tier", 1))
			if _tier_up > 0.0 and rng.randf() < _tier_up:
				tier += 1
			tier = mini(tier, cap)
			var id := pick_part(tier, rng, String(e.get("slot", "")))
			if id != "":
				out.append({"kind": "part", "instance": make_instance(id, rng, String(e.get("condition", "container")))})
		"scrap":
			var amt := rng.randi_range(int(e.get("min", 1)), int(e.get("max", 1)))
			if amt > 0:
				out.append({"kind": "scrap", "amount": amt})
		"item":
			var n := rng.randi_range(int(e.get("min", 1)), int(e.get("max", 1)))
			if n > 0 and not item_info(String(e["id"])).is_empty():
				out.append({"kind": "item", "id": String(e["id"]), "amount": n})
		"collectible", "key", "treasure_map":
			var tier := int(e.get("tier", 1))
			if _tier_up > 0.0 and rng.randf() < _tier_up:
				tier += 1
			tier = mini(tier, cap)
			var id := pick_item(String(e["kind"]), tier, rng, e)
			if id != "":
				out.append({"kind": "item", "id": id, "amount": 1})
		"attachment":  # {id} or {tier}: a mod (data/attachments.json)
			var aid := String(e.get("id", ""))
			if aid == "":
				var pool: Array = []
				for k in Attachments.all_ids():
					if Attachments.tier(String(k)) == mini(int(e.get("tier", 1)), cap):
						pool.append(String(k))
				if pool.is_empty():
					return
				aid = String(pool[rng.randi() % pool.size()])
			if Attachments.exists(aid):
				out.append({"kind": "attachment", "instance": Attachments.make(aid)})
		"gadget":  # {id} or {tier}, min/max: belt gadgets (data/gadgets.json)
			var gid := String(e.get("id", ""))
			if gid == "":
				var t := mini(int(e.get("tier", 1)), cap)
				while t >= 0 and gid == "":
					var gpool: Array = GadgetDB.ids_of_tier(t)
					if not gpool.is_empty():
						gid = String(gpool[rng.randi() % gpool.size()])
					t -= 1
			elif GadgetDB.tier(gid) > cap and not bool(e.get("ignore_cap", false)):
				return  # like parts: a named gadget above the zone cap needs ignore_cap
			var gn := rng.randi_range(int(e.get("min", 1)), int(e.get("max", 1)))
			if gid != "" and GadgetDB.exists(gid) and gn > 0:
				out.append({"kind": "gadget", "id": gid, "amount": gn})
		"crate":
			# A crate never outranks the zone's tier cap: Null (5) needs a Mystic-cap roll.
			out.append({"kind": "crate", "tier": clampi(mini(int(e.get("tier", 1)), maxi(crate_cap(cap), 1)), 1, crate_tier_max())})
		"table":
			_roll_into(out, String(e.get("id", "")), rng, cap, depth + 1, false)
		_:
			pass


## Folds scrap into one entry and stacks identical items.
static func _merge(drops: Array) -> Array:
	var scrap := 0
	var items: Dictionary = {}
	var rest: Array = []
	for d in drops:
		match String(d["kind"]):
			"scrap":
				scrap += int(d["amount"])
			"item":
				items[d["id"]] = int(items.get(d["id"], 0)) + int(d["amount"])
			_:
				rest.append(d)
	var out: Array = []
	if scrap > 0:
		out.append({"kind": "scrap", "amount": scrap})
	for id in items:
		out.append({"kind": "item", "id": id, "amount": items[id]})
	out.append_array(rest)
	return out


# ------------------------------------------------------------- instances
## Unique id for a new instance: unix time, a session counter that never
## wraps, and a random suffix, so ids stay unique across sessions and bulk
## rolls. GameState.add_part still re-issues a uid if one ever clashes.
static func new_uid() -> String:
	_uid_counter += 1
	return "p_%d_%d_%04x" % [int(Time.get_unix_time_from_system()), _uid_counter, randi() % 0x10000]


## A fresh part instance. condition_source is a key of loot.json
## "condition" ("stripped", "shot_off", "container", "crate") or a number.
static func make_instance(part_id: String, rng: RandomNumberGenerator, condition_source: Variant = "container") -> Dictionary:
	var cond := 1.0
	if typeof(condition_source) == TYPE_FLOAT or typeof(condition_source) == TYPE_INT:
		cond = float(condition_source)
	else:
		var r: Array = section("condition").get(String(condition_source), [1.0, 1.0])
		cond = snappedf(rng.randf_range(float(r[0]), float(r[1])), 0.01)
	return {
		"uid": new_uid(),
		"id": part_id,
		"condition": clampf(cond, 0.05, 1.0),
		"stars": 0,
		"refine": 0,
		"affixes": roll_affixes(part_id, rng),
	}


## Rolls the affixes a part of this tier gets (tier table "affixes").
static func roll_affixes(part_id: String, rng: RandomNumberGenerator, count: int = -1) -> Array:
	var p := PartDB.get_part(part_id)
	if p.is_empty() or bool(p.get("junk", false)):
		return []
	var n := count if count >= 0 else int(tier_info(int(p.get("tier", 0))).get("affixes", 0))
	var out: Array = []
	while out.size() < n:
		var af := roll_one_affix(part_id, rng, out)
		if af.is_empty():
			break
		out.append(af)
	return out


## Ids of affixes that can roll on this part, minus those already in `existing`
## (an affix array). Every affix appears at most once per part.
static func affix_pool(part_id: String, existing: Array = []) -> Array[String]:
	var p := PartDB.get_part(part_id)
	var taken := {}
	for af in existing:
		taken[String((af as Dictionary).get("id", ""))] = true
	var out: Array[String] = []
	if p.is_empty() or bool(p.get("junk", false)):
		return out
	for aid in section("affixes"):
		if not taken.has(String(aid)) and affix_fits(String(aid), p):
			out.append(String(aid))
	return out


## One fresh affix {id, value} for this part, not repeating any in `existing`.
## {} when nothing more fits.
static func roll_one_affix(part_id: String, rng: RandomNumberGenerator, existing: Array = []) -> Dictionary:
	var pool := affix_pool(part_id, existing)
	if pool.is_empty():
		return {}
	var weighted: Array = []
	for aid in pool:
		weighted.append([aid, 1.0])
	var pick := String(_weighted_pick(weighted, rng))
	# Same draws as the pre-C77 roller so seeded loot stays the same.
	var a: Dictionary = section("affixes")[pick]
	var v: float = rng.randf_range(float(a["min"]), float(a["max"]))
	if bool(a.get("integer", false)):
		v = float(rng.randi_range(int(a["min"]), int(a["max"])))
	else:
		v = snappedf(v, 0.01)
	return {"id": pick, "value": v}


## A value for affix `aid`, between `lo_q` and 1.0 of the way from its worst
## to its best roll (0.0 = anywhere in the range).
static func roll_affix_value(aid: String, rng: RandomNumberGenerator, lo_q: float = 0.0) -> float:
	var a: Dictionary = section("affixes").get(aid, {})
	if a.is_empty():
		return 0.0
	var worst := _affix_worst(a)
	var best := _affix_best(a)
	var from := lerpf(worst, best, clampf(lo_q, 0.0, 1.0))
	if bool(a.get("integer", false)):
		return float(rng.randi_range(int(round(minf(from, best))), int(round(maxf(from, best)))))
	return snappedf(rng.randf_range(minf(from, best), maxf(from, best)), 0.01)


## The better end of an affix range is the one further from zero
## (Lightened -20% weight beats -8%).
static func _affix_best(a: Dictionary) -> float:
	return float(a["max"]) if absf(float(a["max"])) >= absf(float(a["min"])) else float(a["min"])


static func _affix_worst(a: Dictionary) -> float:
	return float(a["min"]) if absf(float(a["max"])) >= absf(float(a["min"])) else float(a["max"])


## How good a roll is: 0.0 = worst possible, 1.0 = best possible.
static func affix_quality(af: Dictionary) -> float:
	var a: Dictionary = section("affixes").get(String(af.get("id", "")), {})
	if a.is_empty():
		return 0.0
	var worst := _affix_worst(a)
	var best := _affix_best(a)
	if is_equal_approx(worst, best):
		return 1.0
	return clampf((float(af.get("value", 0.0)) - worst) / (best - worst), 0.0, 1.0)


static func affix_fits(affix_id: String, part: Dictionary) -> bool:
	var a: Dictionary = section("affixes").get(affix_id, {})
	if a.is_empty():
		return false
	# "mod" affixes (C77) feed the build modifiers, so the part needn't carry the stat.
	if String(a.get("mode", "mult")) != "mod" and not part.has(String(a["stat"])):
		return false
	var slots: Array = a.get("slots", ["any"])
	if not ("any" in slots or String(part.get("slot", "")) in slots):
		return false
	if a.has("kind") and String(part.get("kind", "")) != String(a["kind"]):
		return false
	return true


## Returns a copy of part_data with the affixes' stat changes applied.
## Called by BuildStats per equipped part.
static func apply_affixes(part_data: Dictionary, affixes: Array) -> Dictionary:
	var out := part_data.duplicate(true)
	for af in affixes:
		var a: Dictionary = section("affixes").get(String(af.get("id", "")), {})
		if a.is_empty():
			continue
		var stat := String(a["stat"])
		var v := float(af.get("value", 0.0))
		if String(a.get("mode", "")) == "mod":
			var m: Dictionary = (out.get("mods", {}) as Dictionary).duplicate() if out.get("mods") is Dictionary else {}
			m[stat] = float(m.get(stat, 0.0)) + v
			out["mods"] = m
			continue
		if not out.has(stat):
			continue
		var base := float(out[stat])
		var nv := base * (1.0 + v) if String(a.get("mode", "mult")) == "mult" else base + v
		if stat in ["power", "cargo", "output"]:
			nv = maxf(0.0, roundf(nv))
		out[stat] = nv
	return out


static func describe_affix(af: Dictionary) -> String:
	var a: Dictionary = section("affixes").get(String(af.get("id", "")), {})
	if a.is_empty():
		return String(af.get("id", "?"))
	var v := float(af.get("value", 0.0))
	if String(a.get("mode", "")) == "mod":
		var lab := String(BuildStats.MOD_LABELS.get(String(a["stat"]), "%+d " + String(a["stat"])))
		return "%s %s" % [a["name"], lab % int(v)]
	var txt := ("%+d%%" % int(round(v * 100.0))) if String(a.get("mode", "mult")) == "mult" else ("%+d" % int(v))
	return "%s %s %s" % [a["name"], txt, String(a["stat"]).replace("_", " ")]


## Just the names of a copy's affixes: "Vampiric, Swift" ("" for none).
static func affix_names(inst: Dictionary) -> String:
	var names: Array[String] = []
	for af: Dictionary in inst.get("affixes", []):
		names.append(String(section("affixes").get(String(af.get("id", "")), {}).get("name", af.get("id", "?"))))
	return ", ".join(names)


static func describe_instance(inst: Dictionary) -> String:
	var id := String(inst.get("id", ""))
	var s := "%s [%s] %d%%" % [PartDB.part_name(id), tier_name(effective_tier(inst)), int(round(float(inst.get("condition", 1.0)) * 100.0))]
	var afx: Array = inst.get("affixes", [])
	if not afx.is_empty():
		var names: Array[String] = []
		for af in afx:
			names.append(describe_affix(af))
		s += "  (" + ", ".join(names) + ")"
	return s


# ----------------------------------------------------------------- value
static func instance_sell_value(inst: Dictionary) -> int:
	var id := String(inst.get("id", ""))
	if PartDB.is_junk(id):
		return 0
	var base := float(tier_info(part_tier(id)).get("sell", 0))
	base *= 1.0 + 0.15 * (inst.get("affixes", []) as Array).size()
	return int(round(base * clampf(float(inst.get("condition", 1.0)), 0.1, 1.0)))


## The tier a copy counts as: its part tier plus refine levels (capped at
## Mystic). Refining a Standard part once makes it worth a Refined one.
static func effective_tier(inst: Dictionary) -> int:
	return mini(part_tier(String(inst.get("id", ""))) + int(inst.get("refine", 0)), PartDB.TIER_NAMES.size() - 1)


## THE break-down price for one copy of a part, in Scrap. Every place that
## turns a part into Scrap (garage Workshop, home Recycler before its bonus,
## Salvage Bay quotes) uses this, so the same copy is always worth the same.
## Tier Scrap (data/loot.json tiers[].scrap) at the effective tier, scaled by
## condition (floor 25%) and x(1 + stars) because a fused part ate copies.
static func instance_scrap_value(inst: Dictionary) -> int:
	var id := String(inst.get("id", ""))
	if PartDB.is_junk(id):
		return 0
	var base := float(tier_info(effective_tier(inst)).get("scrap", 0))
	base *= clampf(float(inst.get("condition", 1.0)), 0.25, 1.0)
	base *= 1.0 + int(inst.get("stars", 0))
	return int(round(base))


static func item_sell_value(id: String) -> int:
	return int(item_info(id).get("sell", 0))


static func describe_drop(d: Dictionary) -> String:
	match String(d.get("kind", "")):
		"part":
			return describe_instance(d["instance"])
		"scrap":
			return "%d Scrap" % int(d["amount"])
		"item":
			var n := int(d.get("amount", 1))
			return ("%dx " % n if n > 1 else "") + item_name(String(d["id"]))
		"gadget":
			var gn := int(d.get("amount", 1))
			return ("%dx " % gn if gn > 1 else "") + GadgetDB.gadget_name(String(d["id"])) + " (gadget)"
		"crate":
			return "%s (tier %d locked crate)" % [String(crate_info(int(d["tier"])).get("name", "Crate")), int(d["tier"])]
		"attachment":
			var aid := String((d.get("instance", {}) as Dictionary).get("id", ""))
			return "%s (%s mod)" % [Attachments.att_name(aid), Attachments.socket_label(String(Attachments.info(aid).get("socket", "")))]
	return "?"


static func drop_color(d: Dictionary) -> Color:
	match String(d.get("kind", "")):
		"part":
			return instance_color(d["instance"])
		"item":
			return tier_color(int(item_info(String(d["id"])).get("tier", 1)))
		"gadget":
			return tier_color(GadgetDB.tier(String(d["id"])))
		"crate":
			return crate_color(int(d["tier"]))
		"attachment":
			return tier_color(Attachments.tier(String((d.get("instance", {}) as Dictionary).get("id", ""))))
	return tier_color(1)


static func _warn(msg: String) -> void:
	if msg not in warnings:
		warnings.append(msg)
