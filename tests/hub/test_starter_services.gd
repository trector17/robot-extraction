extends RefCounted
## Pilot Services tests (C24): a starter (no home base) gets public copies of
## the mirror, the Wanted board and the Neural Link terminal outside the
## Pilot Bay; each works with E; home owners get none (they have the Base
## ones). Also: Close / Esc on the first-run Registry warns before it skips
## registration. The hub was built for a starter, then unlocked by hub_test.


static func run(t: Node, hub: Hub) -> void:
	var ss := hub.module("starter_services")
	t.check(ss != null, "starter_services module loaded")
	if ss == null:
		return
	var root := ss.get("root") as Node3D
	t.check(root != null, "a starter's hub builds the Pilot Services props")
	if root == null:
		return
	var wf := hub.module("wayfinding")
	var dir_z := 19.4
	for nm in ["wanted", "mirror", "terminal"]:
		var n := ss.get(nm) as Node3D
		t.check(n != null, "Pilot Services has a %s" % nm)
		if n == null:
			continue
		var p := n.global_position
		t.check(hub.zone_at(p) != "base" and p.x > 14.0 and p.x < 20.0, "%s stands in the lane outside the Pilot Bay, not in the sealed Base (%s)" % [nm, str(p)])
		t.check(p.z > dir_z + 1.0, "%s keeps clear of the Plaza directory and guide lines (z %.1f)" % [nm, p.z])
	if wf:
		t.check((wf.get("board") as Node3D).global_position.distance_to((ss.get("wanted") as Node3D).global_position) > 4.0, "Wanted board doesn't overlap the Plaza directory board")
	var signs: Array = ss.get("signs")
	t.check(signs.size() >= 5, "Pilot Services carries SignKit signs (%d)" % signs.size())
	var all_text := ""
	for l: Label3D in signs:
		all_text += l.text + "\n"
		var b: Vector2 = l.get_meta("sign_board")
		var sz := SignKit.text_size(l)
		t.check(sz.x <= b.x + 0.02 and sz.y <= b.y + 0.02, "sign fits its board: " + l.text)
		t.check(l.global_transform.basis.z.normalized().dot(Vector3(1, 0, 0)) > 0.95, "sign faces east into the lane: " + l.text)
	for word in ["PILOT SERVICES", "MIRROR", "WANTED", "NEURAL LINK"]:
		t.check(all_text.contains(word), "signs name %s" % word)
	# Varied materials, not one flat colour.
	var mats := {}
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m: Material = (mi as MeshInstance3D).material_override
		if m == null and (mi as MeshInstance3D).mesh:
			m = (mi as MeshInstance3D).mesh.surface_get_material(0)
		if m:
			mats[m] = true
	t.check(mats.size() >= 8, "Pilot Services props use varied materials (%d)" % mats.size())
	# Each prop has an E spot that works.
	var wanted := ss.get("wanted") as Node3D
	var wit: HubInteractable = null
	for c in wanted.get_children():
		if c is HubInteractable:
			wit = c
	t.check(wit != null and wit.prompt.contains("Wanted"), "public Wanted board can be read with E")
	if wit:
		wit.trigger()
	t.check(String(wanted.call("board_text")).length() > 0, "public Wanted board has text on it")
	var cr: Object = ss.call("open_mirror")
	t.check(cr is PlazaPilotCreator and hub.is_panel_open(), "public mirror opens the pilot creator")
	hub.close_panel()
	await t.frames(2)
	var screen: Object = ss.call("open_screen")
	t.check(screen is PilotScreen and hub.is_panel_open(), "public Neural Link opens the Pilot screen (perks)")
	hub.close_panel()
	await t.frames(2)
	t.check((ss.get("screen_label") as Label3D).text.contains("PILOT LV"), "Neural Link screen shows the pilot level")
	# Home owners have the Base copies: a fresh module builds nothing.
	var was := HomeBase.is_unlocked()
	HomeBase.state()["unlocked"] = true
	var owner_mod: Node3D = load("res://scripts/hub/modules/starter_services.gd").new()
	hub.add_child(owner_mod)
	owner_mod.call("setup", hub)
	t.check(owner_mod.get("root") == null, "a home owner gets no public copies (the Base has them)")
	owner_mod.queue_free()
	HomeBase.state()["unlocked"] = was

	# Registry: Close once warns, twice skips.
	var pl := hub.module("plaza_life")
	var created := bool(HubState.profile.get("created", false))
	HubState.profile["created"] = false
	var reg: PlazaPilotCreator = pl.call("open_creator")
	var panel := hub.current_panel
	panel.emit_signal("close_requested")
	await t.frames(1)
	t.check(hub.is_panel_open() and hub.current_panel == panel, "first Close on the Registry keeps it open")
	t.check(reg.warn_label.visible and reg.warn_label.text.contains("not registered") and reg.warn_label.text.contains("MIRROR"), "Registry warns that Close skips registration and names the mirror")
	panel.emit_signal("close_requested")
	await t.frames(1)
	t.check(not hub.is_panel_open(), "second Close skips registration")
	# Esc: the first press is caught by the creator.
	reg = pl.call("open_creator")
	var ev := InputEventAction.new()
	ev.action = "release_mouse"
	ev.pressed = true
	reg._input(ev)
	t.check(hub.is_panel_open() and reg.warn_label.visible, "first Esc on the Registry warns instead of closing")
	t.check(reg.request_close(), "after the warning, closing is allowed")
	hub.close_panel()
	await t.frames(1)
	# A registered pilot's mirror closes at once.
	HubState.profile["created"] = true
	reg = pl.call("open_creator")
	t.check(not reg.guard_close, "Change your look has no Close guard")
	hub.current_panel.emit_signal("close_requested")
	await t.frames(1)
	t.check(not hub.is_panel_open(), "Change your look closes on the first Close")
	HubState.profile["created"] = created
