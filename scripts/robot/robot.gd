class_name Robot
extends CharacterBody3D
## Shared robot logic for the player and AI: per-part health
## (location-based damage), heat and overheat shutdown, weapons, and
## turning into a strippable wreck on death.
##
## Combat depth lives in scripts/combat/ and is delegated to from here:
##   WeaponSystem (weapons)  per-weapon behaviours (hitscan bloom, beam,
##                           projectile+splash, flame cone, saw grind,
##                           charged swings, blade combos)
##   CombatStatus (status)   knockback, stagger with diminishing returns,
##                           venting, burning, location-damage modifiers
## Tunables: data/mechanics/weapons.json.
##
## Physics layers: 1 = world, 2 = robot bodies, 3 (bit value 4) = part hitboxes.
## Weapon rays test world + hitboxes, so they hit individual parts.

signal part_destroyed(slot: String, intact: bool)
signal damaged(slot: String, attacker: Robot)
signal died(robot: Robot)
## Emitted after refit() rebuilt the body with a new loadout (field swaps),
## so the HUD part list can show the new part names (C20).
signal refitted
## Combat event hooks (mechanics). Emitted on the ATTACKER when one of its
## hits lands, so the HUD, sound and camera can react without polling.
signal hit_landed(target: Robot, slot: String, amount: float, part_destroyed: bool)
## Emitted whenever a weapon actually fires/swings (recoil, muzzle FX, sound,
## and AI hearing).
signal weapon_fired(slot: String, from: Vector3, to: Vector3)

const GRAVITY := 22.0
## Gravity on the current map (Biome sets it per map, e.g. low on the Moon,
## and puts it back to GRAVITY when the raid ends).
static var world_gravity: float = GRAVITY
const OVERHEAT_SHUTDOWN := 3.0
const LEGS_DESTROYED_SPEED := 0.35
const RAY_MASK := 1 | 4
## Physics layer 11: invisible barriers along rivers / slag canals
## (TerrainFeatures.build_water). Only robot BODIES collide with it, so bots
## can't wade in, but every shot, beam, lunge and line-of-sight ray (mask 1 /
## RAY_MASK) passes straight over the water (Tyler 12/18 #7).
const WATER_LAYER := 1 << 10
## Movement probes (steering, cover reachability, gadget placement): the world
## plus the water barriers. Never use this for sight or weapon rays.
const MOVE_MASK := 1 | WATER_LAYER
## Damage type strengths from the design doc: kinetic vs armour plating,
## energy vs cores, cutting at joints (arms and locomotion).
const DAMAGE_MULT := {
	"kinetic": {"chassis": 1.2},
	"energy": {"core": 1.3},
	"cutting": {"weapon_l": 1.5, "weapon_r": 1.5, "legs": 1.5},
}
const TracerScript := preload("res://scripts/yard/tracer.gd")
const WeaponSystem := preload("res://scripts/combat/weapon_system.gd")
const CombatStatus := preload("res://scripts/combat/combat_status.gd")
const CombatFx := preload("res://scripts/combat/combat_fx.gd")
## Every Robot joins this group (used for splash and flame cone queries).
const GROUP := "combat_robots"
## Tyler 12/18 #6: the player's own companion bot can't die and no AI ever
## targets it. Keyed to this group / the `untouchable` flag (set by
## make_untouchable), not to every companion, so enemy-owned companions
## added later stay ordinary robots.
const PLAYER_COMPANION_GROUP := "player_companion"

var team: String = "enemy"
## Takes no damage, burn, knockback or stagger, has no hitboxes (shots pass
## straight through) and is never chosen as a target. See make_untouchable.
var untouchable: bool = false
## progression: weapon slot of the direct (hitscan/beam/flame/melee) hit this
## robot is landing right now, set by WeaponSystem around take_hit() so
## hit_landed listeners know what dealt it. Empty for projectiles, gadgets,
## burn and everything else.
var hit_weapon_slot: String = ""
## Gameplay mods (ModFx): weapon slot of the hit being dealt right now,
## including projectiles, ricochets and arcs, so armour piercing, executes
## and kill effects know which weapon's mods apply. "" otherwise.
var fx_slot: String = ""
## ModFx runtime state (shield charge, bleed, coolant recharge, dash charges).
var mod_state: Dictionary = {}
var display_name: String = "Bot"
var last_fired_slot: String = ""  # C27: weapon named on the run-end debrief ("killed by X with Y")
var is_junk: bool = false
var health_mult: float = 1.0
var damage_mult: float = 1.0
var loadout: Dictionary = {}
var stats: Dictionary = {}
var parts: Dictionary = {}     # slot -> {id, data, hp, max_hp, destroyed}
var pivots: Dictionary = {}    # slot -> Node3D (visual group)
var muzzles: Dictionary = {}   # slot -> Node3D
var hitboxes: Array[Area3D] = []
var exclude_rids: Array[RID] = []
var chest_height: float = 1.0
var heat: float = 0.0
## > 0 while a weapon is cycling or charging: cooling runs at the reduced
## firing rate (HeatModel.firing_cooling).
var fire_load: float = 0.0
var shutdown_timer: float = 0.0
var cooldowns: Dictionary = {"weapon_l": 0.0, "weapon_r": 0.0}
var dead: bool = false
## Extracted: the link handed off and the bot is out of the fight. It takes no
## damage and can't be hit or seen by other bots (see link_out).
var linked_out: bool = false
var visual_root: Node3D
## Combat state (see scripts/combat/). stagger_timer > 0 blocks can_act().
var stagger_timer: float = 0.0
## Decaying shove applied by CombatStatus via move_and_collide in robot_tick.
var knock_velocity: Vector3 = Vector3.ZERO
var weapons: WeaponSystem
var status: CombatStatus

