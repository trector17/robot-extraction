class_name Training
extends RefCounted
## Mech bay training missions: a short chain that explains what the game is
## for, how to build a robot, and what every mech bay tab does (BUILD,
## WORKSHOP, PAINT, INVENTORY, SALVAGE BAY, GADGETS, PILOT), ending with
## LINK IN.
##
## Shown by the foreman's headset comms card in the mech bay
## (scripts/garage/training_coach.gd, which also detects each action) and as
## a column on the Pilot Bay FIRST SHIFT board
## (scripts/hub/modules/training_board.gd). No popups.
##
## Saved in HubState.flags["training"] = {"done": [ids], "skipped": bool,
## "collapsed": bool}. Each finished mission pays REWARD Credits once.

const FLAG := "training"
const REWARD := 25

## [id, short board name, card title, what it is, what to do now]
const MISSIONS := [
	["purpose", "Why you're here", "WHY YOU'RE HERE",
		"You are a pilot. Your headset links you to a robot out in the scrapyard. Build a bot here, LINK IN, rip parts off wrecks and enemy bots, then reach an EXTRACT beacon alive. Extract and you keep everything. Get destroyed and you lose what you carried and fitted. Better parts, harder yards, better loot.",
		"Press GOT IT to start training."],
	["slot", "BUILD: the slots", "BUILD: YOUR ROBOT",
		"BUILD is your robot, one row per slot: CHASSIS (armor and cargo space), HEAD (aim and scanner), LOCOMOTION (speed and weight limit), LEFT and RIGHT ARM (weapons), CORE (power and a special ability) and AI CHIP (combat perks).",
		"Click any build slot on the left."],
	["fit", "BUILD: fit a part", "FIT A PART",
		"The STASH on the right is every part you own. With a slot picked it only lists parts that fit it. Watch BUDGETS: weight must stay under the legs' limit, and the core must power every part.",
		"Click a stash part (or drag it onto a slot) to fit it."],
	["gadgets", "GADGETS: the belt", "GADGETS",
		"Gadgets are one-use tools on a 4-slot belt: repair nanites, smoke, snares, mines, sentries, decoys. In a run press 1-4, or F to use and Q to pick the next one. The belt is lost if your bot is destroyed, kept when you extract.",
		"Open GADGETS, look at your belt, then close it (Esc)."],
	["inventory", "INVENTORY: grid + mods", "INVENTORY",
		"INVENTORY shows your stash as a grid, like a backpack: every item takes space. Here you also mount ATTACHMENTS (mods) into the sockets on your parts. In a run, Tab opens your cargo bag. Its size comes from your chassis.",
		"Open INVENTORY, then close it."],
	["workshop", "WORKSHOP: upgrade parts", "WORKSHOP",
		"WORKSHOP spends Scrap on your parts: REPAIR worn parts, FUSE 3 copies into a starred one, REFINE a tier up, BREAK DOWN spares into Scrap, FABRICATE new parts, RESEARCH new recipes. COMPANION programs your helper drone.",
		"Click WORKSHOP and look through its tabs."],
	["salvage", "SALVAGE BAY: sell + crates", "SALVAGE BAY",
		"SALVAGE BAY is your remote shop. Sell parts and valuables from here for 60% (Gearhead's on Vendor Row pays full price), see the locked crates in your VAULT, and craft the TOOLS that crack them.",
		"Open SALVAGE BAY, then close it."],
	["paint", "PAINT: colors", "PAINT",
		"PAINT recolors your robot, part by part. It's only looks, no stats.",
		"Click PAINT."],
	["pilot", "PILOT: level + perks", "PILOT",
		"PILOT is you, not the robot. Every run earns XP. Levels give points for NEURAL LINK perks, unlock stations and the home lot, and daily JOBS pay a bonus.",
		"Open PILOT, then close it."],
	["link", "LINK IN: first raid", "LINK IN",
		"Ready. The DEPLOY MAP under the stash picks where you drop. The PRE-DEPLOY pills must be green. Short on parts or nerve? DEPLOY FREE JUNKYARD BOT risks nothing (half XP).",
		"Press LINK IN and raid."],
]


static func _state() -> Dictionary:
	var s: Variant = HubState.flags.get(FLAG)
	if not (s is Dictionary):
		s = {"done": []}
		HubState.flags[FLAG] = s
	if not ((s as Dictionary).get("done") is Array):
		(s as Dictionary)["done"] = []
	return s


static func ids() -> Array[String]:
	var out: Array[String] = []
	for m in MISSIONS:
		out.append(String(m[0]))
	return out


static func count() -> int:
	return MISSIONS.size()


static func _row(id: String) -> Array:
	for m in MISSIONS:
		if String(m[0]) == id:
			return m
	return []


static func short(id: String) -> String:
	var r := _row(id)
	return String(r[1]) if not r.is_empty() else id


static func title(id: String) -> String:
	var r := _row(id)
	return String(r[2]) if not r.is_empty() else id


static func explain(id: String) -> String:
	var r := _row(id)
	return String(r[3]) if not r.is_empty() else ""


static func todo(id: String) -> String:
	var r := _row(id)
	return String(r[4]) if not r.is_empty() else ""


static func number(id: String) -> int:
	return ids().find(id) + 1


static func is_done(id: String) -> bool:
	if (_state()["done"] as Array).has(id):
		return true
	# A pilot who has already raided has linked in.
	return id == "link" and GameState.runs > 0


## Marks a mission done, pays the reward once and saves. Returns true if new.
static func mark(id: String) -> bool:
	if not ids().has(id) or (_state()["done"] as Array).has(id):
		return false
	(_state()["done"] as Array).append(id)
	HubState.change("credits", REWARD, "training: " + id)
	HubState.save_game()
	return true


## The mission to do now ("" when all are done or training was skipped).
static func current() -> String:
	if skipped():
		return ""
	for id in ids():
		if not is_done(id):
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
