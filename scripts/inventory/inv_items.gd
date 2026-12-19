class_name InvItems
extends RefCounted
## What goes in a grid: footprints and entry lists for the robot's cargo
## bag (mid-run) and the garage stash. Data: data/inventory.json.
##
## An entry is {"key", "kind": "part"|"item"|"attachment", "id", "size":
## Vector2i, "ref"} where ref is the part / attachment instance dictionary
## (or the item id), plus "count" for item stacks and "index" for cargo
## parts (position in PlayerRobot.cargo_parts).

const DATA_PATH := "res://data/inventory.json"

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(DATA_PATH, FileAccess.READ)
		var d: Variant = JSON.parse_string(f.get_as_text()) if f else null
		_data = d if d is Dictionary else {}
	return _data


static func num(key: String, fallback: float) -> float:
	return float(data().get(key, fallback))


static func _fp(key: String, fallback: Vector2i) -> Vector2i:
	var a: Variant = (data().get("footprints", {}) as Dictionary).get(key)
	if a is Array and (a as Array).size() >= 2:
		return Vector2i(int(a[0]), int(a[1]))
	return fallback


static func part_size(part_id: String) -> Vector2i:
	var p := PartDB.get_part(part_id)
	var g: Variant = p.get("grid")
	if g is Array and (g as Array).size() >= 2:
		return Vector2i(int(g[0]), int(g[1]))
	var slot := String(p.get("slot", "weapon"))
	if slot == "weapon" and float(p.get("weight", 0)) >= num("heavy_weapon_weight", 15):
		return _fp("weapon_heavy", Vector2i(2, 2))
	return _fp(slot, Vector2i(1, 2))


static func item_size(_item_id: String) -> Vector2i:
	return _fp("item", Vector2i.ONE)


static func attachment_size(att_id: String) -> Vector2i:
	var g: Variant = Attachments.info(att_id).get("grid")
	if g is Array and (g as Array).size() >= 2:
		return Vector2i(int(g[0]), int(g[1]))
	return _fp("attachment", Vector2i.ONE)


## Smallest part footprint: the bag is "full" when not even this fits.
static func min_part_size() -> Vector2i:
	return _fp("weapon", Vector2i(1, 2))


static func stack_size(item_id: String) -> int:
	var st: Dictionary = data().get("stack", {})
	var t := String(Loot.item_info(item_id).get("type", "default"))
	return maxi(1, int(st.get(t, st.get("default", 3))))


## Cargo grid size for a cargo stat.
static func cargo_dims(cargo: int) -> Vector2i:
	var cols := int(num("columns", 6))
	var cells := maxi(cols, int(ceil(cargo * num("cells_per_cargo", 2))))
	return Vector2i(cols, int(ceil(float(cells) / cols)))


## Item stacks for a {item_id: count} dictionary.
static func item_entries(counts: Dictionary) -> Array:
	var out: Array = []
	var ids: Array = counts.keys()
	ids.sort()
	for id in ids:
		var n := int(counts[id])
		var per := stack_size(String(id))
		var k := 0
		while n > 0:
			var c := mini(n, per)
			out.append({"key": "item:%s:%d" % [id, k], "kind": "item", "id": String(id), "size": item_size(String(id)), "ref": String(id), "count": c})
			n -= c
			k += 1
	return out


static func attachment_entries(list: Array) -> Array:
	var out: Array = []
	for a in list:
		out.append({"key": String(a["uid"]), "kind": "attachment", "id": String(a["id"]), "size": attachment_size(String(a["id"])), "ref": a})
	return out


## Cells needed by `n` more of an item, given what's already carried.
static func item_cells_needed(item_id: String, have: int, n: int) -> int:
	var per := stack_size(item_id)
	return int(ceil(float(have + n) / per)) - int(ceil(float(have) / per))


# ------------------------------------------------------------- display
static func tier_of(e: Dictionary) -> int:
	match String(e.get("kind", "")):
		"part":
			var inst: Dictionary = e.get("ref", {}) if e.get("ref") is Dictionary else {}
			# Loot.effective_tier: the same tier the Mech Bay build slots show.
			return Loot.effective_tier({"id": String(e["id"]), "refine": int(inst.get("refine", 0))})
		"item":
			return int(Loot.item_info(String(e["id"])).get("tier", 1))
		"attachment":
			return Attachments.tier(String(e["id"]))
	return 1


static func display_name(e: Dictionary) -> String:
	match String(e.get("kind", "")):
		"part":
			return PartDB.part_name(String(e["id"]))
		"item":
			return Loot.item_name(String(e["id"]))
		"attachment":
			return Attachments.att_name(String(e["id"]))
	return "?"


## Short label drawn on a grid tile.
static func short_name(e: Dictionary, max_chars: int) -> String:
	var n := display_name(e)
	if n.length() <= max_chars:
		return n
	# "Poster: Rust Rising" -> "Rust Rising"; "Rustfield: Torn Survey Map" -> "Torn Survey Map"
	if n.contains(": "):
		n = n.get_slice(": ", 1)
		if n.length() <= max_chars:
			return n
	var words := n.split(" ")
	if words.size() > 1 and words[0].length() <= max_chars:
		return words[0]
	return n.substr(0, maxi(1, max_chars - 1)) + "."


