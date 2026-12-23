class_name ExitPlan
extends RefCounted
## C47 (improvements N11): real exit choice.
## Each run only some Outer Yard exits are live, so "head to the closest
## beacon" stops being automatic. maps.<id>.extracts lists every candidate;
## Outer Yard entries with a "kind" are special exits:
##   hack  - hold Interact at the terminal (hack_seconds, raises alert)
##   toll  - press Interact at the meter to pay toll_credits (or toll_scrap)
##   crate - a crate lift: carry or drop a locked crate on the pad and only the
##           crate is sent to base storage (Tyler 12/16). Not a pilot exit,
##           never rolled: every raid has one in the Outer Yard (and the Red
##           Yard where the map lists one), and the raid clock never closes it.
## maps.<id>.exit_roll {"plain": [min, max], "special": [min, max]} picks
## how many of each are live. Red Yard lifts are always live (one-way rule).
##
## The roll is seeded by map + GameState.runs, so the Intel Table and the
## mech bay map card show the same exits the yard then builds. The raid
## clock (D3) schedules only the live Outer Yard exits, the last of them
## still at its lowest mark (~10:00 left, then Red Yard lifts only).

const DEFAULT_ROLL := {"plain": [1, 2], "special": [1, 2]}


static func roll_cfg(map_id: String) -> Dictionary:
	var out := DEFAULT_ROLL.duplicate(true)
	var c: Variant = MapDB.get_map(map_id).get("exit_roll", {})
	if c is Dictionary:
		for k in c:
			out[k] = c[k]
	return out


static func is_special(e: Dictionary) -> bool:
	return String(e.get("kind", "")) != "" and String(e.get("zone", "outer")) != "red"


## Ids of the Outer Yard exits live on run number `runs` (default: the next run).
static func active_ids(map_id: String, runs: int = -1) -> Array:
	if runs < 0:
		runs = GameState.runs
	var plain: Array = []
	var special: Array = []
	for e in MapDB.extracts(map_id):
		var d: Dictionary = e
		if String(d.get("zone", "outer")) == "red":
			continue
		if is_crate_lift(d):
			continue  # always live, added below
		(special if is_special(d) else plain).append(String(d.get("id", "")))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("exits|%s|%d" % [map_id, runs])
	var cfg := roll_cfg(map_id)
	var out: Array = []
	out.append_array(_pick(plain, cfg.get("plain", [1, 2]), rng, 1))
	out.append_array(_pick(special, cfg.get("special", [1, 2]), rng, 0))
	for e in MapDB.extracts(map_id):  # crate lifts are on every raid
		if is_crate_lift(e) and String((e as Dictionary).get("zone", "outer")) != "red":
			out.append(String((e as Dictionary).get("id", "")))
	return out


static func is_crate_lift(e: Variant) -> bool:
	if e is ExtractPoint:
		return (e as ExtractPoint).kind == "crate"
	return e is Dictionary and String((e as Dictionary).get("kind", "")) == "crate"


