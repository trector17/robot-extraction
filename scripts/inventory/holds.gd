class_name Holds
extends RefCounted
## Chassis holds: a chassis sitting loose in the cargo bag or the stash is a
## container of its own (Tarkov-style nested storage). Other loot can be put
## inside it; double-clicking it in the inventory opens its own small grid.
##
## Worn chassis give the robot its cargo bag (cargo stat, see InvItems.
## cargo_dims). A carried chassis gives a smaller hold: `cells_per_cargo`
## cells per point of its own cargo stat, `columns` wide (data/inventory.json
## "hold"). A part can override with "hold_grid": [w, h].
##
## Contents live on the chassis instance itself, so they travel with it:
## dropped on the ground, stashed in a container, banked on extract, lost on
## a sever.
##
##   inst["hold"] = {
##       "items": {item_id: count},       # valuables, components, maps...
##       "atts":  [attachment dicts],     # loose mods
##       "parts": [part instances],       # carried parts (never a chassis)
##       "layout": {key: [x, y, rot]},    # where each thing sits
##   }
##
## Rules: no chassis inside a chassis (one level deep, like Tarkov's "no
## backpack in a backpack"), keys stay on the keyring, tools aren't grid
## items. Equipping a chassis or selling / scrapping it empties its hold into
## the stash first (GameState.equip / remove_part).
##
## Grid keys of things inside a hold start with KEY_PREFIX so they can never
## clash with keys in the bag or stash on the same screen.

const KEY_PREFIX := "h:"


static func cfg() -> Dictionary:
	var h: Variant = InvItems.data().get("hold", {})
	return h if h is Dictionary else {}


## True if this part, when carried, can hold other loot.
static func is_container_id(part_id: String) -> bool:
	var p := PartDB.get_part(part_id)
	if String(p.get("slot", "")) != "chassis" or bool(p.get("companion_only", false)):
		return false
	var d := dims_for_id(part_id)
	return d.x > 0 and d.y > 0


static func is_container(inst: Variant) -> bool:
	return inst is Dictionary and is_container_id(String((inst as Dictionary).get("id", "")))


## Hold grid of a chassis id (affixes not counted, so it never changes size
## under its contents).
static func dims_for_id(part_id: String) -> Vector2i:
	var p := PartDB.get_part(part_id)
	var g: Variant = p.get("hold_grid")
	if g is Array and (g as Array).size() >= 2:
		return Vector2i(int(g[0]), int(g[1]))
	var cargo := int(p.get("cargo", 0))
	if cargo <= 0:
		return Vector2i.ZERO
	var c := cfg()
	var cols := maxi(2, int(c.get("columns", 4)))
	var cells := maxi(int(c.get("min_cells", 4)), int(ceil(cargo * float(c.get("cells_per_cargo", 1.0)))))
	return Vector2i(cols, int(ceil(float(cells) / cols)))


static func dims(inst: Dictionary) -> Vector2i:
	return dims_for_id(String(inst.get("id", "")))


## The hold dictionary of an instance, created on demand.
static func data_of(inst: Dictionary) -> Dictionary:
	var h: Variant = inst.get("hold")
	if not (h is Dictionary):
		h = {}
		inst["hold"] = h
	var hd: Dictionary = h
	for k in ["items", "layout"]:
		if not (hd.get(k) is Dictionary):
			hd[k] = {}
	for k in ["atts", "parts"]:
		if not (hd.get(k) is Array):
			hd[k] = []
	return hd


static func is_empty(inst: Variant) -> bool:
	if not (inst is Dictionary):
		return true
	var h: Variant = (inst as Dictionary).get("hold")
	if not (h is Dictionary):
		return true
	var hd: Dictionary = h
	return (hd.get("items", {}) as Dictionary).is_empty() and (hd.get("atts", []) as Array).is_empty() and (hd.get("parts", []) as Array).is_empty()


## Number of things inside (stacks count once per stack).
static func count(inst: Dictionary) -> int:
	return 0 if is_empty(inst) else entries(inst).size()


