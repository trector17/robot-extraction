extends Node
## Ring calibration tool (not a CI suite: the file name has no _test).
## Rates every Ranked Ring rival from real ArenaSim fights, writes
## data/hub/arena_ratings.json, then prints an economy check: the free
## starter build climbing the ladder for 200 matchmade ranked fights.
##
## Run:  godot --headless --path . res://tests/arena_calibrate.tscn
## (add -- --check to only report, without writing the ratings file)

const Arena := preload("res://scripts/hub/modules/arena.gd")
const FARM_FIGHTS := 200


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var check_only := OS.get_cmdline_user_args().has("--check")
	var pool := ArenaRivals.generate_pool(Arena.POOL_SEED)
	var blds := ArenaCalibration.builds(pool)
	var t0 := Time.get_ticks_msec()
	var cal := ArenaCalibration.compute(blds)
	print("calibrated %d builds in %.1f s" % [blds.size(), (Time.get_ticks_msec() - t0) / 1000.0])
	if not check_only:
		ArenaCalibration.save_shipped(cal)
		print("wrote ", ArenaCalibration.SHIPPED_PATH)
	var elo: Dictionary = cal["elo"]
	var rows: Array = []
	for r in pool:
		rows.append([int(elo[r["id"]]), r])
	rows.sort_custom(func(x: Array, y: Array) -> bool: return int(x[0]) > int(y[0]))
	print("starter build: %d" % int(elo[ArenaCalibration.STARTER_ID]))
	for row in rows:
		var r: Dictionary = row[1]
		print("%5d  %-20s %-7s %s%s" % [int(row[0]), r["name"], r["cls"], ArenaRivals.build_summary(r["loadout"]), "  [CHAMPION]" if r.get("champion", false) else ""])
	for r in pool:
		r["elo"] = int(elo[r["id"]])
	_farm(pool, cal)
	get_tree().quit()


## Starter build, matchmade like the terminal does, 200 fights in a row.
func _farm(pool: Array, cal: Dictionary) -> void:
	var lo: Dictionary = PartDB.starter_loadout.duplicate()
	var cls := ArenaRivals.weight_class(lo)
	var p_elo := ArenaRivals.START_ELO
	var wins := 0
	var net := 0
	var champ_w := 0
	var champ_n := 0
	var odds_err := 0.0
	var fame := 0  # Ring wins only: the division caps and champions follow it
	for k in FARM_FIGHTS:
		var rk := FameRank.rank(fame)
		var opp := ArenaRivals.pick_opponent(pool, cls, p_elo, k, lo, bool(FameRank.info(rk).get("champions", false)), FameRank.rival_max_tier(rk))
		var r: Dictionary = pool[opp]
		var res := ArenaSim.simulate(lo, r["loadout"], 7000 + k * 13, {"inst_b": r.get("insts", {})})
		var won := int(res["winner"]) == 0
		var p := ArenaCalibration.matchup(cal, ArenaCalibration.STARTER_ID, String(r["id"]), p_elo, float(r["elo"]))
		odds_err += absf(p - (1.0 if won else 0.0))
		net -= Arena.ENTRY_FEE
		net -= Arena.repair_cost(float(res["taken"][0]))
		if won:
			wins += 1
			net += Arena.WIN_CREDITS
			fame += Arena.WIN_FAME
		if r.get("champion", false):
			champ_n += 1
			champ_w += 1 if won else 0
		var e := ArenaRivals.elo_update(p_elo, int(r["elo"]), 1.0 if won else 0.0)
		p_elo = e[0]
		r["elo"] = e[1]
	print("FARM starter x%d: win %.0f%%  net %+d Cr (%+.1f per fight)  final Elo %d  vs champions %d/%d  mean |p - outcome| %.2f  Ring Fame %d (%s)" % [
		FARM_FIGHTS, 100.0 * wins / FARM_FIGHTS, net, float(net) / FARM_FIGHTS, p_elo, champ_w, champ_n, odds_err / FARM_FIGHTS, fame, FameRank.division(FameRank.rank(fame))])
