class_name Training
extends RefCounted
## Mech bay training missions: a guided tour of the mech bay, one tab at a
## time and in the order the tabs sit on the top bar. A new career pilot gets
## only the CORE missions first and the rest as each tab unlocks (Onboarding). Each tab is covered
## part by part before moving on (BUILD, WORKSHOP, PAINT, INVENTORY, SALVAGE
## BAY, GADGETS, PILOT), and the last mission is LINK IN.
##
## Shown by the foreman's headset comms card in the mech bay
## (scripts/garage/training_coach.gd, which also detects each action and
## lets the player step BACK to reread earlier missions) and as a column on
## the Pilot Bay FIRST SHIFT board (scripts/hub/modules/training_board.gd),
## one row per tab. No popups.
##
## Mission kinds:
##   "read"  the card explains something; GOT IT finishes it.
##   "act"   finishes on its own when the player does the action.
##   "open"  open a tab first (detected), then GOT IT once they've looked.
## "mode" is the bay tab the mission lives on ("" = any); "tab" is the
## WORKSHOP sub-tab it opens. "got_it" on an "act" mission also offers
## GOT IT (for actions a gamepad can't do, like hovering).
##
## Some missions hand out practice gear once (prepare()): a power-hungry part
## to go over budget with, a worn part to repair, fuse fodder, a spare to
## break down, and enough Scrap and Credits for each action.
##
## Saved in HubState.flags["training"] = {"done": [ids], "skipped": bool,
## "collapsed": bool, "practice": {id: {...}}}. Each finished mission pays
## REWARD Credits once.

const FLAG := "training"
const REWARD := 10
## The short first session (12/22 onboarding): just enough to build and link
## in. Every other mission unlocks with its tab (Onboarding.mission_stage), so
## each tab still gets its lesson, the first time it is available.
const CORE: Array[String] = ["purpose", "slot", "fit", "budget", "budget_fix", "link"]

