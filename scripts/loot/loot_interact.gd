class_name LootInteract
extends Node
## The player's hands for world loot: searching containers, lifting and
## dropping locked crates, and handing drops to the cargo hold. Lives as a
## child node of the PlayerRobot, which calls handle() from its interact
## step. Static helpers are used by the yard (run end) and wreck pockets.

const SEARCH_RANGE := 3.0
const CRATE_RANGE := 3.0
const CARRY_HEIGHT := 1.1
## World objects with interact_available(player), interact_range(),
## interact_time(player) (<0 = blocked, 0 = instant), interact_prompt(player),
## interact_noise() and interact_complete(player): LockedRoom, DigSite.
const INTERACT_GROUP := "loot_interactables"
const PadInputScript := preload("res://scripts/input/pad_input.gd")

var player: PlayerRobot
var progress: float = 0.0
var _target: Node3D = null
var _noise_sent: bool = false


func _ready() -> void:
	player = get_parent() as PlayerRobot
	LockedCrate.ensure_input()


# ------------------------------------------------------------ per frame
## Called from PlayerRobot._handle_interact. Returns true when world loot
## was the closest thing to interact with (the robot then skips pickups
## and wreck stripping this frame).
func handle(delta: float, pickup: Node3D, wreck: Node3D) -> bool:
	if player == null or not player.can_act():
		_reset()
		return false
	var crate := player.carried_crate
	if crate != null and Input.is_action_just_pressed(LockedCrate.DROP_ACTION):
		drop_crate()
		return true

	var target := _nearest_target()
	if target == null:
		_reset()
		if player.carried_crate != null:
			player.prompt_text = "Carrying %s (%d wt, %s)  %s Drop" % [player.carried_crate.display_name, player.carried_crate.carry_weight(), slow_text(player, player.carried_crate.tier), _drop_tag()]
			if LootVault.lift_would_overflow():
				player.prompt_text += "\n" + LootVault.lift_warning()
		return false
	if not _beats(target, pickup, wreck):
		_reset()
		return false
	if target != _target:
		_reset()
		_target = target

	if target is LockedCrate:
		_handle_crate(delta, target as LockedCrate)
	elif target.is_in_group(INTERACT_GROUP):
		_handle_generic(delta, target)
	else:
		_handle_container(delta, target as LootContainer)
	return true


## Containers open on a single tap of [E]: no hold, no search bar. The
## loot window then reveals what's inside item by item (LootScreen). The
## alert noise a search makes goes off when an unsearched container opens.
func _handle_container(_delta: float, c: LootContainer) -> void:
	if c.is_searched:
		player.prompt_text = "Press [E] to open %s (%d left)" % [c.display_name, c.contents.size()]
	else:
		player.prompt_text = "Press [E] to search %s" % c.display_name
		var found := c.scan_line()
		if found != "":  # Salvage Scanner
			player.prompt_text += " · SCAN: " + found
	if Input.is_action_just_pressed("interact"):
		tap_open(c)


## What one tap of [E] on a container does: the search noise (first time
## only; Soft Touch lowers it), then the loot window (or a take in tests).
func tap_open(c: LootContainer) -> void:
	if not c.is_searched:
		player.get_tree().call_group("yard", "on_loot_noise", c.global_position, c.noise * Perks.mult("loot_noise"))  # progression: Soft Touch
	_reset()
	open_or_take(c)


func _handle_crate(delta: float, crate: LockedCrate) -> void:
	if player.carried_crate != null:
		player.prompt_text = "Already hauling a crate. %s Drop it first" % _drop_tag()
		return
	if Input.is_action_pressed("interact"):
		progress += delta * Perks.mult("search_speed")  # progression: Quick Hands
		player.prompt_text = "Lifting %s... %d%%" % [crate.display_name, int(minf(progress / LockedCrate.PICKUP_TIME, 1.0) * 100.0)]
		if progress >= LockedCrate.PICKUP_TIME:
			_reset()
			pick_up_crate(crate)
	else:
		progress = 0.0
		player.prompt_text = "Hold [E] to lift %s (tier %d, %d wt: %s)" % [crate.display_name, crate.tier, crate.carry_weight(), slow_text(player, crate.tier)]
		if LootVault.lift_would_overflow():
			player.prompt_text += "\n" + LootVault.lift_warning()


