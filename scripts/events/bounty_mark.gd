class_name BountyMarkEvent
extends RaidEvent
## Bounty Mark: a named elite among the zone's rogue bots is marked. Kill it
## (your shot lands last) and the bounty in Credits is paid into the HubState
## ledger when you extract; its parts strip in near-mint condition. If
## someone else kills it, or the mark times out, the bounty is void.

const COL := Color(1.0, 0.8, 0.2)

var target: EnemyRobot
var bounty_name: String = ""
var credits: int = 0
var left: float = 420.0
var killed_by_player: bool = false
var _last_hit_player: bool = false
var _ring: MeshInstance3D


func begin() -> bool:
	left = float(cfg.get("duration", 420))
	var cr: Variant = cfg.get("credits", 200)
	credits = int((cr as Dictionary).get(zone, 200)) if cr is Dictionary else int(cr)
	target = _pick_target()
	if target == null:
		return false
	var names: Array = cfg.get("names", ["Marked Bot"])
	bounty_name = String(names[rng.randi() % names.size()])
	_mark(target)
	site = target.global_position
	banner("BOUNTY MARKED\n%s · %d Cr on extract" % [bounty_name, credits], 3.5)
	log_msg("Bounty posted: %s, a %s near %s. %d Credits paid on extract, parts in top condition." % [bounty_name, String(target.get_meta("type", "bot")), place_name(site), credits])
	return true


func _pick_target() -> EnemyRobot:
	var types: Array = cfg.get("types", ["brute", "sentinel", "patrol"])
	var cands: Array = []
	for e in get_tree().get_nodes_in_group("enemies"):
		var en := e as EnemyRobot
		if en == null or en.dead or en is RivalRobot or en is HaulerBot or en.has_meta("boss") or en.has_meta("event"):
			continue
		if String(en.get_meta("zone", MapDB.zone_at(map_id(), en.global_position))) != zone:
			continue
		if not types.has(String(en.get_meta("type", en.enemy_type))):
			continue
		if dist_to_player(en.global_position) < 50.0:
			continue  # not right on top of the player
		cands.append(en)
	if cands.is_empty():
		return null
	cands.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		return a.global_position.x < b.global_position.x if a.global_position.x != b.global_position.x else a.global_position.z < b.global_position.z)
	return cands[rng.randi() % cands.size()]


func _mark(en: EnemyRobot) -> void:
	en.set_meta("event", id)
	en.set_meta("bounty", true)
	var hm := float(cfg.get("health_mult", 1.6))
	for slot in en.parts:
		en.parts[slot]["hp"] = float(en.parts[slot]["hp"]) * hm
		en.parts[slot]["max_hp"] = float(en.parts[slot]["max_hp"]) * hm
	en.display_name = bounty_name
	if en.name_tag:
		en.name_tag.text = "BOUNTY: %s\n%d Cr" % [bounty_name, credits]
		en.name_tag.modulate = COL
		en.name_tag.font_size = 52
	_ring = EventFx.ground_ring(en, 1.8, COL, 0.25)
	var b := EventFx.beam(en, COL, 14.0, 0.12, 0.35)
	b.position.y += en.chest_height
	en.damaged.connect(_on_damaged)
	en.died.connect(_on_died)


## Hits with no attacker (storm lightning, hazards) don't change who gets
## the credit: only a real attacker's hit updates it.
func _on_damaged(_slot: String, attacker: Robot) -> void:
	if attacker != null:
		_last_hit_player = attacker == player()


func _on_died(_r: Robot) -> void:
	if state != "active":
		return
	site = target.global_position
	if _ring:
		_ring.visible = false
	if _last_hit_player:
		killed_by_player = true
		_upgrade_salvage()
		complete("Bounty %s collected (%d Cr on extract)." % [bounty_name, credits])
		banner("BOUNTY KILLED\n%s · %d Cr on extract" % [bounty_name, credits], 3.0)
	else:
		fail("Bounty %s was killed by someone else. Contract void." % bounty_name)
	log_msg(result_text)


## The mark's parts strip in near-mint condition: every salvage entry gets
## a rolled instance with condition in cfg.condition.
func _upgrade_salvage() -> void:
	var cr := RaidEventDB.range2(cfg.get("condition", [0.88, 1.0]), Vector2(0.88, 1.0))
	for e in target.salvage:
		var entry := e as Dictionary
		if bool(entry.get("wrecked", false)):
			continue  # wrecked salvage: a shot-up part stays worn
		var inst := Loot.make_instance(String(entry["id"]), rng, snappedf(rng.randf_range(cr.x, cr.y), 0.01))
		entry["instance"] = inst


## Credits owed if the run is extracted.
func payout() -> int:
	return credits if killed_by_player else 0


func tick(delta: float) -> void:
	if state != "active":
		return
	age += delta
	left -= delta
	if target == null or not is_instance_valid(target):
		fail("Bounty %s left the map. Contract void." % bounty_name)
		return
	site = target.global_position
	if left <= 0.0:
		target.remove_meta("bounty")
		if target.name_tag:
			target.name_tag.modulate = Color(1.0, 0.5, 0.4)
			target.name_tag.text = bounty_name
		if _ring:
			_ring.visible = false
		fail("Bounty on %s expired." % bounty_name)
		log_msg(result_text)


func markers() -> Array:
	if state != "active" or target == null or not is_instance_valid(target):
		return []
	return [{"pos": Vector2(site.x, site.z), "kind": "bounty", "color": COL, "label": bounty_name.to_upper(), "pin": true}]


func objective() -> String:
	return "BOUNTY %s near %s (%dm) · %d Cr · %s" % [bounty_name, place_name(site), int(dist_to_player(site)), credits, time_left_text(left)]
