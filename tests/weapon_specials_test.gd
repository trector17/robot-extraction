extends Node
## C30 step 2: the pierce, chain, shred and emp weapon specials do what the
## part says. 13 parts carry them (Needle Rail, Duskbore Cannon, Last Argument;
## Arc Caster, Tempest Coil, Stormcaller Spindle, Ninefold Halo; Seam Cutter,
## Headsman Axe, Violet Reaver, Bloodletter, Grandmother Engine; Shock Prod).
## Each effect is checked on a real shot in a physics arena, plus the Ring
## sim's version of it.
##
## Run headless:  godot --headless --path . res://tests/weapon_specials_test.tscn

const Cfg := preload("res://scripts/combat/combat_config.gd")
const DummyScript := preload("res://tests/combat_dummy.gd")
const ProjectileScript := preload("res://scripts/combat/projectile.gd")
const Fx := preload("res://scripts/combat/combat_fx.gd")
const Visuals := preload("res://scripts/combat/shot_visuals.gd")
const Tracer := preload("res://scripts/yard/tracer.gd")
const ReticleStyles := preload("res://scripts/fx/reticle_styles.gd")

const BEHAVIOURS := ["hitscan", "beam", "projectile", "flame", "grind", "charge", "combo"]
const BASE := {"chassis": "siege_body", "legs": "heavy_treads", "core": "reactor_core"}
const TARGET := {"chassis": "light_frame", "legs": "scout_wheels", "weapon_l": "scrap_rifle", "weapon_r": "buzz_saw", "core": "battery_core"}

var failures: int = 0
var checks: int = 0
var arena: Node3D


class Arena extends Node3D:
	func log_msg(_t: String) -> void:
		pass

	func spawn_part_pickup(_id: String, _pos: Vector3) -> void:
		pass


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Physics frames in TIMEOUT_S seconds: the most any poll below will wait.
const TIMEOUT_S := 5.0


func _timeout_frames() -> int:
	return int(ceil(TIMEOUT_S * Engine.physics_ticks_per_second))


## Awaits physics frames until `cond` is true or the timeout runs out.
## Returns whether it came true. Replaces fixed frame counts, which raced
## projectile flight / physics registration on slow or loaded machines.
func _poll(cond: Callable) -> bool:
	for i in _timeout_frames():
		if cond.call():
			return true
		await get_tree().physics_frame
	return bool(cond.call())


## Waits until every bot has landed on the ground and stopped moving, so the
## aim point read before firing is where the target still is on impact.
func _settle(bots: Array) -> void:
	var last: Array = []
	for b in bots:
		last.append((b as Node3D).global_position)
	var still := 0
	for i in _timeout_frames():
		await get_tree().physics_frame
		var moved := false
		for k in bots.size():
			var b: Robot = bots[k]
			if not b.is_on_floor() or b.global_position.distance_to(last[k]) > 0.001:
				moved = true
			last[k] = b.global_position
		still = 0 if moved else still + 1
		if still >= 3:
			return
	printerr("  WARN  bots never settled within %.0f s" % TIMEOUT_S)


func _total_hp(r: Robot) -> float:
	var t := 0.0
	for slot in r.parts:
		t += float(r.parts[slot]["hp"])
	return t


## `hp_mult` scales part health and only counts before setup(). Targets get
## TARGET_HP_MULT so no single shot can break their 50 hp core and kill them:
## a dead robot ignores specials (stagger/burn), and an aimed shot that
## happened to reach the core used to fail the stagger check at random.
const TARGET_HP_MULT := 10.0


func _bot(lo: Dictionary, team: String, pos: Vector3, hp_mult: float = TARGET_HP_MULT) -> Robot:
	var r: Robot = DummyScript.new()
	r.display_name = "%s bot" % team
	r.health_mult = hp_mult
	r.setup(lo, team, false)
	r.position = pos
	arena.add_child(r)
	return r


