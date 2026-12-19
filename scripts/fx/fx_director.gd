class_name FxDirector
extends Node
## Listens to every Robot in the scene (the player plus anything that
## joins later) and turns combat events into feedback:
##   weapon_fired  -> firing sound, impact sparks (+ impact clank for melee)
##   damaged       -> hit-flash on the struck part
##   hit_landed    -> (player only) hit marker, damage number, tick, hit-stop
##   part_destroyed-> burst, smoke trail, crunch
##   died          -> explosion, wreck smoke
## Created by Hud.bind(); lives under the HUD so it dies with the run.

const TRACK_POLL := 0.5
const HITSTOP_SCALE := 0.05
const HITSTOP_KILL_MS := 70
const HITSTOP_HEAVY_MS := 50
const HEAVY_MELEE_DAMAGE := 30.0
const OVERHEAT_WARN := 85.0
const ALARM_PERIOD := 0.35
const SHOT_VOLUME_DB := -4.0
const IMPACT_MIN_GAP := 0.05      # skip sparks when `to` is the weapon's max reach

const DamageNumberScript := preload("res://scripts/fx/damage_number.gd")
const SfxScript := preload("res://scripts/fx/sfx.gd")

var hud: Node
var player: Robot
var sfx: Sfx
var hitstop_active: bool = false

var _tracked: Dictionary = {}       # instance_id -> WeakRef
var _poll: float = 0.0
var _alarm_t: float = 0.0
var _hitstop_until_ms: int = 0
var _saved_time_scale: float = 1.0
var _numbers: Dictionary = {}       # target instance_id -> WeakRef(DamageNumber)
## Pending hits from the player, resolved at end of frame once the matching
## weapon_fired (which robot.gd emits AFTER take_hit) tells us the weapon
## and impact point.
var _pending: Array[Dictionary] = []
var _last_usec: int = 0
var _last_fire: Dictionary = {}     # robot id -> {slot, from, to, frame}


func setup(p_hud: Node, p_player: Robot) -> void:
	hud = p_hud
	player = p_player


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	sfx = SfxScript.new()
	sfx.name = "Sfx"
	add_child(sfx)
	get_tree().node_added.connect(_on_node_added)
	if player:
		track(player)
	_scan()


func _exit_tree() -> void:
	_end_hitstop()
	if get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)


func _world() -> Node:
	if player and is_instance_valid(player) and player.get_parent():
		return player.get_parent()
	return get_tree().current_scene


# --------------------------------------------------------------- tracking
func _on_node_added(n: Node) -> void:
	if n is Robot:
		track.call_deferred(n)


func _scan() -> void:
	for n in get_tree().get_nodes_in_group("enemies"):
		if n is Robot:
			track(n)


func track(r: Robot) -> void:
	if r == null or not is_instance_valid(r):
		return
	var id := r.get_instance_id()
	if _tracked.has(id) and (_tracked[id] as WeakRef).get_ref() != null:
		return
	_tracked[id] = weakref(r)
	r.weapon_fired.connect(_on_weapon_fired.bind(r))
	r.damaged.connect(_on_damaged.bind(r))
	r.part_destroyed.connect(_on_part_destroyed.bind(r))
	r.died.connect(_on_died)
	if r == player:
		r.hit_landed.connect(_on_player_hit_landed)


func tracked_count() -> int:
	var n := 0
	for id in _tracked:
		if (_tracked[id] as WeakRef).get_ref() != null:
			n += 1
	return n