# ------------------------------------------------------------ grid view
## Grid entries for everything in the hold (InvItems entry shape; parts carry
## "hold_index" = position in hold.parts).
static func entries(inst: Dictionary) -> Array:
	var out: Array = []
	if is_empty(inst):
		return out
	var hd := data_of(inst)
	var seen := {}
	var parts: Array = hd["parts"]
	for i in parts.size():
		var p: Dictionary = parts[i]
		var key := KEY_PREFIX + String(p.get("uid", ""))
		if key == KEY_PREFIX or seen.has(key):
			key = KEY_PREFIX + "hp_%d" % i
		seen[key] = true
		var id := String(p.get("id", ""))
		out.append({"key": key, "kind": "part", "id": id, "size": InvItems.part_size(id), "ref": p, "hold_index": i})
	for e in InvItems.item_entries(hd["items"]):
		e["key"] = KEY_PREFIX + String(e["key"])
		out.append(e)
	for e in InvItems.attachment_entries(hd["atts"]):
		e["key"] = KEY_PREFIX + String(e["key"])
		out.append(e)
	return out


## The hold as a GridBag (keeps saved spots, auto-places the rest, and saves
## the layout back on the instance).
static func bag(inst: Dictionary) -> GridBag:
	var d := dims(inst)
	var lay: Dictionary = (inst.get("hold", {}) as Dictionary).get("layout", {}) if inst.get("hold") is Dictionary else {}
	var b := GridBag.build(d.x, d.y, entries(inst), lay)
	if not is_empty(inst):
		data_of(inst)["layout"] = b.layout_dict()
	return b


static func used_cells(inst: Dictionary) -> int:
	return 0 if is_empty(inst) else bag(inst).used_cells()


static func total_cells(inst: Dictionary) -> int:
	var d := dims(inst)
	return d.x * d.y


# ------------------------------------------------------------ rules
## "" if a payload / entry may go inside a chassis hold, else the reason.
static func accept_error(container: Dictionary, e: Dictionary) -> String:
	if not is_container(container):
		return "That can't hold anything."
	match String(e.get("kind", "")):
		"part":
			if String(PartDB.get_part(String(e.get("id", ""))).get("slot", "")) == "chassis":
				return "A chassis can't go inside another chassis."
			if e.get("ref") is Dictionary and e["ref"] == container:
				return "It can't go inside itself."
		"item":
			var t := String(Loot.item_info(String(e.get("id", ""))).get("type", ""))
			if t == "key":
				return "Keys stay on your keyring."
			if t == "tool":
				return "Tools go on the tool rack."
		"attachment":
			pass
		_:
			return "That can't go in a hold."
	return ""


# ------------------------------------------------------------ moving things
## Puts a payload ({kind, id, ref, count}) into the hold. With a cell it must
## fit exactly there; without one it goes in the first free spot. Returns ""
## or an error, and leaves the hold unchanged on error.
static func put(container: Dictionary, e: Dictionary, cell: Vector2i = Vector2i(-1, -1), rot: bool = false) -> String:
	var why := accept_error(container, e)
	if why != "":
		return why
	var size: Vector2i = e.get("size", Vector2i.ONE)
	var before := bag(container)
	if cell != Vector2i(-1, -1) and _merges_into_stack(container, e):
		cell = Vector2i(-1, -1)  # tops up a stack already inside: no new cell
	if cell != Vector2i(-1, -1):
		if not before.can_place(size, cell.x, cell.y, rot):
			return "It doesn't fit there."
	elif before.find_spot(size).is_empty() and not _merges_into_stack(container, e):
		return "No room inside %s." % PartDB.part_name(String(container["id"]))
	var snap := snapshot(container)
	var hd := data_of(container)
	var new_key := ""
	match String(e["kind"]):
		"part":
			var p: Dictionary = e["ref"] if e.get("ref") is Dictionary and not (e["ref"] as Dictionary).is_empty() else LootInteract.plain_instance(String(e["id"]))
			(hd["parts"] as Array).append(p)
			new_key = KEY_PREFIX + String(p.get("uid", ""))
		"item":
			var iid := String(e["id"])
			var items: Dictionary = hd["items"]
			var have := int(items.get(iid, 0))
			items[iid] = have + int(e.get("count", 1))
			var per := InvItems.stack_size(iid)
			# The stack that gets the new cells (if any) is the last one.
			if int(ceil(float(have + int(e.get("count", 1))) / per)) > int(ceil(float(have) / per)):
				new_key = KEY_PREFIX + "item:%s:%d" % [iid, int(ceil(float(have) / per))]
		"attachment":
			var a: Dictionary = e["ref"]
			(hd["atts"] as Array).append(a)
			new_key = KEY_PREFIX + String(a.get("uid", ""))
	if cell != Vector2i(-1, -1) and new_key != "":
		(hd["layout"] as Dictionary)[new_key] = [cell.x, cell.y, rot]
	var after := bag(container)
	if not after.overflow.is_empty():
		restore(container, snap)
		return "No room inside %s." % PartDB.part_name(String(container["id"]))
	return ""


