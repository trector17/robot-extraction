class_name RunTracker
extends Node
## Counts what the pilot does in one deployment for XP and the tracked
## Job Board jobs (JobBoard, C44): kills by tier (normal, Red Yard elite, rival, boss), melee
## elite kills, containers searched, parts stripped, time survived, time in
## the Red Yard, venting, parts lost. At run end it builds the XP debrief,
## banks XP into Progression (full on extract, death_fraction on a sever)
## and announces jobs that finished (they pay at the Job Board).
##
## DeployWorld hooks (marked "# progression:"):
##   RunTracker.attach(self)            end of _ready
##   RunTracker.run_ended(self, ok)     start of end_run (before the haul is banked)
## Loot hooks call RunTracker.notify(node, "search", kind) / "strip".

const GROUP := "run_tracker"
const SECURE_KINDS: Array[String] = ["locker", "server_rack", "safe"]
const KILL_LABELS := {"normal": "Rogue bots", "elite": "Red Yard elites", "rival": "Rival pilots", "boss": "Bosses"}

var world: Node
var player: PlayerRobot
var elapsed: float = 0.0
var red_seconds: float = 0.0
var visited_red: bool = false
var vented: bool = false
var kills: Dictionary = {"normal": 0, "elite": 0, "rival": 0, "boss": 0}
var melee_elite_kills: int = 0
var searches: Dictionary = {}     # container kind -> count
var hot_kills: Dictionary = {}    # C62: kills by tier made while the yard was a HOT ZONE
var hot_searches: Dictionary = {} # C62: searches by kind made in a HOT ZONE
var hot_xp_mult: float = 1.0      # C62: the yard's xp_mult (from the director)
var strips: int = 0
var parts_lost: int = 0
var last_stand_used: bool = false
var finished: bool = false
var result: Dictionary = {}
var _counted: Dictionary = {}
var _job_t: float = 0.0


# --------------------------------------------------------------- hooks
## Creates the tracker for a DeployWorld (needs world.player).
static func attach(w: Node) -> RunTracker:
	var t := RunTracker.new()
	t.name = "RunTracker"
	t.world = w
	w.add_child(t)
	t.bind(w.get("player") as PlayerRobot)
	return t


static func find(n: Node) -> RunTracker:
	if n == null or not n.is_inside_tree():
		return null
	return n.get_tree().get_first_node_in_group(GROUP) as RunTracker


static func notify(n: Node, event: String, arg: String = "") -> void:
	var t := find(n)
	if t:
		t.note(event, arg)


## Banks the run. Safe to call when no tracker exists.
static func run_ended(w: Node, extracted: bool) -> Dictionary:
	var t := find(w)
	return t.finish(extracted) if t else {}


# ------------------------------------------------------------- tracking
func _ready() -> void:
	add_to_group(GROUP)


func bind(p: PlayerRobot) -> void:
	JobBoard.newly_done()  # jobs finished back in the hub were already shown there
	player = p
	if player == null:
		return
	player.hit_landed.connect(_on_hit_landed)
	player.part_destroyed.connect(func(_slot: String, _intact: bool) -> void: parts_lost += 1)


func _process(delta: float) -> void:
	if finished or player == null or not is_instance_valid(player) or player.dead:
		return
	elapsed += delta
	if player.is_venting():
		vented = true
	if _zone() == "red":
		visited_red = true
		red_seconds += delta
	_job_t -= delta
	if _job_t <= 0.0:
		_job_t = 0.5
		_announce_jobs()  # stat jobs (kills, searches, boss) count through HubState.stats


func _zone() -> String:
	if world and world.get("player_zone") != null:
		return String(world.get("player_zone"))
	return "outer"


func _on_hit_landed(target: Robot, _slot: String, _amount: float, _broke: bool) -> void:
	if target == null or not target.dead or target == player or target.in_wreck_hit:  # wreck shredding
		return
	var key := target.get_instance_id()
	if _counted.has(key):
		return
	_counted[key] = true
	# The killing hit's own weapon slot (set by WeaponSystem while the hit
	# lands): projectiles, gadgets and burn carry none, so they never count
	# as melee, and an earlier swing can't tag a later gun kill.
	var src := player.hit_weapon_slot
	var melee := false
	if src != "" and player.parts.has(src):
		melee = String(player.weapon_data(src).get("kind", "")) == "melee"
	note_kill(kill_tier(target), melee)
	if target.has_meta("boss"):
		_challenge("red_boss_kills" if String(target.get_meta("zone", "")) == "red" else "outer_boss_kills", 1)