# Wreck contents (filled on death)
var salvage: Array = []        # [{slot, id}]
var salvage_scrap: int = 0
## Tyler 12/18: loot the player stashed in this wreck (LootContainer drop
## format: {kind: part|item|attachment, ...}). Kept apart from `salvage` so
## shredding, rivals and storms never touch it; only the player takes it back.
var stash: Array = []
## wreck shredding: true while a hit on a wreck part is being reported, so
## hit listeners (kill counters, hit-stop) don't treat it as a kill.
var in_wreck_hit: bool = false
## slot -> part instance an intact (cutting) detach drops instead of a fresh
## part. Set by NemesisRun for stolen parts; consumed on detach so the same
## instance can't also end up in the wreck.
var detach_instances: Dictionary = {}
## slot -> part instance the robot was built with (refine, stars, ...); {}
## for generic AI parts.
var part_instances: Dictionary = {}
var _scrap_from_destroyed: int = 0


func _init() -> void:
	weapons = WeaponSystem.new(self)
	status = CombatStatus.new(self)
	add_to_group(GROUP)


## Call before add_child(). Builds visuals, body collider and hitboxes.
## p_instances: optional slot -> owned part instance (condition, stars, ...).
## The player's own build uses GameState's equipped instances by default.
func setup(p_loadout: Dictionary, p_team: String, p_junk: bool = false, p_instances: Variant = null) -> void:
	loadout = p_loadout.duplicate()
	team = p_team
	is_junk = p_junk
	var insts: Dictionary = p_instances if p_instances is Dictionary else (
		GameState.active_instances() if p_team == "player" and not p_junk else {})
	part_instances = insts
	stats = GameState.compute_stats(loadout, insts)
	collision_layer = 2
	collision_mask = 1 | 2 | WATER_LAYER
	exclude_rids.append(get_rid())
	_build_body()
	add_child(DamageLook.new())   # C66: sparks, arm droop, limp on damaged parts


## Visuals, body collider, part records and hitboxes for `loadout`.
func _build_body() -> void:
	visual_root = Node3D.new()
	visual_root.name = "Visual"
	add_child(visual_root)
	# Trial GLB parts: raid bots start on the distance models and PartLod swaps
	# them by camera distance. The pilot's robot always stays close-up.
	var glb_lod := PartModels.enabled and PartModels.auto_lod and not has_method("input_active") and _should_bake()
	PartModels.build_lod = 1 if glb_lod else 0
	var info := RobotBuilder.build(visual_root, loadout, team, _cosmetic_head_id())
	PartModels.build_lod = 0
	if glb_lod:
		PartLod.attach(visual_root, 1)
	FactionMarks.apply_to(self, visual_root, loadout)   # C53: friend/foe lights readable at range
	if has_method("input_active"):   # the pilot's own robot (PlayerRobot)
		RobotPaint.paint_pilot(visual_root, loadout)
	elif _should_bake():
		_bake_meshes()
	chest_height = float(info["chest_height"])
	muzzles = info["muzzles"]

	var body_size: Vector3 = info["body_size"]
	_add_body_colliders(body_size)

	for slot in PartDB.SLOTS:
		var id := String(loadout.get(slot, ""))
		if id == "" or not info["slots"].has(slot):
			continue
		var data: Dictionary = (stats.get("part_data", {}) as Dictionary).get(slot, PartDB.get_part(id))
		var hp := float(data.get("health", 50)) * health_mult
		parts[slot] = {"id": id, "data": data, "hp": hp, "max_hp": hp, "destroyed": false}
		var s: Dictionary = info["slots"][slot]
		pivots[slot] = s["pivot"]
		var area := Area3D.new()
		area.name = "Hitbox_" + slot
		area.collision_layer = 0 if untouchable else 4  # untouchable: shots pass through
		area.collision_mask = 0
		area.monitoring = false
		var acs := CollisionShape3D.new()
		acs.shape = s["shape"]
		acs.position = s["pos"]
		area.add_child(acs)
		area.set_meta("robot", self)
		area.set_meta("slot", slot)
		add_child(area)
		hitboxes.append(area)
		exclude_rids.append(area.get_rid())


## Body collider: a box for the upper body, plus a rounded foot under it (a
## capsule, narrow at the ground). A flat full-width box rests on its uphill
## edge on a hill and holds the wheels at the back in the air; the narrow foot
## keeps the robot's origin on the ground on any slope (see RobotAnim, which
## pitches the visuals to match). Walls and anything taller than the foot
## still meet the full-size body.
## The foot used to be a tapered convex hull. Against the map's triangle
## ground that made every move_and_slide about twice as slow (convex-vs-face
## tests are far costlier than capsule-vs-face), and bots call it every
## physics tick: the capsule keeps the same slope behaviour for half the cost.
const FOOT_RADIUS := 0.3
const FOOT_RISE := 0.55