func _process(delta: float) -> void:
	var now := Time.get_ticks_usec()
	var real_delta := delta if _last_usec == 0 else clampf(float(now - _last_usec) / 1000000.0, 0.0, 0.1)
	_last_usec = now
	_poll -= real_delta
	if _poll <= 0.0:
		_poll = TRACK_POLL
		_scan()
	if hitstop_active and Time.get_ticks_msec() >= _hitstop_until_ms:
		_end_hitstop()
	if get_tree().paused:
		return   # pause menu open: no headset alarms / polling
	# Overheat alarm beeps in the headset.
	if player and is_instance_valid(player) and not player.dead:
		var hot := player.heat >= OVERHEAT_WARN or player.shutdown_timer > 0.0
		if hot:
			_alarm_t -= real_delta
			if _alarm_t <= 0.0:
				_alarm_t = ALARM_PERIOD * (2.0 if player.shutdown_timer > 0.0 else 1.0)
				sfx.play_2d("alarm", -10.0, 1.0 if player.shutdown_timer <= 0.0 else 0.8)
		else:
			_alarm_t = 0.0


# ----------------------------------------------------------------- events
func _on_weapon_fired(slot: String, from: Vector3, to: Vector3, r: Robot) -> void:
	if not is_instance_valid(r):
		return
	_last_fire[r.get_instance_id()] = {"slot": slot, "from": from, "to": to, "frame": Engine.get_process_frames()}
	var data := r.weapon_data(slot)
	var melee := String(data.get("kind", "ranged")) == "melee"
	var reach := float(data.get("range", 30)) + (1.5 if melee else 0.0)
	var connected := from.distance_to(to) < reach - IMPACT_MIN_GAP
	var dmg_type := String(data.get("dmg_type", "kinetic"))
	var vol := SHOT_VOLUME_DB + (2.0 if r == player else 0.0)
	var snd := Sfx.weapon_sound(data)
	var pitch := 1.0
	if snd == "swing" and String(data.get("model", "")) == "blade":
		pitch = 1.3
	elif snd == "swing" and String(data.get("model", "")) in ["hammer", "fist"]:
		pitch = 0.8
	sfx.play_3d(snd, from, vol, pitch)
	if connected and r.weapons.behaviour(slot) not in ["projectile", "flame"]:
		var normal := (from - to).normalized()
		WorldFx.sparks(_world(), to, normal, dmg_type, 1.6 if melee else 1.0)
		if melee:
			sfx.play_3d("saw" if snd == "saw" else "clank", to, vol, 0.7 if snd == "saw" else 1.0)


func _on_damaged(slot: String, attacker: Robot, r: Robot) -> void:
	if not is_instance_valid(r):
		return
	var pv: Node3D = r.pivots.get(slot)
	if pv == null and r.pivots.has("chassis"):
		pv = r.pivots["chassis"]
	WorldFx.hit_flash(pv)
	if r == player:
		sfx.play_2d("thud", -3.0)
		if hud and hud.has_method("on_player_damaged"):
			hud.on_player_damaged(slot, attacker)


func _on_part_destroyed(slot: String, _intact: bool, r: Robot) -> void:
	if not is_instance_valid(r):
		return
	var pv: Node3D = r.pivots.get(slot)
	var pos := pv.global_position if pv else r.chest_point()
	var data: Dictionary = r.parts[slot]["data"] if r.parts.has(slot) else {}
	WorldFx.part_burst(_world(), pos, RobotBuilder.part_color(data, r.team))
	WorldFx.smoke_trail(r, r.to_local(pos), WorldFx.SMOKE_TRAIL_TIME)
	sfx.play_3d("crunch", pos, 0.0)


func _on_died(r: Robot) -> void:
	if not is_instance_valid(r):
		return
	WorldFx.explosion(_world(), r.chest_point(), r)
	sfx.play_3d("explosion", r.chest_point(), 4.0)


func _on_player_hit_landed(target: Robot, slot: String, amount: float, broke: bool) -> void:
	var kill := is_instance_valid(target) and target.dead and not target.in_wreck_hit  # wreck shredding
	_pending.append({"target": weakref(target), "slot": slot, "amount": amount, "broke": broke,
		"kill": kill, "frame": Engine.get_process_frames()})
	if kill:
		hit_stop(HITSTOP_KILL_MS)
	if _pending.size() == 1:
		_flush_pending.call_deferred()