const MISSIONS: Array[Dictionary] = [
	# ------------------------------------------------------------- start
	{"id": "purpose", "group": "START", "kind": "read", "mode": "",
		"short": "Why you're here", "title": "WHY YOU'RE HERE",
		"explain": "Welcome to the MECH BAY. You build your robot here, then LINK IN to send it out into the scrapyard.\n\nYour starter robot is ready. The plan: 1) look at your build, 2) fit a part, 3) LINK IN. Loot parts off wrecks and enemy bots, then reach a green EXTRACT beacon alive and you keep everything. Get destroyed and you lose what you carried and fitted.\n\nMore of the mech bay unlocks after each raid. Use BACK on this card any time to reread a step.",
		"todo": "Press GOT IT to start training."},
	# ------------------------------------------------------------- build
	{"id": "slot", "group": "BUILD", "kind": "act", "mode": "build",
		"short": "Your robot's slots", "title": "BUILD: YOUR ROBOT",
		"explain": "The BUILD tab is where you BUILD your robot. Each row on the left is one slot: CHASSIS (armor and cargo space), HEAD (aim and scanner), LOCOMOTION (speed and weight limit), LEFT and RIGHT ARM (weapons), CORE (power and a special ability) and AI CHIP (combat perks).",
		"todo": "Click any build slot on the left."},
	{"id": "fit", "group": "BUILD", "kind": "act", "mode": "build",
		"short": "Fit a part", "title": "BUILD: FIT A PART",
		"explain": "The STASH on the right is every part you own that is not currently fitted to a stored bot. With a slot picked, it only lists parts that fit that slot.",
		"todo": "Click a stash part (or drag it onto a slot) to fit it."},
	{"id": "hover", "group": "BUILD", "kind": "act", "mode": "build", "got_it": true,
		"short": "Part stats", "title": "BUILD: READ A PART",
		"explain": "HOVER over a stash part to see its full stat card, every stat compared with the part in that slot now: green is better, red is worse. Fit it and the BUDGETS bars and stat tiles at the bottom of the BUILD column change right away.",
		"todo": "Hover a stash part until its stat card shows."},
	{"id": "budget", "group": "BUILD", "kind": "act", "mode": "build",
		"short": "Budgets: go over", "title": "BUILD: BUDGETS",
		"explain": "BUDGETS sit at the bottom of the BUILD column (scroll down, or click \"Budgets & stats below\"). POWER: every part draws power and your CORE supplies it. WEIGHT: your LOCOMOTION carries up to its limit. HEAT: firing builds heat and the core cools it.\n\nWe put a power-hungry {part} in your stash. Fit it and watch the bars.",
		"todo": "Fit the {part} to go over budget on purpose."},
	{"id": "budget_fix", "group": "BUILD", "kind": "act", "mode": "build",
		"short": "Budgets: fix it", "title": "BUILD: OVER BUDGET",
		"explain": "Over budget. The POWER bar is red, the red POWER pill under the bay says why, and LINK IN is blocked until you fix it. Too much WEIGHT never blocks a deploy, but every 10% over your limit costs 15% speed.\n\nTo fix it: swap the hungry part back out, or fit a core with more power.",
		"todo": "Get back under budget (refit your old part)."},
	{"id": "loadouts", "group": "BUILD", "kind": "act", "mode": "build",
		"short": "Saved loadouts", "title": "BUILD: SAVED LOADOUTS",
		"explain": "SAVED LOADOUTS, under the slots, keep a whole build and its paint. Save one now and load it later with one click. Right-click a saved name to rename it, and use × to clear a row.",
		"todo": "Press Save on a loadout row."},
	{"id": "bonuses", "group": "BUILD", "kind": "read", "mode": "build",
		"short": "Stats and set bonuses", "title": "BUILD: STATS AND BONUSES",
		"explain": "Under the Budgets, the stat tiles sum up the whole build: DPS, total HP, speed, cargo, rating, cooling, armor, spread and scanner range. Hover a tile for what it means.\n\nSET BONUSES: parts of the same family (Ion, Piston, Rust...) work together. Fit 2, 3 or 4 pieces of one family for extra perks. Reached tiers show in green and the next one is highlighted, so you can see what one more piece would add.",
		"todo": "Press GOT IT."},
	{"id": "deploymap", "group": "BUILD", "kind": "read", "mode": "build",
		"short": "Deploy map", "title": "BUILD: DEPLOY MAP",
		"explain": "The MAP button beside LINK IN is where you drop next. Click it to switch maps. Hover it for the map card: a sketch of the map (the safer yard, the harder Red Yard band, extract beacons and your spawn), what each zone can drop, its hazard and the forecast. Harder maps unlock as you progress and drop better loot.",
		"todo": "Press GOT IT."},
	{"id": "deploy", "group": "BUILD", "kind": "read", "mode": "build",
		"short": "Deploy strip", "title": "BUILD: DEPLOY",
		"explain": "The DEPLOY strip under the bay: the PRE-DEPLOY pills must all be green (click a red one to jump to its fix). LINK IN deploys this build to the chosen map. DEPLOY FREE JUNKYARD BOT risks nothing but earns half XP. UNPLUG walks you out to the hub.",
		"todo": "Press GOT IT."},
	# ---------------------------------------------------------- workshop
	{"id": "workshop", "group": "WORKSHOP", "kind": "open", "mode": "workshop",
		"short": "Open the Workshop", "title": "WORKSHOP",
		"explain": "WORKSHOP spends Scrap (and some Credits) to improve your parts. Its tabs run along the top: Repair, Fuse, Refine, Affixes, Break down, Fabricate, Salvage, Research and Companion. We left practice parts and Scrap in your stash for it.",
		"todo": "Click WORKSHOP.", "todo2": "Press GOT IT to start with Repair."},
	{"id": "ws_repair", "group": "WORKSHOP", "kind": "act", "mode": "workshop", "tab": "repair",
		"short": "Repair", "title": "WORKSHOP: REPAIR",
		"explain": "Parts wear down every raid, and a worn part has less health and damage. REPAIR brings it back to 100%. Scrap-tier parts cost only Scrap; better parts also cost Credits. The bar under each slot on BUILD shows condition.\n\nWe left a worn {part} for you.",
		"todo": "Repair the {part} (or any worn part)."},
	{"id": "ws_fuse", "group": "WORKSHOP", "kind": "act", "mode": "workshop", "tab": "fuse",
		"short": "Fuse", "title": "WORKSHOP: FUSE",
		"explain": "FUSE feeds a part 2 fodder points at the same star level: it gains a star (+6% stats) and is fully repaired, and the fodder is destroyed. An exact copy is worth 1 point; other parts of the same slot and tier also count.\n\nYou have spare {part} copies to fuse.",
		"todo": "Fuse a part."},
	{"id": "ws_refine", "group": "WORKSHOP", "kind": "act", "mode": "workshop", "tab": "refine",
		"short": "Refine", "title": "WORKSHOP: REFINE",
		"explain": "REFINE raises a part one tier (+10% stats), up to +2. Reaching Refined or higher rolls a bonus AFFIX. The part must be above 50% condition.",
		"todo": "Refine a part."},
	{"id": "ws_affixes", "group": "WORKSHOP", "kind": "read", "mode": "workshop", "tab": "affixes",
		"short": "Affixes", "title": "WORKSHOP: AFFIXES",
		"explain": "AFFIXES are bonus stats rolled onto refined and looted parts (the part you just refined has one). Here you can reroll one affix into a fresh one while the others stay locked in. Each reroll of the same part costs 50% more.",
		"todo": "Press GOT IT."},
	{"id": "ws_breakdown", "group": "WORKSHOP", "kind": "act", "mode": "workshop", "tab": "breakdown",
		"short": "Break down", "title": "WORKSHOP: BREAK DOWN",
		"explain": "BREAK DOWN turns parts you don't need into Scrap. Better, refined and starred parts give more; junk gives nothing. Family parts also give typed salvage. Lock a part to keep it safe from bulk break-downs.\n\nWe left a spare {part}.",
		"todo": "Break down the spare {part} (or any spare)."},
	{"id": "ws_fabricate", "group": "WORKSHOP", "kind": "read", "mode": "workshop", "tab": "fabricate",
		"short": "Fabricate", "title": "WORKSHOP: FABRICATE",
		"explain": "FABRICATE builds fresh, perfect-condition parts from Scrap, or mods (attachments) for their sockets: switch between PARTS and MODS at the top. Some recipes need Research first, and blueprints you learn from boss parts add more.",
		"todo": "Press GOT IT."},
	{"id": "ws_salvage", "group": "WORKSHOP", "kind": "read", "mode": "workshop", "tab": "salvage",
		"short": "Salvage", "title": "WORKSHOP: SALVAGE",
		"explain": "Breaking down family parts gives that family's typed salvage (Ion Coils, Piston Rods...). SALVAGE spends it, plus Scrap, to build that family's parts. No research needed.",
		"todo": "Press GOT IT."},
	{"id": "ws_research", "group": "WORKSHOP", "kind": "read", "mode": "workshop", "tab": "research",
		"short": "Research", "title": "WORKSHOP: RESEARCH",
		"explain": "RESEARCH projects unlock Fabricate recipes. Finish a project's prerequisites to open its branch.",
		"todo": "Press GOT IT."},
	{"id": "ws_companion", "group": "WORKSHOP", "kind": "read", "mode": "workshop", "tab": "companion",
		"short": "Companion", "title": "WORKSHOP: COMPANION",
		"explain": "COMPANION programs your helper drone: switch it on, pick its frame and weapon, and give it IF / THEN rules (or load a preset) for how it acts in a raid. More rule chips cost Scrap.",
		"todo": "Press GOT IT."},
	# -------------------------------------------------------------- other tabs
	{"id": "paint", "group": "PAINT", "kind": "open", "mode": "paint",
		"short": "Paint", "title": "PAINT",
		"explain": "PAINT recolors your robot part by part. It's only looks, no stats. Saved loadouts remember their paint.",
		"todo": "Click PAINT.", "todo2": "Try a color if you like, then press GOT IT."},
	{"id": "inventory", "group": "INVENTORY", "kind": "open", "mode": "inventory",
		"short": "Inventory", "title": "INVENTORY",
		"explain": "INVENTORY shows your stash as a grid, like a backpack: every item takes space. Mount ATTACHMENTS (mods) into the sockets on your parts here, and double-click a chassis to open its cargo hold. In a raid, Tab opens your cargo bag; its size comes from your chassis.",
		"todo": "Click INVENTORY.", "todo2": "Look around, then press GOT IT."},
	{"id": "salvage", "group": "SALVAGE BAY", "kind": "open", "mode": "salvage",
		"short": "Salvage Bay", "title": "SALVAGE BAY",
		"explain": "SALVAGE BAY is your remote shop. Sell parts and valuables from here for 60% (Gearhead's on Vendor Row pays full price), see the locked crates in your VAULT, and craft the TOOLS that crack them.",
		"todo": "Click SALVAGE BAY.", "todo2": "Look around, then press GOT IT."},
	{"id": "gadgets", "group": "GADGETS", "kind": "open", "mode": "gadgets",
		"short": "Gadgets", "title": "GADGETS",
		"explain": "Gadgets are one-use tools on a 4-slot belt: repair nanites, smoke, snares, mines, sentries, decoys. Pick a belt slot, then buy (Credits), craft (Scrap) or load a gadget into it. In a run press 1-4, or F to use and Q to pick the next one. The belt is lost if your bot is destroyed, kept when you extract.",
		"todo": "Click GADGETS.", "todo2": "Look at your belt, then press GOT IT."},
	{"id": "pilot", "group": "PILOT", "kind": "open", "mode": "pilot",
		"short": "Pilot", "title": "PILOT",
		"explain": "PILOT is you, not the robot. Every run earns XP. Levels give points for NEURAL LINK perks (click a perk to read it, buy it with a point), unlock stations and the home lot, and tracked daily JOBS pay a bonus.",
		"todo": "Click PILOT.", "todo2": "Look around, then press GOT IT."},
	# --------------------------------------------------------------- deploy
	{"id": "link", "group": "LINK IN", "kind": "act", "mode": "build",
		"short": "First raid", "title": "LINK IN",
		"explain": "That's all you need for a first raid. Check the PRE-DEPLOY pills are green and LINK IN. Find loot, then reach an EXTRACT beacon. Short on parts or nerve? DEPLOY FREE JUNKYARD BOT risks nothing (half XP).\n\nMore of the mech bay opens after you come back.",
		"todo": "Press LINK IN and raid."},
]


