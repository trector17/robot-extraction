class_name MapDB
extends RefCounted
## Read-only access to data/maps.json: maps, zones, extraction points,
## enemy rosters and per-zone death rules. Static, so no autoload is
## needed. Other systems should read zone rules through here:
##   MapDB.zone(map_id, "red")["loot_tier_cap"]   (loot system)
##   MapDB.zone(map_id, zone_id)["death"]          (run results)

const PATH := "res://data/maps.json"

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(PATH, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(f.get_as_text()) if f else null
		if typeof(parsed) != TYPE_DICTIONARY:
			push_error("MapDB: cannot read %s" % PATH)
			return {}
		_data = parsed
	return _data


static func default_map() -> String:
	return String(data().get("default_map", "rustfield"))


static func map_ids() -> Array:
	var ids: Array = (data().get("maps", {}) as Dictionary).keys()
	ids.sort_custom(func(a, b) -> bool: return int(get_map(a).get("order", 0)) < int(get_map(b).get("order", 0)))
	return ids


## Drop-zone safe zone: no enemy spawns or patrols within `radius` of the
## spawn, and for `grace_seconds` enemies can't spot a pilot inside it
## (until the pilot opens fire). Defaults apply when a map has no entry.
static func safe_zone(map_id: String) -> Dictionary:
	var out := {"radius": 80.0, "grace_seconds": 60.0, "gate_radius": 35.0}
	var s: Variant = get_map(map_id).get("safe_zone", null)
	if s is Dictionary:
		for k in s:
			out[k] = float(s[k])
	return out


## Raid clock (Tyler, 2026-12-13). Empty when the map has no clock.
## Keys: total_seconds, outer_close_remaining (Array of seconds left when
## each Outer Yard extract closes), close_order ("random" | "listed"),
## warning_seconds, final_warning_seconds.
static func raid_clock(map_id: String) -> Dictionary:
	var c: Variant = get_map(map_id).get("raid_clock", null)
	if not (c is Dictionary) or float((c as Dictionary).get("total_seconds", 0)) <= 0.0:
		return {}
	var out := {"total_seconds": 1800.0, "outer_close_remaining": [1200.0, 900.0, 600.0],
		"close_order": "random", "warning_seconds": 60.0, "final_warning_seconds": 120.0}
	for k in c:
		out[k] = c[k]
	return out


static func get_map(map_id: String) -> Dictionary:
	return (data().get("maps", {}) as Dictionary).get(map_id, {})


static func zone(map_id: String, zone_id: String) -> Dictionary:
	return (get_map(map_id).get("zones", {}) as Dictionary).get(zone_id, {})


## A zone name for mid-sentence use: "the Red Yard", but "The Crucible"
## for names that already carry the article (playtest 2 RAID-9).
static func zone_phrase(zone_name: String) -> String:
	return zone_name if zone_name.begins_with("The ") else "the " + zone_name


static func death_rules(map_id: String, zone_id: String) -> Dictionary:
	return zone(map_id, zone_id).get("death", {"lose_cargo": true, "lose_equipped": false})


static func extracts(map_id: String) -> Array:
	return get_map(map_id).get("extracts", [])


static func extract_hold_seconds() -> float:
	return float(data().get("extract_hold_seconds", 5))


static func extract_radius() -> float:
	return float(data().get("extract_radius", 4))


static func v3(a: Array) -> Vector3:
	return Vector3(float(a[0]), 0.0, float(a[1]))


## Which zone a world position is in. Anything outside every bounded zone
## is the Outer Yard.
static func zone_at(map_id: String, pos: Vector3) -> String:
	var zones: Dictionary = get_map(map_id).get("zones", {})
	for zid in zones:
		var b: Dictionary = (zones[zid] as Dictionary).get("bounds", {})
		if b.is_empty():
			continue
		var bx: Array = b["x"]
		var bz: Array = b["z"]
		if pos.x >= float(bx[0]) and pos.x <= float(bx[1]) and pos.z >= float(bz[0]) and pos.z <= float(bz[1]):
			return String(zid)
	return "outer"


## Red Yard death rule: equipped parts are lost except the ones covered by
## Recall Tags. Tags go first to `recall_slots` (picked in the mech bay, C7),
## then any left over go to the highest-tier parts. A picked slot that is
## empty or holds a junk part doesn't use up a tag. Junk parts are never
## lost. Returns [{slot, id, tier}] lost.
static func equipped_losses(rules: Dictionary, lo: Dictionary, recall_slots: Array = []) -> Array:
	if not bool(rules.get("lose_equipped", false)):
		return []
	var candidates: Array = []
	for slot in lo:
		var id := String(lo[slot])
		var p := PartDB.get_part(id)
		if id == "" or p.is_empty() or bool(p.get("junk", false)):
			continue
		candidates.append({"slot": String(slot), "id": id, "tier": int(p.get("tier", 0))})
	var tags := int(rules.get("recall_tags", 0))
	var protected: Array = []
	var cand_slots: Array = candidates.map(func(c: Dictionary) -> String: return String(c["slot"]))
	for s in recall_slots:
		if protected.size() < tags and cand_slots.has(String(s)) and not protected.has(String(s)):
			protected.append(String(s))
	if protected.size() < tags:
		var by_tier := candidates.duplicate()
		by_tier.sort_custom(func(a, b) -> bool: return int(a["tier"]) > int(b["tier"]))
		for c in by_tier:
			if protected.size() >= tags:
				break
			if not protected.has(c["slot"]):
				protected.append(c["slot"])
	var lost: Array = []
	for c in candidates:
		if not protected.has(c["slot"]):
			lost.append(c)
	return lost