func _add_body_colliders(body_size: Vector3) -> void:
	var rise := minf(FOOT_RISE, body_size.y * 0.5)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(body_size.x, body_size.y - rise, body_size.z)
	cs.shape = bs
	cs.position = Vector3(0, rise + bs.size.y * 0.5, 0)
	cs.set_meta("body_size", body_size)   # the whole body, for wreck lying (RobotAnim)
	add_child(cs)
	var foot := CapsuleShape3D.new()
	foot.radius = FOOT_RADIUS
	foot.height = rise + FOOT_RADIUS
	var fcs := CollisionShape3D.new()
	fcs.name = "Foot"
	fcs.shape = foot
	fcs.position = Vector3(0, foot.height * 0.5, 0)
	add_child(fcs)


## A wreck lies as the whole box again (old behaviour): drop the standing foot
## and give the body box its full height back.
func _merge_body_colliders() -> void:
	var foot := get_node_or_null("Foot")
	if foot == null:
		return
	remove_child(foot)
	foot.queue_free()
	for ch in get_children():
		if ch is CollisionShape3D and ch.has_meta("body_size") and ch.shape is BoxShape3D:
			var full: Vector3 = (ch as CollisionShape3D).get_meta("body_size")
			var box := (ch.shape as BoxShape3D).duplicate() as BoxShape3D
			box.size = full
			ch.shape = box
			ch.position = Vector3(0, full.y * 0.5, 0)
			return


## Merge this body's static meshes after it is built (MeshBake): about 4x
## fewer nodes and draw calls per bot. Only raid enemies and drones do (many
## of them, never repainted); the pilot's robot, the companion and previews
## keep their separate meshes.
func _should_bake() -> bool:
	return false


## A looks-only head model for a robot that carries no head part (raid enemies,
## see EnemyHeads). "" = the sensor puck.
var cosmetic_head := ""


func _cosmetic_head_id() -> String:
	return ""


var _extras_on := true


## Far-sleep (EnemyDirector LOD, EnemyDrone): a bot that is asleep far from
## the player stops its walk animation and damage look scripts; a wreck always
## runs them again so it still topples. Cheap to call every frame.
## `ground` (world normal) lays a bot going to sleep on the slope it stands on.
func sync_extras(awake: bool, ground := Vector3.ZERO) -> void:
	if not awake and not dead and ground != Vector3.ZERO and visual_root:
		var anim := visual_root.get_node_or_null("Anim") as RobotAnim
		if anim:
			anim.rest_on(ground)
	var want := awake or dead
	if want == _extras_on:
		return
	_extras_on = want
	if visual_root:
		var a := visual_root.get_node_or_null("Anim")
		if a:
			a.set_process(want)
	for c in get_children():
		if c is DamageLook:
			c.set_process(want)


func _bake_meshes() -> void:
	var protect: Array = []
	var anim := visual_root.get_node_or_null("Anim") as RobotAnim
	if anim:
		protect = anim.rig_nodes()
	MeshBake.bake(visual_root, protect)


## Rebuilds the robot with a new loadout mid-run (field part swaps). Parts in
## slots that keep the same instance keep their health and destroyed state;
## a newly fitted part starts at `hp_ratios[slot]` (default healthy).
## `moved` (old slot -> new slot, e.g. an arm swap) carries a part's health,
## destroyed state, cooldown and weapon state along to its new slot.
func refit(new_loadout: Dictionary, new_insts: Dictionary, hp_ratios: Dictionary = {}, moved: Dictionary = {}) -> void:
	var keep := {}
	for slot in parts:
		if moved.has(slot) or String(new_loadout.get(slot, "")) == String(parts[slot]["id"]) and new_insts.get(slot, {}) == part_instances.get(slot, {}):
			var p: Dictionary = parts[slot]
			keep[moved.get(slot, slot)] = {"ratio": clampf(float(p["hp"]) / maxf(1.0, float(p["max_hp"])), 0.0, 1.0), "destroyed": bool(p["destroyed"])}
	# Weapon state can hold beam / flame nodes parented to old muzzles.
	for ws in weapons.state.values():
		for k in ["beam", "flame"]:
			var n: Variant = (ws as Dictionary).get(k)
			if n is Node and is_instance_valid(n):
				(n as Node).queue_free()
	var moved_state := {}
	var moved_cd := {}
	for slot in moved:
		moved_cd[moved[slot]] = float(cooldowns.get(slot, 0.0))
		if weapons.state.has(slot):
			var ws: Dictionary = weapons.state[slot]
			ws.merge({"beam": null, "flame": null, "charging": false, "charge": 0.0}, true)  # nodes died with the old arm
			moved_state[moved[slot]] = ws
	weapons.state.clear()
	weapons.state.merge(moved_state)
	cooldowns.merge(moved_cd, true)
	# Tear down the old body.
	if visual_root:
		remove_child(visual_root)
		visual_root.queue_free()
	for a in hitboxes:
		exclude_rids.erase(a.get_rid())
		remove_child(a)
		a.queue_free()
	hitboxes.clear()
	for ch in get_children():
		if ch is CollisionShape3D:
			remove_child(ch)
			ch.queue_free()
	parts.clear()
	pivots.clear()
	muzzles.clear()
	loadout = new_loadout.duplicate()
	part_instances = new_insts
	stats = GameState.compute_stats(loadout, new_insts)
	if has_meta("base_cooling"):
		set_meta("base_cooling", float(stats.get("cooling", 10.0)))
	_build_body()
	for slot in parts:
		if not keep.has(slot) and hp_ratios.has(slot):
			parts[slot]["hp"] = float(parts[slot]["max_hp"]) * clampf(float(hp_ratios[slot]), 0.01, 1.0)
		if keep.has(slot):
			var p: Dictionary = parts[slot]
			p["destroyed"] = bool(keep[slot]["destroyed"])
			p["hp"] = 0.0 if p["destroyed"] else float(p["max_hp"]) * float(keep[slot]["ratio"])
			if p["destroyed"] and pivots.has(slot):
				if slot == "chassis":
					_tint_pivot(pivots[slot], 0.75)
				else:
					(pivots[slot] as Node3D).visible = false
			elif not moved.is_empty() and float(p["hp"]) < float(p["max_hp"]):
				_update_tint(slot)  # battle damage stays visible on the rebuilt body
	refitted.emit()


