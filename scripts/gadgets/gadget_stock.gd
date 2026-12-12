class_name GadgetStock
extends RefCounted
## Owned gadgets and the belt, stored on GameState (saved with the raid save
## under the "gadgets" key):
##   GameState.gadgets      {id: count}  spare gadgets in the stash
##   GameState.gadget_belt  [{id, count}] x 4, what goes into the next run
## Belt contents are taken into every run. Using a gadget in a run takes it
## off the belt straight away; when the link is severed the belt is emptied
## (lost like the haul), when you extract whatever is left stays loaded.
## Buying spends Credits through HubState.change (reason "gadget_buy"),
## crafting spends Scrap.

const SAVE_KEY := "gadgets"


static func _gs() -> Node:
	return (Engine.get_main_loop() as SceneTree).root.get_node("GameState")


static func empty_belt() -> Array:
	var b: Array = []
	for i in GadgetDB.belt_slots():
		b.append({"id": "", "count": 0})
	return b


# ------------------------------------------------------------------ stash
static func owned(id: String) -> int:
	return int((_gs().gadgets as Dictionary).get(id, 0))


## Adds n gadgets to the stash. Returns false for unknown ids.
static func add(id: String, n: int = 1) -> bool:
	if not GadgetDB.exists(id) or n <= 0:
		if not GadgetDB.exists(id):
			push_warning("GameState.add_gadget: unknown gadget %s" % id)
		return false
	var gs := _gs()
	gs.gadgets[id] = owned(id) + n
	return true


static func _take(id: String, n: int) -> bool:
	if owned(id) < n:
		return false
	var gs := _gs()
	var left := owned(id) - n
	if left <= 0:
		gs.gadgets.erase(id)
	else:
		gs.gadgets[id] = left
	return true


## Total of a gadget across stash and belt.
static func total(id: String) -> int:
	var n := owned(id)
	for s in belt():
		if String(s.get("id", "")) == id:
			n += int(s.get("count", 0))
	return n


# ------------------------------------------------------------------- belt
static func belt() -> Array:
	var gs := _gs()
	if not (gs.gadget_belt is Array) or (gs.gadget_belt as Array).size() != GadgetDB.belt_slots():
		gs.gadget_belt = _normalise_belt(gs.gadget_belt)
	return gs.gadget_belt


static func slot(i: int) -> Dictionary:
	var b := belt()
	return b[i] if i >= 0 and i < b.size() else {"id": "", "count": 0}


static func belt_count() -> int:
	var n := 0
	for s in belt():
		n += int(s.get("count", 0))
	return n


## Moves n of a gadget from the stash into belt slot i (up to the stack
## size). A slot holding another gadget is unloaded first. Returns "" or an
## error message.
static func load_slot(i: int, id: String, n: int = 1) -> String:
	if i < 0 or i >= GadgetDB.belt_slots():
		return "No such belt slot."
	if not GadgetDB.exists(id):
		return "Unknown gadget."
	var s := slot(i)
	if String(s["id"]) != "" and String(s["id"]) != id:
		unload_slot(i)
		s = slot(i)
	var room := GadgetDB.stack(id) - int(s["count"])
	if room <= 0:
		return "%s slot is full (%d max)." % [GadgetDB.gadget_name(id), GadgetDB.stack(id)]
	var take := mini(mini(n, room), owned(id))
	if take <= 0:
		return "No spare %s in the stash. Buy or craft one." % GadgetDB.gadget_name(id)
	_take(id, take)
	s["id"] = id
	s["count"] = int(s["count"]) + take
	return ""


## Moves n (default all) gadgets from belt slot i back to the stash.
static func unload_slot(i: int, n: int = -1) -> int:
	var s := slot(i)
	var id := String(s.get("id", ""))
	if id == "":
		return 0
	var c := int(s["count"])
	var k := c if n < 0 else mini(n, c)
	if GadgetDB.exists(id):
		add(id, k)
	s["count"] = c - k
	if int(s["count"]) <= 0:
		s["id"] = ""
		s["count"] = 0
	return k


## Uses one gadget from slot i (in a run). Returns its id or "".
static func consume(i: int) -> String:
	var s := slot(i)
	var id := String(s.get("id", ""))
	if id == "" or int(s.get("count", 0)) <= 0:
		return ""
	s["count"] = int(s["count"]) - 1
	if int(s["count"]) <= 0:
		s["id"] = ""
		s["count"] = 0
	return id


