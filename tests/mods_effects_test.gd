extends Node
## Gameplay mods (data/attachments/62_mods.json, scripts/combat/mod_fx.gd).
## Every new mod is fitted to a real robot and shown to change behaviour
## against the same setup without it: ricochet hits a 2nd bot, incendiary
## burns, arc chains, overcharge holds then fires a bigger shot, the
## suppressor keeps a listening bot calm, AP ignores armour, the thumper
## shoves, leech repairs on a kill, seeker rockets curve into an off-axis
## bot, bleed ticks, lunge servos reach further, parry grip widens the parry
## and throws the blow back, executioner finishes worn parts, reactive
## plating reflects, the shield soaks and recharges, emergency coolant
## skips a shutdown, the thermal sink heats neighbours, overclock trades
## heat for speed/rate, jump jets chain two dashes, mag-lift pulls loot,
## the stealth dampener stops a bot noticing you, the salvage scanner shows
## container contents, and scopes publish optic_zoom. Also the data rules:
## 7-tier scale tiers, effect + drawback text, loot table wiring.
##
## Run headless:  godot --headless --path . res://tests/mods_effects_test.tscn

const DummyScript := preload("res://tests/combat_dummy.gd")
const ProjectileScript := preload("res://scripts/combat/projectile.gd")
const PickupScript := preload("res://scripts/yard/pickup.gd")

const GUN := {"chassis": "brawler_hull", "legs": "walker_legs", "weapon_l": "scrap_rifle", "weapon_r": "", "core": "reactor_core"}
const SAW := {"chassis": "brawler_hull", "legs": "walker_legs", "weapon_l": "scrap_rifle", "weapon_r": "buzz_saw", "core": "reactor_core"}
const ROCKET := {"chassis": "brawler_hull", "legs": "walker_legs", "weapon_l": "flock_pod", "weapon_r": "", "core": "reactor_core"}
const NEW_MODS := ["ricochet_rounds", "incendiary_rounds", "arc_coil", "overcharge_capacitor", "baffled_suppressor",
	"scout_scope", "marksman_scope", "longwatch_optic", "tungsten_ap_feed", "thumper_choke", "leech_targeter",
	"seeker_lock", "bleeder_edge", "lunge_servos", "parry_grip", "executioner_edge", "reactive_plating",
	"shield_emitter", "emergency_coolant", "thermal_sink", "overclock_core", "jump_jets", "mag_lift_rig",
	"stealth_dampener", "salvage_scanner"]


class YardStub extends Node3D:
	var player: Robot = null

	func _ready() -> void:
		add_to_group("yard")

	func log_msg(_text: String) -> void:
		pass

	func spawn_part_pickup(_id: String, _pos: Vector3, _inst: Dictionary = {}) -> void:
		pass

	func add_alert(_amount: float, _reason: String = "") -> void:
		pass


