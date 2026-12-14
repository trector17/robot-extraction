class_name GridSort
extends RefCounted
## C85: tidy-up tools for the item grids (cargo bag, garage stash) and the
## loot window. Pure layout maths on GridBag; the screens apply the result.
##
##   GridSort.sort_layout(w, h, entries, "value")  # {layout, mode, packed}
##   GridSort.auto_pack(w, h, entries, current)     # {layout, changed, free}
##   GridSort.best_fit(bag, loot_entries)           # {keys, value, layout}
##
## Sort reads left to right, top to bottom in the chosen order (value, tier,
## size or type). If the bag is too full to sort that way without leaving an
## item out, it auto-packs instead. Auto-pack tries a few packing orders and
## keeps the one with the biggest empty rectangle (the largest thing you
## could still pick up). Best value picks the loot worth the most Credits
## that still fits, repacking the bag first if that makes room for more.

const DEFAULT_MODES := ["value", "tier", "size", "type"]
const MODE_NAMES := {"value": "Value", "tier": "Tier", "size": "Size", "type": "Type"}
## Part slots in "type" order; attachments and then valuables come after.
const SLOT_ORDER := ["chassis", "head", "legs", "core", "weapon", "chip"]


## Sort modes in button order (data/inventory.json "sort_modes").
static func modes() -> Array:
	var m: Variant = InvItems.data().get("sort_modes")
	if m is Array and not (m as Array).is_empty():
		return (m as Array).filter(func(x: Variant) -> bool: return MODE_NAMES.has(String(x)))
	return DEFAULT_MODES


static func next_mode(mode: String) -> String:
	var ms := modes()
	var i := ms.find(mode)
	return String(ms[(i + 1) % ms.size()])


static func mode_name(mode: String) -> String:
	return String(MODE_NAMES.get(mode, mode.capitalize()))


# ----------------------------------------------------------------- keys
static func value_of(e: Dictionary) -> int:
	return HaulValue.entry_value(e, true)


static func area_of(e: Dictionary) -> int:
	var s: Vector2i = e.get("size", Vector2i.ONE)
	return s.x * s.y


static func type_rank(e: Dictionary) -> int:
	match String(e.get("kind", "")):
		"part":
			var slot := String(PartDB.get_part(String(e.get("id", ""))).get("slot", ""))
			var i := SLOT_ORDER.find(slot)
			return i if i >= 0 else SLOT_ORDER.size()
		"attachment":
			return SLOT_ORDER.size() + 1
		"item":
			return SLOT_ORDER.size() + 2
	return SLOT_ORDER.size() + 3


## Sort keys for one entry, most significant first (all sorted descending
## except the name and key, which break ties alphabetically).
static func _keys(e: Dictionary, mode: String) -> Array:
	var v := value_of(e)
	var t := InvItems.tier_of(e)
	var a := area_of(e)
	match mode:
		"tier":
			return [t, v, a]
		"size":
			return [a, v, t]
		"type":
			return [-type_rank(e), t, v]
	return [v, t, a]


static func sorted(entries: Array, mode: String) -> Array:
	var rows: Array = []
	for e in entries:
		rows.append({"e": e, "k": _keys(e, mode), "n": InvItems.display_name(e), "key": String(e["key"])})
	rows.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		var kx: Array = x["k"]
		var ky: Array = y["k"]
		for i in kx.size():
			if kx[i] != ky[i]:
				return kx[i] > ky[i]
		if x["n"] != y["n"]:
			return String(x["n"]) < String(y["n"])
		return String(x["key"]) < String(y["key"]))
	return rows.map(func(r: Dictionary) -> Dictionary: return r["e"])