static func _pick(pool: Array, range_v: Variant, rng: RandomNumberGenerator, at_least: int) -> Array:
	var lo := at_least
	var hi := pool.size()
	if range_v is Array and (range_v as Array).size() == 2:
		lo = maxi(at_least, int(range_v[0]))
		hi = int(range_v[1])
	hi = clampi(hi, 0, pool.size())
	lo = clampi(lo, 0, hi)
	var n := rng.randi_range(lo, hi)
	var p := pool.duplicate()
	for i in range(p.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t: Variant = p[i]
		p[i] = p[j]
		p[j] = t
	var out := p.slice(0, n)
	# Keep map order so lists read the same everywhere.
	out.sort_custom(func(a: String, b: String) -> bool: return pool.find(a) < pool.find(b))
	return out


## The extract configs the yard builds: every Red Yard lift plus the live
## Outer Yard exits. `ids` overrides the roll (tests, DeployWorld meta "exits").
static func live_extracts(map_id: String, ids: Variant = null) -> Array:
	var act: Array = ids if ids is Array else active_ids(map_id)
	var out: Array = []
	for e in MapDB.extracts(map_id):
		var d: Dictionary = e
		if String(d.get("zone", "outer")) == "red" or act.has(String(d.get("id", ""))):
			out.append(d)
	return out


## Briefing line: "Live exits: Port Beacon · Signal Relay (hack the terminal)".
static func briefing_line(map_id: String, runs: int = -1) -> String:
	var act := active_ids(map_id, runs)
	var names: Array = []
	for e in MapDB.extracts(map_id):
		var d: Dictionary = e
		if not act.has(String(d.get("id", ""))) or is_crate_lift(d):
			continue
		var k := String(d.get("kind", ""))
		names.append(String(d.get("name", "")) + ("" if k == "" else " (%s)" % ExtractPoint.kind_text(k)))
	var lifts: Array = []
	for e in MapDB.extracts(map_id):
		if is_crate_lift(e) and String((e as Dictionary).get("zone", "outer")) != "red":
			lifts.append(String((e as Dictionary).get("name", "")))
	return "Live exits: " + " · ".join(names) + ("" if lifts.is_empty() else " · Crate lift: " + ", ".join(lifts))


## Same line from the yard's built beacons (honours a test override).
static func live_line(points: Array) -> String:
	var names: Array = []
	for p in points:
		var ep := p as ExtractPoint
		if ep != null and ep.zone != "red" and not is_crate_lift(ep):
			names.append(ep.display_name + ("" if ep.kind == "" else " (%s)" % ExtractPoint.kind_text(ep.kind)))
	return "Live exits: " + " · ".join(names)


## "Crate lift: Cargo Chute (north, 285 m from the drop) · Red Yard: Vault Hoist
## (north-east, 395 m)". Every raid has these (Tyler 12/16).
static func crate_line(map_id: String) -> String:
	var spawn := MapDB.v3(MapDB.get_map(map_id).get("spawn", [0, 0]))
	var parts: Array = []
	for e in MapDB.extracts(map_id):
		var d: Dictionary = e
		if not is_crate_lift(d):
			continue
		var p := MapDB.v3(d["pos"])
		var txt := "%s (%s, %d m%s)" % [String(d.get("name", "Crate lift")), compass(spawn, p), int(spawn.distance_to(p)), " from the drop" if parts.is_empty() else ""]
		parts.append(("Red Yard: " if String(d.get("zone", "outer")) == "red" else "") + txt)
	if parts.is_empty():
		return ""
	return "Crate lift: " + " · ".join(parts) + ". Bring or drop a locked crate on the pad: only the crate goes home."


## 8-way compass from  to  (north is -z on these maps).
static func compass(a: Vector3, b: Vector3) -> String:
	var d := Vector2(b.x - a.x, -(b.z - a.z))
	if d.length() < 1.0:
		return "here"
	var names := ["east", "north-east", "north", "north-west", "west", "south-west", "south", "south-east"]
	return names[int(round(fposmod(d.angle(), TAU) / (TAU / 8.0))) % 8]


# ------------------------------------------------------------- crate lifts
## How far past the pad's edge a dropped crate still counts as "on the pad".
const CRATE_DROP_REACH := 4.0


## Tyler 12/16: a crate lift sends ONLY the crate home. DeployWorld calls
## this every frame for every crate pad (`player_on` = the pilot is standing
## on it). A crate carried onto the pad, or dropped ([G]) on / within
## CRATE_DROP_REACH m of it, lifts after the extract hold time. The pilot
## stays in the raid; this never runs the pilot's extract hold.
static func crate_pad_tick(world: Node, p: ExtractPoint, delta: float, player_on: bool) -> void:
	var player: Node3D = world.get("player")
	if p.is_closed() or player == null:
		p.crate_hold = 0.0
		return
	var carried: Variant = player.get("carried_crate") if player_on else null
	var crate: LockedCrate = carried as LockedCrate if carried != null and is_instance_valid(carried) else dropped_crate_near(p)
	var near := player_on or Vector2(player.global_position.x - p.global_position.x, player.global_position.z - p.global_position.z).length() < p.radius + 8.0
	if crate == null:
		p.crate_hold = 0.0
		if p.is_open():
			p.relock()
		if player_on:
			_prompt(player, "%s: CRATE LIFT · carry or drop a locked crate here and only the crate goes to base storage" % p.display_name)
		return
	if p.is_locked():
		p.unlock()
		world.call("log_msg", "%s: crate clamps engaged. Lifting it to base storage." % p.display_name)
	var need := float(world.get("hold_seconds"))
	p.crate_hold += delta
	if near:
		var how := "Hold the pad" if crate == carried else "Crate on the pad"
		_prompt(player, "%s: lifting %s to base storage · %ds (you stay in the raid)" % [how, crate.display_name, ceili(maxf(0.0, need - p.crate_hold))], true)
	if p.crate_hold >= need:
		world.call("lift_crate", p, crate)


## A locked crate lying on (or right next to) the pad, not carried.
static func dropped_crate_near(p: ExtractPoint) -> LockedCrate:
	if not p.is_inside_tree():
		return null
	var best: LockedCrate = null
	var best_d := p.radius + CRATE_DROP_REACH
	for n in p.get_tree().get_nodes_in_group(LockedCrate.GROUP):
		var c := n as LockedCrate
		if c == null or not is_instance_valid(c) or c.carried or not c.is_inside_tree():
			continue
		var d := Vector2(c.global_position.x - p.global_position.x, c.global_position.z - p.global_position.z).length()
		if d <= best_d:
			best_d = d
			best = c
	return best


# ------------------------------------------------------------- in the yard
## Called by DeployWorld while the player stands on a special exit.
## Returns true when the pad will extract them right now.
static func on_pad(world: Node, p: ExtractPoint, delta: float) -> bool:
	var player: Node = world.get("player")
	if p.is_closed() or player == null:
		return false
	if p.kind == "crate":
		crate_pad_tick(world, p, delta, true)
		return false
	if p.is_open():
		return true
	var busy: bool = bool(player.call("has_interact_target")) or not bool(player.call("input_active")) or not bool(player.call("can_act"))
	if busy:
		p.interact_armed = false
		return false
	if Input.is_action_just_pressed("interact"):
		p.interact_armed = true
	var held := p.interact_armed and Input.is_action_pressed("interact")
	if p.kind == "hack":
		if held:
			hack_tick(world, p, delta)
			if p.is_locked():
				_prompt(player, "Hacking %s... %d%% · stay on the pad, it's loud" % [p.display_name, int(p.hack_progress / p.hack_seconds * 100.0)], true)
		else:
			p.interact_armed = false
			_prompt(player, "Hold [E] to hack the %s terminal (%ds, raises alert)%s" % [p.display_name, ceili(p.hack_seconds), "" if p.hack_progress <= 0.0 else " · %d%% done" % int(p.hack_progress / p.hack_seconds * 100.0)])
	elif p.kind == "toll":
		if p.interact_armed and Input.is_action_just_pressed("interact"):
			p.interact_armed = false
			var how := pay_toll(world, p)
			if how == "":
				world.call("log_msg", "%s toll: %d Credits or %d Scrap. You can't cover it." % [p.display_name, p.toll_credits, p.toll_scrap])
		if p.is_locked():
			_prompt(player, "Press [E] to pay the %s toll: %d Credits (or %d Scrap)" % [p.display_name, p.toll_credits, p.toll_scrap])
	return false


## Hack progress; tests call it directly. Each second adds alert.
static func hack_tick(world: Node, p: ExtractPoint, delta: float) -> void:
	if not p.is_locked() or p.kind != "hack":
		return
	p.hack_progress += delta
	p.hack_tick_msec = Time.get_ticks_msec()
	if world.has_method("add_alert"):
		world.call("add_alert", 1.5 * delta, "")
	if p.hack_progress >= p.hack_seconds:
		p.unlock()
		if world.has_method("add_alert"):
			world.call("add_alert", 12.0, "terminal hacked")
		world.call("log_msg", "%s hacked: the beacon is open. Every bot nearby heard it." % p.display_name)


## Pays a toll exit: Credits first, then banked Scrap, then the Scrap in
## your cargo. Returns "credits" / "scrap" / "cargo", or "" if you can't pay.
static func pay_toll(world: Node, p: ExtractPoint) -> String:
	if not p.is_locked() or p.kind != "toll":
		return ""
	var how := ""
	if LootVault.balance("credits") >= p.toll_credits and LootVault.change("credits", -p.toll_credits, "exit toll"):
		how = "credits"
	elif LootVault.balance("scrap") >= p.toll_scrap and LootVault.change("scrap", -p.toll_scrap, "exit toll"):
		how = "scrap"
	else:
		var player: Node = world.get("player")
		if player != null and int(player.get("cargo_scrap")) >= p.toll_scrap:
			player.set("cargo_scrap", int(player.get("cargo_scrap")) - p.toll_scrap)
			how = "cargo"
	if how == "":
		return ""
	p.unlock()
	var paid := "%d Credits" % p.toll_credits if how == "credits" else "%d Scrap%s" % [p.toll_scrap, " from your cargo" if how == "cargo" else ""]
	world.call("log_msg", "%s toll paid (%s). The boom lifts: hold the pad to extract." % [p.display_name, paid])
	return how


static func _prompt(player: Node, text: String, force: bool = false) -> void:
	if force or String(player.get("prompt_text")) == "":
		player.set("prompt_text", text)
