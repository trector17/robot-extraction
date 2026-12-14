class_name CollectorCase
extends RefCounted
## Collector's Case rules (C87 / H31). Collection-set pieces (treasure.json
## collection_sets) can be slotted into the glass cabinet in your Base
## (scripts/hub/base/base_collector_case.gd) instead of being sold. A slotted
## piece leaves LootVault for good. When a set's last piece goes in, the set
## pays its reward once (data/loot/collector_case.json): Fame, a title and a
## permanent perk (+% run XP or +% sale Credits).
##
## State rides in HubState.flags["collector_case"] (saved with the hub
## profile): {slotted: {set_id: [item ids]}, done: [set ids in the order
## they were finished]}.
##
##   CollectorCase.slot("card_gearjaw")   # -> {ok, msg, completed: "" | set id}
##   CollectorCase.slot_all()             # every piece you own that fits
##   CollectorCase.perk_pct("xp")         # 5.0 = +5% run XP


static func cfg() -> Dictionary:
	return Loot.section("collector_case")


## Set ids in data order (the case's shelves, top to bottom).
static func set_ids() -> Array[String]:
	var out: Array[String] = []
	for id in Loot.section("collection_sets"):
		out.append(String(id))
	return out


static func set_def(set_id: String) -> Dictionary:
	return Loot.section("collection_sets").get(set_id, {})


static func pieces(set_id: String) -> Array:
	return set_def(set_id).get("items", [])


static func reward(set_id: String) -> Dictionary:
	var r: Dictionary = (cfg().get("rewards", {}) as Dictionary).get(set_id, {})
	if r.is_empty():
		return {"fame": int(cfg().get("default_fame", 0)), "title": "", "perk": "", "pct": 0}
	return r


## The set a piece belongs to, or "".
static func set_of(item_id: String) -> String:
	for sid in set_ids():
		if pieces(sid).has(item_id):
			return sid
	return ""


# ----------------------------------------------------------------- state
static func state() -> Dictionary:
	var hs := _hub_state()
	if hs == null:
		return {"slotted": {}, "done": []}
	var flags: Dictionary = hs.get("flags")
	if not (flags.get("collector_case") is Dictionary):
		flags["collector_case"] = {"slotted": {}, "done": []}
	var st: Dictionary = flags["collector_case"]
	if not (st.get("slotted") is Dictionary):
		st["slotted"] = {}
	if not (st.get("done") is Array):
		st["done"] = []
	return st


static func slotted(set_id: String) -> Array:
	return (state()["slotted"] as Dictionary).get(set_id, [])


static func is_slotted(item_id: String) -> bool:
	var sid := set_of(item_id)
	return sid != "" and slotted(sid).has(item_id)


static func slotted_count(set_id: String) -> int:
	var n := 0
	for id in pieces(set_id):
		if slotted(set_id).has(id):
			n += 1
	return n


static func is_complete(set_id: String) -> bool:
	return (state()["done"] as Array).has(set_id)


static func completed_sets() -> Array:
	return (state()["done"] as Array).duplicate()


## Titles earned, oldest first.
static func titles() -> Array[String]:
	var out: Array[String] = []
	for sid in state()["done"]:
		var t := String(reward(String(sid)).get("title", ""))
		if t != "":
			out.append(t)
	return out


## The title the pilot wears: the newest one earned, or "".
static func current_title() -> String:
	var t := titles()
	return t[t.size() - 1] if not t.is_empty() else ""


# ----------------------------------------------------------------- perks
## Total bonus percent of a perk kind ("xp" | "sell") from finished sets,
## capped by perk_caps.
static func perk_pct(kind: String) -> float:
	var total := 0.0
	for sid in state()["done"]:
		var r := reward(String(sid))
		if String(r.get("perk", "")) == kind:
			total += float(r.get("pct", 0))
	var cap := float((cfg().get("perk_caps", {}) as Dictionary).get(kind, 100.0))
	return minf(total, cap)


## Multiplier for a perk kind (1.04 for +4%).
static func perk_mult(kind: String) -> float:
	return 1.0 + perk_pct(kind) / 100.0


