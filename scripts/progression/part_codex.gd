class_name PartCodex
extends RefCounted
## C92 (improvements H36): the parts codex. Records which parts the pilot
## has discovered and how many times each was found, and works out where
## each part comes from (yard loot by map zone, enemies it can be stripped
## from, bosses, the Fabricator, Gearhead's stock). Shown on the holo
## codex beside the Intel Table (scripts/home/stations/codex_display.gd).
##
## Discovery: a part is discovered the first time you loot it in the field
## (PlayerRobot.add_cargo -> note_looted) or own it at all
## (GameState.add_part -> note_owned: vendors, fabricator, crates, starters).
## "Found" counts field pickups (at least 1 once discovered).
## Saved inside the pilot save (GameState "codex").

## Part ids found -> times found (>= 1 means discovered).
static var found: Dictionary = {}
## Discovered parts not yet looked at in the codex (tile shows NEW).
static var unseen: Dictionary = {}
## Loot instance uids already counted, so moving a part around the cargo
## grid or dropping and re-taking it doesn't count twice.
static var _counted: Dictionary = {}


static func reset() -> void:
	found = {}
	unseen = {}
	_counted = {}


static func to_dict() -> Dictionary:
	return {"found": found.duplicate(), "new": unseen.keys()}


static func load_from(v: Variant) -> void:
	reset()
	if not v is Dictionary:
		return
	var f: Variant = (v as Dictionary).get("found", {})
	if f is Dictionary:
		for id in f:
			if int(f[id]) > 0:
				found[String(id)] = int(f[id])
	var n: Variant = (v as Dictionary).get("new", [])
	if n is Array:
		for id in n:
			if found.has(String(id)):
				unseen[String(id)] = true


## Every part in the stash counts as discovered (old saves, and parts owned
## before the codex existed). Quiet: no NEW badge.
static func seed_from(inventory: Array) -> void:
	for inst in inventory:
		if not inst is Dictionary:
			continue
		var id := String((inst as Dictionary).get("id", ""))
		if id != "" and int(found.get(id, 0)) < 1:
			found[id] = 1
		var hold: Variant = (inst as Dictionary).get("hold")
		if hold is Dictionary:
			seed_from((hold as Dictionary).get("parts", []))


## The pilot owns a copy (stash add). Discovers it if new.
static func note_owned(id: String, quiet: bool = false) -> void:
	if id == "" or int(found.get(id, 0)) >= 1:
		return
	found[id] = 1
	if not quiet:
		unseen[id] = true


## A part picked up in the field. `uid` (the loot instance's) stops the
## same copy counting twice. Returns true if this was a new discovery.
static func note_looted(id: String, uid: String = "") -> bool:
	if id == "":
		return false
	if uid != "":
		if _counted.has(uid):
			return false
		if _counted.size() > 4000:
			_counted.clear()
		_counted[uid] = true
	var first := int(found.get(id, 0)) < 1
	found[id] = int(found.get(id, 0)) + 1
	if first:
		unseen[id] = true
	return first


static func is_discovered(id: String) -> bool:
	return int(found.get(id, 0)) >= 1


static func times_found(id: String) -> int:
	return int(found.get(id, 0))


static func is_new(id: String) -> bool:
	return unseen.has(id)


static func mark_seen(id: String) -> void:
	unseen.erase(id)


# ------------------------------------------------------------ catalog
## Parts listed in the codex: everything a pilot can fit (companion-only
## parts belong to the companion bot, not the catalog).
static func in_catalog(id: String) -> bool:
	var p := PartDB.get_part(id)
	return not p.is_empty() and not bool(p.get("companion_only", false))


## Codex entries of one part type ("chassis", "weapon", ...) sorted by
## tier then name; "" = every type in PartDB.PART_TYPES order.
static func catalog(part_type: String = "") -> Array[String]:
	var out: Array[String] = []
	var types: Array = []
	if part_type != "":
		types.append(part_type)
	else:
		types.append_array(PartDB.PART_TYPES)
	for t in types:
		for id in PartDB.ids_of_type(String(t)):
			if in_catalog(id):
				out.append(id)
	return out