static func kill_tier(r: Node) -> String:
	if r.has_meta("boss"):
		return "boss"
	if r is RivalRobot:
		return "rival"
	if String(r.get_meta("zone", "")) == "red":
		return "elite"
	return "normal"


func note_kill(tier: String, melee: bool = false) -> void:
	if finished:
		return
	kills[tier] = int(kills.get(tier, 0)) + 1
	if _hot():
		hot_kills[tier] = int(hot_kills.get(tier, 0)) + 1
	_challenge("kills", 1)
	if world and world.get("map_id") != null:
		_challenge("kills_" + String(world.get("map_id")), 1)
	match tier:
		"rival": _challenge("rival_kills", 1)
		"boss": _challenge("boss_kills", 1)
		"elite":
			if melee:
				melee_elite_kills += 1
				_challenge("elite_melee_kills", 1)


## Generic event from hooks: "search" (arg = container kind), "strip",
## "last_stand".
func note(event: String, arg: String = "") -> void:
	if finished:
		return
	match event:
		"search":
			var k := arg if arg != "" else "box"
			searches[k] = int(searches.get(k, 0)) + 1
			if _hot():
				hot_searches[k] = int(hot_searches.get(k, 0)) + 1
			_challenge("searches", total_searches(), true)
			if SECURE_KINDS.has(k):
				_challenge("secure_searches", 1)
		"strip":
			strips += 1
			_challenge("strips", 1)
		"last_stand":
			last_stand_used = true


## C62: true while the yard is a HOT ZONE (and remembers its XP multiplier).
func _hot() -> bool:
	var m := EnemyDirector.hot_mult(self, "xp_mult")
	if m == 1.0:
		return false
	hot_xp_mult = m
	return true


func total_searches() -> int:
	var n := 0
	for k in searches:
		n += int(searches[k])
	return n


func _challenge(type: String, amount: int, run_value: bool = false) -> void:
	JobBoard.bump(type, amount, run_value)
	_announce_jobs()


func _announce_jobs() -> void:
	for def in JobBoard.newly_done():
		_announce(def)


func _announce(def: Dictionary) -> void:
	if world == null:
		return
	world.call("log_msg", "JOB DONE: %s  (tear it off at the Job Board: %s)" % [def.get("text", ""), JobBoard.reward_text(def)])
	if world.has_method("_banner"):
		world.call("_banner", "JOB DONE\n%s" % def.get("text", ""), 2.5)


# ------------------------------------------------------------- run end
## Snapshot of everything XP is paid for.
func counts(extracted: bool) -> Dictionary:
	var part_tiers: Array = []
	var refined := 0
	if player:
		for i in player.cargo_parts.size():
			var id := String(player.cargo_parts[i])
			var inst: Dictionary = player.cargo_instances[i] if i < player.cargo_instances.size() else {}
			var t := mini(int(PartDB.get_part(id).get("tier", 1)) + int(inst.get("refine", 0)), PartDB.TIER_NAMES.size() - 1)
			part_tiers.append(t)
			if t >= 3:
				refined += 1
			# Parts carried inside a chassis hold (Holds) count too.
			for he in Holds.entries(inst):
				if String(he["kind"]) != "part":
					continue
				var hi: Dictionary = he["ref"]
				var ht := mini(int(PartDB.get_part(String(he["id"])).get("tier", 1)) + int(hi.get("refine", 0)), PartDB.TIER_NAMES.size() - 1)
				part_tiers.append(ht)
				if ht >= 3:
					refined += 1
	var crates: Array = []
	if extracted and player and player.carried_crate != null and is_instance_valid(player.carried_crate):
		crates.append(int(player.carried_crate.tier))
	return {
		"kills": kills.duplicate(),
		"searches": searches.duplicate(),
		"hot_kills": hot_kills.duplicate(),
		"hot_searches": hot_searches.duplicate(),
		"hot_xp_mult": hot_xp_mult,
		"crates": crates,
		"parts": part_tiers,
		"refined_parts": refined,
		"seconds": elapsed,
		"visited_red": visited_red,
		"map": String(world.get("map_id")) if world and world.get("map_id") != null else "",
		"junk": bool(world.get("junk_run")) if world and world.get("junk_run") != null else false,
	}


