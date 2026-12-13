extends Node
## Headless check of every sign (Label3D on a board) in the deploy maps and the
## hub. Catches the bugs playtesters keep finding:
##   - text wider/taller than its board (cut off or hanging off the edge),
##   - text that swings away from its board (billboard) or shows mirrored
##     through the board from behind (double-sided / negative scale),
##   - signs whose lettering is blocked by a post, pipe or wall right in front.
## Signs are built with SignKit.on_board (or carry meta "sign_board").
## Run:  godot --headless --path . res://tests/sign_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const HubScript := preload("res://scripts/hub/hub.gd")
const MIN_SIZE := 1.0   # metres; smaller text is stencils/screens, not signs

var failures: int = 0
var checks: int = 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		pass
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	# Test-only save files, so the player's real profile/vault are never read or overwritten.
	GameState.save_path = "user://sign_test_save.json"
	HubState.save_path = "user://sign_test_hub.json"
	LootVault.save_path = "user://sign_test_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	_unit_checks()
	for run in [["rustfield", 3], ["smelter_row", 3], ["rustfield", 4242], ["smelter_row", 77]]:
		GameState.extracts = 999   # unlock every map
		GameState.deploy_map = run[0]
		var d: Node = DeployWorldScript.new()
		d.set_meta("seed", run[1])
		add_child(d)
		await _frames(3)
		_check_world(d, "%s seed %d" % run)
		d.queue_free()
		await _frames(2)
	HubState.profile["created"] = true   # skip the pilot registry popup
	var h: Node = HubScript.new()
	add_child(h)
	await _frames(3)
	_check_world(h, "hub", false)
	h.queue_free()
	await _frames(2)
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## SignKit itself: fit shrinks long text, the label faces the board front.
func _unit_checks() -> void:
	var root := Node3D.new()
	add_child(root)
	var board := Transform3D(Basis(Vector3.UP, 0.7), Vector3(3, 2, 1))
	var l := SignKit.on_board(root, board, Vector2(3.0, 0.8), 0.2, "A VERY LONG SHOP NAME INDEED", {"font_size": 96, "back": true})
	var sz := SignKit.text_size(l)
	check(sz.x <= 3.0 and sz.y <= 0.8, "fit_size shrinks long text into its board (%.2fx%.2f)" % [sz.x, sz.y])
	check(l.transform.basis.z.dot(board.basis.z) > 0.99, "front lettering faces the board's front")
	check(l.transform.origin.distance_to(board.origin + board.basis.z * 0.13) < 0.01, "lettering sits just proud of the board face")
	var back := root.get_node_or_null(NodePath(String(l.name) + "Back")) as Label3D
	check(back != null and back.transform.basis.z.dot(board.basis.z) < -0.99, "back lettering faces the back")
	root.queue_free()


## strict: deploy-world rules (SignKit board, single-sided). The hub predates
## SignKit, so there only fit (where declared), mirroring, billboards and
## blocking are checked.
func _check_world(w: Node, tag: String, strict: bool = true) -> void:
	var signs := 0
	var space := (w as Node3D).get_world_3d().direct_space_state if w is Node3D else get_viewport().world_3d.direct_space_state
	for n in w.find_children("*", "Label3D", true, false):
		var l := n as Label3D
		if l.text.strip_edges() == "" or not l.is_visible_in_tree():
			continue
		if l.billboard == BaseMaterial3D.BILLBOARD_ENABLED:
			continue   # floating markers (extract beacons, prompts) always face the camera
		if _under_robot(l):
			continue
		var sz := SignKit.text_size(l) * l.scale.x
		if maxf(sz.x, sz.y) < MIN_SIZE:
			continue
		var gb := l.global_transform.basis
		if absf(gb.z.normalized().y) > 0.7:
			continue   # floor / ceiling paint, read from above
		signs += 1
		var id := "%s: %s '%s'" % [tag, l.name, l.text.replace("\n", " | ")]
		check(l.billboard == BaseMaterial3D.BILLBOARD_DISABLED, id + " is fixed to its board (no billboard)")
		if strict:
			check(not l.double_sided, id + " is single-sided (can't show mirrored from behind)")
		check(gb.determinant() > 0.0, id + " is not mirrored")
		check(gb.y.normalized().dot(Vector3.UP) > 0.7, id + " is upright")
		if strict:
			check(l.has_meta("sign_board"), id + " declares its board size (SignKit)")
		if l.has_meta("sign_board"):
			var b: Vector2 = l.get_meta("sign_board")
			check(sz.x <= b.x + 0.02 and sz.y <= b.y + 0.02, id + " fits its %.1fx%.1f board (text %.2fx%.2f)" % [b.x, b.y, sz.x, sz.y])
		# Nothing solid right in front of the lettering (centre and both ends).
		var face := gb.z.normalized()
		var right := gb.x.normalized()
		for k in [-0.45, 0.0, 0.45]:
			var from: Vector3 = l.global_position + right * (sz.x * float(k)) + face * 0.05
			var q := PhysicsRayQueryParameters3D.create(from, from + face * 1.5)
			var hit := space.intersect_ray(q)
			check(hit.is_empty(), id + " is not blocked in front%s" % ("" if hit.is_empty() else " (%s at %.2f m)" % [
				(hit["collider"] as Node).get_path(), from.distance_to(hit["position"])]) + " from %s" % str(from.snapped(Vector3.ONE * 0.1)))
	check(signs >= 5, "%s has signs to check (%d)" % [tag, signs])
	print("  %s: %d signs checked" % [tag, signs])


func _under_robot(n: Node) -> bool:
	var p := n.get_parent()
	while p:
		if p is CharacterBody3D:
			return true
		p = p.get_parent()
	return false