## [discovered, total] for a part type ("" = all).
static func progress(part_type: String = "") -> Vector2i:
	var ids := catalog(part_type)
	var n := 0
	for id in ids:
		if is_discovered(id):
			n += 1
	return Vector2i(n, ids.size())


# ------------------------------------------------------------ sources
## True when yard loot tables can roll this part (tier-based drops).
static func lootable(id: String) -> bool:
	var p := PartDB.get_part(id)
	return not p.is_empty() and not bool(p.get("junk", false)) and not bool(p.get("companion_only", false)) \
		and not p.has("boss_drop") and float(p.get("loot_weight", 1.0)) > 0.0


static func _zone_cap(map_id: String, zone_id: String) -> int:
	var z := MapDB.zone(map_id, zone_id)
	return int(z.get("loot_tier_cap", Loot.zone_cap(map_id, zone_id)))


static func _map_name(map_id: String) -> String:
	return String(MapDB.get_map(map_id).get("name", map_id.capitalize()))


static func _zone_name(map_id: String, zone_id: String) -> String:
	var n := String(MapDB.zone(map_id, zone_id).get("name", ""))
	if n != "":
		return n
	return "Red Yard" if zone_id == "red" else "Outer Yard"


## Where a part comes from. Each entry: {kind, text}; kind is one of
## "boss", "enemy", "loot", "crate", "fab", "vendor", "starter".
##   boss   - a boss's loot table names it, or the boss fights with it
##   enemy  - an enemy type's loadout carries it (strip it from the wreck)
##   loot   - yard loot (containers, crates, enemy drops) in zones whose
##            loot tier cap reaches the part's tier
static func sources(id: String) -> Array:
	var p := PartDB.get_part(id)
	if p.is_empty():
		return []
	var out: Array = []
	var tier := int(p.get("tier", 0))
	var bosses: Array[String] = []
	var enemies: Dictionary = {}   # enemy name -> [map names]
	var boss_tag := "b_" + String(p.get("boss_drop", ""))
	for map_id in MapDB.map_ids():
		var mname := _map_name(String(map_id))
		for zid in (MapDB.get_map(String(map_id)).get("zones", {}) as Dictionary):
			var roster: Variant = MapDB.zone(String(map_id), String(zid)).get("roster", [])
			if not roster is Array:
				continue
			for e in roster:
				if not e is Dictionary:
					continue
				var et := String(e.get("type", ""))
				var tdef: Dictionary = PartDB.enemy_types.get(et, {})
				var lo: Dictionary = e.get("loadout", tdef.get("loadout", {}))
				var carries := lo.values().has(id)
				var ename := String(e.get("name", tdef.get("name", et.capitalize())))
				if bool(e.get("boss", false)):
					if carries or (p.has("boss_drop") and String(e.get("loot", "")) == boss_tag):
						var bt := "%s (%s)" % [ename, mname]
						if not bosses.has(bt):
							bosses.append(bt)
				elif carries:
					var maps: Array = enemies.get(ename, [])
					if not maps.has(mname):
						maps.append(mname)
					enemies[ename] = maps
	for b in bosses:
		out.append({"kind": "boss", "text": "Boss: " + b})
	if not enemies.is_empty():
		var bits: Array[String] = []
		for en in enemies:
			bits.append("%s (%s)" % [en, ", ".join(enemies[en])])
		out.append({"kind": "enemy", "text": "Strip from: " + ", ".join(bits)})
	if lootable(id):
		var zones: Array[String] = []
		for map_id in MapDB.map_ids():
			var here: Array[String] = []
			for zid in ["outer", "red"]:
				if not MapDB.zone(String(map_id), zid).is_empty() and _zone_cap(String(map_id), zid) >= tier:
					here.append(_zone_name(String(map_id), zid))
			if not here.is_empty():
				zones.append("%s: %s" % [_map_name(String(map_id)), " + ".join(here)])
		if not zones.is_empty():
			out.append({"kind": "loot", "text": "Yard loot: " + "; ".join(zones)})
		var crates: Array[String] = []
		var cdefs := Loot.section("crates")
		var ckeys: Array = cdefs.keys()
		ckeys.sort_custom(func(a, b) -> bool: return int(a) < int(b))
		for ck in ckeys:
			if _table_part_tiers(String((cdefs[ck] as Dictionary).get("table", ""))).has(tier):
				crates.append(Loot.crate_name(int(ck)))
		if not crates.is_empty():
			out.append({"kind": "crate", "text": "Locked crates: " + ", ".join(crates)})
	if int(p.get("fab_cost", 0)) > 0:
		var rid := String(p.get("fab_research", ""))
		var rname := String((PartDB.research.get(rid, {}) as Dictionary).get("name", rid.capitalize()))
		out.append({"kind": "fab", "text": "Fabricator: %d Scrap%s" % [int(p["fab_cost"]), (" after research: " + rname) if rid != "" else ""]})
	if not PartDB.is_junk(id) and not PartDB.is_boss_only(id) and not bool(p.get("companion_only", false)) and tier >= 1:
		out.append({"kind": "vendor", "text": "Gearhead's daily stock (some days)"})
	var lo_ids: Array = PartDB.starter_inventory.keys() + PartDB.starter_loadout.values()
	if lo_ids.has(id):
		out.append({"kind": "starter", "text": "Starter issue (new pilots)"})
	elif PartDB.junkyard_loadout.values().has(id):
		out.append({"kind": "starter", "text": "Junkyard rig (free junk deploy)"})
	return out