# ----------------------------------------------------------------- packing
## Places entries in list order into a fresh w x h bag. `by_column` scans
## columns first (left edge fills top to bottom); `prefer_rot` tries the
## rotated footprint first. Items that don't fit are in the bag's overflow.
static func pack_in_order(w: int, h: int, entries: Array, by_column: bool = false, prefer_rot: bool = false) -> GridBag:
	var bag := GridBag.new(w, h)
	for e in entries:
		var key := String(e["key"])
		var size: Vector2i = e["size"]
		var spot := _spot(bag, size, by_column, prefer_rot)
		if spot.is_empty():
			bag.overflow.append(key)
			continue
		bag.place(key, int(spot["x"]), int(spot["y"]), bool(spot["rot"]), size)
	return bag


static func _spot(bag: GridBag, size: Vector2i, by_column: bool, prefer_rot: bool) -> Dictionary:
	if not by_column:
		return bag.find_spot(size, prefer_rot)
	for rot in [prefer_rot, not prefer_rot]:
		if size.x == size.y and rot != prefer_rot:
			continue
		for x in bag.width:
			for y in bag.height:
				if bag.can_place(size, x, y, rot):
					return {"x": x, "y": y, "rot": rot}
	return {}


## The best empty rectangle in the bag (histogram method), as its size.
## "Best" = area x shorter side, so a 3x2 block beats a 6x1 strip: it takes
## a chassis as well as a gun.
static func free_block(bag: GridBag) -> Vector2i:
	var occ := {}
	for k in bag.items:
		var r := bag.rect_of(String(k))
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				occ[Vector2i(x, y)] = true
	var heights := PackedInt32Array()
	heights.resize(bag.width)
	var best := Vector2i.ZERO
	var best_s := 0
	for y in bag.height:
		for x in bag.width:
			heights[x] = 0 if occ.has(Vector2i(x, y)) else heights[x] + 1
		for x in bag.width:
			var hmin := 1 << 30
			for x2 in range(x, bag.width):
				hmin = mini(hmin, heights[x2])
				if hmin == 0:
					break
				var w := x2 - x + 1
				var s := w * hmin * mini(w, hmin)
				if s > best_s:
					best_s = s
					best = Vector2i(w, hmin)
	return best


## Area of the best empty rectangle (see free_block).
static func largest_free_rect(bag: GridBag) -> int:
	var b := free_block(bag)
	return b.x * b.y


## Lowest row anything reaches (a tall stash wants this small).
static func bottom(bag: GridBag) -> int:
	var b := 0
	for k in bag.items:
		b = maxi(b, bag.rect_of(String(k)).end.y)
	return b


static func rotated(bag: GridBag) -> int:
	var n := 0
	for k in bag.items:
		var it: Dictionary = bag.items[k]
		if bool(it["rot"]) and int(it["w"]) != int(it["h"]):
			n += 1
	return n


## Higher is tidier: everything placed, then the best free block, then the
## fewest rows used, then the fewest items turned on their side.
static func score(bag: GridBag) -> Array:
	var b := free_block(bag)
	return [1 if bag.overflow.is_empty() else 0, b.x * b.y * mini(b.x, b.y), b.x * b.y, -bottom(bag), -rotated(bag)]


static func _better(a: Array, b: Array) -> bool:
	for i in a.size():
		if a[i] != b[i]:
			return a[i] > b[i]
	return false


## Packing orders auto-pack tries (biggest first in a few flavours).
static func _orders(entries: Array) -> Array:
	var by_area := entries.duplicate()
	by_area.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa: Vector2i = a["size"]
		var sb: Vector2i = b["size"]
		if sa.x * sa.y != sb.x * sb.y:
			return sa.x * sa.y > sb.x * sb.y
		if maxi(sa.x, sa.y) != maxi(sb.x, sb.y):
			return maxi(sa.x, sa.y) > maxi(sb.x, sb.y)
		return String(a["key"]) < String(b["key"]))
	var by_long := entries.duplicate()
	by_long.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa: Vector2i = a["size"]
		var sb: Vector2i = b["size"]
		if maxi(sa.x, sa.y) != maxi(sb.x, sb.y):
			return maxi(sa.x, sa.y) > maxi(sb.x, sb.y)
		if sa.x * sa.y != sb.x * sb.y:
			return sa.x * sa.y > sb.x * sb.y
		return String(a["key"]) < String(b["key"]))
	return [by_area, by_long]


