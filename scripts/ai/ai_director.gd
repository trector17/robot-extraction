extends Node
## Shared AI blackboard (one per SceneTree, created lazily by AIBrain):
##  - hearing: listens to every Robot's weapon_fired and tells nearby bots
##  - ad-hoc squads: bots within squad.radius cluster; one flanker per squad
##  - attack tokens: caps simultaneous shooters per target (fairness)
##  - per-frame budget for expensive cover searches

const AIConfig := preload("res://scripts/ai/ai_config.gd")

static var instance: Node = null

var _hooked: bool = false
var _last_noise: Dictionary = {}       # robot id -> time
var _tokens: Dictionary = {}           # target id -> {brain id: {"since": t, "beat": t}}
var _waiting: Dictionary = {}          # target id -> {brain id: t}
var _token_cd: Dictionary = {}         # brain id -> time when it may hold again
var _squad_time: float = -999.0
var _budget_frame: int = -1
var _budget_used: int = 0
var squads: Array = []                 # Array of {"members": Array[brain], "flanker": brain}


static func now() -> float:
	return Time.get_ticks_msec() * 0.001


func hook(tree: SceneTree) -> void:
	if _hooked:
		return
	_hooked = true
	name = "AIDirector"
	tree.node_added.connect(_on_node_added)
	_scan(tree.root)


func _scan(n: Node) -> void:
	if n is Robot:
		watch(n as Robot)
	for c in n.get_children():
		_scan(c)


func _on_node_added(n: Node) -> void:
	if n is Robot:
		watch(n as Robot)


func watch(r: Robot) -> void:
	if r == null or r.has_meta("_ai_watched"):
		return
	r.set_meta("_ai_watched", true)
	r.weapon_fired.connect(_on_fired.bind(r))


# ------------------------------------------------------------------ hearing
func _on_fired(slot: String, from: Vector3, to: Vector3, r: Robot) -> void:
	if not is_instance_valid(r) or not r.is_inside_tree():
		return
	var t := now()
	var hear := AIConfig.section("hearing")
	var rid := r.get_instance_id()
	if t - float(_last_noise.get(rid, -99.0)) < float(hear.get("emitter_cooldown", 0.3)):
		return
	_last_noise[rid] = t
	var w := r.weapon_data(slot)
	var kind := String(w.get("kind", "ranged"))
	var loud := float(hear.get(kind, 45.0 if kind != "melee" else 12.0))
	var models: Dictionary = hear.get("models", {})
	var model := String(w.get("model", ""))
	if models.has(model):
		loud = float(models[model])
	loud *= ModFx.noise_mult(r, slot)  # gameplay mods: Suppressor
	if loud <= 0.5:
		return
	var ally_mult := float(hear.get("ally_shot_mult", 0.7))
	# Only the nearest few bots that aren't already fighting react to a shot,
	# so one fight pulls a couple of neighbours instead of the whole district.
	var max_resp := int(hear.get("max_responders", 999))
	var heard: Array = []   # [dist, EnemyRobot, ally?]
	for n in r.get_tree().get_nodes_in_group("enemies"):
		var e := n as EnemyRobot
		if e == null or e == r or e.dead or e.brain == null:
			continue
		var d := e.global_position.distance_to(from)
		if e.team == r.team:
			if d < loud * ally_mult:
				heard.append([d, e, true])
		elif d < loud:
			heard.append([d, e, false])
	heard.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var fresh := 0
	for h in heard:
		var e: EnemyRobot = h[1]
		var already: bool = e.brain.is_aware()
		if not already:
			if fresh >= max_resp:
				continue
			fresh += 1
		if h[2]:
			e.brain.hear_ally(r, to)
		else:
			e.brain.hear_enemy(r, from, float(h[0]))