## "+3% run XP", "+2% sale Credits" or "".
static func perk_text(set_id: String) -> String:
	var r := reward(set_id)
	var pct := int(r.get("pct", 0))
	if pct <= 0:
		return ""
	match String(r.get("perk", "")):
		"xp": return "+%d%% run XP" % pct
		"sell": return "+%d%% sale Credits" % pct
	return ""


## One line for a set's reward: "+12 Fame, title Ring Historian, +3% run XP".
static func reward_text(set_id: String) -> String:
	var r := reward(set_id)
	var bits: Array[String] = []
	if int(r.get("fame", 0)) > 0:
		bits.append("+%d Fame" % int(r["fame"]))
	if String(r.get("title", "")) != "":
		bits.append("title %s" % String(r["title"]))
	var p := perk_text(set_id)
	if p != "":
		bits.append(p)
	return ", ".join(bits)


## Summary of every active perk: "+5% run XP  +2% sale Credits" or "".
static func perks_line() -> String:
	var bits: Array[String] = []
	if perk_pct("xp") > 0.0:
		bits.append("+%d%% run XP" % int(perk_pct("xp")))
	if perk_pct("sell") > 0.0:
		bits.append("+%d%% sale Credits" % int(perk_pct("sell")))
	return "  ".join(bits)


# --------------------------------------------------------------- slotting
## "" if this piece can go in the case now, else why not.
static func slot_block(item_id: String) -> String:
	var sid := set_of(item_id)
	if sid == "":
		return "%s isn't part of a collection." % Loot.item_name(item_id)
	if slotted(sid).has(item_id):
		return "%s is already in the case." % Loot.item_name(item_id)
	if LootVault.item_count(item_id) <= 0:
		return "You don't have %s yet." % Loot.item_name(item_id)
	return ""


## Moves one copy of a piece from your stash into the case. Finishing a set
## pays its reward. Returns {ok, msg, completed: set id or ""}.
static func slot(item_id: String) -> Dictionary:
	var why := slot_block(item_id)
	if why != "":
		return {"ok": false, "msg": why, "completed": ""}
	var sid := set_of(item_id)
	LootVault.items[item_id] = LootVault.item_count(item_id) - 1
	if int(LootVault.items[item_id]) <= 0:
		LootVault.items.erase(item_id)
	LootVault.save_game()
	var st := state()
	var arr: Array = (st["slotted"] as Dictionary).get(sid, [])
	arr.append(item_id)
	(st["slotted"] as Dictionary)[sid] = arr
	var msg := "%s goes in the case." % Loot.item_name(item_id)
	var done := ""
	if slotted_count(sid) == pieces(sid).size() and not is_complete(sid):
		done = sid
		(st["done"] as Array).append(sid)
		msg = "%s complete! %s." % [String(set_def(sid).get("name", sid)), reward_text(sid)]
	var hs := _hub_state()
	if hs:
		if done != "":
			hs.call("bump_stat", "sets_cased")
			var fame := int(reward(done).get("fame", 0))
			if fame > 0:
				hs.call("change", "fame", fame, "collector_case")  # saves too
		hs.call("save_game")
	LootVault.changed.emit()
	return {"ok": true, "msg": msg, "completed": done}


## Slots every piece you own that the case is missing.
## Returns {count, completed: [set ids], msg}.
static func slot_all() -> Dictionary:
	var count := 0
	var completed: Array = []
	for sid in set_ids():
		for id in pieces(sid):
			if slot_block(String(id)) == "":
				var r := slot(String(id))
				count += 1
				if String(r["completed"]) != "":
					completed.append(String(r["completed"]))
	var msg := "Nothing new to slot: find more pieces out in the yard." if count == 0 else "Slotted %d piece%s." % [count, "" if count == 1 else "s"]
	return {"count": count, "completed": completed, "msg": msg}


## Pieces you own that the case is still missing.
static func slottable_count() -> int:
	var n := 0
	for sid in set_ids():
		for id in pieces(sid):
			if slot_block(String(id)) == "":
				n += 1
	return n


static func _hub_state() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("/root/HubState") if tree else null
