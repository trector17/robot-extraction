extends Node
## Enemy balance sim (a tool, not a pass/fail suite; the real checks live in
## tests/enemy_scaling_test.gd). Prints, for each map and zone, what the
## roster really spawns as (gear, health_mult / damage_mult from
## data/maps.json x data/mechanics/enemy_scaling.json) and how a player build
## of the map's recommended rating fares against it on paper.
##
##   godot --headless --path . res://tests/enemy_balance_sim.tscn -- --maps=the_underworks,moon_breakers --n=12
##
## K = (player HP / enemy DPS) / (enemy HP / player DPS): above 1 the player
## wins a perfect duel. Bosses count their energy shield and re-shields as HP.
## Targets (AGENTS.md / Tyler 12/22 "enemy strength gives no reason to bring a
## better build"), for a build AT the map's recommended rating:
##   grunt  K 2.5 to 6   wins taking some damage, loses when careless or against a squad
##   elite  K 1.0 to 2.5 a real fight; a careless player loses
##   boss   K 0.4 to 1.0 needs better gear or good play; K >= 1.2 once the build is 7+ rating higher
## The rating-to-K curve is interpolated between the best-per-slot builds of
## tier 1..6 (the "tier" columns).

const DW := preload("res://scripts/deploy/deploy_world.gd")
const BOSS_SHIELD_HP_FRAC := 1.0 + 0.3 + 2.0 * 0.2  # shield + two re-shields (enemy_scaling.json boss)

var args := {}


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	_run.call_deferred()


# ------------------------------------------------------------ player builds
static func _parts(slot: String, tier: int) -> Array:
	var out := []
	for id in PartDB.parts:
		var p: Dictionary = PartDB.parts[id]
		if String(p.get("slot")) == slot and int(p.get("tier", 0)) == tier and not bool(p.get("junk", false)):
			out.append(p)
	return out


static func _best(slot: String, tier: int, key: String) -> String:
	var bid := ""
	var bv := -1.0
	for p in _parts(slot, tier):
		var v := float(p.get(key, 0.0))
		if v > bv:
			bv = v
			bid = String(p["id"])
	return bid


static func _dps(p: Dictionary) -> float:
	return float(p.get("damage", 0)) * float(p.get("fire_rate", 1.0)) * float(p.get("pellets", 1))


## Best part per slot of a tier (the strongest build a player can field at it).
static func build_tier(t: int) -> Dictionary:
	var lo := {}
	lo["chassis"] = _best("chassis", t, "health")
	lo["head"] = _best("head", t, "health")
	lo["legs"] = _best("legs", t, "speed")
	lo["core"] = _best("core", t, "output")
	lo["chip"] = _best("chip", t, "tier")
	var ws := _parts("weapon", t).filter(func(p: Dictionary) -> bool:
		return String(p.get("kind", "")) == "ranged" and float(p.get("range", 0)) >= 50.0)
	ws.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _dps(a) > _dps(b))
	if ws.size() > 0:
		lo["weapon_l"] = String(ws[0]["id"])
	if ws.size() > 1:
		lo["weapon_r"] = String(ws[1]["id"])
	for k in lo.keys():
		if String(lo[k]) == "":
			lo.erase(k)
	return lo


# --------------------------------------------------------------------- run
func _run() -> void:
	GameState.save_path = "user://bal_save.json"
	HubState.save_path = "user://bal_hub.json"
	LootVault.save_path = "user://bal_loot.json"
	HubState.new_game()
	LootVault.new_game()
	GameState.new_game()
	Missions.reset_state()
	GameState.extracts = 99
	for m in ["the_underworks", "moon_breakers"]:
		(Missions.state()["codes"] as Array).append(m)
	var n := int(args.get("n", 12))
	var maps: Array = String(args.get("maps", "the_crucible,the_underworks,moon_breakers")).split(",")
	# Player builds by tier.
	var builds := {}
	var ratings: Array = []
	for t in range(1, 7):
		var st := BuildStats.compute(build_tier(t))
		builds[t] = {"hp": float(st["total_hp"]), "dps": float(st["dps"]), "rating": int(st["rating"])}
		ratings.append(int(st["rating"]))
	print("== PLAYER BUILDS (best part per slot)")
	for t in range(1, 7):
		var b: Dictionary = builds[t]
		print("   tier %d rating %2d  hp %5.0f  dps %5.0f" % [t, b["rating"], b["hp"], b["dps"]])
	for map in maps:
		await _one_map(String(map), n, builds)
	get_tree().quit()