# ------------------------------------------------------------ per-frame core
## Subclasses call this at the start of _physics_process.
func robot_tick(delta: float) -> void:
	for slot in cooldowns:
		cooldowns[slot] = maxf(0.0, float(cooldowns[slot]) - delta)
	var cooling := float(stats.get("cooling", 10.0)) * status.cooling_mult()
	cooling *= Perks.robot_mult(self, "heat_dissipation")  # progression: Heat Sinks
	cooling = heat_pct(cooling)
	if fire_load > 0.0 and shutdown_timer <= 0.0:
		cooling *= HeatModel.firing_cooling()
	fire_load = maxf(0.0, fire_load - delta)
	if shutdown_timer > 0.0:
		shutdown_timer -= delta
		heat = maxf(0.0, heat - cooling * 1.5 * delta)
		if shutdown_timer <= 0.0:
			heat = minf(heat, 40.0)
	else:
		heat = maxf(0.0, heat - cooling * delta)
	status.tick(delta)
	weapons.tick(delta)
	ModFx.tick(self, delta)  # gameplay mods: bleed, shield recharge, coolant
	if not is_on_floor():
		velocity.y -= world_gravity * delta
	else:
		velocity.y = -0.5


func can_act() -> bool:
	return not dead and shutdown_timer <= 0.0 and stagger_timer <= 0.0


func move_speed() -> float:
	var s := float(stats.get("speed", 5.0))
	if parts.has("legs") and parts["legs"]["destroyed"]:
		s *= LEGS_DESTROYED_SPEED
	else:
		s *= status.legs_speed_mult()  # progressive below 50% hp
	s *= CoreAbility.speed_mult(self)  # abilities: Overclock speed
	s *= DevHooks.speed_mult(self)  # dev tools: speed multipliers (1.0 in release)
	return s


## Heat units -> points on the 0..100 bar (a bigger chassis holds more).
func heat_pct(units: float) -> float:
	return units * 100.0 / maxf(1.0, float(stats.get("heat_capacity", 100.0)))


## Adds heat units (see heat_pct), with the ability and perk multipliers.
func add_heat(amount: float) -> void:
	if shutdown_timer > 0.0:
		return
	amount *= CoreAbility.heat_mult(self)  # abilities: Overclock doubles heat
	amount *= ModFx.heat_gen_mult(self)  # gameplay mods: Overclock Core
	heat += heat_pct(amount) * Perks.robot_mult(self, "heat_generation")  # progression: Thermal Baffles
	if heat >= 100.0:
		if ModFx.try_emergency_vent(self):  # gameplay mods: Emergency Coolant
			return
		heat = 100.0
		shutdown_timer = OVERHEAT_SHUTDOWN * Perks.robot_mult(self, "overheat_shutdown")  # progression: Cold Start
		_log("%s OVERHEATED and shut down!" % display_name)


func has_weapon(slot: String) -> bool:
	return parts.has(slot) and not parts[slot]["destroyed"]


func weapon_ready(slot: String) -> bool:
	return can_act() and not is_venting() and has_weapon(slot) and float(cooldowns.get(slot, 0.0)) <= 0.0


func weapon_data(slot: String) -> Dictionary:
	return parts[slot]["data"] if parts.has(slot) else {}


func chest_point() -> Vector3:
	return global_position + Vector3(0, chest_height, 0)


# ------------------------------------------------------------------ weapons
## Called every frame while fire is held. Behaviour depends on the weapon
## (see WeaponSystem): guns fire on cooldown with bloom, beams/flamers/saws
## tick at 10 Hz while held, charge weapons build charge (fire on release;
## non-player robots auto-release at a random 0.4..1.0 charge).
func fire_weapon(slot: String, aim_point: Vector3, extra_spread_deg: float = 0.0) -> void:
	last_fired_slot = slot
	weapons.fire(slot, aim_point, extra_spread_deg)