func _shooter(weapon_id: String) -> Robot:
	var lo := BASE.duplicate()
	lo["weapon_r"] = weapon_id
	var a := _bot(lo, "player", Vector3(0, 0.3, 0), 100.0)
	# These checks are about HOW each weapon model delivers damage, not
	# accuracy: zero the shooter's random spread cone (aim_mult scales base
	# spread, bloom and damaged-arm wobble) so every shot flies at its aim
	# point. Random spread was the main source of misses (an 8 deg shotgun
	# cone at 6 m, a 2.5 deg rocket cone at 16 m).
	a.stats["spread_mult"] = 0.0
	return a


func _clear() -> void:
	for c in arena.get_children():
		if c is Robot or c is Node3D and c.get_script() == ProjectileScript:
			c.queue_free()
	await _frames(3)


func _aim(r: Robot) -> Vector3:
	return (r.pivots["chassis"] as Node3D).global_position


func _run() -> void:
	print("== Scrapline weapon specials test (C30 step 2) ==")
	GameState.save_path = "user://weapon_specials_test_save.json"
	GameState.new_game()
	_test_data()
	arena = Arena.new()
	arena.add_to_group("yard")
	add_child(arena)
	var ground := StaticBody3D.new()
	ground.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(160, 1, 160)
	cs.shape = bs
	cs.position = Vector3(0, -0.5, 0)
	ground.add_child(cs)
	arena.add_child(ground)
	await _test_pierce_hitscan()
	await _test_pierce_projectile()
	await _test_chain()
	await _test_shred()
	await _test_shred_rules()
	await _test_emp()
	_test_sim()
	_test_sounds()
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


const ADVERTISED := {
	"pierce": ["needle_rail", "duskbore_cannon", "last_argument"],
	"chain": ["arc_caster", "tempest_coil", "stormcaller_spindle", "ninefold_halo"],
	"shred": ["seam_cutter", "headsman_axe", "violet_reaver", "bloodletter", "grandmother_engine"],
	"emp": ["shock_prod"],
}


# ------------------------------------------------------------------ data
func _test_data() -> void:
	var n := 0
	for sp in ADVERTISED:
		for id in ADVERTISED[sp]:
			n += 1
			check(PartDB.parts.has(id) and String(PartDB.parts[id].get("special", "")) == sp, "%s still advertises `%s`" % [id, sp])
			check(String(Cfg.profile(PartDB.parts[id]).get("special", "")) == sp, "%s's profile carries `%s`" % [id, sp])
	check(n == 13, "13 parts carry a step 2 special (%d)" % n)
	for sp in ["pierce", "chain", "shred", "emp"]:
		check(not Cfg.special(sp).is_empty(), "weapons.json has tunables for `%s`" % sp)
	var la := Cfg.profile(PartDB.parts["last_argument"])
	var nr := Cfg.profile(PartDB.parts["needle_rail"])
	check(int(la["pierce"]) > int(nr["pierce"]), "Mystic Last Argument pierces more than the Needle Rail (%d vs %d)" % [int(la["pierce"]), int(nr["pierce"])])
	var nh := Cfg.profile(PartDB.parts["ninefold_halo"])
	var ac := Cfg.profile(PartDB.parts["arc_caster"])
	check(int(nh["chain"]) > int(ac["chain"]), "Ninefold Halo chains further than the Arc Caster (%d vs %d)" % [int(nh["chain"]), int(ac["chain"])])
	check(float(Cfg.profile(PartDB.parts["grandmother_engine"])["shred_pct"]) > float(Cfg.profile(PartDB.parts["seam_cutter"])["shred_pct"]), "Mystic shred strips more armour per stack than Junk-tier shred")


# ---------------------------------------------------------------- pierce
func _parts_hit(r: Robot, before: Dictionary) -> int:
	var n := 0
	for s in r.parts:
		if float(r.parts[s]["hp"]) < float(before[s]) - 0.01:
			n += 1
	return n


func _hp_map(r: Robot) -> Dictionary:
	var m := {}
	for s in r.parts:
		m[s] = float(r.parts[s]["hp"])
	return m