## Pure XP math for a run. Returns the debrief without challenges or levels.
static func compute_breakdown(c: Dictionary, extracted: bool) -> Dictionary:
	var cfg := Progression.xp_cfg()
	var lines: Array = []
	var kxp: Dictionary = cfg.get("kill", {})
	var ck: Dictionary = c.get("kills", {})
	for tier in ["normal", "elite", "rival", "boss"]:
		var n := int(ck.get(tier, 0))
		if n > 0:
			lines.append({"label": String(KILL_LABELS[tier]), "count": n, "xp": n * int(kxp.get(tier, 25))})
	var cxp: Dictionary = cfg.get("container", {})
	var sxp := 0
	var scount := 0
	var cs: Dictionary = c.get("searches", {})
	for k in cs:
		scount += int(cs[k])
		sxp += int(cs[k]) * int(cxp.get(String(k), cxp.get("default", 12)))
	if scount > 0:
		lines.append({"label": "Containers searched", "count": scount, "xp": sxp})
	var crates: Array = c.get("crates", [])
	if not crates.is_empty():
		var x := 0
		for t in crates:
			x += int(t) * int(cfg.get("crate_extracted_per_tier", 120))
		lines.append({"label": "Crates extracted", "count": crates.size(), "xp": x})
	var parts: Array = c.get("parts", [])
	if not parts.is_empty():
		var x := 0
		for t in parts:
			x += int(cfg.get("part_base", 20)) + int(cfg.get("part_per_tier", 10)) * int(t)
		lines.append({"label": "Parts salvaged", "count": parts.size(), "xp": x})
	# C62: kills and searches made while the yard was a HOT ZONE pay
	# (xp_mult - 1) extra, as its own debrief line.
	var hot_base := 0
	var hot_n := 0
	var hk: Dictionary = c.get("hot_kills", {})
	for tier in hk:
		hot_n += int(hk[tier])
		hot_base += int(hk[tier]) * int(kxp.get(String(tier), 25))
	var hs: Dictionary = c.get("hot_searches", {})
	for k in hs:
		hot_n += int(hs[k])
		hot_base += int(hs[k]) * int(cxp.get(String(k), cxp.get("default", 12)))
	var hot_xp := int(round(hot_base * (float(c.get("hot_xp_mult", 1.0)) - 1.0)))
	if hot_xp > 0:
		lines.append({"label": "HOT ZONE bonus", "count": hot_n, "xp": hot_xp})
	var secs := float(c.get("seconds", 0.0))
	var surv := mini(int(secs / maxf(0.1, float(cfg.get("survival_seconds_per_xp", 5)))), int(cfg.get("survival_cap", 360)))
	if surv > 0:
		lines.append({"label": "Time linked", "count": int(secs), "xp": surv, "time": true})
	if extracted:
		lines.append({"label": "Extraction bonus", "count": 0, "xp": int(cfg.get("extract_bonus", 150))})
	var subtotal := 0
	for l in lines:
		subtotal += int(l["xp"])
	# C41: a free junkyard bot risks nothing, so it earns junk_xp_mult (half)
	# and never gets the Red Yard multiplier.
	var junk := bool(c.get("junk", false))
	# C43: harder maps pay more (map_mult) and every boss kill raises the run
	# multiplier (boss_mult_per_kill, capped at boss_mult_max).
	var map_mult := float((cfg.get("map_mult", {}) as Dictionary).get(String(c.get("map", "")), 1.0))
	var bosses := int(ck.get("boss", 0))
	var boss_mult := minf(1.0 + bosses * float(cfg.get("boss_mult_per_kill", 0.0)), maxf(1.0, float(cfg.get("boss_mult_max", 1.0)))) if bosses > 0 else 1.0
	var red_mult := float(cfg.get("red_yard_mult", 1.5)) if bool(c.get("visited_red", false)) and not junk else 1.0
	var junk_mult := float(cfg.get("junk_xp_mult", 0.5)) if junk else 1.0
	var frac := 1.0 if extracted else float(cfg.get("death_fraction", 0.35))
	var run_xp := int(round(subtotal * map_mult * boss_mult * red_mult * junk_mult * frac))
	return {"extracted": extracted, "lines": lines, "subtotal": subtotal, "red_mult": red_mult,
		"map_mult": map_mult, "boss_mult": boss_mult, "map": String(c.get("map", "")),
		"junk_mult": junk_mult, "death_fraction": frac, "run_xp": run_xp, "junk": junk}