## A gadget found mid-run goes straight onto the belt (Loot thread): first
## topping up slots that already hold it, then into empty slots. Returns
## how many were loaded; the caller keeps the rest in the run haul.
static func pocket(id: String, n: int = 1) -> int:
	if not GadgetDB.exists(id) or n <= 0:
		return 0
	var cap := GadgetDB.stack(id)
	var loaded := 0
	for pass_i in 2:
		for s in belt():
			if loaded >= n:
				break
			var sid := String(s.get("id", ""))
			if (pass_i == 0 and sid == id) or (pass_i == 1 and sid == ""):
				var room := cap - int(s.get("count", 0))
				var put := mini(room, n - loaded)
				if put > 0:
					s["id"] = id
					s["count"] = int(s.get("count", 0)) + put
					loaded += put
	return loaded


# --------------------------------------------------------------- economy
static func buy(id: String, n: int = 1) -> String:
	if not GadgetDB.exists(id):
		return "Unknown gadget."
	if GadgetDB.loot_only(id):
		return "%s isn't sold anywhere. Find it in the field." % GadgetDB.gadget_name(id)
	var cost := GadgetDB.price(id) * n
	var hub := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("HubState")
	if hub == null:
		return "No wallet."
	if not hub.can_afford("credits", cost):
		return "Not enough Credits (%d needed)." % cost
	if not hub.change("credits", -cost, "gadget_buy"):
		return "Not enough Credits."
	add(id, n)
	_gs().save_game()
	return ""


static func craft(id: String, n: int = 1) -> String:
	if not GadgetDB.exists(id):
		return "Unknown gadget."
	if GadgetDB.loot_only(id):
		return "%s can't be crafted. Find it in the field." % GadgetDB.gadget_name(id)
	var cost := GadgetDB.craft_cost(id) * n
	var gs := _gs()
	if int(gs.scrap) < cost:
		return "Not enough Scrap (%d needed)." % cost
	gs.scrap = int(gs.scrap) - cost
	add(id, n)
	gs.save_game()
	return ""


# ------------------------------------------------------------- run rules
## Called from GameState.finish_run. A severed link loses the belt. A
## junkyard bot deploys without the belt (junk runs cost nothing), so its
## death leaves the belt untouched.
## Returns a short line for the run report ("" if nothing to say).
static func on_run_end(extracted: bool, junk: bool = false) -> String:
	var n := belt_count()
	if junk:
		return ""
	if extracted:
		return " %d gadget%s still on the belt." % [n, "" if n == 1 else "s"] if n > 0 else ""
	var gs := _gs()
	gs.gadget_belt = empty_belt()
	return " Belt lost: %d gadget%s." % [n, "" if n == 1 else "s"] if n > 0 else ""


# ------------------------------------------------------------ save / load
static func grant_starters() -> void:
	var gs := _gs()
	gs.gadget_belt = empty_belt()
	var i := 0
	for e in GadgetDB.starter_belt():
		if i >= GadgetDB.belt_slots():
			break
		var id := String(e[0])
		if GadgetDB.exists(id):
			gs.gadget_belt[i] = {"id": id, "count": mini(int(e[1]), GadgetDB.stack(id))}
			i += 1


static func new_game() -> void:
	_gs().gadgets = {}
	grant_starters()


static func save_dict() -> Dictionary:
	return {"owned": (_gs().gadgets as Dictionary).duplicate(), "belt": belt().duplicate(true)}


## Restores from the save's "gadgets" value. A save without it (older than
## the gadget belt) gets the starter belt, like a new pilot.
static func load_from(v: Variant) -> void:
	var gs := _gs()
	gs.gadgets = {}
	if not (v is Dictionary):
		grant_starters()
		return
	var d: Dictionary = v
	var o: Variant = d.get("owned", {})
	if o is Dictionary:
		for id in o:
			if GadgetDB.exists(String(id)) and int(o[id]) > 0:
				gs.gadgets[String(id)] = int(o[id])
	gs.gadget_belt = _normalise_belt(d.get("belt", []))


static func _normalise_belt(v: Variant) -> Array:
	var out := empty_belt()
	if v is Array:
		for i in mini((v as Array).size(), out.size()):
			var e: Variant = v[i]
			if e is Dictionary:
				var id := String(e.get("id", ""))
				var c := int(e.get("count", 0))
				if GadgetDB.exists(id) and c > 0:
					out[i] = {"id": id, "count": mini(c, GadgetDB.stack(id))}
	return out