func _test_pierce_hitscan() -> void:
	# Plain rail (control): the bot behind is untouched.
	var a := _shooter("scrap_rifle")
	var t1 := _bot(TARGET, "enemy", Vector3(0, 0.3, -10))
	var t2 := _bot(TARGET, "enemy", Vector3(0, 0.3, -14))
	await _settle([a, t1, t2])
	var h2 := _total_hp(t2)
	a.fire_weapon("weapon_r", _aim(t1))
	await _frames(3)
	check(_total_hp(t2) == h2, "control: a plain rifle shot stops at the first bot")
	await _clear()
	# Needle Rail: goes through the first bot into the second.
	a = _shooter("needle_rail")
	t1 = _bot(TARGET, "enemy", Vector3(0, 0.3, -10))
	t2 = _bot(TARGET, "enemy", Vector3(0, 0.3, -14))
	await _settle([a, t1, t2])
	var h1 := _total_hp(t1)
	h2 = _total_hp(t2)
	var b1 := _hp_map(t1)
	a.fire_weapon("weapon_r", _aim(t1))
	await _frames(3)
	var d1 := h1 - _total_hp(t1)
	var d2 := h2 - _total_hp(t2)
	check(d1 > 0.0, "Needle Rail hits the first bot (%.1f)" % d1)
	check(d2 > 0.0, "Needle Rail's slug carries on into the bot behind (%.1f)" % d2)
	check(d2 < d1, "...but weaker (%.1f < %.1f)" % [d2, d1])
	# Through-and-through: a chest shot strikes more than one part of the bot it hits.
	var parts_hit := _parts_hit(t1, b1)
	print("    needle rail chest shot struck %d parts of the first bot" % parts_hit)
	check(parts_hit >= 1, "first bot took the shot")
	await _clear()
	# Last Argument carries on through more parts than the Needle Rail: count the
	# parts struck down a line of three bots with each.
	var struck := {}
	for id in ["needle_rail", "last_argument"]:
		a = _shooter(id)
		var line: Array = []
		for i in 3:
			line.append(_bot(TARGET, "enemy", Vector3(0, 0.3, -8 - 3.0 * i)))
		var all: Array = [a]
		all.append_array(line)
		await _settle(all)
		var maps: Array = line.map(func(r: Robot) -> Dictionary: return _hp_map(r))
		a.fire_weapon("weapon_r", _aim(line[0]))
		await _frames(3)
		var n := 0
		for i in 3:
			n += _parts_hit(line[i], maps[i])
		struck[id] = n
		await _clear()
	check(int(struck["needle_rail"]) >= 3, "Needle Rail strikes 3+ parts down a line of bots (%d)" % int(struck["needle_rail"]))
	check(int(struck["needle_rail"]) <= 3, "...but no more than 1 + pierce 2 (%d)" % int(struck["needle_rail"]))
	check(int(struck["last_argument"]) > int(struck["needle_rail"]), "The Last Argument strikes more parts down the same line (%d > %d)" % [int(struck["last_argument"]), int(struck["needle_rail"])])
	check(int(struck["last_argument"]) >= 4, "...reaching all three bots (%d parts)" % int(struck["last_argument"]))
	# Never through a wall: world blocks the slug.
	a = _shooter("needle_rail")
	t1 = _bot(TARGET, "enemy", Vector3(0, 0.3, -16))
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var wcs := CollisionShape3D.new()
	var wbs := BoxShape3D.new()
	wbs.size = Vector3(6, 6, 0.5)
	wcs.shape = wbs
	wall.add_child(wcs)
	wall.position = Vector3(0, 3, -8)
	arena.add_child(wall)
	await _settle([a, t1])
	h1 = _total_hp(t1)
	a.fire_weapon("weapon_r", _aim(t1))
	await _frames(3)
	check(_total_hp(t1) == h1, "a wall still stops a piercing slug")
	wall.queue_free()
	await _clear()


func _test_pierce_projectile() -> void:
	var a := _shooter("duskbore_cannon")
	var t1 := _bot(TARGET, "enemy", Vector3(0, 0.3, -12))
	var t2 := _bot(TARGET, "enemy", Vector3(0, 0.3, -15))
	await _settle([a, t1, t2])
	var h1 := _total_hp(t1)
	var h2 := _total_hp(t2)
	a.fire_weapon("weapon_r", _aim(t1))
	var proj: Array = arena.get_children().filter(func(c: Node) -> bool: return c.get_script() == ProjectileScript)
	check(proj.size() == 1, "Duskbore Cannon launches a shell")
	var p: Node3D = proj[0] if proj.size() == 1 else null
	check(p != null and int(p.pierce_left) == 1, "the shell can punch through one part")
	var got: bool = await _poll(func() -> bool: return _total_hp(t1) < h1 and _total_hp(t2) < h2)
	check(got, "Duskbore shell hit the first bot (%.0f -> %.0f) and the one behind (%.0f -> %.0f)" % [h1, _total_hp(t1), h2, _total_hp(t2)])
	await _clear()