## Called by controllers when the fire input for `slot` is released.
## Charge-up weapons swing here; continuous weapons stop.
func release_weapon(slot: String, aim_point: Vector3) -> void:
	last_fired_slot = slot
	weapons.release(slot, aim_point)


func release_all_weapons() -> void:
	weapons.release_all()


## 0..1 charge of a hold-to-charge weapon (0 when not charging). For HUD.
func get_charge(slot: String) -> float:
	return weapons.get_charge(slot)


## Current spread cone in degrees (base + bloom + damaged-arm penalty).
func get_bloom(slot: String) -> float:
	return weapons.get_bloom(slot)


# ------------------------------------------------------- heat and status
## Manual heat dump: sheds a chunk of heat over ~1 s. No firing while
## venting, and incoming damage is increased (exposed radiators).
## Returns false if venting isn't possible right now.
func vent() -> bool:
	return status.vent()


func is_venting() -> bool:
	return status.is_venting()


## Shove this robot. Heavier robots (stats.weight) resist. Decays over time.
func apply_knockback(impulse: Vector3) -> void:
	if untouchable:
		return
	status.apply_knockback(impulse)


## Stun for 0.3-0.6 s with diminishing returns. Returns applied duration.
func stagger(duration: float = -1.0) -> float:
	if untouchable:
		return 0.0
	return status.stagger(duration)


## Set on fire: heat per second plus a small DoT credited to `attacker`.
func ignite(seconds: float, dps: float, heat_per_sec: float, attacker: Robot) -> void:
	if untouchable:
		return
	# Burn is the attacker's damage too: scale it like their direct hits
	# (yard enemies' damage_mult, the Ring's RING_DMG_MULT).
	if attacker and is_instance_valid(attacker):
		dps *= attacker.damage_mult
	status.ignite(seconds, dps, heat_per_sec, attacker)


func is_burning() -> bool:
	return status.is_burning()


# ---------------------------------------------------- head and sensors
## Weapon spread multiplier from the build (head/chassis tradeoffs). A
## destroyed head blinds the robot: +50% spread.
func aim_mult() -> float:
	var m := float(stats.get("spread_mult", 1.0))
	return m * 1.5 if head_destroyed() else m


## Minimap scanner multiplier from the build; halved with the head destroyed.
func sensor_mult() -> float:
	var m := float(stats.get("scanner_mult", 1.0))
	return m * 0.5 if head_destroyed() else m


func head_destroyed() -> bool:
	return parts.has("head") and bool(parts["head"]["destroyed"])


# ------------------------------------------------------------ untouchable
## Tyler 12/18 #6: makes this robot the player's untouchable companion. Its
## hitboxes leave the hitbox layer, so hitscan, beams and projectiles fly
## straight through it; take_hit / ignite / knockback / stagger do nothing,
## covering splash, flames, rams, hazards, storms and zone damage too.
func make_untouchable() -> void:
	untouchable = true
	add_to_group(PLAYER_COMPANION_GROUP)
	for a in hitboxes:
		a.collision_layer = 0


## True for a robot no AI may target or damage (the player's companion).
static func is_untouchable(r: Variant) -> bool:
	return is_instance_valid(r) and r is Robot and (r as Robot).untouchable


## What an AI should target instead of `r`: `r` itself for ordinary robots;
## for the player's untouchable companion, the robot it serves (its
## `leader`), or null. A companion's shot makes enemies turn on its pilot,
## never on the companion.
static func aggro_redirect(r: Variant) -> Robot:
	if not is_instance_valid(r) or not (r is Robot):
		return null
	if not (r as Robot).untouchable:
		return r
	var l: Variant = r.get("leader")
	if is_instance_valid(l) and l is Robot and not (l as Robot).untouchable:
		return l
	return null