## The container / crate / door / dig site that Interact would drive this
## frame, given the nearest pickup and salvageable wreck (either may be
## null), or null when one of those is at least as close (they win ties) or
## nothing is in reach. The same rule handle() applies; PlayerRobot's
## interact_target() (and so the HUD hint) reads it from here.
func world_target(pickup: Node3D, wreck: Node3D) -> Node3D:
	var target := _nearest_target()
	return target if target != null and _beats(target, pickup, wreck) else null


func _beats(target: Node3D, pickup: Node3D, wreck: Node3D) -> bool:
	var td := _flat_dist(target)
	if pickup != null and _flat_dist(pickup) <= td:
		return false
	if wreck != null and _flat_dist(wreck) <= td:
		return false
	return true


## True when a container or crate is in reach, so other Interact users
## (the Red Yard gate) stand aside: one press, one target.
func has_target() -> bool:
	return _nearest_target() != null


func _handle_generic(delta: float, o: Node3D) -> void:
	var need := float(o.call("interact_time", player))
	var prompt := String(o.call("interact_prompt", player))
	if need < 0.0:
		player.prompt_text = prompt
		return
	if need == 0.0:
		player.prompt_text = prompt
		if Input.is_action_just_pressed("interact"):
			o.call("interact_complete", player)
		return
	if Input.is_action_pressed("interact"):
		if not _noise_sent:
			_noise_sent = true
			player.get_tree().call_group("yard", "on_loot_noise", o.global_position, float(o.call("interact_noise")))
		progress += delta
		player.prompt_text = "%s... %d%%" % [String(o.call("interact_verb")), int(minf(progress / need, 1.0) * 100.0)]
		if progress >= need:
			_reset()
			o.call("interact_complete", player)
	else:
		progress = 0.0
		_noise_sent = false
		player.prompt_text = prompt


func _reset() -> void:
	progress = 0.0
	_target = null
	_noise_sent = false


func _flat_dist(n: Node3D) -> float:
	var a := n.global_position
	var b := player.global_position
	return Vector2(a.x - b.x, a.z - b.z).length()


## Tyler 12/18 #3: with two things in reach at once, the one the pilot is
## facing wins unless the other is clearly closer. Facing straight away from
## a target counts as this many metres further off.
const FACING_WEIGHT := 1.0


## The pilot's flat facing (the robot's yaw; the camera follows it).
func _facing() -> Vector2:
	var f := Basis(Vector3.UP, player.yaw) * Vector3.FORWARD
	return Vector2(f.x, f.z)


## Distance plus the facing penalty: what _nearest_target ranks by.
func _score(n: Node3D, d: float, facing: Vector2) -> float:
	if d < 0.01:
		return d
	var to := Vector2(n.global_position.x - player.global_position.x, n.global_position.z - player.global_position.z) / d
	return d + FACING_WEIGHT * (1.0 - facing.dot(to)) * 0.5


## Containers near the player. A big map holds ~650 of them, and scanning all
## of them every physics tick cost about 1.5 ms (raid fight profile, Dec 24).
## Only a container within reach can be the target, so the scan keeps the
## ones within CAND_RADIUS of where the list was built and rebuilds it when
## the player has walked CAND_MOVE away, when the group changed size, or every
## CAND_EVERY seconds. Reach is at most ~10 m (SEARCH_RANGE plus half the
## largest container), well inside CAND_RADIUS - CAND_MOVE, so the nearest
## target is the same as with a full scan, in the same order for ties.
const CAND_RADIUS := 45.0
const CAND_MOVE := 20.0
const CAND_EVERY := 0.5
var _cand: Array = []
var _cand_at := Vector2(INF, INF)
var _cand_msec := -100000
var _cand_count := -1