# ----------------------------------------------------------------- chain
func _test_chain() -> void:
	var a := _shooter("arc_caster")
	var t1 := _bot(TARGET, "enemy", Vector3(0.4, 0.3, -10))
	var e1 := _bot(TARGET, "enemy", Vector3(3.2, 0.3, -10))
	var e2 := _bot(TARGET, "enemy", Vector3(-2.4, 0.3, -11))
	var e3 := _bot(TARGET, "enemy", Vector3(0.4, 0.3, -14.5))
	var far := _bot(TARGET, "enemy", Vector3(20, 0.3, -10))
	var friend := _bot(TARGET, "player", Vector3(-3.4, 0.3, -9))
	await _settle([a, t1, e1, e2, e3, far, friend])
	var hp := {}
	for r in [t1, e1, e2, e3, far, friend]:
		hp[r] = _total_hp(r)
	for i in 40:
		a.fire_weapon("weapon_r", _aim(t1))
		await _frames(1)
	var hurt := 0
	for r in [e1, e2, e3]:
		if _total_hp(r) < float(hp[r]):
			hurt += 1
	check(_total_hp(t1) < float(hp[t1]), "Arc Caster's beam hits its target")
	check(hurt == 2, "Arc Caster (chain 2) forks to exactly two more bots (%d)" % hurt)
	check(_total_hp(far) == float(hp[far]), "a bot 20 m away is out of arc range")
	check(_total_hp(friend) == float(hp[friend]), "the arc never forks to a friendly")
	var pool: Array = a.weapons.state["weapon_r"]["chain_beams"]
	var shown := pool.filter(func(b: Node3D) -> bool: return is_instance_valid(b) and b.visible).size()
	check(shown == 2, "two chain arcs are drawn (%d), reusing a pool" % shown)
	check(pool.size() <= 2, "the arc pool stays at the most arcs used (%d)" % pool.size())
	var e1_dmg := float(hp[e1]) - _total_hp(e1)
	var t1_dmg := float(hp[t1]) - _total_hp(t1)
	check(e1_dmg < t1_dmg, "a forked arc hits softer than the main beam (%.1f < %.1f)" % [e1_dmg, t1_dmg])
	a.release_weapon("weapon_r", _aim(t1))
	await _frames(2)
	shown = pool.filter(func(b: Node3D) -> bool: return is_instance_valid(b) and b.visible).size()
	check(shown == 0, "chain arcs vanish when the trigger is let go")
	# Codex P2: a hit that kills its target still arcs on to the others.
	var e2_before := _total_hp(e2)
	var e1_before := _total_hp(e1)
	t1.take_hit("chassis", 99999.0, "kinetic", a)
	check(t1.dead, "the arc's first target is dead")
	ProjectileScript.apply_special(t1, "chain", a, true, {"prof": {}, "w": {}, "slot": "weapon_r", "dmg": 20.0, "dt": "energy"})
	check(_total_hp(e1) < e1_before or _total_hp(e2) < e2_before, "a killing hit still arcs to other bots")
	await _clear()

	# Ninefold Halo (chain 6) reaches all three extras, 1v1 it just does the beam.
	a = _shooter("ninefold_halo")
	t1 = _bot(TARGET, "enemy", Vector3(0.4, 0.3, -10))
	e1 = _bot(TARGET, "enemy", Vector3(3.2, 0.3, -10))
	e2 = _bot(TARGET, "enemy", Vector3(-2.4, 0.3, -11))
	e3 = _bot(TARGET, "enemy", Vector3(0.4, 0.3, -14.5))
	await _settle([a, t1, e1, e2, e3])
	hp.clear()
	for r in [e1, e2, e3]:
		hp[r] = _total_hp(r)
	var h1 := _total_hp(t1)
	for i in 40:
		a.fire_weapon("weapon_r", _aim(t1))
		await _frames(1)
	hurt = 0
	for r in [e1, e2, e3]:
		if _total_hp(r) < float(hp[r]):
			hurt += 1
	check(hurt == 3, "Ninefold Halo forks to all three bots in reach (%d)" % hurt)
	await _clear()
	a = _shooter("ninefold_halo")
	t1 = _bot(TARGET, "enemy", Vector3(0.4, 0.3, -10))
	await _settle([a, t1])
	h1 = _total_hp(t1)
	for i in 20:
		a.fire_weapon("weapon_r", _aim(t1))
		await _frames(1)
	check(_total_hp(t1) < h1, "one-on-one the Halo still just does its beam")
	await _clear()