static func _state() -> Dictionary:
	var s: Variant = HubState.flags.get(FLAG)
	if not (s is Dictionary):
		s = {"done": []}
		HubState.flags[FLAG] = s
	if not ((s as Dictionary).get("done") is Array):
		(s as Dictionary)["done"] = []
	if not ((s as Dictionary).get("practice") is Dictionary):
		(s as Dictionary)["practice"] = {}
	return s


static func ids() -> Array[String]:
	var out: Array[String] = []
	for m in MISSIONS:
		out.append(String(m["id"]))
	return out


static func count() -> int:
	return MISSIONS.size()


static func row(id: String) -> Dictionary:
	for m in MISSIONS:
		if String(m["id"]) == id:
			return m
	return {}


static func _field(id: String, key: String) -> String:
	return _fill(id, String(row(id).get(key, "")))


## Replaces {part} with the practice part's name for this mission.
static func _fill(id: String, text: String) -> String:
	if not text.contains("{part}"):
		return text
	var pid := String(practice(id).get("id", ""))
	return text.replace("{part}", PartDB.part_name(pid) if pid != "" else "practice part")


static func short(id: String) -> String:
	return _field(id, "short") if not row(id).is_empty() else id


static func title(id: String) -> String:
	return _field(id, "title") if not row(id).is_empty() else id


