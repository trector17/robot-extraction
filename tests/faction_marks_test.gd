extends Node
## C53 faction marks: hostile bots get faction-coloured slit/chevron lights
## (scavenger red-orange, rival magenta, nemesis its own colour, never
## friendly cyan), friendly bots a round cyan eye; marks survive refit and
## dim with damage; the pilot's own marks follow the Customize glow paint.

const EnemyRobotScript := preload("res://scripts/robot/enemy_robot.gd")
const RivalRobotScript := preload("res://scripts/deploy/rival_robot.gd")
const PlayerRobotScript := preload("res://scripts/robot/player_robot.gd")

var checks := 0
var failed := 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failed += 1
		print("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _marks(r: Robot) -> Array:
	return r.visual_root.find_children("*", "MeshInstance3D", true, false).filter(
		func(n: Node) -> bool: return n.has_meta(FactionMarks.MARK_META))


func _emission(mi: MeshInstance3D) -> Color:
	return ((mi as MeshInstance3D).material_override as StandardMaterial3D).emission


func _all_emit(r: Robot, c: Color) -> bool:
	var ms := _marks(r)
	if ms.is_empty():
		return false
	for mi in ms:
		if not _emission(mi).is_equal_approx(c):
			return false
	return true


func _has_mesh(r: Robot, cls: String) -> bool:
	for mi in _marks(r):
		if (mi as MeshInstance3D).mesh.is_class(cls):
			return true
	return false


func _friendly_glow_on_body(r: Robot) -> bool:
	for pname in ["chassis", "legs", "head_part"]:
		var pv := r.visual_root.get_node_or_null(pname)
		if pv == null:
			continue
		for mi in pv.find_children("*", "MeshInstance3D", true, false):
			var m := (mi as MeshInstance3D).material_override as StandardMaterial3D
			if m and m.emission_enabled and FactionMarks.is_friendly_hue(m.emission):
				return true
	return false


func _run() -> void:
	GameState.save_path = "user://faction_marks_test_save.json"
	Customize.save_path = "user://faction_marks_test_custom.json"
	GameState.new_game()
	NemesisRoster.reset()
	Customize.set_paint(RobotPaint.default_paint())
	var lo: Dictionary = GameState.active_loadout().duplicate()

	var scav: Robot = EnemyRobotScript.new()
	scav.setup(lo, "enemy", false, {})
	add_child(scav)
	check(FactionMarks.faction_of(scav) == "scav", "yard enemy is a scavenger")
	check(_all_emit(scav, FactionMarks.SCAV), "scavenger marks glow red-orange")
	check(_has_mesh(scav, "BoxMesh") and not _has_mesh(scav, "TorusMesh"), "hostile shape cue: slits and chevrons, no round eye")
	check(_marks(scav).size() >= 8, "hostile gets eye slit, brows, corner seams, spine and back chevron (%d)" % _marks(scav).size())
	check(not _friendly_glow_on_body(scav), "no friendly-cyan light left on a hostile's body or legs")

	var rival: Robot = RivalRobotScript.new()
	rival.setup(lo, "rival_1", false, {})
	add_child(rival)
	check(FactionMarks.faction_of(rival) == "rival" and _all_emit(rival, FactionMarks.RIVAL), "Red Yard rival glows magenta")

	var p := NemesisRoster.new_pilot("hunter")
	p["color"] = [0.95, 0.85, 0.25]
	var nem: Robot = RivalRobotScript.new()
	nem.set_meta("nemesis_id", String(p["id"]))
	nem.setup(lo, "rival_2", false, {})
	add_child(nem)
	check(FactionMarks.faction_of(nem) == "nemesis" and _all_emit(nem, Color(0.95, 0.85, 0.25)), "a nemesis glows its own roster colour")
	var cyan := FactionMarks.away_from_friendly(Color(0.25, 0.85, 0.85))
	check(not FactionMarks.is_friendly_hue(cyan), "a cyan nemesis is turned off friendly cyan")
	check(not FactionMarks.is_friendly_hue(FactionMarks.away_from_friendly(Color(0.35, 0.55, 1.0))), "a blue nemesis is turned off friendly cyan")

	var comp := CompanionRobot.new()
	comp.configure(CompanionData.default_companion())
	add_child(comp)
	check(FactionMarks.faction_of(comp) == "companion" and _all_emit(comp, FactionMarks.FRIENDLY), "companion marks glow friendly cyan")
	check(_has_mesh(comp, "TorusMesh"), "friendly shape cue: a round ring eye")

	# Pilot's own bot: factory paint = cyan; a paint job recolours the marks.
	var pilot: Robot = PlayerRobotScript.new()
	pilot.setup(lo, "player", false)
	check(FactionMarks.faction_of(pilot) == "friendly" and _all_emit(pilot, FactionMarks.FRIENDLY), "pilot bot (factory paint) wears friendly cyan marks")
	pilot.free()
	var paint := RobotPaint.from_scheme("toxic")
	Customize.set_paint(paint)
	var painted: Robot = PlayerRobotScript.new()
	painted.setup(lo, "player", false)
	check(_all_emit(painted, Color(paint["glow"])), "Customize glow paint recolours the pilot's marks")
	painted.free()
	Customize.set_paint(RobotPaint.default_paint())

	# Refit rebuilds the marks; damage dims them.
	var n0 := _marks(scav).size()
	scav.refit(lo.duplicate(), {})
	check(_marks(scav).size() == n0, "marks are rebuilt after a refit")
	var mi := _marks(scav)[0] as MeshInstance3D
	var e0 := (mi.material_override as StandardMaterial3D).emission_energy_multiplier
	scav.take_hit("chassis", 99999.0, "kinetic", null)
	check((mi.material_override as StandardMaterial3D).emission_energy_multiplier < e0, "a wrecked bot's marks go dim")

	FactionMarks.enabled = false
	var off: Robot = EnemyRobotScript.new()
	off.setup(lo, "enemy", false, {})
	check(_marks(off).is_empty(), "marks can be switched off (before/after shots)")
	off.free()
	FactionMarks.enabled = true

	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)