func _nearby_containers() -> Array:
	var tree := player.get_tree()
	var now := Time.get_ticks_msec()
	var here := Vector2(player.global_position.x, player.global_position.z)
	var count := tree.get_node_count_in_group(LootContainer.GROUP)
	if count != _cand_count or now - _cand_msec > int(CAND_EVERY * 1000.0) or here.distance_to(_cand_at) > CAND_MOVE:
		_cand_count = count
		_cand_msec = now
		_cand_at = here
		_cand.clear()
		for n in tree.get_nodes_in_group(LootContainer.GROUP):
			var c := n as LootContainer
			if c == null:
				continue
			if Vector2(c.global_position.x - here.x, c.global_position.z - here.y).length() < CAND_RADIUS:
				_cand.append(c)
	return _cand


func _nearest_target() -> Node3D:
	var best: Node3D = null
	var best_s := INF
	var facing := _facing()
	for n in _nearby_containers():
		if not is_instance_valid(n):
			continue
		var c := n as LootContainer
		if c == null or not c.has_loot() or c.sealed:
			continue
		var d := _flat_dist(c)
		if d < SEARCH_RANGE + maxf(c.size.x, c.size.z) * 0.5 + c.extra_reach and _score(c, d, facing) < best_s:
			best_s = _score(c, d, facing)
			best = c
	# Locked room doors, dig sites: duck-typed (see _handle_generic).
	for n in player.get_tree().get_nodes_in_group(INTERACT_GROUP):
		var o := n as Node3D
		if o == null or not o.call("interact_available", player):
			continue
		var d := _flat_dist(o)
		if d < float(o.call("interact_range")) and _score(o, d, facing) < best_s:
			best_s = _score(o, d, facing)
			best = o
	for n in player.get_tree().get_nodes_in_group(LockedCrate.GROUP):
		var k := n as LockedCrate
		if k == null or k.carried:
			continue
		var d := _flat_dist(k)
		if d < CRATE_RANGE and _score(k, d, facing) < best_s:
			best_s = _score(k, d, facing)
			best = k
	return best


# ------------------------------------------------------------ actions
## The HUD that can show the loot window, or null (headless tests, old yard).
static func loot_hud(p: PlayerRobot) -> Node:
	if DisplayServer.get_name() == "headless":
		return null
	var yard := p.get_tree().get_first_node_in_group("yard")
	var hud: Variant = yard.get("hud") if yard != null else null
	if hud is Node and (hud as Node).has_method("open_loot"):
		return hud
	return null


## Finishes a search and shows the loot window (container beside the cargo
## bag). Scrap, gadgets and crates are handed over straight away; parts,
## valuables and mods wait in the container for the player to move them.
## Without a HUD (tests) it falls back to take_from().
func open_or_take(c: LootContainer) -> void:
	var hud := loot_hud(player)
	if hud == null:
		take_from(c)
		return
	open_container(c)
	hud.call("open_loot", c)


## Searches a container (first time: stats, noise already sent) and hands
## over the drops that never take grid space. The rest stays inside.
func open_container(c: LootContainer) -> void:
	var first := not c.is_searched
	SoundKit.cue_at("container_open", c, -4.0, 30.0, 0.2)
	if first:
		RunTracker.notify(player, "search", c.kind)  # progression: search counter
	var drops := c.complete_search()
	var hs := get_node_or_null("/root/HubState")
	if hs and first:
		hs.call("bump_stat", "containers_searched")
	var instant: Array = []
	var keep: Array = []
	for d in drops:
		if ["scrap", "gadget", "crate"].has(String(d.get("kind", ""))):
			instant.append(d)
		else:
			keep.append(d)
	if drops.is_empty():
		player._log("%s: nothing useful inside." % c.display_name)
	keep.append_array(give_drops(player, instant, c))
	c.keep_leftovers(keep)


## Searches (or empties) a container right now and gives its drops to the
## player. Leftovers stay in the container.
func take_from(c: LootContainer) -> void:
	var first := not c.is_searched
	if first:
		RunTracker.notify(player, "search", c.kind)  # progression: search counter
	var drops := c.complete_search()
	var hs := get_node_or_null("/root/HubState")
	if hs and first:  # re-taking leftovers is not another search
		hs.call("bump_stat", "containers_searched")
	if drops.is_empty():
		player._log("%s: nothing useful inside." % c.display_name)
	var left := give_drops(player, drops, c)
	c.keep_leftovers(left)


