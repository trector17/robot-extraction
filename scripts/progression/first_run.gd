class_name FirstRun
extends RefCounted
## The guided first run (C22, playtest M-12 / N1): a short chain of
## objectives that teaches the loop to a new pilot, then a permanent
## "Next unlock" line.
##
##   link -> loot -> extract -> crack -> sell -> home
##
## Shown in the world, never in a popup: the FIRST SHIFT duty board and a
## holo-marker in the Pilot Bay, and PA lines (scripts/hub/modules/
## first_run.gd); in a run, one line on the HUD (scripts/ui/hud.gd).
##
## Progress is saved in HubState.flags["first_run"] ({"done": [ids]}).
## Most steps are also read from counters that already exist (runs,
## extracts, crates_opened, parts_sold, home lot), so older saves pick up
## where they are. Only "loot" needs its own mark (set by the HUD the first
## time the cargo holds anything). Owning a home lot completes the chain.

const STEPS: Array[String] = ["link", "loot", "extract", "crack", "sell", "home"]
const FLAG := "first_run"

## Short checklist names (board rows).
const SHORT := {
	"link": "Build your bot, then link in",
	"loot": "Loot a wreck or container",
	"extract": "Extract with your haul",
	"crack": "Crack a crate at the counter",
	"sell": "Sell a part at Gearhead's",
	"home": "Lv %d: buy a home lot",
}

## Tag over a pod once the pilot has already built: just go raid again.
const TAG_RAID := "LINK IN HERE"

## Holo-marker tags over the place to go.
const TAGS := {
	"link": "MECH BAY: SIT HERE",
	"crack": "CRACK CRATES HERE",
	"sell": "SELL PARTS HERE",
	"home": "BUY A HOME LOT",
}


static func _state() -> Dictionary:
	var s: Variant = HubState.flags.get(FLAG)
	if not (s is Dictionary):
		s = {"done": []}
		HubState.flags[FLAG] = s
	if not ((s as Dictionary).get("done") is Array):
		(s as Dictionary)["done"] = []
	return s


static func is_marked(id: String) -> bool:
	return (_state()["done"] as Array).has(id)


## Records a step as done (saved). Returns true if it was new.
static func mark(id: String) -> bool:
	if not STEPS.has(id) or is_marked(id):
		return false
	(_state()["done"] as Array).append(id)
	HubState.save_game()
	return true


## Saves every step the counters already show as done (so the marks stay
## even if a counter is reset). Returns the ids newly marked.
static func sync() -> Array[String]:
	var out: Array[String] = []
	for id in STEPS:
		if not is_marked(id) and is_done(id):
			(_state()["done"] as Array).append(id)
			out.append(id)
	if not out.is_empty():
		HubState.save_game()
	return out


static func _sold() -> int:
	var s := HubState.stats
	return int(s.get("parts_sold", 0)) + int(s.get("valuables_sold", 0)) + int(s.get("collectibles_sold", 0))


## What the existing counters say about a step.
static func _derived(id: String) -> bool:
	match id:
		"link":
			return GameState.runs > 0 or GameState.in_run()
		"extract":
			return GameState.extracts > 0
		"crack":
			return int(HubState.stats.get("crates_opened", 0)) > 0
		"sell":
			return _sold() > 0
		"home":
			return HomeBase.is_unlocked()
	return false


static func is_done(id: String) -> bool:
	if is_marked(id) or _derived(id) or _derived("home"):
		return true
	# Run steps follow from each other: an extraction means you linked in
	# and (as far as the chain cares) looted.
	if id == "link":
		return is_done("loot")
	if id == "loot":
		return is_done("extract")
	return false


## True once the pilot carries anything picked up this run: parts, scrap, a
## crate, attachments, or valuables/components (which go to
## LootVault.run_items, not the cargo arrays). The HUD marks "loot" on it.
static func has_looted(player: PlayerRobot) -> bool:
	if player == null:
		return false
	return not player.cargo_parts.is_empty() or player.cargo_scrap > 0 or player.carried_crate != null \
			or not player.cargo_attachments.is_empty() or not LootVault.run_items.is_empty()


## The step to do now ("" once the chain is complete).
static func current() -> String:
	for id in STEPS:
		if not is_done(id):
			return id
	return ""


static func complete() -> bool:
	return current() == ""


static func done_count() -> int:
	var n := 0
	for id in STEPS:
		if is_done(id):
			n += 1
	return n


static func step_number(id: String) -> int:
	return STEPS.find(id) + 1


static func short(id: String) -> String:
	var s := String(SHORT.get(id, id))
	return s % HomeBase.unlock_level() if s.contains("%d") else s


static func tag(id: String) -> String:
	if id == "crack" and LootVault.vault.is_empty():
		return TAG_RAID   # no crate yet: go and haul one
	if id == "home" and Progression.level() < HomeBase.unlock_level():
		return TAG_RAID   # level up first
	return String(TAGS.get(id, TAG_RAID))