func _flush_pending() -> void:
	var fire: Dictionary = _last_fire.get(player.get_instance_id(), {}) if is_instance_valid(player) else {}
	var fresh := not fire.is_empty() and int(fire["frame"]) == Engine.get_process_frames()
	var wdata: Dictionary = player.weapon_data(String(fire["slot"])) if fresh and is_instance_valid(player) else {}
	var dmg_type := String(wdata.get("dmg_type", "kinetic"))
	var melee := String(wdata.get("kind", "")) == "melee"
	var any_kill := false
	for h in _pending:
		var target: Robot = (h["target"] as WeakRef).get_ref()
		if target == null:
			continue
		var slot := String(h["slot"])
		var amount := float(h["amount"])
		var kind := "kill" if h["kill"] else ("part" if h["broke"] else "hit")
		any_kill = any_kill or bool(h["kill"])
		var crit := slot == "core"
		if hud and hud.has_method("on_player_hit"):
			hud.on_player_hit(kind, slot, crit)
		var pos: Vector3 = fire["to"] if fresh else _part_pos(target, slot)
		var col := WorldFx.type_color(dmg_type)
		if crit:
			col = Color(1.0, 0.85, 0.2)
		if kind == "kill":
			col = Color(1.0, 0.25, 0.15)
		if amount > 0.0:  # a hit fully soaked by a Bulwark dome gets a marker, no "0"
			_damage_number(target, pos, amount, col, "!" if crit else "")
		if melee and amount >= HEAVY_MELEE_DAMAGE:
			hit_stop(HITSTOP_HEAVY_MS)
	_pending.clear()
	if any_kill:
		sfx.play_2d("kill_tick", -2.0)
	else:
		sfx.play_2d("tick", -6.0)


func _part_pos(target: Robot, slot: String) -> Vector3:
	var pv: Node3D = target.pivots.get(slot)
	if pv and pv.is_inside_tree():
		return pv.global_position
	return target.chest_point()


func _damage_number(target: Robot, pos: Vector3, amount: float, col: Color, suffix: String) -> void:
	var id := target.get_instance_id()
	var existing: DamageNumber = (_numbers[id] as WeakRef).get_ref() if _numbers.has(id) else null
	if existing and is_instance_valid(existing) and existing.can_merge(target):
		existing.add(amount, suffix)
		existing.set_color(col)
		return
	var world := _world()
	if world == null:
		return
	var dn: DamageNumber = DamageNumberScript.new()
	dn.setup(amount, col, target, suffix)
	world.add_child(dn)
	dn.global_position = pos + Vector3(randf_range(-0.25, 0.25), 0.35, randf_range(-0.25, 0.25))
	_numbers[id] = weakref(dn)


# --------------------------------------------------------------- hit-stop
## Freezes time almost completely for `ms` real milliseconds. Restored by a
## real-time timer, by _process, and by _exit_tree, whichever comes first.
func hit_stop(ms: int) -> void:
	if not is_inside_tree():
		return
	var until := Time.get_ticks_msec() + ms
	if not hitstop_active:
		_saved_time_scale = Engine.time_scale if Engine.time_scale > HITSTOP_SCALE else 1.0
		hitstop_active = true
		Engine.time_scale = HITSTOP_SCALE
	_hitstop_until_ms = maxi(_hitstop_until_ms, until)
	get_tree().create_timer(float(ms) / 1000.0 + 0.005, true, false, true).timeout.connect(_on_hitstop_timer)


func _on_hitstop_timer() -> void:
	if hitstop_active and Time.get_ticks_msec() >= _hitstop_until_ms:
		_end_hitstop()


func _end_hitstop() -> void:
	if hitstop_active:
		hitstop_active = false
		# Dev tools slow-mo/fast-forward wins over the pre-hit-stop value.
		Engine.time_scale = DevHooks.mult(&"speed.time_scale") if DevHooks.active else _saved_time_scale