## Multi-line description for the details panel (plain text). `fit_hint`
## says how to jury-rig a locked part from this screen ("press Wear twice").
static func describe(e: Dictionary, fit_hint: String = "") -> String:
	var lines: Array[String] = []
	var tname: String = PartDB.TIER_NAMES[clampi(tier_of(e), 0, PartDB.TIER_NAMES.size() - 1)]
	match String(e.get("kind", "")):
		"part":
			var id := String(e["id"])
			var p := PartDB.get_part(id)
			var inst: Dictionary = e.get("ref", {}) if e.get("ref") is Dictionary else {}
			lines.append("%s  [%s %s]" % [PartDB.part_name(id), tname, String(PartDB.SLOT_TYPES.get(String(p.get("slot", "")), p.get("slot", ""))).capitalize()])
			var lock_t := int(p.get("tier", 0))
			if HomeBase.is_tier_locked(lock_t):
				lines.append("LOCKED: %s.%s" % [HomeBase.tier_lock_label(lock_t),
					" Can be jury-rigged now%s (affixes off, condition capped at %d%%; %s)." % [": " + fit_hint if fit_hint != "" else "", int(HomeBase.JURY_CONDITION_CAP * 100.0), HomeBase.jury_cost_text(lock_t)] if HomeBase.can_jury_rig(lock_t) else " Keep it for later."])
			if not inst.is_empty() and not bool(inst.get("plain", false)):
				var cond_s := "%d%%" % int(float(inst.get("condition", 1.0)) * 100.0)
				if BuildStats.is_jury(id, inst) and float(inst.get("condition", 1.0)) > HomeBase.JURY_CONDITION_CAP:
					cond_s += " (works as %d%%: jury-rigged)" % int(HomeBase.JURY_CONDITION_CAP * 100.0)  # C123
				lines.append("Condition %s%s%s" % [cond_s,
					"  ·  %d star%s" % [int(inst.get("stars", 0)), "" if int(inst.get("stars", 0)) == 1 else "s"] if int(inst.get("stars", 0)) > 0 else "",
					"  ·  refine +%d" % int(inst.get("refine", 0)) if int(inst.get("refine", 0)) > 0 else ""])
			elif bool(inst.get("plain", false)):
				lines.append("Salvage: condition rolled when you extract")
			var aff: Array = inst.get("affixes", [])
			if not aff.is_empty():
				lines.append(Loot.describe_instance(inst))
			var mods := Attachments.mods_of(inst)
			for s in Attachments.sockets_for(id):
				var a: Dictionary = mods.get(s, {})
				lines.append("  %s: %s" % [Attachments.socket_label(String(s)), ("%s (%s)" % [Attachments.att_name(String(a["id"])), Attachments.describe(String(a["id"]))]) if not a.is_empty() else "empty"])
			if String(p.get("slot", "")) == "chassis" and not bool(p.get("companion_only", false)):
				var cd := cargo_dims(int(p.get("cargo", 0)))
				lines.append("Cargo %d: a %d x %d cargo bag when worn" % [int(p.get("cargo", 0)), cd.x, cd.y])
				if Holds.is_container(inst if not inst.is_empty() else {"id": id}):
					lines.append(Holds.summary(inst if not inst.is_empty() else {"id": id}) + " when carried · double-click to open")
			if String(p.get("desc", "")) != "":
				lines.append(String(p["desc"]))
		"item":
			var info := Loot.item_info(String(e["id"]))
			lines.append("%s x%d  [%s %s]" % [Loot.item_name(String(e["id"])), int(e.get("count", 1)), tname, String(info.get("type", "item")).capitalize()])
			if int(info.get("sell", 0)) > 0:
				lines.append("Sells for %d Cr each" % int(info["sell"]))
			lines.append(String(info.get("desc", "")))
		"attachment":
			var aid := String(e["id"])
			var ai := Attachments.info(aid)
			lines.append("%s  [%s %s mod]" % [Attachments.att_name(aid), tname, Attachments.socket_label(String(ai.get("socket", "")))])
			lines.append(Attachments.describe(aid))
			if bool((e.get("ref", {}) as Dictionary).get("found", false)):
				lines.append("Found this run: secured only if you extract.")
			lines.append(String(ai.get("desc", "")))
	return "\n".join(lines)


# ------------------------------------------------------------- garage stash
## The garage stash as entries: unequipped parts, loose attachments and the
## valuables / components in the Vault.
static func stash_entries() -> Array:
	var out: Array = []
	for inst in GameState.inventory:
		var uid := String(inst["uid"])
		# Parts on the active robot or on a robot in a storage bay aren't in the stash.
		if GameState.is_in_use(uid):
			continue
		out.append({"key": uid, "kind": "part", "id": String(inst["id"]), "size": part_size(String(inst["id"])), "ref": inst})
	out.append_array(attachment_entries(GameState.attachments))
	var vault_items := {}
	for id in LootVault.items:
		var t := String(Loot.item_info(String(id)).get("type", ""))
		if int(LootVault.items[id]) > 0 and t != "tool":
			vault_items[id] = LootVault.items[id]
	out.append_array(item_entries(vault_items))
	return out


## Stash grid: stash_columns wide, as tall as it needs plus spare rows.
static func stash_bag(entries: Array, saved: Dictionary) -> GridBag:
	var cols := int(num("stash_columns", 10))
	var cells := 0
	for e in entries:
		var s: Vector2i = e["size"]
		cells += s.x * s.y
		cols = maxi(cols, mini(s.x, s.y))  # an item must fit (rotated) across
	var rows := maxi(4, int(ceil(float(cells) / cols)) + 1)
	for y in saved.values():
		if y is Array and (y as Array).size() >= 2:
			rows = maxi(rows, int(y[1]) + 2)
	var bag := GridBag.build(cols, rows, entries, saved)
	var limit := rows + cells + 4  # every item fits in a column this tall
	while not bag.overflow.is_empty() and rows < limit:
		rows += 2
		bag = GridBag.build(cols, rows, entries, saved)
	var used := 0
	for k in bag.items:
		var r := bag.rect_of(String(k))
		used = maxi(used, r.position.y + r.size.y)
	bag.height = maxi(used + int(num("stash_spare_rows", 2)), 4)
	return bag