func pick_up_crate(crate: LockedCrate) -> bool:
	if player.carried_crate != null or crate.carried:
		return false
	if not crate.attach_to(player, player.chest_height + CARRY_HEIGHT):
		return false
	player.carried_crate = crate
	player._log("Hauling %s [tier %d, %d wt]: %s, arms free. %s to drop." % [crate.display_name, crate.tier, crate.carry_weight(), slow_text(player, crate.tier), _drop_tag()])
	if LootVault.lift_would_overflow():
		player._log(LootVault.lift_warning() + " (claim it at home when a slot frees).")
	return true


## "[G]" on keyboard, "[R3]" on a pad (from the live bindings, C34).
static func _drop_tag() -> String:
	return Settings.prompt_tag(LockedCrate.DROP_ACTION, PadInputScript.using_gamepad)


func drop_crate() -> void:
	var crate := player.carried_crate
	if crate == null:
		return
	player.carried_crate = null
	var fwd := -player.global_transform.basis.z
	fwd.y = 0.0
	var pos := player.global_position + (fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD) * 1.6
	crate.drop_at(player.get_parent(), pos)
	player._log("Dropped %s." % crate.display_name)


# ------------------------------------------------------------ static helpers
## Gives drops to the player: parts, valuables and attachments to the
## cargo grid if they fit, scrap to cargo, gadgets to the belt / haul,
## crates become LockedCrates beside `origin` (you carry those by hand).
## Nothing is ever spilled on the ground: whatever doesn't fit is returned
## so the caller keeps it in its container to take later.
static func give_drops(p: PlayerRobot, drops: Array, origin: Node3D) -> Array:
	var left: Array = []
	var pos := origin.global_position if origin else p.global_position
	var tree := p.get_tree()
	var has_yard := not tree.get_nodes_in_group("yard").is_empty()
	var spill := 0
	for d in drops:
		match String(d.get("kind", "")):
			"part":
				var inst: Dictionary = d["instance"]
				var id := String(inst.get("id", ""))
				if p.can_stow_part(id):
					p.add_cargo(id, inst)
				else:
					left.append(d)
					p._log("No room in the bag for %s [%s]. Left it inside." % [PartDB.part_name(id), Loot.tier_name(Loot.part_tier(id))])
			"scrap":
				var amt := int(d.get("amount", 0))
				var hot := EnemyDirector.hot_mult(p, "scrap_mult")  # C62: HOT ZONE pays more
				if hot != 1.0 and amt > 0:
					var base := amt
					amt = int(round(amt * hot))
					p._log("+ %d Scrap (HOT ZONE +%d)" % [amt, amt - base])
				else:
					p._log("+ %d Scrap" % amt)
				p.cargo_scrap += amt
			"item":
				# Valuables top up carried stacks (holds included), then take
				# cargo grid cells. What doesn't fit stays in the container.
				var iid := String(d["id"])
				var n := int(d.get("amount", 1))
				var fit := int(HoldStock.take_item(p, iid, n)["total"])
				if fit > 0:
					var taken: Dictionary = d.duplicate()
					taken["amount"] = fit
					p._log("+ %s [%s]" % [Loot.describe_drop(taken), Loot.tier_name(int(Loot.item_info(iid).get("tier", 1)))])
					if has_yard:
						tree.call_group("yard", "on_item_found", iid)
				if fit < n:
					var rest: Dictionary = d.duplicate()
					rest["amount"] = n - fit
					left.append(rest)
					p._log("No room in the bag for %s. Left it behind." % Loot.describe_drop(rest))
			"gadget":
				# Found gadgets go straight onto the belt (ready on keys 1-4);
				# what doesn't fit rides home in the haul. A junk bot carries
				# no belt, so its finds all go to the haul.
				var gid := String(d["id"])
				var gn := int(d.get("amount", 1))
				var on_belt := 0 if GameState.deploying_junk else GadgetStock.pocket(gid, gn)
				if gn - on_belt > 0:
					LootVault.run_add_gadget(gid, gn - on_belt)
				if on_belt > 0 and GadgetBelt.of(p) != null:
					GadgetBelt.of(p).changed.emit()
				var where := "loaded on the belt" if on_belt == gn else ("%d on the belt, %d in the haul" % [on_belt, gn - on_belt] if on_belt > 0 else "in the haul")
				p._log("+ %s [%s], %s" % [Loot.describe_drop(d), Loot.tier_name(GadgetDB.tier(gid)), where])
			"attachment":
				var att: Dictionary = d.get("instance", {})
				if not p.add_cargo_attachment(att):
					left.append(d)
			"crate":
				var parent := origin.get_parent() if origin and origin.get_parent() else p.get_parent()
				if parent == null:
					left.append(d)
					continue
				var crate := LockedCrate.create(int(d["tier"]))
				parent.add_child(crate)
				spill += 1
				var a := spill * 2.1 + 0.7
				crate.global_position = Vector3(pos.x + cos(a) * 1.6, 0.0, pos.z + sin(a) * 1.6)
				p._log("Found a %s! Haul it out to keep it." % crate.display_name)
	return left