static func explain(id: String) -> String:
	return _field(id, "explain")


static func todo(id: String) -> String:
	return _field(id, "todo")


## The second instruction of an "open" mission, once its tab is open.
static func todo2(id: String) -> String:
	return _field(id, "todo2")


static func kind(id: String) -> String:
	return String(row(id).get("kind", "read"))


static func mode(id: String) -> String:
	return String(row(id).get("mode", ""))


static func workshop_tab(id: String) -> String:
	return String(row(id).get("tab", ""))


static func group(id: String) -> String:
	return String(row(id).get("group", ""))


## True when GOT IT finishes the mission (read missions, and act missions
## that allow it).
static func got_it_ok(id: String) -> bool:
	return kind(id) == "read" or bool(row(id).get("got_it", false))


static func number(id: String) -> int:
	return ids().find(id) + 1


## Tab groups in order ("START", "BUILD", "WORKSHOP", ...).
static func groups() -> Array[String]:
	var out: Array[String] = []
	for m in MISSIONS:
		var g := String(m["group"])
		if not out.has(g):
			out.append(g)
	return out


static func group_ids(g: String) -> Array[String]:
	var out: Array[String] = []
	for m in MISSIONS:
		if String(m["group"]) == g:
			out.append(String(m["id"]))
	return out


