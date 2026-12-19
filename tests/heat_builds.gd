extends RefCounted
## Representative builds for tests/heat_report and tests/heat_test, plus
## drive(): hold the triggers on a real robot and time its heat bar.

const DummyScript := preload("res://tests/combat_dummy.gd")
const DT := 1.0 / 60.0
const LIMIT := 60.0


static func b(name: String, chassis: String, legs: String, l: String, r: String, core: String, chip: String, head: String, stars: int = 0, refine: int = 0, mods: Dictionary = {}) -> Dictionary:
	var ids := {"chassis": chassis, "legs": legs, "weapon_l": l, "weapon_r": r, "core": core, "chip": chip, "head": head}
	var insts := {}
	for slot in ids:
		var id := String(ids[slot])
		var i := {"uid": "", "id": id, "condition": 1.0, "stars": stars, "refine": mini(refine, 5 - int(PartDB.get_part(id).get("tier", 0))), "affixes": []}
		if mods.has(slot):
			i["mods"] = mods[slot]
		insts[slot] = i
	return {"name": name, "ids": ids, "insts": insts}


static func att(id: String) -> Dictionary:
	return {"uid": "t", "id": id}


static func all() -> Array:
	var jet := {"feed": att("coolant_jacket")}
	return [
		b("T0 junkyard bot", "junk_frame", "junk_wheels", "rivet_gun", "pipe_club", "junk_cell", "junk_chip", "junk_bucket"),
		b("T1 starter", "light_frame", "scout_wheels", "scrap_rifle", "buzz_saw", "battery_core", "coolant_logic", "scrap_visor"),
		b("T1 two light guns", "light_frame", "scout_wheels", "scrap_rifle", "tack_spitter", "battery_core", "scav_logic", "scrap_visor"),
		b("T1 flamer + prod", "ore_drum", "mudcrawler_treads", "cinder_hose", "shock_prod", "dynamo_cell", "trigger_happy", "bucket_helm"),
		b("T2 balanced", "brawler_hull", "walker_legs", "mule_carbine", "flock_pod", "reactor_core", "bulwark_protocol", "periscope_mast"),
		b("T2 melee", "brawler_hull", "heavy_treads", "ripsaw_bar", "power_fist", "reactor_core", "bulwark_protocol", "brawler_jaw"),
		b("T2 energy", "relay_frame", "walker_legs", "ion_laser", "plasma_spitter", "slag_furnace", "steady_eye", "lookout_dome"),
		b("T2 cooling", "kiln_hull", "walker_legs", "ion_laser", "plasma_spitter", "furnace_heart", "kiln_logic", "kiln_crest"),
		b("T3 balanced", "slag_bulwark", "strider_legs", "slug_cannon", "magpie_rack", "ion_lattice", "salvage_savant", "compound_eye", 1),
		b("T3 damage energy", "conductor_frame", "kick_jets", "prism_lance", "tempest_coil", "redline_core", "red_mist", "arc_antennae", 1),
		b("T3 cooling energy", "slag_bulwark", "smelter_treads", "prism_lance", "tempest_coil", "glacier_core", "forge_mind", "kiln_crest", 1, 0, {"core": {"regulator": att("fin_array")}}),
		b("T4 balanced", "vanguard_shell", "drift_lifter", "thunderclap", "headsman_axe", "stormheart", "ghost_routine", "bastion_cupola", 1),
		b("T4 damage", "vanguard_shell", "phantom_skids", "molten_lance", "mantle_bore", "stormheart", "signal_ghost", "arc_antennae", 2),
		b("T4 cooling", "bastion_hull", "smelter_treads", "molten_lance", "mantle_bore", "glacier_core", "forge_mind", "kiln_crest", 2, 0, {"core": {"regulator": att("fin_array")}, "weapon_l": jet}),
		b("T5 kinetic/melee", "wardens_aegis", "titan_stride", "last_argument", "wardens_gavel", "sunken_star", "warden_protocol", "bastion_cupola", 2),
		b("T5 balanced", "hollow_monolith", "aurora_glide", "last_argument", "grandmother_engine", "sunken_star", "warden_protocol", "oracle_halo", 2),
		b("T5 damage energy", "wardens_aegis", "phantom_skids", "ninefold_halo", "kiln_mother", "crucible_heart", "signal_ghost", "arc_antennae", 3),
		b("T5 cooling energy", "wardens_aegis", "smelter_treads", "ninefold_halo", "kiln_mother", "sunken_star", "forge_mind", "kiln_crest", 3, 0, {"core": {"regulator": att("perpetual_regulator")}, "weapon_l": jet, "weapon_r": jet}),
		b("T5 two light guns", "hollow_monolith", "titan_stride", "rivet_storm", "mule_carbine", "sunken_star", "warden_protocol", "oracle_halo", 3, 2),
	]


static func by_name(name: String) -> Dictionary:
	for x in all():
		if String(x["name"]) == name:
			return x
	return {}


## Holds `arms` on a fresh robot (charge weapons: full charge, then swing)
## until it overheats or LIMIT seconds pass. pilot: use a PlayerRobot, so
## the pilot's perks count. Returns {rate, cooling, redline, overheat, recover}.
static func drive(host: Node, ids: Dictionary, insts: Dictionary, arms: Array, pilot: bool = false) -> Dictionary:
	var root := Node3D.new()
	host.add_child(root)
	var bot: Robot = PlayerRobot.new() if pilot else DummyScript.new()
	bot.setup(ids, "player", false, insts)
	root.add_child(bot)
	bot.set_physics_process(false)
	await host.get_tree().physics_frame
	var added := [0.0]
	var out := {"rate": 0.0, "cooling": float(bot.stats["cooling"]), "redline": -1.0, "overheat": -1.0, "recover": 0.0}
	var aim := bot.chest_point() + Vector3(0, 0, -20)
	var t := 0
	while t < int(LIMIT * 60.0):
		bot.robot_tick(DT)
		var h := bot.heat
		for slot in arms:
			if bot.weapons.behaviour(slot) == "charge" and bot.get_charge(slot) >= 0.999:
				bot.release_weapon(slot, aim)
			else:
				bot.fire_weapon(slot, aim)
		# Redline can scorch the core: keep the test bot whole.
		for s in bot.parts:
			bot.parts[s]["hp"] = bot.parts[s]["max_hp"]
		added[0] += bot.heat - h
		if bot.heat >= 85.0 and float(out["redline"]) < 0.0:
			out["redline"] = t / 60.0
		if bot.shutdown_timer > 0.0:
			out["overheat"] = t / 60.0
			break
		t += 1
	out["rate"] = added[0] * 60.0 / maxi(1, t) * (float(bot.stats.get("heat_capacity", 100.0)) / 100.0)
	bot.release_all_weapons()
	bot.shutdown_timer = 0.0
	if "fire_load" in bot:
		bot.set("fire_load", 0.0)
	bot.heat = 85.0
	var n := 0
	while bot.heat > 0.0 and n < 3600:
		bot.robot_tick(DT)
		n += 1
	out["recover"] = n / 60.0
	root.queue_free()
	await host.get_tree().process_frame
	return out
