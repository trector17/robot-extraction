extends Node

## Robot paint: scheme/finish application, role inference, decals,
## idempotence, factory paint, enemies untouched, persistence, unlocks,
## and the garage PAINT mode.

const Pieces := preload("res://scripts/hub/visual/pilot_pieces.gd")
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


func _meshes(root: Node, pivot: String) -> Array:
	var pv := root.get_node_or_null(pivot)
	return pv.find_children("*", "MeshInstance3D", true, false) if pv else []


## The mesh that carries the primary (armour) colour: code-built chassis keep it
## first, GLB models put trim and metal first, so go by the paint role.
func _armour(root: Node, pivot: String) -> MeshInstance3D:
	var all := _meshes(root, pivot)
	for mi in all:
		if mi.has_meta("paint_role") and String(mi.get_meta("paint_role")) == "primary":
			return mi as MeshInstance3D
	return all[0] as MeshInstance3D


func _decals(root: Node) -> Array:
	return root.find_children("*", "MeshInstance3D", true, false).filter(func(n: Node) -> bool: return n.has_meta("paint_decal"))


func _run() -> void:
	GameState.save_path = "user://paint_test_save.json"
	Customize.save_path = "user://paint_test_custom.json"
	GameState.new_game()
	var lo: Dictionary = GameState.loadout.duplicate()

	# Factory paint keeps tier colours.
	Customize.set_paint(RobotPaint.default_paint())
	var r0 := Node3D.new()
	add_child(r0)
	RobotBuilder.build(r0, lo, "player")
	var ch0: Array = _meshes(r0, "chassis")
	var m0 := (ch0[0] as MeshInstance3D).material_override as StandardMaterial3D
	check(m0.albedo_color.is_equal_approx(ch0[0].get_meta("base_color")), "factory paint leaves the chassis tier colour")

	# A scheme recolours the player's robot.
	var p := RobotPaint.from_scheme("rust_runner")
	p["wear"] = 0.0
	p["emblem"] = "cog"
	p["number"] = "07"
	Customize.set_paint(p)
	var r1 := Node3D.new()
	add_child(r1)
	RobotBuilder.build(r1, lo, "player")
	var r_np := Node3D.new()
	add_child(r_np)
	RobotBuilder.build(r_np, lo, "player")
	var np_m := _armour(r_np, "chassis").material_override as StandardMaterial3D
	check(not np_m.albedo_color.is_equal_approx(Color("#c8641e")) and _decals(r_np).is_empty(), "plain 'player' builds (companions, statue, NPC fights) stay unpainted")
	RobotPaint.paint_pilot(r1, lo)
	var prim := Color("#c8641e")
	var main := _armour(r1, "chassis").material_override as StandardMaterial3D
	check(main.albedo_color.is_equal_approx(prim), "chassis armour takes the primary colour")
	var eye_glow := false
	for mi in _meshes(r1, "chassis"):
		var mm := (mi as MeshInstance3D).material_override as StandardMaterial3D
		if mm and mm.emission_enabled and mm.emission.is_equal_approx(Color("#38e8ff")):
			eye_glow = true
	check(eye_glow, "optics glow takes the glow colour")
	var w := _meshes(r1, "weapon_r")
	var any_sec := false
	for mi in w:
		var mm := (mi as MeshInstance3D).material_override as StandardMaterial3D
		if mm and (mm.albedo_color.is_equal_approx(Color("#3a3d44")) or mm.albedo_color.is_equal_approx(Color("#1c1d21"))):
			any_sec = true
	check(any_sec, "weapon housings take secondary / trim")
	var emblems := _decals(r1)
	check(emblems.size() == 3, "emblem on both flanks and the top deck (%d)" % emblems.size())
	check(r1.find_children("HullNumber*", "Label3D", true, false).size() == 1, "hull number painted")
	check(_armour(r1, "chassis").get_meta("base_color").is_equal_approx(Color("#c8641e")), "base_color meta follows the paint (damage tint keeps it)")
	# Idempotent
	RobotPaint.paint_pilot(r1, lo)
	check(_decals(r1).size() == 3, "applying twice adds no extra decals")

	# Explicit role meta wins over inference.
	var r2 := Node3D.new()
	add_child(r2)
	RobotBuilder.build(r2, lo, "enemy")
	var tagged := _meshes(r2, "chassis")[0] as MeshInstance3D
	var before := (tagged.material_override as StandardMaterial3D).albedo_color
	check(not before.is_equal_approx(prim), "enemy robots don't wear the player's paint")
	var r3 := Node3D.new()
	add_child(r3)
	var holder := Node3D.new()
	r3.add_child(holder)
	var pv := Node3D.new()
	pv.name = "chassis"
	holder.add_child(pv)
	var joint := Node3D.new()
	pv.add_child(joint)
	var box := RobotBuilder.add_box(joint, Vector3.ONE, Vector3.ZERO, Color.GRAY)
	box.set_meta("paint_role", "trim")
	var box2 := RobotBuilder.add_box(joint, Vector3.ONE, Vector3.ZERO, Color.GRAY)
	box2.set_meta("paint_role", "none")
	RobotPaint.paint_tree(holder, p, lo)
	check((box.material_override as StandardMaterial3D).albedo_color.is_equal_approx(Color("#1c1d21")), "paint_role meta is honoured on nested joints")
	check((box2.material_override as StandardMaterial3D).albedo_color.is_equal_approx(Color.GRAY), "paint_role none keeps its colour")

	# Patterned finish uses a triplanar texture.
	var p2 := RobotPaint.from_scheme("whiteout")
	var cm := RobotPaint.make_material("primary", p2, RobotPaint.FINISHES["camo"], 0.3)
	check(cm.albedo_texture != null and cm.uv1_triplanar, "camo finish bakes a triplanar texture")
	check(RobotPaint.emblem_texture("skullbot") != null and RobotPaint.emblem_texture("") == null, "emblem textures generate")
	var opaque := 0
	var img := RobotPaint.emblem_texture("star").get_image()
	for y in range(0, img.get_height(), 8):
		for x in range(0, img.get_width(), 8):
			if img.get_pixel(x, y).a > 0.5:
				opaque += 1
	check(opaque > 20 and opaque < 250, "star emblem is a shape, not empty or solid (%d)" % opaque)

	# Unlocks
	GameState.runs = 0
	GameState.extracts = 0
	var lockedp := RobotPaint.from_scheme("sunflare")
	lockedp["emblem"] = "wings"
	var sp := RobotPaint.sanitize(lockedp)
	check(String(sp["finish"]) == "satin" and String(sp["emblem"]) == "", "locked finish / emblem dropped after a progress reset")
	for i in 30:
		RobotPaint.pattern_texture("camo", Color(randf(), randf(), randf()), Color.BLACK, 0.0)
	check(RobotPaint._tex_cache.size() <= RobotPaint.TEX_CACHE_MAX, "texture cache stays bounded (%d)" % RobotPaint._tex_cache.size())
	check(not RobotPaint.unlocked(RobotPaint.FINISHES["chrome"]["unlock"]), "chrome locked for a new pilot")
	GameState.extracts = 8
	check(RobotPaint.unlocked(RobotPaint.FINISHES["chrome"]["unlock"]), "chrome unlocks at 8 extracts")

	# Persistence
	Customize.load_custom()
	check(String(Customize.robot_paint.get("scheme")) == "rust_runner" and String(Customize.robot_paint.get("number")) == "07", "paint job survives a reload")

	# Garage PAINT mode
	var g: Node = load("res://scripts/garage/garage.gd").new()
	add_child(g)
	await get_tree().process_frame
	g.call("set_mode", "paint")
	check(g.paint_panel.visible and not g.left_column.visible, "PAINT mode shows the paint shop in place of the build panel")
	g.paint_panel.call("apply_scheme", "toxic")
	check(String(Customize.robot_paint.get("scheme")) == "toxic", "picking a scheme saves it")
	g.paint_panel.call("set_channel", "primary", Color("#123456"))
	check(String(Customize.robot_paint.get("primary")) == "#123456" and String(Customize.robot_paint.get("scheme")) == "custom", "custom colour marks the scheme custom")
	GameState.extracts = 0
	g.paint_panel.call("_set_finish", "chrome")
	check(String(Customize.robot_paint.get("finish")) != "chrome", "locked finish can't be applied")
	g.paint_panel.call("randomize_paint")
	check(RobotPaint.unlocked(RobotPaint.FINISHES[String(Customize.robot_paint["finish"])]["unlock"]), "randomize only picks unlocked finishes")
	g.call("set_mode", "build")
	check(not g.paint_panel.visible and g.left_column.visible, "back to BUILD")

	# Saved loadouts
	for i in Customize.LOADOUT_SLOTS:
		Customize.clear_loadout(i)
	GameState.new_game()
	for id in ["ion_laser", "brawler_hull", "walker_legs"]:
		if PartDB.parts.has(id):
			GameState.add_part(id, 0.9)
	var start_lo: Dictionary = GameState.loadout.duplicate()
	Customize.set_paint(RobotPaint.from_scheme("night_shift"))
	var e := Customize.save_loadout(0)
	check(String(e.get("name", "")) != "" and Customize.get_loadout(0).has("equipped"), "loadout 1 saved with an auto name (%s)" % e.get("name", ""))
	GameState.equip_id("chassis", "brawler_hull")
	GameState.equip_id("legs", "walker_legs")
	GameState.equip_id("weapon_r", "ion_laser")
	GameState.equip("weapon_l", "")
	Customize.set_paint(RobotPaint.from_scheme("toxic"))
	Customize.save_loadout(1, "Heavy laser")
	check(String(Customize.get_loadout(1)["name"]) == "Heavy laser", "custom loadout name kept")
	var r := Customize.apply_loadout(0)
	check(bool(r["ok"]) and GameState.loadout == start_lo, "loading loadout 1 restores the starter build")
	check(String(Customize.robot_paint.get("scheme")) == "night_shift", "loading a loadout restores its paint")
	Customize.apply_loadout(1)
	check(String(GameState.loadout.get("chassis")) == "brawler_hull" and String(GameState.loadout.get("weapon_l", "")) == "", "loading loadout 2 fits its parts and leaves the empty arm empty")
	# Lose the saved Ion Laser instance: falls back to another copy or reports missing.
	var laser_uid := String(GameState.equipped.get("weapon_r", ""))
	GameState.equip("weapon_r", "")
	GameState.remove_part(laser_uid)
	r = Customize.apply_loadout(1)
	var has_other := GameState.owned("ion_laser") > 0
	if has_other:
		check(String(GameState.loadout.get("weapon_r")) == "ion_laser" and (r["substituted"] as Array).size() == 1, "lost instance replaced by another copy")
	else:
		check((r["emptied"] as Array).size() == 1 and String(GameState.loadout.get("weapon_r", "")) == "", "lost part reported, empty arm stays empty")
	# A missing optional part keeps whatever is fitted in that slot.
	Customize.apply_loadout(0)
	var arm := "weapon_r" if String(GameState.loadout.get("weapon_r", "")) != "" else "weapon_l"
	var fitted := String(GameState.equipped.get(arm, ""))
	var ghost_ids: Dictionary = GameState.loadout.duplicate()
	ghost_ids[arm] = "ion_laser"
	# Stored robots own their parts (Tyler 12/17): free the fitted parts first so
	# this checks only the missing-part fallback.
	Customize.forget_part_uids()
	Customize.loadouts[3] = {"name": "Ghost", "equipped": {}, "ids": ghost_ids}
	if GameState.owned("ion_laser") == 0 and fitted != "":
		r = Customize.apply_loadout(3)
		check((r["missing"] as Array).size() == 1 and String(GameState.equipped.get(arm, "")) == fitted, "missing optional part keeps the current part")
	Customize.clear_loadout(3)
	Customize.forget_part_uids()
	check((Customize.get_loadout(1).get("equipped", {}) as Dictionary).is_empty() and String(Customize.get_loadout(1)["ids"].get("chassis")) == "brawler_hull", "reset forgets saved uids but keeps part ids")
	Customize.load_custom()
	check(String(Customize.get_loadout(1).get("name", "")) == "Heavy laser", "loadouts survive a reload")
	g.loadout_panel.call("refresh")
	check(not (g.loadout_panel._rows[0]["load"] as Button).disabled and (g.loadout_panel._rows[4]["load"] as Button).disabled, "loadout panel shows saved and empty slots")

	# Pilot looks
	var meshes_before := 0
	for o in PilotModel.OUTFITS.size():
		for h in PilotModel.HAIR_STYLES.size():
			var fig := Node3D.new()
			var look := PilotModel.look_from_profile({"outfit": o, "hair": h, "accessory": (o + h) % PilotModel.ACCESSORIES.size(), "facial": h % PilotModel.FACIAL.size()})
			var parts := PilotModel.build(fig, look)
			if parts.has("head") and parts.has("torso"):
				meshes_before += 1
			fig.free()
	check(meshes_before == PilotModel.OUTFITS.size() * PilotModel.HAIR_STYLES.size(), "every outfit x hair combination builds")
	var plain := Node3D.new()
	PilotModel.build(plain, PilotModel.look_from_profile({}))
	var geared := Node3D.new()
	PilotModel.build(geared, PilotModel.look_from_profile({"accessory": 1, "outfit": 4}))
	check(geared.find_children("*", "MeshInstance3D", true, false).size() > plain.find_children("*", "MeshInstance3D", true, false).size(), "backpack + trench coat add geometry")
	plain.free()
	geared.free()
	HubState.save_path = "user://paint_test_hub.json"
	var prof := HubState.profile.duplicate()
	prof.merge({"hair": 3, "hair_color": 6, "outfit": 2, "pants": 5, "accessory": 4, "facial": 1}, true)
	HubState.set_profile(prof)
	HubState.load_game()
	check(int(HubState.profile.get("hair")) == 3 and int(HubState.profile.get("outfit")) == 2 and int(HubState.profile.get("accessory")) == 4, "new look options save in the pilot profile")
	var cr := PlazaPilotCreator.new()
	add_child(cr)
	cr.setup("")
	var h0 := int(cr.draft["hair"])
	cr.cycle("hair", 1)
	check(h0 == 3 and int(cr.draft["hair"]) != h0 and Pieces.supports("hair", int(cr.draft["hair"])), "creator cycles to a hair style the new pilot has")
	check(cr.value_text("outfit") == "Vest (not yet)", "creator names outfits and marks the ones with no model yet")
	cr.randomize_look()
	check(cr.KINDS.size() == 11, "creator offers 11 look options")
	cr.queue_free()

	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)