## The available missions of a tab group (see available()).
static func group_available_ids(g: String) -> Array[String]:
	var out: Array[String] = []
	for id in group_ids(g):
		if available(id):
			out.append(id)
	return out


static func group_done(g: String) -> int:
	var n := 0
	for id in group_ids(g):
		if is_done(id):
			n += 1
	return n


## One-time migration (reviewer, 12/19): the board grew from 10 to ~28 missions.
## A pilot who had already raided or cleared the old "link" step has seen
## training, so don't reopen it with the new missions.
static func _migrate_legacy() -> void:
	var st := _state()
	if bool(st.get("v2", false)):
		return
	st["v2"] = true
	if GameState.runs > 0 or (st["done"] as Array).has("link"):
		for i in ids():
			if not (st["done"] as Array).has(i):
				(st["done"] as Array).append(i)


static func is_done(id: String) -> bool:
	_migrate_legacy()
	if (_state()["done"] as Array).has(id):
		return true
	# A pilot who has already raided has linked in.
	if id == "link" and GameState.runs > 0:
		return true
	# A new career pilot who went straight to LINK IN skips the short first
	# session; don't bring it back after the raid (Onboarding).
	return id in CORE and GameState.runs > 0 and not Onboarding.everything_open()


## Marks a mission done, pays the reward once and saves. Returns true if new.
static func mark(id: String) -> bool:
	if not ids().has(id) or (_state()["done"] as Array).has(id):
		return false
	(_state()["done"] as Array).append(id)
	HubState.change("credits", REWARD, "training: " + id)
	HubState.save_game()
	return true


## True when the mission's tab is unlocked (Onboarding): a new career pilot
## meets the CORE missions first, the rest as each tab opens.
static func available(id: String) -> bool:
	return Onboarding.stage() >= Onboarding.mission_stage(id)


## Ids of the missions available now, in order.
static func available_ids() -> Array[String]:
	var out: Array[String] = []
	for id in ids():
		if available(id):
			out.append(id)
	return out


## How many missions are available now, and the 1-based place of one of them
## (for the "TRAINING 3 / 6" label).
static func shown_count() -> int:
	return available_ids().size()


