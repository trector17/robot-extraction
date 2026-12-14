class_name BayData
extends RefCounted
## Tuning and small rules for the public Pilot Bay (data/home/pilot_bay.json):
## crate counter fees, pod counts, loudspeaker lines and the home-base
## advert board text. Static so tests can call it without the hub.

const DATA_PATH := "res://data/home/pilot_bay.json"

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(DATA_PATH, FileAccess.READ)
		var d: Variant = JSON.parse_string(f.get_as_text()) if f else null
		_data = d if d is Dictionary else {}
	return _data


static func pods() -> int:
	return int(data().get("pods", 8))


static func busy_pods() -> int:
	return int(data().get("busy_pods", 4))


static func pod_swap_seconds() -> float:
	return float(data().get("pod_swap_seconds", 35.0))


static func announce_seconds() -> float:
	return float(data().get("announce_seconds", 26.0))


static func announcements() -> Array:
	return data().get("announcements", [])


static func counter_max_tier() -> int:
	return int(data().get("counter_max_tier", 3))


## Credits the counter charges to crack a crate of `tier` (-1: won't open it).
static func crate_fee(tier: int) -> int:
	if tier > counter_max_tier():
		return -1
	var fees: Dictionary = data().get("crate_fee", {})
	return int(fees.get(str(tier), -1))


## The pilot's own tool that fits a `tier` crate ("" = none): the clerk
## uses it (spending a charge) for the cheaper own_tool_fee.
static func own_tool(tier: int) -> String:
	return LootVault.best_tool_for(tier)


## The bench fee when the clerk uses your own tool (-1: won't open it).
static func own_tool_fee(tier: int) -> int:
	if tier > counter_max_tier():
		return -1
	var fees: Dictionary = data().get("own_tool_fee", {})
	return int(fees.get(str(tier), crate_fee(tier)))


## What cracking a `tier` crate costs right now: the own-tool fee when you
## carry a fitting tool, else the clerk's tool fee (-1: won't open it).
static func counter_fee(tier: int) -> int:
	return own_tool_fee(tier) if own_tool(tier) != "" else crate_fee(tier)


## The pilot level the first home Robot Assembly needs.
static func assembly_level() -> int:
	return int(HomeBase.level_def("assembly", 1).get("level", HomeBase.unlock_level()))


static func frame_plaque() -> String:
	return "PUBLIC FRAME - fits tier 1-%d parts" % HomeBase.bay_max_tier()


## Playtest 1 (HUB-8): Mk I only adds one tier; say so instead of "higher
## tiers", e.g. "Tier 3: home Assembly Mk I (Lv 5) · 4+: upgrade it".
static func frame_plaque_sub() -> String:
	var first := HomeBase.level_def("assembly", 1)
	var t := int(first.get("max_tier", HomeBase.bay_max_tier() + 1))
	var mark := String(first.get("name", "Mk I"))
	var line := "Tier %d: home Assembly %s (Lv %d)" % [t, mark, assembly_level()]
	if HomeBase.max_station_level("assembly") > 1 and t < PartDB.TIER_NAMES.size() - 1:
		line += " · %d+: upgrade it" % (t + 1)
	return line


## Lines on the home-base advert board near the exit.
static func board_lines() -> Dictionary:
	var lv := Progression.level()
	var need := HomeBase.unlock_level()
	var out := {
		"title": "YOUR OWN HOME BASE",
		"level": "PILOT LEVEL %d / %d" % [mini(lv, need), need],
		"ratio": clampf(float(lv) / maxf(1.0, float(need)), 0.0, 1.0),
		"cost": "HOME LOT  %s" % HomeBase.cost_text(HomeBase.lot_cost()),
		"where": "Buy at the HOME PIPE kiosk on the Plaza",
		"status": "",
	}
	if HomeBase.is_unlocked():
		out["status"] = "YOU OWN A HOME BASE - ride the HOME PIPE"
		out["ratio"] = 1.0
	elif lv >= need:
		out["status"] = "READY! You can buy a lot now"
	else:
		out["status"] = "%d more level%s to go" % [need - lv, "" if need - lv == 1 else "s"]
	return out


## Perks shown on the board (from home_base.json, so numbers stay in sync).
static func board_perks() -> Array[String]:
	var mk1 := HomeBase.level_def("assembly", 1)
	var out: Array[String] = []
	out.append("Robot Assembly %s: fit tier %d parts" % [String(mk1.get("name", "Mk I")), int(mk1.get("max_tier", 3))])
	out.append("Your own link rig and robot lineup")
	out.append("Workbench: open crates with your own tools, no fee")
	out.append("Bunk, recycler, repair dock and more")
	return out


# ------------------------------------------------------------- crates
## "" if the counter can crack vault crate `index` now, else the reason
## (said by the clerk).
static func crate_block_reason(index: int) -> String:
	if index < 0 or index >= LootVault.vault.size():
		return "That shelf slot is empty."
	var tier := int(LootVault.vault[index].get("tier", 1))
	var fee := counter_fee(tier)
	if fee < 0:
		return "A tier %d crate? Not with my tools. Take it to a home Workbench." % tier
	if HubState.credits < fee:
		return "That's %d Credits to crack, pilot. You're short." % fee
	return ""


## Charges the fee and cracks vault crate `index`. If you own a tool that
## fits, the clerk uses it (one charge, own_tool_fee); otherwise she uses
## her own (crate_fee, your tools untouched). Tools that drop from the crate
## are yours. Returns LootVault.open_crate's result plus "fee" and "own".
static func open_crate_for_fee(index: int, rng: RandomNumberGenerator = null) -> Dictionary:
	var why := crate_block_reason(index)
	if why != "":
		return {"ok": false, "msg": why}
	var tier := int(LootVault.vault[index].get("tier", 1))
	var fee := counter_fee(tier)
	var mine := own_tool(tier)
	var r: Dictionary
	if mine != "":
		# Your tool, her bench: one of your charges is spent.
		r = LootVault.open_crate(index, rng, mine)
	else:
		# Her tool: none of the pilot's charges are spent.
		r = LootVault.open_crate(index, rng, LootVault.tool_needed_for(tier), true)
	if not bool(r.get("ok", false)):
		return r
	HubState.change("credits", -fee, "bay_crate_fee")
	HubState.bump_stat("bay_crates_cracked")
	r["fee"] = fee
	r["own"] = mine != ""
	r["msg"] = ("Bench fee %d Cr (your %s). %s" % [fee, Loot.item_name(mine), String(r.get("msg", ""))]) if mine != "" else ("Counter fee %d Cr. %s" % [fee, String(r.get("msg", ""))])
	return r