var failures: int = 0
var checks: int = 0
var arena: YardStub
var _n: int = 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _physics(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _run() -> void:
	print("== Gameplay mods effects test ==")
	GameState.save_path = "user://mods_fx_test_save.json"
	HubState.save_path = "user://mods_fx_test_hub.json"
	GameState.new_game()
	HubState.new_game()
	Attachments.reload()
	_test_data()
	await _fresh()
	await _test_ricochet()
	await _fresh()
	await _test_on_hit()
	await _fresh()
	await _test_overcharge()
	await _fresh()
	await _test_suppressor()
	await _fresh()
	await _test_armor_and_execute()
	await _fresh()
	await _test_leech()
	await _fresh()
	await _test_seeker()
	await _fresh()
	await _test_melee()
	await _fresh()
	await _test_defence()
	await _fresh()
	await _test_heat()
	await _fresh()
	await _test_movement_and_loot()
	await _fresh()
	await _test_stealth()
	for p in [GameState.save_path, HubState.save_path]:
		SafeSave.remove_all(p)
	print("== %d checks, %d failed ==" % [checks, failures])
	print("MODS EFFECTS TEST: ", "PASS" if failures == 0 else "FAIL")
	get_tree().quit(1 if failures > 0 else 0)


# ---------------------------------------------------------------- helpers
func _fresh() -> void:
	if arena:
		arena.queue_free()
		await _physics(2)
	arena = YardStub.new()
	add_child(arena)
	var ground := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(300, 1, 300)
	cs.shape = bs
	cs.position = Vector3(0, -0.5, 0)
	ground.add_child(cs)
	arena.add_child(ground)


## Part instances for `lo` with mods fitted: {slot: {socket: mod_id}}.
func _insts(lo: Dictionary, mods: Dictionary) -> Dictionary:
	var out := {}
	for slot in lo:
		var id := String(lo[slot])
		if id == "":
			continue
		_n += 1
		var inst := {"uid": "p_modfx_%d" % _n, "id": id, "condition": 1.0}
		for socket in (mods.get(slot, {}) as Dictionary):
			var err := Attachments.mount(inst, String(socket), Attachments.make(String(mods[slot][socket])))
			if err != "":
				printerr("mount failed: ", err)
		out[slot] = inst
	return out


func _bot(lo: Dictionary, team: String, pos: Vector3, mods: Dictionary = {}, rot_y: float = 0.0, hp_mult: float = 5.0) -> Robot:
	var r: Robot = DummyScript.new()
	r.display_name = "%s bot" % team
	r.health_mult = hp_mult
	r.setup(lo, team, false, _insts(lo, mods))
	r.position = pos
	r.rotation.y = rot_y
	arena.add_child(r)
	return r


func _hp(r: Robot) -> float:
	var t := 0.0
	for s in r.parts:
		t += float(r.parts[s]["hp"])
	return t


## Holds fire on `slot` at `t` for `frames` physics frames.
func _shoot(r: Robot, slot: String, t: Robot, frames: int) -> void:
	for i in frames:
		r.fire_weapon(slot, t.chest_point())
		await get_tree().physics_frame


# ------------------------------------------------------------------- data
func _test_data() -> void:
	var tiers := {}
	var bad: Array = []
	var sockets_all: Array = []
	for k in Attachments.data()["sockets"]:
		sockets_all.append_array(Attachments.data()["sockets"][k])
	for id in NEW_MODS:
		var info := Attachments.info(id)
		if info.is_empty():
			bad.append(id + " missing")
			continue
		var t := int(info.get("tier", 0))
		tiers[t] = int(tiers.get(t, 0)) + 1
		if t < 2 or t > 6:
			bad.append(id + " tier")
		if String(info.get("effect", "")) == "" or String(info.get("drawback", "")) == "":
			bad.append(id + " text")
		if not sockets_all.has(String(info.get("socket", ""))):
			bad.append(id + " socket")
		if info.get("effects", {}).is_empty() and not info.has("optic_zoom"):
			bad.append(id + " no gameplay effect")
	check(bad.is_empty(), "all %d new mods load with tier 2-6, effect, drawback and a socket (%s)" % [NEW_MODS.size(), bad])
	check(int(tiers.get(4, 0)) >= 5, "several Elite (tier 4) mods (%d)" % int(tiers.get(4, 0)))
	check(tiers.has(2) and tiers.has(3) and tiers.has(5) and tiers.has(6), "tiers spread 2..6 (%s)" % [tiers])
	check(Attachments.all_ids().has("flash_baffle") and Attachments.info("flash_baffle").get("tier") != null, "old mods still load beside the new file")
	check(Attachments.sockets_for("scrap_visor") == ["sensor"], "heads gained a Sensor socket")
	check(Attachments.fit_error("salvage_scanner", "scrap_visor", "sensor") == "", "salvage scanner fits a head")
	check(Attachments.describe("thermal_sink").contains("Drawback"), "tooltip text names the drawback: %s" % Attachments.describe("thermal_sink"))
	var found := {}
	for tid in (Loot.data().get("tables", {}) as Dictionary):
		for e in (Loot.data()["tables"][tid] as Dictionary).get("entries", []):
			if String((e as Dictionary).get("kind", "")) == "attachment" and NEW_MODS.has(String(e.get("id", ""))):
				found[String(e["id"])] = true
	check(found.size() >= NEW_MODS.size() - 1, "new mods are wired into loot tables (%d / %d)" % [found.size(), NEW_MODS.size()])
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var dropped := 0
	for i in 400:
		for d in Loot.roll("c_weapon_locker", rng, "rustfield", "outer"):
			if String(d.get("kind", "")) == "attachment" and NEW_MODS.has(String(d["instance"]["id"])):
				dropped += 1
	check(dropped > 0, "weapon lockers actually drop the new mods (%d in 400 rolls)" % dropped)
	var models_ok := true
	for id in NEW_MODS:
		var holder := Node3D.new()
		add_child(holder)
		var m: Node3D = ItemModels.build(holder, "attachment", id)
		models_ok = models_ok and m != null and holder.get_child_count() > 0
		holder.free()
	check(models_ok, "every new mod builds an inventory model (Sensor socket included)")
	var stats := GameState.compute_stats(GUN, _insts(GUN, {"weapon_l": {"optic": "marksman_scope"}}))
	check(is_equal_approx(float(stats.get("optic_zoom", 1.0)), 4.0) and is_equal_approx(float((stats["part_data"]["weapon_l"] as Dictionary).get("optic_zoom", 1.0)), 4.0), "Marksman Scope publishes optic_zoom 4 for the HUD zoom")
	check(is_equal_approx(float(GameState.compute_stats(GUN, _insts(GUN, {})).get("optic_zoom", 0.0)), 1.0), "no scope: optic_zoom 1")


# --------------------------------------------------------------- ricochet
func _test_ricochet() -> void:
	var shooter := _bot(GUN, "player", Vector3(0, 0.3, 0), {"weapon_l": {"feed": "ricochet_rounds"}})
	var plain := _bot(GUN, "player", Vector3(40, 0.3, 0))
	var a := _bot(GUN, "enemy", Vector3(0, 0.3, -6), {}, PI)
	var b := _bot(GUN, "enemy", Vector3(5, 0.3, -7), {}, PI)
	var a2 := _bot(GUN, "enemy", Vector3(40, 0.3, -6), {}, PI)
	var b2 := _bot(GUN, "enemy", Vector3(45, 0.3, -7), {}, PI)
	await _physics(3)
	var b0 := _hp(b)
	var b20 := _hp(b2)
	var a0 := _hp(a)
	await _shoot(shooter, "weapon_l", a, 30)
	await _shoot(plain, "weapon_l", a2, 30)
	check(_hp(a) < a0, "ricochet shooter hits the first target")
	check(_hp(b) < b0, "Ricochet Rounds bounce into the second bot (%.1f dmg)" % (b0 - _hp(b)))
	check(is_equal_approx(_hp(b2), b20), "without the mod the second bot is untouched")


# ---------------------------------------------------------- on-hit mods
func _test_on_hit() -> void:
	var inc := _bot(GUN, "player", Vector3(0, 0.3, 0), {"weapon_l": {"feed": "incendiary_rounds"}})
	var plain := _bot(GUN, "player", Vector3(20, 0.3, 0))
	var arc := _bot(GUN, "player", Vector3(40, 0.3, 0), {"weapon_l": {"muzzle": "arc_coil"}})
	var thump := _bot(GUN, "player", Vector3(60, 0.3, 0), {"weapon_l": {"muzzle": "thumper_choke"}})
	var t1 := _bot(GUN, "enemy", Vector3(0, 0.3, -6))
	var t2 := _bot(GUN, "enemy", Vector3(20, 0.3, -6))
	var t3 := _bot(GUN, "enemy", Vector3(40, 0.3, -6))
	var t3b := _bot(GUN, "enemy", Vector3(43, 0.3, -6))
	var t3c := _bot(GUN, "enemy", Vector3(46, 0.3, -6))
	var t4 := _bot(GUN, "enemy", Vector3(60, 0.3, -6))
	await _physics(3)
	inc.weapons._land("weapon_l", t1, "chassis", 5.0, "kinetic", false)
	plain.weapons._land("weapon_l", t2, "chassis", 5.0, "kinetic", false)
	check(t1.is_burning() and not t2.is_burning(), "Incendiary Rounds set the target burning (plain rounds don't)")
	var h0 := t1.heat
	await _physics(20)
	check(t1.heat > h0, "the burn adds heat to the target (%.1f -> %.1f)" % [h0, t1.heat])
	var b0 := _hp(t3b)
	var c0 := _hp(t3c)
	arc.weapons._land("weapon_l", t3, "chassis", 20.0, "kinetic", false)
	check(_hp(t3b) < b0 and _hp(t3c) < c0, "Arc Coil chains into the next two bots (%.1f, %.1f)" % [b0 - _hp(t3b), c0 - _hp(t3c)])
	check(t3b.heat > 0.0, "the arc is energy: it heats the bots it jumps to")
	plain.weapons._land("weapon_l", t2, "chassis", 5.0, "kinetic", false)
	check(t2.knock_velocity.length() < 0.01, "a plain hit doesn't shove")
	thump.weapons._land("weapon_l", t4, "chassis", 5.0, "kinetic", false)
	check(t4.knock_velocity.length() > 1.0, "Thumper Choke shoves the target (%.1f m/s)" % t4.knock_velocity.length())


# ------------------------------------------------------------- overcharge
func _test_overcharge() -> void:
	var oc := _bot(GUN, "player", Vector3(0, 0.3, 0), {"weapon_l": {"feed": "overcharge_capacitor"}})
	var plain := _bot(GUN, "player", Vector3(20, 0.3, 0))
	var t := _bot(GUN, "enemy", Vector3(0, 0.3, -5), {}, PI, 20.0)
	var t2 := _bot(GUN, "enemy", Vector3(20, 0.3, -5), {}, PI, 20.0)
	await _physics(3)
	var p0 := _hp(t2)
	plain.fire_weapon("weapon_l", t2.chest_point())
	var one_shot := p0 - _hp(t2)
	check(one_shot > 0.0, "a plain shot lands (%.1f)" % one_shot)
	var h0 := _hp(t)
	await _shoot(oc, "weapon_l", t, 50)  # ~0.83 s of held fire
	check(is_equal_approx(_hp(t), h0), "holding fire with Overcharge charges instead of shooting")
	check(oc.get_charge("weapon_l") > 0.5, "charge builds while held (%.2f)" % oc.get_charge("weapon_l"))
	await _shoot(oc, "weapon_l", t, 40)
	oc.release_weapon("weapon_l", t.chest_point())
	var dealt := h0 - _hp(t)
	check(dealt > one_shot * 1.8, "releasing a full charge fires one big shot (%.1f vs %.1f)" % [dealt, one_shot])
	check(oc.get_charge("weapon_l") == 0.0, "charge resets after the shot")
	var ai := _bot(GUN, "enemy", Vector3(60, 0.3, 0), {"weapon_l": {"feed": "overcharge_capacitor"}})
	var tgt := _bot(GUN, "player", Vector3(60, 0.3, -5), {}, PI, 20.0)
	await _physics(2)
	var g0 := _hp(tgt)
	await _shoot(ai, "weapon_l", tgt, 90)
	check(_hp(tgt) < g0, "non-player bots auto-release a full overcharge")


# -------------------------------------------------------------- suppressor
func _test_suppressor() -> void:
	var loud := await _hearing_case(Vector3(0, 0.3, 0), {})
	var quiet := await _hearing_case(Vector3(100, 0.3, 0), {"weapon_l": {"muzzle": "baffled_suppressor"}})
	check(loud, "a plain gunshot 14 m away sends a bot to investigate")
	check(not quiet, "Baffled Suppressor: the same bot never hears it")


## A patrolling bot 14 m behind the shooter, facing away. Returns true if it reacted.
func _hearing_case(at: Vector3, mods: Dictionary) -> bool:
	var shooter := _bot(GUN, "player", at, mods)
	var dummy := _bot(GUN, "enemy", at + Vector3(0, 0, -8), {}, PI)
	var t: Dictionary = PartDB.enemy_types["scav"]
	var e := EnemyRobot.new()
	e.display_name = "Listener"
	e.damage_mult = 0.01
	e.detect_range = 28.0
	e.setup(t["loadout"], "enemy", false)
	e.position = at + Vector3(0, 0, 14)
	e.rotation.y = 0.0  # faces -Z? robots face -Z: turn it away from the shooter
	e.rotation.y = PI
	arena.add_child(e)
	await _physics(4)
	e.state = "patrol"
	var b: Object = e.brain
	b.set("suspicion", 0.0)
	var pos0: Vector3 = b.get("investigate_pos")
	await _shoot(shooter, "weapon_l", dummy, 12)
	await _physics(2)
	return e.state != "patrol" or Vector3(b.get("investigate_pos")) != pos0 or float(b.get("suspicion")) > 0.0


# ------------------------------------------------------- armour / execute
func _test_armor_and_execute() -> void:
	var ap := _bot(GUN, "player", Vector3(0, 0.3, 0), {"weapon_l": {"feed": "tungsten_ap_feed"}})
	var plain := _bot(GUN, "player", Vector3(10, 0.3, 0))
	var exe := _bot(SAW, "player", Vector3(20, 0.3, 0), {"weapon_r": {"edge": "executioner_edge"}})
	var t := _bot(GUN, "enemy", Vector3(0, 0.3, -6), {}, PI, 20.0)
	await _physics(2)
	t.stats["armor_mult"] = 0.7
	var d_plain := _hit_legs(plain, "weapon_l", t, 10.0)
	var d_ap := _hit_legs(ap, "weapon_l", t, 10.0)
	check(is_equal_approx(d_plain, 7.0), "armour soaks 30%% of a plain hit (%.2f)" % d_plain)
	check(is_equal_approx(d_ap, 10.0), "Tungsten AP ignores the armour (%.2f)" % d_ap)
	var p: Dictionary = t.parts["legs"]
	t.stats["armor_mult"] = 1.0
	var healthy := _hit_legs(exe, "weapon_r", t, 10.0)
	p["hp"] = float(p["max_hp"]) * 0.2
	var worn := _hit_legs(exe, "weapon_r", t, 10.0)
	check(worn > healthy * 2.0, "Executioner Edge finishes worn parts (%.1f vs %.1f on healthy)" % [worn, healthy])
	check(healthy < 10.0 * 1.5 * 0.85, "...and hits healthy parts softer (%.1f)" % healthy)


func _hit_legs(att: Robot, slot: String, t: Robot, amount: float) -> float:
	var before := float(t.parts["legs"]["hp"])
	att.fx_slot = slot
	t.take_hit("legs", amount, "kinetic", att)
	att.fx_slot = ""
	return before - float(t.parts["legs"]["hp"])


# ------------------------------------------------------------------ leech
func _test_leech() -> void:
	var leech := _bot(GUN, "player", Vector3(0, 0.3, 0), {"weapon_l": {"optic": "leech_targeter"}})
	var plain := _bot(GUN, "player", Vector3(20, 0.3, 0))
	var v1 := _bot(GUN, "enemy", Vector3(0, 0.3, -5), {}, PI, 0.2)
	var v2 := _bot(GUN, "enemy", Vector3(20, 0.3, -5), {}, PI, 0.2)
	await _physics(2)
	for r in [leech, plain]:
		var lp: Dictionary = (r as Robot).parts["legs"]
		lp["hp"] = float(lp["max_hp"]) * 0.3
	leech.heat = 50.0
	leech.weapons._land("weapon_l", v1, "core", 9999.0, "kinetic", false)
	plain.weapons._land("weapon_l", v2, "core", 9999.0, "kinetic", false)
	check(v1.dead and v2.dead, "both targets die")
	var lr := float(leech.parts["legs"]["hp"]) / float(leech.parts["legs"]["max_hp"])
	var pr := float(plain.parts["legs"]["hp"]) / float(plain.parts["legs"]["max_hp"])
	check(lr > 0.55 and is_equal_approx(pr, 0.3), "Leech Targeter: the kill repairs the worst part (%.2f vs %.2f)" % [lr, pr])
	check(leech.heat <= 30.5, "...and dumps heat (%.1f)" % leech.heat)


# ----------------------------------------------------------------- seeker
func _test_seeker() -> void:
	var seek := await _rocket_case(Vector3(0, 0.3, 0), {"weapon_l": {"optic": "seeker_lock"}})
	var dumb := await _rocket_case(Vector3(60, 0.3, 0), {})
	check(seek > 0.0, "Seeker Lock rockets curve into a bot 6 m off the line of fire (%.1f dmg)" % seek)
	check(dumb == 0.0, "unguided rockets fly past it")


func _rocket_case(at: Vector3, mods: Dictionary) -> float:
	var s := _bot(ROCKET, "player", at, mods)
	var t := _bot(GUN, "enemy", at + Vector3(6, 0, -22), {}, PI, 20.0)
	await _physics(3)
	var h0 := _hp(t)
	s.fire_weapon("weapon_l", at + Vector3(0, 1.2, -60))
	await _physics(90)
	return h0 - _hp(t)


# ------------------------------------------------------------------ melee
func _test_melee() -> void:
	var bleed := _bot(SAW, "player", Vector3(0, 0.3, 0), {"weapon_r": {"edge": "bleeder_edge"}})
	var t := _bot(GUN, "enemy", Vector3(0, 0.3, -3), {}, PI, 20.0)
	await _physics(2)
	bleed.weapons._land("weapon_r", t, "legs", 1.0, "cutting", false)
	check(ModFx.is_bleeding(t), "Bleeder Edge makes the target bleed")
	var h0 := _hp(t)
	var heat0 := t.heat
	await _physics(100)
	check(_hp(t) < h0 - 6.0, "bleed keeps ticking damage (%.1f)" % (h0 - _hp(t)))
	check(t.heat <= heat0 + 0.01, "bleed adds no heat")
	var lunge := _bot(SAW, "player", Vector3(20, 0.3, 0), {"weapon_r": {"grip": "lunge_servos"}})
	var plain := _bot(SAW, "player", Vector3(30, 0.3, 0))
	await _physics(1)
	var w1 := lunge.weapon_data("weapon_r")
	var w2 := plain.weapon_data("weapon_r")
	check(lunge.weapons._lunge_mult("weapon_r") > 1.7 and is_equal_approx(plain.weapons._lunge_mult("weapon_r"), 1.0), "Lunge Servos: lunge x1.8")
	check(lunge.weapons._melee_reach(w1, {}) > plain.weapons._melee_reach(w2, {}) + 0.9, "Lunge Servos: +1 m reach")
	# Parry Grip: a hit 0.3 s after raising the guard is a block normally, a parry with the grip.
	var res_plain := await _parry_case(Vector3(60, 0.3, 0), {})
	var res_grip := await _parry_case(Vector3(80, 0.3, 0), {"weapon_r": {"grip": "parry_grip"}})
	check(res_plain["parries"] == 0 and res_plain["foe_lost"] == 0.0, "late guard (0.3 s) does not parry without the grip")
	check(res_grip["parries"] == 1, "Parry Grip widens the parry window (0.3 s parries)")
	check(res_grip["foe_lost"] > 10.0, "Parry Grip throws the blow back at the attacker (%.1f)" % res_grip["foe_lost"])


func _parry_case(at: Vector3, mods: Dictionary) -> Dictionary:
	var pl := PlayerRobot.new()
	pl.health_mult = 10.0
	pl.setup(SAW, "player", false, _insts(SAW, mods))
	pl.position = at
	arena.add_child(pl)
	pl.controls_enabled = false
	pl.set_physics_process(false)
	var foe := _bot(SAW, "enemy", at + Vector3(0, 0, -2.4), {}, PI, 5.0)
	await _physics(3)
	var g := DashGuard.of(pl)
	g.guarding = true
	g.guard_time = 0.3
	var f0 := _hp(foe)
	foe.hit_weapon_slot = "weapon_r"
	pl.take_hit("chassis", 30.0, "cutting", foe)
	foe.hit_weapon_slot = ""
	var out := {"parries": g.parries, "foe_lost": f0 - _hp(foe)}
	g.guarding = false
	pl.queue_free()
	return out


# ---------------------------------------------------------------- defence
func _test_defence() -> void:
	var refl := _bot(GUN, "enemy", Vector3(0, 0.3, -5), {"chassis": {"plating": "reactive_plating"}}, PI, 20.0)
	var att := _bot(GUN, "player", Vector3(0, 0.3, 0), {}, 0.0, 20.0)
	var ap := _bot(GUN, "player", Vector3(3, 0.3, 0), {"weapon_l": {"feed": "tungsten_ap_feed"}}, 0.0, 20.0)
	await _physics(2)
	var a0 := _hp(att)
	att.weapons._land("weapon_l", refl, "legs", 20.0, "kinetic", false)
	check(a0 - _hp(att) > 5.0, "Reactive Plating sends ~30%% back to the attacker (%.1f)" % (a0 - _hp(att)))
	var ap0 := _hp(ap)
	ap.weapons._land("weapon_l", refl, "legs", 20.0, "kinetic", false)
	check(is_equal_approx(_hp(ap), ap0), "armour-piercing rounds aren't reflected")
	var sh := _bot(GUN, "enemy", Vector3(20, 0.3, -5), {"chassis": {"plating": "shield_emitter"}}, PI, 20.0)
	await _physics(1)
	var s0 := _hp(sh)
	sh.take_hit("legs", 30.0, "energy", att)
	check(is_equal_approx(_hp(sh), s0), "Shield Emitter soaks the first 45 damage")
	sh.take_hit("legs", 30.0, "energy", att)
	check(_hp(sh) < s0 and _hp(sh) > s0 - 30.0 * 1.0 - 0.1, "the overflow gets through (%.1f)" % (s0 - _hp(sh)))
	check(ModFx.shield(sh) <= 0.01, "shield is empty")
	await _physics(150)  # 2.5 s: still waiting to recharge
	check(ModFx.shield(sh) <= 0.01, "no recharge while recently hit")
	await _physics(150)
	check(ModFx.shield(sh) > 10.0, "shield recharges after 4 s untouched (%.1f)" % ModFx.shield(sh))
	var plainb := _bot(GUN, "enemy", Vector3(40, 0.3, -5), {}, PI, 20.0)
	await _physics(1)
	var pb0 := _hp(plainb)
	plainb.take_hit("legs", 30.0, "energy", att)
	check(_hp(plainb) < pb0, "no shield: the hit lands")


# ------------------------------------------------------------------- heat
func _test_heat() -> void:
	var cool := _bot(GUN, "player", Vector3(0, 0.3, 0), {"core": {"regulator": "emergency_coolant"}})
	var plain := _bot(GUN, "player", Vector3(20, 0.3, 0))
	await _physics(1)
	cool.heat = 95.0
	cool.add_heat(20.0)
	check(cool.shutdown_timer <= 0.0 and is_equal_approx(cool.heat, 35.0), "Emergency Coolant: overheating dumps to 35 heat, no shutdown")
	cool.heat = 95.0
	cool.add_heat(20.0)
	check(cool.shutdown_timer > 0.0, "...once: the next overheat inside 60 s shuts down")
	plain.heat = 95.0
	plain.add_heat(20.0)
	check(plain.shutdown_timer > 0.0, "without it the bot shuts down")
	# Thermal Sink
	var sink := _bot(GUN, "player", Vector3(40, 0.3, 0), {"core": {"regulator": "thermal_sink"}})
	var near := _bot(GUN, "enemy", Vector3(44, 0.3, 0))
	var far := _bot(GUN, "enemy", Vector3(60, 0.3, 0))
	var plain_v := _bot(GUN, "player", Vector3(80, 0.3, 0))
	var near2 := _bot(GUN, "enemy", Vector3(84, 0.3, 0))
	await _physics(1)
	sink.heat = 80.0
	plain_v.heat = 80.0
	check(sink.vent() and plain_v.vent(), "both bots vent")
	check(near.heat > 20.0 and far.heat == 0.0, "Thermal Sink cooks the bot within 9 m (%.1f), not the far one" % near.heat)
	check(near2.heat == 0.0, "a plain vent heats nobody")
	check(sink.status.vent_cooldown > plain_v.status.vent_cooldown + 0.5, "...and its vent cooldown is longer (%.1f vs %.1f)" % [sink.status.vent_cooldown, plain_v.status.vent_cooldown])
	# Overclock Core
	var oc := _bot(GUN, "player", Vector3(100, 0.3, 0), {"core": {"regulator": "overclock_core"}})
	await _physics(1)
	check(float(oc.stats["speed"]) > float(plain.stats["speed"]) * 1.1, "Overclock Core: faster (%.2f vs %.2f)" % [oc.stats["speed"], plain.stats["speed"]])
	check(oc.status.arm_rate_mult("weapon_l") > plain.status.arm_rate_mult("weapon_l") * 1.15, "Overclock Core: arms fire faster")
	oc.heat = 0.0
	plain.shutdown_timer = 0.0
	plain.heat = 0.0
	oc.add_heat(10.0)
	plain.add_heat(10.0)
	check(oc.heat > plain.heat * 1.3, "Overclock Core: everything runs hotter (%.1f vs %.1f)" % [oc.heat, plain.heat])


# ---------------------------------------------------------- movement/loot
func _test_movement_and_loot() -> void:
	var jj := PlayerRobot.new()
	jj.setup(GUN, "player", false, _insts(GUN, {"legs": {"drive": "jump_jets"}, "chassis": {"plating": "spall_liner"}}))
	jj.position = Vector3(0, 0.3, 0)
	arena.add_child(jj)
	jj.controls_enabled = false
	var pl := PlayerRobot.new()
	pl.setup(GUN, "player", false, _insts(GUN, {}))
	pl.position = Vector3(30, 0.3, 0)
	arena.add_child(pl)
	pl.controls_enabled = false
	await _physics(3)
	check(jj.try_dash() and jj.try_dash(), "Jump Jets: two dashes back to back")
	check(not jj.try_dash(), "...but not three")
	var h_jj := jj.heat
	check(pl.try_dash() and not pl.try_dash(), "a plain build gets one dash per cooldown")
	check(h_jj > pl.heat * 1.4, "Jump Jets dashes cost more heat (%.1f vs %.1f)" % [h_jj, pl.heat])
	jj.queue_free()
	pl.queue_free()
	await _physics(2)
	# Mag-Lift Rig
	var mag := PlayerRobot.new()
	mag.setup(GUN, "player", false, _insts(GUN, {"legs": {"drive": "mag_lift_rig"}}))
	mag.position = Vector3(0, 0.3, 0)
	arena.add_child(mag)
	mag.controls_enabled = false
	mag.set_physics_process(false)
	var pl2 := PlayerRobot.new()
	pl2.setup(GUN, "player", false, _insts(GUN, {}))
	pl2.position = Vector3(50, 0.3, 0)
	arena.add_child(pl2)
	pl2.controls_enabled = false
	pl2.set_physics_process(false)
	await _physics(2)
	check(mag.pickup_range() > pl2.pickup_range() * 2.0, "Mag-Lift Rig: 2.5x pickup reach (%.1f vs %.1f)" % [mag.pickup_range(), pl2.pickup_range()])
	var pick: Node3D = PickupScript.new()
	pick.call("setup", "scrap_rifle")
	arena.add_child(pick)
	pick.global_position = Vector3(6, 0.3, 0)
	var pick2: Node3D = PickupScript.new()
	pick2.call("setup", "scrap_rifle")
	arena.add_child(pick2)
	pick2.global_position = Vector3(56, 0.3, 0)
	for i in 30:
		ModFx.pull_pickups(mag, 1.0 / 60.0)
		ModFx.pull_pickups(pl2, 1.0 / 60.0)
	check(pick.global_position.x < 4.5, "Mag-Lift pulls loose parts in (%.1f m away now)" % pick.global_position.x)
	check(is_equal_approx(pick2.global_position.x, 56.0), "without it loot stays put")
	# Salvage Scanner (head socket)
	var lo := GUN.duplicate()
	lo["head"] = "scrap_visor"
	var scan := PlayerRobot.new()
	scan.setup(lo, "player", false, _insts(lo, {"head": {"sensor": "salvage_scanner"}}))
	scan.position = Vector3(100, 0.3, 0)
	arena.add_child(scan)
	scan.controls_enabled = false
	scan.set_physics_process(false)
	var c_near := LootContainer.create("toolbox", "rustfield", "outer", 4242)
	arena.add_child(c_near)
	c_near.global_position = Vector3(110, 0, 0)
	var c_far := LootContainer.create("toolbox", "rustfield", "outer", 4243)
	arena.add_child(c_far)
	c_far.global_position = Vector3(160, 0, 0)
	var twin := LootContainer.create("toolbox", "rustfield", "outer", 4242)
	arena.add_child(twin)
	twin.global_position = Vector3(-100, 0, 0)
	await _physics(1)
	check(scan.sensor_mult() < 1.0, "Salvage Scanner costs minimap scanner range (%.2f)" % scan.sensor_mult())
	var n := ModFx.scan_containers(scan)
	check(n == 1 and c_near.has_meta("mod_scanned") and not c_far.has_meta("mod_scanned"), "the scanner reveals containers within 25 m only")
	check(c_near.scan_line() != "" and c_far.scan_line() == "", "a scanned container names its best loot for the [E] prompt (%s)" % c_near.scan_line())
	check(c_near.find_children("*", "Label3D", true, false).all(func(l: Label3D) -> bool: return l.billboard == BaseMaterial3D.BILLBOARD_DISABLED), "and no text floats over it")
	check(not c_near.is_searched, "scanning doesn't search the container")
	check(ModFx.scan_containers(pl2) == 0, "no scanner: nothing revealed")
	var got := c_near.complete_search()
	var twin_got := twin.complete_search()
	check(str(_ids(got)) == str(_ids(twin_got)), "scanned loot is the same loot the seed would give")


func _ids(drops: Array) -> Array:
	var out: Array = []
	for d in drops:
		var inst: Variant = (d as Dictionary).get("instance")
		out.append("%s:%s" % [d.get("kind", ""), (inst as Dictionary).get("id", "") if inst is Dictionary else d.get("id", d.get("amount", ""))])
	return out


# ---------------------------------------------------------------- stealth
func _test_stealth() -> void:
	var sneaky := await _sight_case(Vector3(0, 0.3, 0), {"legs": {"drive": "stealth_dampener"}})
	var plain := await _sight_case(Vector3(100, 0.3, 0), {})
	check(plain > 0.2, "a bot facing you at 20 m grows suspicious (%.2f)" % plain)
	check(sneaky < plain * 0.2, "Stealth Dampener: the same bot doesn't notice you (%.2f)" % sneaky)
	var s2 := _bot(GUN, "player", Vector3(200, 0.3, 0), {"legs": {"drive": "stealth_dampener"}})
	check(is_equal_approx(ModFx.detect_mult(s2), 0.6), "sight range vs a dampened bot x0.6")


## A patrol bot 20 m away facing the target. Returns its suspicion after ~0.6 s.
func _sight_case(at: Vector3, mods: Dictionary) -> float:
	var me := _bot(GUN, "player", at, mods)
	var t: Dictionary = PartDB.enemy_types["scav"]
	var e := EnemyRobot.new()
	e.display_name = "Watcher"
	e.damage_mult = 0.0
	e.detect_range = 28.0
	e.setup(t["loadout"], "enemy", false)
	e.position = at + Vector3(0, 0, -20)
	e.rotation.y = PI  # face +Z, toward the target
	arena.add_child(e)
	e.player_target = me
	e.target = me
	await _physics(2)
	e.state = "patrol"
	(e.brain as Object).set("suspicion", 0.0)
	var peak := 0.0
	for i in 36:
		await get_tree().physics_frame
		e.rotation.y = PI
		if e.state != "patrol":
			return 1.0
		peak = maxf(peak, float((e.brain as Object).get("suspicion")))
	return peak