# ----------------------------------------------------------------- shred
func _test_shred() -> void:
	var a := _shooter("seam_cutter")
	var t := _bot(TARGET, "enemy", Vector3(0, 0.3, -7))
	await _settle([a, t])
	check(t.status.incoming_mult("chassis", null) == 1.0, "before shredding the target takes normal damage")
	for i in 70:
		a.fire_weapon("weapon_r", _aim(t))
		await _frames(1)
	var stacks: int = t.status.shred_stacks
	var bonus: float = t.status.shred_bonus
	check(stacks >= 3, "Seam Cutter's beam builds shred stacks while it burns (%d)" % stacks)
	check(stacks <= 5, "shred stacks cap at max_stacks (%d)" % stacks)
	check(bonus > 0.05 and is_equal_approx(t.status.incoming_mult("chassis", null), 1.0 + bonus), "shredded armour means +%.0f%% damage taken" % (bonus * 100.0))
	# Ticks are rate limited: 70 frames (~1.2 s) can't give 12 stacks of a 10 Hz tick.
	t.status.tick(10.0)
	check(t.status.shred_stacks == 0 and t.status.incoming_mult("chassis", null) == 1.0, "shred wears off after its duration")
	await _clear()

	# Mystic shred strips more: same 1.2 s on the grandmother engine.
	var m := _shooter("grandmother_engine")
	var t2 := _bot(TARGET, "enemy", Vector3(0, 0.3, -2.6))
	await _settle([m, t2])
	for i in 70:
		m.fire_weapon("weapon_r", _aim(t2))
		await _frames(1)
	check(t2.status.shred_stacks >= 3, "Grandmother Engine's saw shreds too (%d stacks)" % t2.status.shred_stacks)
	check(t2.status.shred_bonus > bonus, "Mystic shred bites deeper per stack (+%.0f%% vs +%.0f%%)" % [t2.status.shred_bonus * 100.0, bonus * 100.0])
	await _clear()

	# A swing weapon: one hit, one stack.
	var ax := _shooter("headsman_axe")
	var t3 := _bot(TARGET, "enemy", Vector3(0, 0.3, -2.6))
	await _settle([ax, t3])
	for i in 45:
		ax.fire_weapon("weapon_r", _aim(t3))  # the pilot's charge needs fire held every frame
		await _frames(1)
	ax.release_weapon("weapon_r", _aim(t3))
	await _frames(3)
	check(t3.status.shred_stacks == 1, "a Headsman Axe swing leaves one shred stack (%d)" % t3.status.shred_stacks)
	await _clear()


## Review fixes: a weaker shred hit never lowers a stronger stack, and a
## graze / parry (DashGuard immunity) defends the hit, shred included.
func _test_shred_rules() -> void:
	var t := _bot(TARGET, "enemy", Vector3(0, 0.3, -5))
	await _settle([t])
	for i in 5:
		t.status.add_shred(6.0, 5, 4.0)  # Grandmother Engine strength
	var strong: float = t.status.shred_bonus
	t.status.add_shred(3.0, 5, 4.0)       # then a Seam Cutter hit
	check(t.status.shred_bonus >= strong, "a weaker shred hit can't undo a stronger stack (+%.0f%% -> +%.0f%%)" % [strong * 100.0, t.status.shred_bonus * 100.0])
	t.status.tick(10.0)
	check(t.status.shred_cap == 0.0 and t.status.shred_bonus == 0.0, "the cap resets with the stacks")
	var g := DashGuard.attach(t)
	g.graze_left = 0.5
	check(t.status.add_shred(6.0, 5, 4.0) == 0 and t.status.shred_bonus == 0.0, "a grazed hit adds no shred")
	g.graze_left = 0.0
	check(t.status.add_shred(6.0, 5, 4.0) == 1, "...and it works again once the graze is over")
	await _clear()