## The tidiest packing of `entries` in w x h. `current` (a layout_dict) is
## the baseline: if nothing beats it, changed = false and it is kept.
## Returns {layout, changed, free, fits}.
static func auto_pack(w: int, h: int, entries: Array, current: Dictionary = {}) -> Dictionary:
	var best_bag: GridBag = null
	var best_score: Array = []
	if not current.is_empty():
		var cur := GridBag.build(w, h, entries, current)
		best_bag = cur
		best_score = score(cur)
	var base_score := best_score
	for order in _orders(entries):
		for by_column in [false, true]:
			for rot in [false, true]:
				var b := pack_in_order(w, h, order, by_column, rot)
				var s := score(b)
				if best_bag == null or _better(s, best_score):
					best_bag = b
					best_score = s
	return {"layout": best_bag.layout_dict(), "changed": base_score.is_empty() or _better(best_score, base_score),
		"free": int(best_score[2]), "fits": best_bag.overflow.is_empty()}


## Layout with entries in `mode` order. Falls back to auto_pack when sorting
## would leave something out. Returns {layout, packed (fell back), fits}.
static func sort_layout(w: int, h: int, entries: Array, mode: String, current: Dictionary = {}) -> Dictionary:
	var order := sorted(entries, mode)
	for by_column in [false, true]:
		var b := pack_in_order(w, h, order, by_column)
		if b.overflow.is_empty():
			return {"layout": b.layout_dict(), "packed": false, "fits": true}
	var p := auto_pack(w, h, entries, current)
	return {"layout": p["layout"], "packed": true, "fits": bool(p["fits"])}


# ----------------------------------------------------------------- best value
static func clone(bag: GridBag) -> GridBag:
	var b := GridBag.new(bag.width, bag.height)
	b.items = bag.items.duplicate(true)
	return b


## Loot worth taking for "best value": anything with a sale value, plus
## mods (worth nothing at the counter but never junk). Junk parts are left.
static func worth_taking(e: Dictionary) -> bool:
	return value_of(e) > 0 or String(e.get("kind", "")) == "attachment"