static func shown_number(id: String) -> int:
	return available_ids().find(id) + 1


## True when every available mission is done (more may unlock with the next raid).
static func caught_up() -> bool:
	for id in available_ids():
		if not is_done(id):
			return false
	return true


## The mission to do now ("" when all available ones are done or training was skipped).
static func current() -> String:
	if skipped():
		return ""
	for id in ids():
		if available(id) and not is_done(id):
			return id
	return ""


static func done_count() -> int:
	var n := 0
	for id in ids():
		if is_done(id):
			n += 1
	return n


static func complete() -> bool:
	return done_count() == count()


static func skipped() -> bool:
	return bool(_state().get("skipped", false))


static func skip() -> void:
	_state()["skipped"] = true
	HubState.save_game()


## Brings training back (after a skip) without losing progress.
static func resume() -> void:
	_state()["skipped"] = false
	HubState.save_game()


static func collapsed() -> bool:
	return bool(_state().get("collapsed", false))


static func set_collapsed(c: bool) -> void:
	_state()["collapsed"] = c
	HubState.save_game()


# ------------------------------------------------------------ practice gear
## What prepare() handed out for a mission ({} = nothing yet).
static func practice(id: String) -> Dictionary:
	var p: Variant = (_state()["practice"] as Dictionary).get(id)
	return p if p is Dictionary else {}


## Hands out a mission's practice gear once and tops up Scrap / Credits so
## its action is affordable. Safe to call every time the mission starts.
## Returns the practice record.
static func prepare(id: String) -> Dictionary:
	var have := practice(id)
	if not have.is_empty():
		_top_up(id, have)
		return have
	var rec := {}
	match id:
		"budget":
			var b := budget_buster()
			if not b.is_empty():
				rec = {"id": b["id"], "slot": b["slot"], "uid": GameState.add_part(String(b["id"]))}
		"ws_repair":
			rec = _worn_part()
		"ws_fuse":
			rec = _fuse_kit()
		"ws_refine":
			rec = _refine_pick()
		"ws_breakdown":
			var sid := _spare_id()
			if sid != "":
				rec = {"id": sid, "uid": GameState.add_part(sid, 0.8)}
	if rec.is_empty():
		rec = {"none": true}
	(_state()["practice"] as Dictionary)[id] = rec
	_top_up(id, rec)
	GameState.save_game()
	HubState.save_game()
	return rec


## Gives just enough Scrap and Credits for the practice action.
static func _top_up(id: String, rec: Dictionary) -> void:
	var uid := String(rec.get("uid", ""))
	if uid == "" or GameState.get_instance(uid).is_empty():
		return
	var scrap := 0
	var cr := 0
	match id:
		"ws_repair":
			scrap = Workshop.repair_cost(uid)
			cr = Workshop.repair_credits(uid)
		"ws_fuse":
			scrap = Workshop.fuse_cost(uid)
			cr = Workshop.fuse_credits(uid)
		"ws_refine":
			scrap = Workshop.refine_cost(uid)
			cr = Workshop.refine_credits(uid)
	if GameState.scrap < scrap:
		GameState.scrap = scrap
	if HubState.credits < cr:
		HubState.change("credits", cr - HubState.credits, "training: practice " + id)