## Part tiers a loot table names directly (entries + guaranteed).
static func _table_part_tiers(table_id: String) -> Array:
	var t: Dictionary = (Loot.section("tables").get(table_id, {}) as Dictionary)
	var out: Array = []
	for e in (t.get("entries", []) as Array) + (t.get("guaranteed", []) as Array):
		if e is Dictionary and String(e.get("kind", "")) == "part" and e.has("tier") and not out.has(int(e["tier"])):
			out.append(int(e["tier"]))
	return out


## Stat lines for the detail panel (no name; see PartDB.describe for the
## one-line version).
static func stat_lines(id: String) -> Array[String]:
	var p := PartDB.get_part(id)
	var out: Array[String] = []
	if p.is_empty():
		return out
	var head := "WT %d  ·  PWR %d" % [int(p.get("weight", 0)), int(p.get("power", 0))]
	if p.has("health"):
		head += "  ·  HP %d" % int(p["health"])
	out.append(head)
	match String(p.get("slot", "")):
		"chassis":
			out.append("CAPACITY %d  ·  CARGO %d" % [int(p.get("capacity", 0)), int(p.get("cargo", 0))])
		"legs":
			out.append("%s  ·  SPEED %.1f" % [String(p.get("type", "legs")).to_upper(), float(p.get("speed", 0))])
		"weapon":
			out.append("%s %s  ·  %d DMG x %.1f/s" % [String(p.get("kind", "")).to_upper(), String(p.get("dmg_type", "")).to_upper(), int(p.get("damage", 0)), float(p.get("fire_rate", 0))])
			out.append("RANGE %d  ·  HEAT %s" % [int(p.get("range", 0)), str(snappedf(float(p.get("heat", 0)), 0.1))])
			if p.has("pellets") or p.has("burst"):
				out.append(("%d PELLETS PER SHOT" % int(p["pellets"])) if p.has("pellets") else ("%d-ROUND BURSTS" % int(p["burst"])))
		"core":
			out.append("OUTPUT %d  ·  COOLING %d" % [int(p.get("output", 0)), int(p.get("cooling", 0))])
	if p.get("mods") is Dictionary and not (p["mods"] as Dictionary).is_empty():
		out.append(BuildStats.describe_mods(p["mods"]))
	for t in PartTraits.describe(p.get("traits", {})):  # More Parts: build-around traits
		out.append(t)
	var maps: Variant = p.get("maps", [])
	if maps is Array and not (maps as Array).is_empty():
		var names: Array[String] = []
		for m in maps:
			names.append(String(m).capitalize())
		out.append("FOUND ONLY IN %s" % ", ".join(names).to_upper())
	return out