## True if an item payload fits into stacks already inside (no new cell).
static func merges_into_stack(container: Dictionary, e: Dictionary) -> bool:
	return _merges_into_stack(container, e)


static func _merges_into_stack(container: Dictionary, e: Dictionary) -> bool:
	if String(e.get("kind", "")) != "item" or is_empty(container):
		return false
	var iid := String(e["id"])
	var have := int((data_of(container)["items"] as Dictionary).get(iid, 0))
	return InvItems.item_cells_needed(iid, have, int(e.get("count", 1))) == 0


## Takes a hold entry out (by grid key). Returns the payload {kind, id, ref,
## count, size} or {} if it isn't there.
static func take(container: Dictionary, key: String) -> Dictionary:
	var e := {}
	for x in entries(container):
		if String(x["key"]) == key:
			e = x
			break
	if e.is_empty():
		return {}
	var hd := data_of(container)
	match String(e["kind"]):
		"part":
			(hd["parts"] as Array).remove_at(int(e["hold_index"]))
		"item":
			var items: Dictionary = hd["items"]
			var iid := String(e["id"])
			var left := int(items.get(iid, 0)) - int(e.get("count", 1))
			if left > 0:
				items[iid] = left
			else:
				items.erase(iid)
		"attachment":
			(hd["atts"] as Array).erase(e["ref"])
	(hd["layout"] as Dictionary).erase(key)
	_tidy(container)
	return e


## Moves something already inside to another cell.
static func move(container: Dictionary, key: String, cell: Vector2i, rot: bool) -> String:
	var b := bag(container)
	if not b.has(key):
		return "That isn't in the hold."
	if not b.place(key, cell.x, cell.y, rot):
		return "It doesn't fit there."
	data_of(container)["layout"] = b.layout_dict()
	return ""


## Copy of a hold for an exact undo (contents keep their identity: the
## arrays and dicts are copied shallowly, the instances inside are shared).
static func snapshot(container: Dictionary) -> Dictionary:
	if not (container.get("hold") is Dictionary):
		return {}
	var hd: Dictionary = container["hold"]
	return {"items": (hd.get("items", {}) as Dictionary).duplicate(), "atts": (hd.get("atts", []) as Array).duplicate(),
		"parts": (hd.get("parts", []) as Array).duplicate(), "layout": (hd.get("layout", {}) as Dictionary).duplicate(true)}


static func restore(container: Dictionary, snap: Dictionary) -> void:
	if snap.is_empty():
		container.erase("hold")
	else:
		container["hold"] = snap.duplicate()


static func _tidy(container: Dictionary) -> void:
	if is_empty(container):
		container.erase("hold")


# ------------------------------------------------------------ banking
## Extract: make the hold's contents stash-ready. Found mods are secured and
## get stash uids, stripped (plain) parts roll their salvage condition, and a
## plain chassis that holds anything keeps its own record so the stash
## doesn't turn it back into a bare id.
static func secure(container: Dictionary) -> void:
	if is_empty(container):
		return
	if bool(container.get("plain", false)):
		container.erase("plain")
		container["condition"] = snappedf(randf_range(GameState.SALVAGE_CONDITION.x, GameState.SALVAGE_CONDITION.y), 0.01)
	var hd := data_of(container)
	var remap := {}
	for a in hd["atts"]:
		_secure_att(a, remap)
	for p in hd["parts"]:
		var pd: Dictionary = p
		var old := KEY_PREFIX + String(pd.get("uid", ""))
		if bool(pd.get("plain", false)):
			pd.erase("plain")
			pd["condition"] = snappedf(randf_range(GameState.SALVAGE_CONDITION.x, GameState.SALVAGE_CONDITION.y), 0.01)
		pd["uid"] = "p_%d" % GameState.next_uid
		GameState.next_uid += 1
		remap[old] = KEY_PREFIX + String(pd["uid"])
		var mods := Attachments.mods_of(pd)
		for s in mods:
			var m: Dictionary = mods[s]
			m.erase("found")
			if GameState._att_uid_num(String(m.get("uid", ""))) <= 0:
				m["uid"] = GameState.claim_att_uid()
	var lay: Dictionary = hd["layout"]
	for old in remap:
		if lay.has(old):
			lay[remap[old]] = lay[old]
			lay.erase(old)