## Where the holo-marker points for a step: "pod", "counter", "gearhead",
## "kiosk".
static func target(id: String) -> String:
	match id:
		"crack":
			return "counter" if not LootVault.vault.is_empty() else "pod"
		"sell":
			return "gearhead"
		"home":
			return "kiosk" if Progression.level() >= HomeBase.unlock_level() else "pod"
	return "pod"


## The first-session route a brand-new pilot follows, shown above the hub as
## "1 MECH BAY > 2 BUILD > 3 DEPLOY" while the step is "link". The pod opens
## the mech bay; the training there walks through build and LINK IN.
const ROUTE: Array[String] = ["MECH BAY", "BUILD", "DEPLOY"]


## The line on the always-visible goal strip for a step ("" = nothing to show).
static func goal_text(id: String) -> String:
	if id == "":
		return ""
	return hub_text(id)


## The full instruction for the hub (board, PA).
static func hub_text(id: String) -> String:
	match id:
		"link":
			return "Sit in the glowing LINK POD on the south wall. It opens the MECH BAY: check your robot, then press LINK IN."
		"loot":
			return "Link in and loot: walk up to a wreck or container and press E."
		"extract":
			return "Link in, grab salvage, then hold at a green EXTRACT beacon."
		"crack":
			if LootVault.vault.is_empty():
				return "Haul a locked crate out of a run, then crack it at the CRATE COUNTER."
			return "Crack your crate at the CRATE COUNTER on the north wall."
		"sell":
			return "Sell a spare part at GEARHEAD'S SALVAGE on Vendor Row."
		"home":
			var lv := Progression.level()
			if lv < HomeBase.unlock_level():
				return "Reach pilot Lv %d (Lv %d now): raid, extract, sell. Then buy a home lot." % [HomeBase.unlock_level(), lv]
			return "Buy a home lot at the HOME PIPE kiosk on the Plaza (%s)." % HomeBase.cost_text(HomeBase.lot_cost())
	return ""


## The PA line for a step.
static func pa_line(id: String) -> String:
	var who := String(HubState.profile.get("callsign", "pilot"))
	match id:
		"link":
			return "%s, your robot is waiting in the mech bay. Sit in the pod under the cyan marker, check your build, then LINK IN." % who
		"loot", "extract":
			return "%s, back to a pod. Bring salvage home: extract at a green beacon." % who
		"crack":
			return "%s, the crate counter is open. North wall." % who if not LootVault.vault.is_empty() else "%s, haul a locked crate home and the counter will crack it." % who
		"sell":
			return "%s, Gearhead's buys spare parts. Out the roller door, follow the amber floor line to Vendor Row." % who
		"home":
			return "%s, home lots open at pilot level %d. Kiosk by the Plaza pipe." % [who, HomeBase.unlock_level()]
	return ""


## The in-run HUD line (one line, may wrap).
static func run_text(id: String) -> String:
	var n := "FIRST SHIFT %d/%d · " % [step_number(id), STEPS.size()]
	match id:
		"link", "loot":
			return n + "Loot: walk up to a wreck or container, press E"
		"extract":
			return n + "Extract: hold at a green EXTRACT beacon to bank it"
		"crack":
			return n + "Bring a locked crate home: the Pilot Bay counter cracks it"
		"sell":
			return n + "Back at the hub: sell a spare part at Gearhead's"
		"home":
			return n + "Pilot Lv %d, then a home lot (Lv %d now)" % [HomeBase.unlock_level(), Progression.level()]
	return "NEXT UNLOCK · " + next_unlock()


## The nearest thing still to unlock, as one line ("Smelter Row map: 1 more
## extraction"). Always says something.
static func next_unlock() -> String:
	var maps: Array = MapDB.map_ids().duplicate()
	maps.sort_custom(func(a: Variant, b: Variant) -> bool:
		return int(MapDB.get_map(String(a)).get("unlock_extracts", 0)) < int(MapDB.get_map(String(b)).get("unlock_extracts", 0)))
	for m in maps:
		if not GameState.map_unlocked(String(m)):
			var left := int(MapDB.get_map(String(m)).get("unlock_extracts", 0)) - GameState.extracts
			if left <= 0:  # extractions done; a Fame rank still gates it (C42)
				return "%s map: %s" % [String(MapDB.get_map(String(m)).get("name", m)), MapAccess.lock_text(String(m)).trim_prefix("Locked: ")]
			return "%s map: %d more extraction%s" % [String(MapDB.get_map(String(m)).get("name", m)), left, "" if left == 1 else "s"]
	var lv := Progression.level()
	if not HomeBase.is_unlocked():
		return "Home lot at pilot Lv %d (Lv %d now)" % [HomeBase.unlock_level(), lv]
	# C43: stations, paint, titles and bonus perk points share one track.
	var nxt := LevelRewards.upcoming(lv, 1)
	if not nxt.is_empty():
		return "%s at pilot Lv %d (Lv %d now)" % [String(nxt[0]["name"]), int(nxt[0]["level"]), lv]
	if FameRank.to_next() > 0:
		var r := FameRank.rank() + 1
		return "%s rank in %d Fame: %s" % [FameRank.rank_name(r), FameRank.to_next(), String(FameRank.info(r).get("perk", ""))]
	return "Everything is open. Go make a name."