## Player hp and dps at a given rating, interpolated between tier builds.
func _build_at(builds: Dictionary, rating: float) -> Dictionary:
	var lo_t := 1
	for t in range(1, 6):
		if rating >= float(builds[t]["rating"]):
			lo_t = t
	var a: Dictionary = builds[lo_t]
	var b: Dictionary = builds[mini(lo_t + 1, 6)]
	var span := maxf(1.0, float(b["rating"]) - float(a["rating"]))
	var f := clampf((rating - float(a["rating"])) / span, 0.0, 1.0)
	return {"hp": lerpf(float(a["hp"]), float(b["hp"]), f), "dps": lerpf(float(a["dps"]), float(b["dps"]), f)}


static func _k(player: Dictionary, e_hp: float, e_dps: float) -> float:
	return (float(player["hp"]) / maxf(1.0, e_dps)) / (e_hp / maxf(1.0, float(player["dps"])))


func _one_map(map: String, n: int, builds: Dictionary) -> void:
	GameState.deploy_map = map
	var w = DW.new()
	add_child(w)
	for i in 3:
		await get_tree().process_frame
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player and r is Robot:
			r.queue_free()
	await get_tree().process_frame
	var rec := float(MapDB.get_map(map).get("recommended_rating", 20))
	var rec_build := _build_at(builds, rec)
	var hi_build := _build_at(builds, rec + 7.0)
	print("")
	print("== %s  recommended rating %d (build hp %.0f dps %.0f); +7 build hp %.0f dps %.0f" % [map, int(rec), rec_build["hp"], rec_build["dps"], hi_build["hp"], hi_build["dps"]])
	print("   %-26s %-6s %5s %7s %7s %6s | K@rec  K@+7  K@t3  K@t4  K@t5  K@t6" % ["roster (zone)", "class", "rate", "eff_hp", "eff_dps", "rating"])
	var cls_acc := {}  # zone|class -> {w, k, k7}
	for zone in ["outer", "red"]:
		for entry in MapDB.zone(map, zone).get("roster", []):
			var ty := String(entry.get("type", ""))
			if not PartDB.enemy_types.has(ty):
				continue
			var e_entry: Dictionary = (entry as Dictionary).duplicate(true)
			var count := maxi(1, int(e_entry.get("count", 1)))
			for kk in ["at", "count", "squad_size", "near_extract"]:
				e_entry.erase(kk)
			var is_boss := bool(e_entry.get("boss", false))
			var sum_hp := 0.0
			var sum_dps := 0.0
			var sum_rating := 0.0
			var cls := ""
			for i in n:
				var e: EnemyRobot = w.director._make_enemy(ty, e_entry, zone, w.drop_pos + Vector3(0, 0, -20))
				if e == null:
					continue
				cls = String(e.get_meta("enemy_class", "grunt"))
				sum_hp += float(e.stats.get("total_hp", 0)) * e.health_mult * (BOSS_SHIELD_HP_FRAC if is_boss else 1.0)
				sum_dps += float(e.stats.get("dps", 0)) * e.damage_mult
				sum_rating += float(e.stats.get("rating", 0))
				w.director._set_awake(e, false, true)
				e.queue_free()
			await get_tree().process_frame
			var hp := sum_hp / n
			var dps := sum_dps / n
			var k_rec := _k(rec_build, hp, dps)
			var k_hi := _k(hi_build, hp, dps)
			var ks := []
			for t in [3, 4, 5, 6]:
				ks.append(_k(builds[t], hp, dps))
			var label := "%s%s (%s)" % [String(e_entry.get("name", ty)) if e_entry.has("name") else ty, " x%d" % count, zone]
			print("   %-26s %-6s %5s %7.0f %7.0f %6.1f | %5.2f %5.2f %5.2f %5.2f %5.2f %5.2f" % [label, cls, "", hp, dps, sum_rating / n, k_rec, k_hi, ks[0], ks[1], ks[2], ks[3]])
			var key := "%s|%s" % [zone, cls]
			if not cls_acc.has(key):
				cls_acc[key] = {"w": 0.0, "k": 0.0, "k7": 0.0, "lo": 1e9, "hi": 0.0}
			var a: Dictionary = cls_acc[key]
			a["w"] += count
			a["k"] += k_rec * count
			a["k7"] += k_hi * count
			a["lo"] = minf(float(a["lo"]), k_rec)
			a["hi"] = maxf(float(a["hi"]), k_rec)
	print("   -- count-weighted K at the recommended rating, by zone and class (min..max across roster)")
	var keys := cls_acc.keys()
	keys.sort()
	for key in keys:
		var a: Dictionary = cls_acc[key]
		print("   %-14s K@rec %5.2f (%4.2f..%4.2f)   K@+7 %5.2f" % [key, a["k"] / a["w"], a["lo"], a["hi"], a["k7"] / a["w"]])
	w.queue_free()
	await get_tree().process_frame