static func _secure_att(a: Dictionary, remap: Dictionary) -> void:
	var old := KEY_PREFIX + String(a.get("uid", ""))
	a.erase("found")
	if GameState._att_uid_num(String(a.get("uid", ""))) <= 0:
		a["uid"] = GameState.claim_att_uid()
		remap[old] = KEY_PREFIX + String(a["uid"])


## Garage: moves everything inside a stashed chassis into the stash (vault
## items, loose mods, spare parts). Returns how many things moved.
static func dump_to_stash(container: Dictionary) -> int:
	if is_empty(container):
		container.erase("hold")
		return 0
	var n := 0
	var hd := data_of(container)
	container.erase("hold")  # first: each add below may save the stash
	for iid in (hd["items"] as Dictionary):
		LootVault.add_item(String(iid), int(hd["items"][iid]))
		n += 1
	for a in hd["atts"]:
		GameState.add_attachment(a)
		n += 1
	for p in hd["parts"]:
		GameState.add_part(p)
		n += 1
	return n


## "Ion Laser, 2x Data Shard, Drum Feeder" for run reports.
static func contents_text(container: Dictionary) -> String:
	var out: Array[String] = []
	for e in entries(container):
		var c := int(e.get("count", 1))
		out.append(("%dx " % c if String(e["kind"]) == "item" and c > 1 else "") + InvItems.display_name(e))
	return ", ".join(out)


## One-line summary for tooltips: "Hold 4x3 · 5/12 cells".
static func summary(inst: Dictionary) -> String:
	if not is_container(inst):
		return ""
	var d := dims(inst)
	return "Hold %dx%d · %d/%d cells used" % [d.x, d.y, used_cells(inst), d.x * d.y]


# ------------------------------------------------------------ stash view (C37)
## Parts sitting inside the holds of stashed chassis, so the Build stash,
## Salvage Bay and saved loadouts can still show them ("in hold") instead of
## calling them missing. [{part, container}] in stash order.
static func held_parts() -> Array:
	var out: Array = []
	for c in GameState.inventory:
		if not (c is Dictionary) or is_empty(c):
			continue
		for p in (data_of(c)["parts"] as Array):
			if p is Dictionary:
				out.append({"part": p, "container": c})
	return out


## {part, container} for a part (by uid) inside a stashed chassis, else {}.
static func find_held(uid: String) -> Dictionary:
	if uid == "":
		return {}
	for h in held_parts():
		if String((h["part"] as Dictionary).get("uid", "")) == uid:
			return h
	return {}


## The first held copy of a part id (best condition first), else {}.
static func find_held_id(part_id: String) -> Dictionary:
	var best := {}
	for h in held_parts():
		var p: Dictionary = h["part"]
		if String(p.get("id", "")) != part_id:
			continue
		if best.is_empty() or float(p.get("condition", 1.0)) > float((best["part"] as Dictionary).get("condition", 1.0)):
			best = h
	return best


## An owned instance by uid: the stash first, then chassis holds.
static func instance_anywhere(uid: String) -> Dictionary:
	var inst := GameState.get_instance(uid)
	if not inst.is_empty():
		return inst
	var h := find_held(uid)
	return h["part"] if not h.is_empty() else {}


## True if `uid` is a part inside a stashed chassis hold.
static func is_held(uid: String) -> bool:
	return GameState.get_instance(uid).is_empty() and not find_held(uid).is_empty()


## Name of the chassis holding `uid`, or "".
static func holder_name(uid: String) -> String:
	var h := find_held(uid)
	return "" if h.is_empty() else PartDB.part_name(String((h["container"] as Dictionary).get("id", "")))


## Moves a held part back into the stash. Returns its stash uid ("" if it
## wasn't in any hold). The uid is kept when it is still free.
static func take_out_part(uid: String) -> String:
	var h := find_held(uid)
	if h.is_empty():
		return ""
	var c: Dictionary = h["container"]
	var p: Dictionary = h["part"]
	var parts: Array = data_of(c)["parts"]
	var key := ""
	for e in entries(c):
		if String(e["kind"]) == "part" and is_same(e["ref"], p):
			key = String(e["key"])
			break
	if key != "":
		take(c, key)
	else:
		parts.erase(p)
		_tidy(c)
	return GameState.add_part(p)