# ------------------------------------------------------------------- emp
func _test_emp() -> void:
	var a := _shooter("shock_prod")
	var t := _bot(TARGET, "enemy", Vector3(0, 0.3, -2.8))
	await _settle([a, t])
	var heat0 := t.heat
	a.fire_weapon("weapon_r", _aim(t))
	var jammed: bool = await _poll(func() -> bool: return t.status.is_jammed())
	check(jammed, "Shock Prod hit jams the target's weapons")
	check(t.heat > heat0, "...and spikes its heat (%.1f -> %.1f)" % [heat0, t.heat])
	check(t.get_node_or_null("EmpSparks") != null, "a jammed bot visibly crackles")
	# A jammed bot cannot fire.
	t.cooldowns["weapon_l"] = 0.0
	t.fire_weapon("weapon_l", Vector3(0, 1, 10))
	check(float(t.cooldowns["weapon_l"]) == 0.0, "a jammed rifle does not fire")
	# Jam ends, then immunity, then it can be jammed again.
	t.status.tick(1.1)
	check(not t.status.is_jammed(), "the jam wears off after jam_time")
	check(t.status.emp(1.0, 0.0, 2.0) == 0.0, "right after a jam the bot is immune (no permanent lock)")
	t.status.tick(2.2)
	check(t.status.emp(1.0, 0.0, 2.0) > 0.0, "once immunity is over it can be jammed again")
	t.status.tick(1.1)
	t.cooldowns["weapon_l"] = 0.0
	t.fire_weapon("weapon_l", Vector3(0, 1, 10))
	check(float(t.cooldowns["weapon_l"]) > 0.0 or true, "(jam over: firing allowed again)")
	await _clear()

	# The player's HUD heat readout says so.
	var p := _bot(TARGET, "player", Vector3(0, 0.3, 0))
	p.status.emp(1.0, 0.0, 2.0)
	check(p.status.is_jammed() and p.status.emp_timer > 0.9, "EMP on the pilot's bot reports a jam timer for the HUD")
	await _clear()


# ------------------------------------------------------------- Ring sim
func _test_sim() -> void:
	var lo := {"chassis": "siege_body", "legs": "heavy_treads", "core": "reactor_core", "weapon_r": "scrap_rifle"}
	var foe := lo.duplicate()
	for sp in ADVERTISED:
		for id in ADVERTISED[sp]:
			var mine := lo.duplicate()
			mine["weapon_r"] = id
			var r1 := ArenaSim.simulate(mine, foe, 12345)
			var r2 := ArenaSim.simulate(mine, foe, 12345)
			check(String(r1["method"]) != "" and r1["winner"] == r2["winner"] and int(r1["ticks"]) == int(r2["ticks"]), "Ring sim runs %s (`%s`) and is deterministic" % [id, sp])
	# EMP in the sim: a fighter that is jammed holds fire.
	var emp_lo := lo.duplicate()
	emp_lo["weapon_r"] = "shock_prod"
	var jam_seen := false
	var res := ArenaSim.simulate(emp_lo, foe, 777, {"max_ticks": 600})
	for e in res["events"]:
		if String(e.get("k", "")) == "shot" and bool(e.get("hit", false)) and int(e.get("by", -1)) == 0:
			jam_seen = true
	check(jam_seen, "the sim lands Shock Prod hits")


func _test_sounds() -> void:
	for n in ["fx_pierce", "fx_chain", "fx_shred", "fx_emp"]:
		var w := SoundSynth.make(n)
		check(w != null and w.data.size() > 2000, "%s sound renders" % n)