## Which loot entries to take so the bag ends up holding the most Credits.
## Tries greedy orders (Credits per cell, then total Credits) on the bag as
## it is and on an auto-packed copy. `bag_entries` are the bag's own entries
## (needed to repack). `have_items` ({item_id: count} already carried) lets
## a valuable that tops up a stack in the bag take no new cell. Returns
## {keys (in take order), value, cells, counts ({key: how many go in}; a
## valuable stack may only part fit, as take() allows), layout (a bag
## layout to apply first, or {}), skipped (worth-taking keys not wholly
## taken)}.
static func best_fit(bag: GridBag, bag_entries: Array, loot: Array, have_items: Dictionary = {}) -> Dictionary:
	var pool := loot.filter(worth_taking)
	var by_density := pool.duplicate()
	by_density.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var da := float(value_of(a)) / area_of(a)
		var db := float(value_of(b)) / area_of(b)
		if da != db:
			return da > db
		return value_of(a) > value_of(b))
	var by_value := pool.duplicate()
	by_value.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if value_of(a) != value_of(b):
			return value_of(a) > value_of(b)
		return area_of(a) < area_of(b))
	var starts: Array = [{"bag": bag, "layout": {}}]
	var packed := auto_pack(bag.width, bag.height, bag_entries, bag.layout_dict())
	if bool(packed["changed"]) and bool(packed["fits"]):
		starts.append({"bag": GridBag.build(bag.width, bag.height, bag_entries, packed["layout"]), "layout": packed["layout"]})
	var best := {}
	for st in starts:
		for order in [by_density, by_value]:
			# Greedy by worth; each new pick is checked by packing the whole
			# pick biggest first, the order it is then taken in (small items
			# first would chop up the free space a big part needs).
			var chosen: Array = []
			var sim := _sim_set(st["bag"], chosen, have_items)
			for e in order:
				var trial := chosen.duplicate()
				trial.append(e)
				# A valuable stack counts for the part of it that fits, as
				# take() then moves; a pick that lowers the total is refused.
				var ts := _sim_set(st["bag"], trial, have_items)
				if bool(ts["ok"]) and int(ts["value"]) >= int(sim["value"]):
					chosen = trial
					sim = ts
			chosen = _big_first(chosen)
			var keys: Array = []
			var counts: Dictionary = sim["counts"]
			for e in chosen:
				if int(counts.get(String(e["key"]), 0)) > 0:
					keys.append(String(e["key"]))
			var v := int(sim["value"])
			var cells := int(sim["cells"])
			# More Credits wins; then fewer cells used; then no repack.
			if best.is_empty() or v > int(best["value"]) or (v == int(best["value"]) and cells < int(best["cells"])):
				best = {"keys": keys, "value": v, "cells": cells, "layout": st["layout"], "counts": counts}
	var skipped: Array = []
	for e in pool:
		# Left behind: not taken, or only part of a stack taken.
		var got := int((best["counts"] as Dictionary).get(String(e["key"]), 0))
		if got < int(e.get("count", 1)) or not (best["keys"] as Array).has(String(e["key"])):
			skipped.append(String(e["key"]))
	best["skipped"] = skipped
	return best


## Adds a loot entry to a scratch bag. Returns how many of it went in:
## 0 when it doesn't fit, 1 for a part or mod. Item stacks top up what's
## carried first and then take as many units as there are cells for, like
## PlayerRobot.stowable_items() (take() moves that many and leaves the rest).
static func _sim_add(sim: GridBag, e: Dictionary, have: Dictionary) -> int:
	var k := "bf_" + String(e["key"])
	if String(e.get("kind", "")) != "item":
		return 1 if sim.add(k, e["size"]) else 0
	var iid := String(e["id"])
	var n := int(e.get("count", 1))
	var held := int(have.get(iid, 0))
	var per := InvItems.stack_size(iid)
	var fit := mini(n, (per - held % per) % per)
	var i := 0
	while fit < n:
		if not sim.add("%s_%d" % [k, i], e["size"]):
			break
		i += 1
		fit = mini(n, fit + per)
	have[iid] = held + fit
	return fit


## Places `list` on a copy of `start` biggest first, the way the real bag
## auto-places them one by one. ok is false if a part or mod doesn't fit;
## item stacks may go in short (counts says how many of each key went in).
## Returns {ok, value, cells, counts}.
static func _sim_set(start: GridBag, list: Array, have_items: Dictionary) -> Dictionary:
	var sim := clone(start)
	var have := have_items.duplicate()
	var counts := {}
	var value := 0
	for e in _big_first(list):
		var got := _sim_add(sim, e, have)
		if got <= 0 and String(e.get("kind", "")) != "item":
			return {"ok": false, "value": 0, "cells": 0, "counts": {}}
		counts[String(e["key"])] = got
		var n := maxi(1, int(e.get("count", 1)))
		value += value_of(e) if got >= n else int(value_of(e) * got / n)
	return {"ok": true, "value": value, "cells": sim.used_cells() - start.used_cells(), "counts": counts}


static func _big_first(list: Array) -> Array:
	var out := list.duplicate()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ia := 1 if String(a.get("kind", "")) == "item" else 0
		var ib := 1 if String(b.get("kind", "")) == "item" else 0
		if ia != ib:
			return ia < ib
		if area_of(a) != area_of(b):
			return area_of(a) > area_of(b)
		return String(a["key"]) < String(b["key"]))
	return out