## A plain instance for a part with no rolled stats (stripped, starter).
static func plain_instance(part_id: String) -> Dictionary:
	return {"uid": Loot.new_uid(), "id": part_id, "condition": 1.0, "stars": 0, "refine": 0, "affixes": [], "plain": true}


## The cargo list to hand to GameState.finish_run. Looted instances keep
## their affixes and condition when the stash takes instances (Builder's
## GameState.add_part); plain stripped parts stay bare ids so the stash
## rolls their salvage condition. Falls back to ids on the old stash.
static func haul_for_finish(p: PlayerRobot) -> Array:
	var out: Array = []
	var instances_ok := GameState.has_method("add_part")
	for i in p.cargo_parts.size():
		var inst: Dictionary = p.cargo_instances[i] if i < p.cargo_instances.size() else {}
		# Index-matched lists: only trust the instance if it is the same part.
		if instances_ok and not inst.is_empty() and (not bool(inst.get("plain", false)) or not Holds.is_empty(inst)) \
				and String(inst.get("id", "")) == String(p.cargo_parts[i]):
			out.append(inst.duplicate(true))
		else:
			out.append(String(p.cargo_parts[i]))
	return out


## Speed factor for a robot (1.0 unless it hauls a crate).
static func carry_speed_mult(bot: PlayerRobot) -> float:
	if bot.carried_crate == null:
		return 1.0
	return crate_speed_mult(bot.carried_crate.tier, float(bot.stats.get("capacity", 0.0)))


## C75: speed factor for hauling a crate of this tier on a chassis with this
## weight capacity. Heavier tiers and weaker frames slow you more; tuning in
## data/loot.json "crate_carry", crate weights in "crates".
static func crate_speed_mult(tier: int, capacity: float) -> float:
	var cfg := Loot.section("crate_carry")
	var w := float(Loot.crate_info(tier).get("weight", 20.0))
	var cap := capacity if capacity > 0.0 else float(cfg.get("fallback_capacity", 58.0))
	var m := 1.0 - float(cfg.get("slow_per_capacity", 0.8)) * w / cap
	return clampf(m, float(cfg.get("min_mult", 0.45)), float(cfg.get("max_mult", 0.9)))


## "-23% speed" for a crate of this tier on this bot (HUD / prompts).
static func slow_text(bot: PlayerRobot, tier: int) -> String:
	var m := crate_speed_mult(tier, float(bot.stats.get("capacity", 0.0)))
	return "-%d%% speed" % roundi((1.0 - m) * 100.0)


## Called by the yard right before GameState.finish_run: an extracted
## crate joins the run haul, a crate on a dead bot falls where it died.
static func on_run_end(p: PlayerRobot, extracted: bool) -> void:
	if p == null:
		return
	if p.carried_crate == null:
		return
	var crate := p.carried_crate
	p.carried_crate = null
	if extracted:
		var parks := LootVault.lift_would_overflow()
		LootVault.run_add_crate(crate.tier)
		p._log(("%s secured. Vault full: it waits in overflow." if parks else "%s secured for the Vault.") % crate.display_name)
		crate.queue_free()
	else:
		var parent := p.get_parent()
		if parent:
			crate.drop_at(parent, p.global_position)
		else:
			crate.queue_free()