# ------------------------------------------------------------------- damage
func take_hit(slot: String, amount: float, dmg_type: String, attacker: Robot) -> void:
	if linked_out or untouchable:
		return
	if dead:
		_wreck_hit(slot, amount, attacker)  # wreck shredding (Tyler 12/17)
		return
	if not parts.has(slot) or parts[slot]["destroyed"]:
		slot = "chassis"  # hits on missing parts land on the frame
	if not parts.has(slot):
		return
	amount = DevHooks.damage(self, attacker, amount)  # dev tools: god mode / damage mults (no-op in release)
	amount = DashGuard.intercept(self, slot, amount, dmg_type, attacker)  # C72: dash graze / melee guard
	if amount <= 0.0:
		return
	var p: Dictionary = parts[slot]
	var mult: float = DAMAGE_MULT.get(dmg_type, {}).get(slot, 1.0)
	mult *= status.incoming_mult(slot, attacker)  # venting, backstab
	mult *= Perks.incoming_mult(self, attacker)  # progression: armour, vent, weapon damage, Last Stand
	mult *= ModFx.armor_term(self, attacker)  # chassis/head armor tradeoffs (pierced by AP mods)
	mult *= ModFx.hit_mult(self, slot, attacker, dmg_type)  # gameplay mods: plating bonus, execute
	mult *= PartTraits.hit_mult(self, slot, attacker)  # part traits: Executioner, Bastion
	var dealt := amount * mult
	var soaked := CoreAbility.absorb(self, dealt, attacker)  # abilities: Bulwark dome soaks hits
	soaked = BossFight.absorb(self, soaked, attacker)  # boss energy shield (EnemyScaling)
	if soaked > 0.0:
		soaked = ModFx.shield_absorb(self, soaked)  # gameplay mods: Shield Emitter
	if soaked <= 0.0 and dealt > 0.0:  # abilities: fully absorbed. Still a hit (aggro, hit
		damaged.emit(slot, attacker)    # marker), but 0 damage: no hp loss, no break, no kill.
		_on_damaged(slot, attacker)
		if attacker and is_instance_valid(attacker):
			attacker.hit_landed.emit(self, slot, 0.0, false)
		return
	dealt = soaked  # abilities:
	CoreAbility.on_hit(self, attacker, dealt)  # abilities: combat charges Overdrive
	if dmg_type == "energy":
		status.on_energy_hit(dealt)
	p["hp"] = float(p["hp"]) - dealt
	_update_tint(slot)
	damaged.emit(slot, attacker)
	_on_damaged(slot, attacker)
	var broke := float(p["hp"]) <= 0.0
	if broke and Perks.try_last_stand(self, slot):  # progression: Last Stand
		broke = false
	if broke:
		_destroy_part(slot, Perks.salvage_dmg_type(self, attacker, slot, dmg_type))  # progression: Salvage Cutter
	PartTraits.after_hit(self, attacker, dealt, broke)  # part traits: Leech, Kill Vent, Thorns
	if attacker and is_instance_valid(attacker):
		attacker.hit_landed.emit(self, slot, dealt, broke)
	if dead:
		ModFx.on_kill(attacker, self)  # gameplay mods: Leech Targeter
	else:
		ModFx.after_hit(self, dealt, dmg_type, attacker)  # gameplay mods: Reactive Plating


## Hook for subclasses (AI aggro, HUD flashes).
func _on_damaged(_slot: String, _attacker: Robot) -> void:
	pass


func _destroy_part(slot: String, dmg_type: String) -> void:
	var p: Dictionary = parts[slot]
	if p["destroyed"]:
		return
	p["destroyed"] = true
	p["hp"] = 0.0
	var pv: Node3D = pivots.get(slot)
	var junk_part := bool(p["data"].get("junk", false))
	# Cutting damage detaches a part cleanly (intact salvage drops on the
	# ground). Anything else breaks it into scrap.
	var intact := dmg_type == "cutting" and slot != "chassis" and not junk_part
	if slot == "chassis":
		_tint_pivot(pv, 0.75)
	else:
		if pv:
			if not intact:
				_spawn_debris(pv.global_position, (p["data"] as Dictionary))
			pv.visible = false
		# The player's own parts never become salvage: an intact pickup of an
		# equipped part would let the player bank a copy while keeping it.
		if team == "player":
			pass
		elif intact:
			p["detached"] = true  # wrecked salvage: already dropped as a pickup
			var inst: Dictionary = detach_instances.get(slot, {})
			detach_instances.erase(slot)
			get_tree().call_group("yard", "spawn_part_pickup", String(p["id"]), pv.global_position if pv else global_position, inst)
		elif not junk_part:
			_scrap_from_destroyed += 4 + 3 * int(p["data"].get("tier", 1))
	var verb := "DETACHED intact" if intact else "destroyed"
	_log("%s: %s %s" % [display_name, PartDB.part_name(String(p["id"])), verb])
	part_destroyed.emit(slot, intact)
	if slot == "chassis" or slot == "core":
		die()


## The bot leaves the fight on a successful extract: no more damage, no
## hitboxes, and its body drops off the "bodies" layer so shots and sight
## lines pass through. Gravity and the floor still work (mask untouched).
func link_out() -> void:
	if linked_out or dead:
		return
	linked_out = true
	velocity = Vector3.ZERO
	collision_layer = 0
	for a in hitboxes:
		a.collision_layer = 0