## A fittable, non-junk part that pushes the current build over its power
## budget when swapped in: {"id", "slot"} ({} if none does).
static func budget_buster() -> Dictionary:
	var lo: Dictionary = GameState.loadout.duplicate()
	var best := {}
	var best_over := 0.0
	var ids_sorted: Array = PartDB.parts.keys()
	ids_sorted.sort()
	for pid in ids_sorted:
		var p := PartDB.get_part(String(pid))
		if PartDB.is_junk(String(pid)) or PartDB.is_boss_only(String(pid)):
			continue
		if HomeBase.tier_block_reason(int(p.get("tier", 1))) != "":
			continue
		for slot in PartDB.SLOTS:
			if String(PartDB.SLOT_TYPES[slot]) != String(p.get("slot", "")):
				continue
			var trial := lo.duplicate()
			trial[slot] = String(pid)
			var inst: Dictionary = GameState.equipped_instances().duplicate()
			inst.erase(slot)
			var s := GameState.compute_stats(trial, inst)
			var over := float(s.get("power_draw", 0)) - float(s.get("power_output", 0))
			# Prefer the smallest overshoot: one part, clearly over.
			if over > 0.0 and (best.is_empty() or over < best_over):
				best = {"id": String(pid), "slot": slot}
				best_over = over
	return best


## True when the fitted build is over its power or weight budget.
static func over_budget() -> bool:
	var s := GameState.compute_stats(GameState.loadout, GameState.equipped_instances())
	if float(s.get("power_draw", 0)) > float(s.get("power_output", 0)):
		return true
	return float(s.get("capacity", 0)) > 0.0 and float(s.get("weight", 0)) > float(s.get("capacity", 0))


## Damaged, repairable part to practise on (an owned one if any).
static func _worn_part() -> Dictionary:
	for inst in GameState.inventory:
		if float(inst["condition"]) < 0.999 and Workshop.is_upgradable(inst) and not PartDB.is_junk(String(inst["id"])):
			return {"id": String(inst["id"]), "uid": String(inst["uid"]), "owned": true}
	var sid := _spare_id()
	return {} if sid == "" else {"id": sid, "uid": GameState.add_part(sid, 0.55)}


## Two copies of a fitted part's id, so that part can be fused.
static func _fuse_kit() -> Dictionary:
	for slot in ["weapon_l", "weapon_r", "legs", "chassis", "head", "core"]:
		var uid := String(GameState.equipped.get(slot, ""))
		if uid == "":
			continue
		var inst := GameState.get_instance(uid)
		if inst.is_empty() or not Workshop.is_upgradable(inst) or PartDB.is_junk(String(inst["id"])):
			continue
		var pid := String(inst["id"])
		var plan := Workshop.fuse_plan(uid)
		var added: Array = []
		var tries := 0
		while not bool(plan["ready"]) and tries < 2:
			added.append(GameState.add_part(pid))
			plan = Workshop.fuse_plan(uid)
			tries += 1
		return {"id": pid, "uid": uid, "added": added}
	return {}


## A part that can be refined (fitted ones first).
static func _refine_pick() -> Dictionary:
	for slot in ["weapon_l", "weapon_r", "legs", "chassis", "head", "core"]:
		var uid := String(GameState.equipped.get(slot, ""))
		if uid != "" and Workshop.can_refine(uid) and float(GameState.get_instance(uid)["condition"]) > 0.5:
			return {"id": String(GameState.get_instance(uid)["id"]), "uid": uid}
	for inst in GameState.inventory:
		var uid := String(inst["uid"])
		if Workshop.can_refine(uid) and float(inst["condition"]) > 0.5:
			return {"id": String(inst["id"]), "uid": uid}
	return {}


## A cheap starter weapon id for practice copies.
static func _spare_id() -> String:
	for pid in [String(PartDB.starter_loadout.get("weapon_l", "")), "scrap_rifle", String(PartDB.starter_loadout.get("weapon_r", ""))]:
		if pid != "" and PartDB.parts.has(pid):
			return pid
	return ""


## Snapshot of the stash used to notice workshop actions.
static func stash_snapshot() -> Dictionary:
	var stars := 0
	var refine := 0
	var cond := 0.0
	for inst in GameState.inventory:
		stars += int(inst.get("stars", 0))
		refine += int(inst.get("refine", 0))
		cond += float(inst.get("condition", 1.0))
	return {"stars": stars, "refine": refine, "cond": cond, "parts": GameState.inventory.size(), "scrap": GameState.scrap}