# ------------------------------------------------------------------- squads
func ensure_squads(tree: SceneTree) -> void:
	var sq := AIConfig.section("squad")
	var t := now()
	if t - _squad_time < float(sq.get("update_interval", 0.4)):
		return
	_squad_time = t
	var radius := float(sq.get("radius", 20.0))
	var brains: Array = []
	for n in tree.get_nodes_in_group("enemies"):
		var e := n as EnemyRobot
		if e and not e.dead and e.brain != null and e.is_inside_tree():
			brains.append(e.brain)
	# union-find by distance
	var parent: Array[int] = []
	for i in brains.size():
		parent.append(i)
	var r2 := radius * radius
	for i in brains.size():
		var pi: Vector3 = brains[i].body.global_position
		for j in range(i + 1, brains.size()):
			if pi.distance_squared_to(brains[j].body.global_position) <= r2:
				var a := _find(parent, i)
				var b := _find(parent, j)
				if a != b:
					parent[b] = a
	var groups: Dictionary = {}
	for i in brains.size():
		var root := _find(parent, i)
		if not groups.has(root):
			groups[root] = []
		(groups[root] as Array).append(brains[i])
	squads.clear()
	for k in groups:
		var members: Array = groups[k]
		var squad := {"members": members, "flanker": null}
		_assign_flanker(squad, sq)
		for b in members:
			b.squad = squad
			b.is_flanker = squad["flanker"] == b
		squads.append(squad)


func _find(parent: Array[int], i: int) -> int:
	while parent[i] != i:
		parent[i] = parent[parent[i]]
		i = parent[i]
	return i


func _assign_flanker(squad: Dictionary, sq: Dictionary) -> void:
	var members: Array = squad["members"]
	var aware := 0
	var roles: Array = sq.get("flank_roles", ["skirmisher", "trooper", "brawler"])
	var cands: Array = []
	for b in members:
		if b.is_aware():
			aware += 1
			if b.can_flank() and roles.has(b.role):
				cands.append(b)
	if aware < int(sq.get("flank_min_aware", 2)) or cands.is_empty():
		return
	for b in cands:
		if b.is_flanker:
			squad["flanker"] = b   # sticky
			return
	var best: Variant = null
	var best_score := INF
	for b in cands:
		var score := float(roles.find(b.role)) * 10.0
		if b.body.target and is_instance_valid(b.body.target):
			score += b.body.global_position.distance_to(b.body.target.global_position) * 0.2
		if score < best_score:
			best_score = score
			best = b
	squad["flanker"] = best


# ------------------------------------------------------------ attack tokens
## Returns true if `brain` may shoot `target` right now. Call every think
## while wanting to shoot (heartbeat); stale holders expire.
func request_token(brain: Object, target: Robot) -> bool:
	if target == null:
		return false
	var sq := AIConfig.section("squad")
	var t := now()
	var tid := target.get_instance_id()
	var bid := brain.get_instance_id()
	var holders: Dictionary = _tokens.get(tid, {})
	var beat := float(sq.get("token_heartbeat", 0.6))
	for h in holders.keys():
		if t - float(holders[h]["beat"]) > beat or not is_instance_valid(instance_from_id(h)):
			holders.erase(h)
	_tokens[tid] = holders
	var waiting: Dictionary = _waiting.get(tid, {})
	for w in waiting.keys():
		if t - float(waiting[w]) > beat:
			waiting.erase(w)
	_waiting[tid] = waiting
	if holders.has(bid):
		var others_wait := waiting.size() > 0
		if others_wait and t - float(holders[bid]["since"]) > float(sq.get("token_max_hold", 4.0)):
			holders.erase(bid)
			_token_cd[bid] = t + float(sq.get("token_cooldown", 1.2))
			waiting[bid] = t
			return false
		holders[bid]["beat"] = t
		waiting.erase(bid)
		return true
	if t < float(_token_cd.get(bid, 0.0)) or holders.size() >= int(sq.get("max_shooters", 2)):
		waiting[bid] = t
		return false
	holders[bid] = {"since": t, "beat": t}
	waiting.erase(bid)
	return true


## `target` is untyped: a rival pilot that extracted may already be freed.
func release_token(brain: Object, target: Variant) -> void:
	if target == null or not is_instance_valid(target):
		return
	var tid: int = (target as Object).get_instance_id()
	var holders: Dictionary = _tokens.get(tid, {})
	holders.erase(brain.get_instance_id())
	var waiting: Dictionary = _waiting.get(tid, {})
	waiting.erase(brain.get_instance_id())


func token_holders(target: Robot) -> int:
	return (_tokens.get(target.get_instance_id(), {}) as Dictionary).size()


# ------------------------------------------------------------------- budget
func take_cover_budget() -> bool:
	var f := Engine.get_physics_frames()
	if f != _budget_frame:
		_budget_frame = f
		_budget_used = 0
	if _budget_used >= int(AIConfig.num("cover", "max_searches_per_frame", 4)):
		return false
	_budget_used += 1
	return true