func die() -> void:
	if dead or linked_out:
		return
	dead = true
	sync_extras(false)   # a bot shot dead while asleep still topples
	velocity = Vector3.ZERO
	# Tyler 12/17: a wreck never body-blocks anyone (like the companion bot).
	# It leaves the "bodies" layer and only collides with the world so it
	# still rests on the floor; part hitboxes (shots, shredding) are separate.
	collision_layer = 0
	collision_mask = 1
	for a in hitboxes:
		a.collision_layer = 0
	salvage.clear()
	for slot in PartDB.SLOTS:
		if not parts.has(slot):
			continue
		var p: Dictionary = parts[slot]
		if bool(p["data"].get("junk", false)):
			continue
		if not p["destroyed"]:
			# part condition (Tyler 12/17): a part still fitted to the wreck
			# keeps the damage it took. Untouched = 100%.
			salvage.append({"slot": slot, "id": String(p["id"]), "instance": fitted_part_instance(String(p["id"]), float(p["hp"]) / maxf(1.0, float(p["max_hp"])), _worn_instance(slot))})
		elif not bool(p.get("detached", false)) and randf() < wrecked_drop_chance():
			# wrecked salvage (Tyler 12/17): any part shot to pieces (chassis,
			# arms, legs, head, core...) stays on the wreck 40% of the time,
			# badly worn (loot.json wrecked_salvage). Parts that were never
			# broken strip at the normal, better condition.
			salvage.append({"slot": slot, "id": String(p["id"]), "instance": wrecked_part_instance(String(p["id"]), _worn_instance(slot)), "wrecked": true})
	salvage_scrap = Loot.rush_scrap(8 + _scrap_from_destroyed)  # C61: Scrap Rush (HOT ZONE / perks scale at strip time)
	_refresh_wreck_hitboxes()  # wreck shredding: parts still on the wreck stay shootable
	for slot in pivots:
		_tint_pivot(pivots[slot], 0.6)
	if visual_root:
		visual_root.rotation = Vector3(deg_to_rad(randf_range(-8, 8)), 0, deg_to_rad(randf_range(-12, 12)))
	_merge_body_colliders()
	add_to_group("wrecks")
	# C27 / RUST-8: the pilot's own bot is not a wreck to strip.
	_log("%s is down." % display_name if team == "player" else "%s is down. Wreck can be stripped." % display_name)
	died.emit(self)


# ---------------------------------------------------------- wreck shredding
## Tyler 12/17: a wreck stays attackable. Every part still on it (intact, or
## left worn by the 40% wrecked-salvage roll) can be shot apart; shredding a
## part pays its break-down Scrap (Loot.instance_scrap_value) straight to the
## attacker, so shredding the whole wreck pays the whole bot's Scrap value.

## True when this wreck still has body parts that can be shot apart.
func is_shreddable_wreck() -> bool:
	if not dead or linked_out or team == "player":
		return false
	for e in salvage:
		if parts.has(String((e as Dictionary).get("slot", ""))):
			return true
	return false


## Scrap a salvage entry pays when shredded: its break-down value at its
## own condition, or at the middle of the normal salvage roll if plain.
static func shred_value(entry: Dictionary) -> int:
	var inst: Dictionary = entry.get("instance", {}) if entry.get("instance") is Dictionary else {}
	if inst.is_empty():
		inst = {"id": String(entry.get("id", "")), "condition": (GameState.SALVAGE_CONDITION.x + GameState.SALVAGE_CONDITION.y) * 0.5}
	return Loot.instance_scrap_value(inst)


func _salvage_index_for(slot: String) -> int:
	for i in salvage.size():
		if String((salvage[i] as Dictionary).get("slot", "")) == slot:
			return i
	return -1


## Hitboxes on a wreck: on for each body part still in its salvage.
func _refresh_wreck_hitboxes() -> void:
	var keep := team != "player" and not linked_out
	for a in hitboxes:
		if is_instance_valid(a):
			a.collision_layer = 4 if keep and _salvage_index_for(String(a.get_meta("slot", ""))) >= 0 else 0


func _wreck_hit(slot: String, amount: float, attacker: Robot) -> void:
	if attacker == null or not is_instance_valid(attacker) or attacker == self or amount <= 0.0:
		return
	if not is_shreddable_wreck():
		return
	var idx := _salvage_index_for(slot)
	if idx < 0 or not parts.has(slot):
		return
	var p: Dictionary = parts[slot]
	if not p.has("wreck_hp"):
		p["wreck_hp"] = float(p["max_hp"]) * float(Loot.section("wrecked_salvage").get("shred_hp_frac", 0.5))
	p["wreck_hp"] = float(p["wreck_hp"]) - amount
	var broke := float(p["wreck_hp"]) <= 0.0
	if broke:
		var entry: Dictionary = salvage[idx]
		salvage.remove_at(idx)
		var value := shred_value(entry)
		var pv: Node3D = pivots.get(slot)
		if pv:
			_spawn_debris(pv.global_position, (p["data"] as Dictionary))
			if slot != "chassis":
				pv.visible = false
		if not is_shreddable_wreck() and stash.is_empty() and visual_root:
			visual_root.visible = false  # nothing left but scrap (a stash keeps the wreck)
		if attacker.get("cargo_scrap") != null:
			if attacker.team == "player":
				value = int(round(value * Perks.mult("wreck_scrap")))  # progression: Scrap Sense
			attacker.set("cargo_scrap", int(attacker.get("cargo_scrap")) + value)
		else:
			salvage_scrap += value
		_refresh_wreck_hitboxes()
		if attacker.team == "player":
			_log("+ %d Scrap: shredded %s off %s" % [value, PartDB.part_name(String(entry.get("id", ""))), display_name])
		if salvage.is_empty():
			_pay_last_wreck_scrap(attacker)
		RaidCleanup.request(self)  # Tyler 12/18: a fully shredded wreck leaves the raid
	in_wreck_hit = true
	attacker.hit_landed.emit(self, slot, amount, broke)
	in_wreck_hit = false