## Evaluates extraction jobs and banks XP. Returns the
## debrief (also stored as Progression.last_debrief).
func finish(extracted: bool) -> Dictionary:
	if finished:
		return result
	finished = true
	var c := counts(extracted)
	NewsWire.note_tracker(self, extracted, c)  # C96: the hub ticker reports this run
	if extracted and player:
		_challenge("extract_refined", int(c["refined_parts"]), true)
		var end_zone := String(world.call("zone_of", player.global_position)) if world and world.has_method("zone_of") else _zone()
		if end_zone == "red" and not vented:
			_challenge("red_extract_no_vent", 1, true)
		if not (c["crates"] as Array).is_empty():
			_challenge("extract_crate", 1, true)
		if parts_lost == 0:
			_challenge("extract_untouched", 1, true)
		for id in JobBoard.tracked():
			var def := JobBoard.def(String(id))
			if String(def.get("type", "")) == "extract_fast":
				var pr: Dictionary = def.get("params", {})
				if elapsed <= float(pr.get("seconds", 360)) and (c["parts"] as Array).size() >= int(pr.get("parts", 3)):
					_challenge("extract_fast", 1, true)
	var b := compute_breakdown(c, extracted)
	# Finished jobs pay at the Job Board (the debrief names them, live).
	JobBoard._save()  # job progress from this run
	# C58: extract streak. Settled here (start of end_run) so DeployWorld can
	# read b["streak"] for the Scrap bonus before the haul is banked.
	var st := ExtractStreak.settle(extracted, bool(c.get("junk", false)))
	b["streak"] = st
	if float(st["xp_bonus"]) > 0.0 and int(b["run_xp"]) > 0:
		var sb := int(round(int(b["run_xp"]) * float(st["xp_bonus"])))
		b["streak_bonus"] = sb
		b["run_xp"] = int(b["run_xp"]) + sb
	# home: a night in the base bunk boosts this run's XP once (applied after the
	# Red Yard / death multipliers; a 0-XP run doesn't use the rest up).
	if int(b["run_xp"]) > 0 and HomeBase.is_rested():
		var rest_mult := HomeBase.take_rested_bonus()
		var bonus := int(round(int(b["run_xp"]) * (rest_mult - 1.0)))
		b["rested_bonus"] = bonus
		b["run_xp"] = int(b["run_xp"]) + bonus
		b["rested"] = true
	# C87: finished sets in the Collector's Case add a permanent XP perk.
	var case_pct := CollectorCase.perk_pct("xp")
	if int(b["run_xp"]) > 0 and case_pct > 0.0:
		var case_bonus := int(round(int(b["run_xp"]) * case_pct / 100.0))
		b["case_bonus"] = case_bonus
		b["run_xp"] = int(b["run_xp"]) + case_bonus
	b["total"] = int(b["run_xp"])
	b["xp_before"] = Progression.xp
	b["level_before"] = Progression.level()
	Progression.award_xp(int(b["total"]))
	b["xp_after"] = Progression.xp
	b["level_after"] = Progression.level()
	b["seen"] = false
	var lt := Progression.lifetime
	lt["runs"] = int(lt.get("runs", 0)) + 1
	if extracted:
		lt["extracts"] = int(lt.get("extracts", 0)) + 1
	var nk := 0
	for k in kills:
		nk += int(kills[k])
	lt["kills"] = int(lt.get("kills", 0)) + nk
	# C89 milestones: kills by type and containers searched.
	for k in kills:
		lt["kills_" + String(k)] = int(lt.get("kills_" + String(k), 0)) + int(kills[k])
	lt["searches"] = int(lt.get("searches", 0)) + total_searches()
	lt["best_run"] = maxi(int(lt.get("best_run", 0)), int(b["total"]))
	Progression.last_debrief = b
	result = b
	return b
