extends Node
## Locked-room loot balance (Tyler 12/18: rooms "drop multiple items of the
## rarity of the key that opened it"). LockedRoom.roll_room +
## data/loot/room_balance.json. Includes a small headless sim that prints
## expected gear at the room tier per opening, old rolls vs new.
##
## Run headless:  godot --headless --path . res://tests/loot_room_nerf_test.tscn

const OPENINGS := 3000
const CONTAINERS := 3   # ordinary containers per sealed building (plus the chest)

var failures: int = 0
var checks: int = 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


## One room opening. Returns {top, gear, scrap, max_top}.
func _open(p_tier: int, rng: RandomNumberGenerator, new_rules: bool) -> Dictionary:
	var types: Dictionary = Loot.section("rooms").get("types", {})
	var def: Dictionary = types.get(str(p_tier), {})
	var table := String(def.get("table", "room_t%d" % p_tier))
	var chest := String(def.get("chest", "room_chest_t%d" % p_tier))
	var all: Array = []
	for i in CONTAINERS + 1:
		var is_chest := i == 0
		var tid := chest if is_chest else table
		if new_rules:
			all.append_array(LockedRoom.roll_room(tid, rng, "rustfield", "red", p_tier, is_chest))
		else:
			all.append_array(Loot.roll(tid, rng, "rustfield", "red", p_tier))
	var top := 0
	var gear := 0
	var scrap := 0
	for d in all:
		var gt := LockedRoom.gear_tier(d)
		if gt >= 0:
			gear += 1
			if gt >= p_tier:
				top += 1
		if String(d.get("kind", "")) == "scrap":
			scrap += int(d["amount"])
	return {"top": top, "gear": gear, "scrap": scrap}


func _run() -> void:
	print("== Locked-room loot balance test ==")
	Loot.reload()
	var c := LockedRoom.balance_cfg()
	check(not c.is_empty() and bool(c.get("enabled", false)), "room_balance config loads from data/loot/room_balance.json")
	check(is_equal_approx(LockedRoom.top_chance(1), float(c.get("top_chance_min", 0.6))), "tier-1 room chest keeps its top piece at top_chance_min")
	check(is_equal_approx(LockedRoom.top_chance(Loot.tier_count() - 1), float(c.get("top_chance_max", 1.0))), "top-tier room chest always keeps its one top piece")
	check(LockedRoom.container_cap(4) == 4 - int(c.get("container_cap_drop", 2)), "room containers roll below the room tier (cap - drop)")
	check(LockedRoom.container_cap(1) >= 1, "container cap never drops under the minimum")

	# limit_top unit: three top parts in, at most one out, the rest demoted.
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var pid := Loot.pick_part(3, rng, "weapon")
	var drops: Array = [{"kind": "scrap", "amount": 10}]
	for i in 3:
		drops.append({"kind": "part", "instance": Loot.make_instance(Loot.pick_part(3, rng), rng)})
	var lim := LockedRoom.limit_top(drops, 3, 1.0, rng, 2.0)
	var tops := 0
	var parts := 0
	var scrap_amt := 0
	for d in lim:
		if LockedRoom.gear_tier(d) >= 3:
			tops += 1
		if String(d["kind"]) == "part":
			parts += 1
		if String(d["kind"]) == "scrap":
			scrap_amt = int(d["amount"])
	check(tops == 1 and parts == 3, "limit_top keeps one room-tier part and demotes the other two (%d top, %d parts)" % [tops, parts])
	check(scrap_amt == 20, "room scrap is multiplied (10 x 2 = %d)" % scrap_amt)
	var lim0 := LockedRoom.limit_top(drops, 3, 0.0, rng)
	check(lim0.all(func(d: Dictionary) -> bool: return LockedRoom.gear_tier(d) < 3), "with no keep chance nothing at the room tier survives")
	check(pid != "", "weapon parts exist at tier 3")

	# The sim: expected room-tier gear per opening, old vs new.
	print("")
	print("  Room opening sim (%d openings per tier, chest + %d containers, Rustfield red)" % [OPENINGS, CONTAINERS])
	print("  tier | room-tier gear / opening  old -> new | max new | all gear old -> new | scrap old -> new")
	var types: Dictionary = Loot.section("rooms").get("types", {})
	for t in range(1, types.size() + 1):
		var sums := {"old_top": 0.0, "new_top": 0.0, "old_gear": 0.0, "new_gear": 0.0, "old_scrap": 0.0, "new_scrap": 0.0}
		var max_new := 0
		var r1 := RandomNumberGenerator.new()
		r1.seed = 1000 + t
		var r2 := RandomNumberGenerator.new()
		r2.seed = 2000 + t
		for i in OPENINGS:
			var o := _open(t, r1, false)
			var n := _open(t, r2, true)
			sums["old_top"] += o["top"]
			sums["new_top"] += n["top"]
			sums["old_gear"] += o["gear"]
			sums["new_gear"] += n["gear"]
			sums["old_scrap"] += o["scrap"]
			sums["new_scrap"] += n["scrap"]
			max_new = maxi(max_new, int(n["top"]))
		for k in sums:
			sums[k] /= float(OPENINGS)
		print("  T%d   | %5.2f -> %4.2f                       | %d       | %5.2f -> %4.2f        | %5.1f -> %5.1f" % [t,
			sums["old_top"], sums["new_top"], max_new, sums["old_gear"], sums["new_gear"], sums["old_scrap"], sums["new_scrap"]])
		if t < int(c.get("limit_from_tier", 2)):
			check(sums["new_gear"] <= sums["old_gear"], "T%d (Scrap-tier) room: fewer rolls (%.2f -> %.2f gear)" % [t, sums["old_gear"], sums["new_gear"]])
			continue
		check(max_new <= 1, "T%d room: never more than ONE gear piece at the room tier per opening" % t)
		check(sums["new_top"] <= LockedRoom.top_chance(t) + 0.05, "T%d room: room-tier gear per opening ~ chest keep chance (%.2f)" % [t, sums["new_top"]])
		if t >= 2:
			check(sums["old_top"] > sums["new_top"], "T%d room: fewer room-tier pieces than before (%.2f -> %.2f)" % [t, sums["old_top"], sums["new_top"]])
		check(sums["new_scrap"] >= sums["old_scrap"], "T%d room: scrap stays generous (%.1f -> %.1f)" % [t, sums["old_scrap"], sums["new_scrap"]])
		check(sums["new_gear"] >= 1.0, "T%d room: still a haul (%.2f gear pieces per opening)" % [t, sums["new_gear"]])
	print("")
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