## part condition (Tyler 12/17): a part stripped off a wreck is as worn as
## the damage it took (hp ratio, 100% if never hit). Banks as-is.
static func fitted_part_instance(part_id: String, hp_ratio: float, worn: Dictionary = {}) -> Dictionary:
	var inst := LootInteract.plain_instance(part_id)
	inst.erase("plain")
	inst["condition"] = clampf(snappedf(hp_ratio, 0.01), 0.05, 1.0)
	_keep_gear(inst, worn)
	return inst


## enemy gear (EnemyScaling): a part an AI bot wore keeps its fusion stars,
## refine level and affixes when it is stripped from the wreck.
static func _keep_gear(inst: Dictionary, worn: Dictionary) -> void:
	if worn.is_empty() or String(worn.get("id", "")) != String(inst.get("id", "")):
		return
	for k in ["stars", "refine"]:
		inst[k] = int(worn.get(k, 0))
	inst["affixes"] = (worn.get("affixes", []) as Array).duplicate(true)


## The instance this AI bot wears in `slot` (empty for the pilot's own bot,
## whose instances belong to the stash).
func _worn_instance(slot: String) -> Dictionary:
	if team == "player" or not part_instances.has(slot):
		return {}
	var w: Variant = part_instances[slot]
	return w if w is Dictionary else {}


## wrecked salvage: chance a destroyed part is left on the wreck.
static func wrecked_drop_chance() -> float:
	return float(Loot.section("wrecked_salvage").get("chance", 0.4))


## wrecked salvage: the worn copy of a destroyed part left on the wreck.
## Same shape as a plain stripped part, but with a fixed low condition so it
## banks as-is and needs Workshop repair before it is worth fielding.
static func wrecked_part_instance(part_id: String, worn: Dictionary = {}) -> Dictionary:
	var r: Array = Loot.section("wrecked_salvage").get("condition", [0.15, 0.35])
	var inst := LootInteract.plain_instance(part_id)
	inst.erase("plain")
	inst["condition"] = snappedf(randf_range(float(r[0]), float(r[1])), 0.01)
	_keep_gear(inst, worn)
	return inst


## Removes the next part from a wreck. Returns its id, or "" if empty.
func strip_next() -> String:
	return String(strip_next_entry().get("id", ""))


## Removes the next salvage entry ({slot, id, optional instance}) from a
## wreck, hiding its part. "pocket" entries (carried loot) have no pivot.
## Returns {} if the wreck is empty.
func strip_next_entry() -> Dictionary:
	if salvage.is_empty():
		return {}
	var entry: Dictionary = salvage.pop_front()
	var pv: Node3D = pivots.get(entry["slot"])
	if pv and entry["slot"] != "chassis":
		pv.visible = false
	RaidCleanup.request(self)
	return entry


func take_wreck_scrap() -> int:
	var s := salvage_scrap
	salvage_scrap = 0
	RaidCleanup.request(self)
	return s


## Tyler 12/18: shredding the last part off a wreck also hands over its loose
## Scrap (what walking up to it would have paid), so the emptied wreck can
## leave the raid instead of hanging around for a few Scrap.
func _pay_last_wreck_scrap(attacker: Robot) -> void:
	if salvage_scrap <= 0 or attacker.get("cargo_scrap") == null:
		return
	var s := salvage_scrap
	if attacker.team == "player":
		s = int(round(s * Perks.mult("wreck_scrap") * EnemyDirector.hot_mult(attacker, "scrap_mult")))  # as PlayerRobot's walk-up pickup
		_log("+ %d Scrap salvaged from %s" % [s, display_name])
	salvage_scrap = 0
	attacker.set("cargo_scrap", int(attacker.get("cargo_scrap")) + s)


# ------------------------------------------------------------------ visuals
func _update_tint(slot: String) -> void:
	var p: Dictionary = parts[slot]
	var ratio := clampf(float(p["hp"]) / maxf(1.0, float(p["max_hp"])), 0.0, 1.0)
	_tint_pivot(pivots.get(slot), (1.0 - ratio) * 0.6)


func _tint_pivot(pv: Node3D, darken: float) -> void:
	RobotBuilder.tint_pivot(pv, darken)


func _spawn_debris(pos: Vector3, data: Dictionary) -> void:
	var parent := get_parent()
	if parent == null:
		return
	var col := RobotBuilder.part_color(data, team).darkened(0.3)
	for i in 5:
		var rb := RigidBody3D.new()
		rb.collision_layer = 0
		rb.collision_mask = 1
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		var sz := randf_range(0.12, 0.3)
		bs.size = Vector3(sz, sz, sz)
		cs.shape = bs
		rb.add_child(cs)
		RobotBuilder.add_box(rb, bs.size, Vector3.ZERO, col)
		parent.add_child(rb)
		rb.global_position = pos + Vector3(randf_range(-0.3, 0.3), randf_range(0, 0.3), randf_range(-0.3, 0.3))
		rb.apply_central_impulse(Vector3(randf_range(-2, 2), randf_range(2, 4), randf_range(-2, 2)) * rb.mass)
		get_tree().create_timer(4.0).timeout.connect(rb.queue_free)


func _log(text: String) -> void:
	get_tree().call_group("yard", "log_msg", text)
