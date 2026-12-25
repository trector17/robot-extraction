extends Node
## C93: the Threadbare Tailor is an in-world fitting room, not a menu.
## E at the counter pans the camera to the fitting platform; the rack shows
## one bust per option, each wearing that option (no more identical
## swatches); clicking a bust dresses the big pilot on the turntable; the
## bell wears / buys + wears; rank locks hold; Esc puts things back.

const HubScript := preload("res://scripts/hub/hub.gd")

var failures: int = 0
var checks: int = 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _ready() -> void:
	_run.call_deferred()


## Colours of every emissive headset/visor box under a node (what the
## headset looks like), as a sorted string, plus the mesh count.
static func look_sig(n: Node) -> String:
	var bits: Array[String] = []
	var count := 0
	for c in n.find_children("*", "MeshInstance3D", true, false):
		var mi := c as MeshInstance3D
		count += 1
		var m := mi.material_override as StandardMaterial3D
		if m and m.emission_enabled:
			bits.append("%s@%s" % [m.albedo_color.to_html(false), str(mi.position.snapped(Vector3.ONE * 0.01))])
	bits.sort()
	return "%d|%s" % [count, ",".join(bits)]


static func jacket_of(n: Node) -> Color:
	# The torso (box, or the shaped chest capsule) is the first 0.58-tall mesh.
	for c in n.find_children("*", "MeshInstance3D", true, false):
		var mi := c as MeshInstance3D
		if (mi.mesh is BoxMesh and absf((mi.mesh as BoxMesh).size.y - 0.58) < 0.001) or (mi.mesh is CapsuleMesh and absf((mi.mesh as CapsuleMesh).height - 0.58) < 0.001):
			return (mi.material_override as StandardMaterial3D).albedo_color
	return Color.BLACK


## How many pilot pieces (meta pilot_piece) the first assembled level has.
static func _piece_count(n: Node) -> int:
	var c := 0
	for m in n.find_children("*", "MeshInstance3D", true, false):
		if m.has_meta("pilot_piece") and int(m.get_meta("pilot_level", -1)) == 0:
			c += 1
	return c


static func _jacket_mesh(n: Node) -> Mesh:
	for m in n.find_children("*", "MeshInstance3D", true, false):
		if String(m.get_meta("pilot_piece", "")) == "outfit_jacket":
			return (m as MeshInstance3D).mesh
	return null


## Is p inside a 16:9 frame of cam (vertical fov), with a small margin?
static func on_screen(cam: Camera3D, p: Vector3) -> bool:
	var l := cam.global_transform.affine_inverse() * p
	if l.z >= -0.05:
		return false
	var ty := tan(deg_to_rad(cam.fov) / 2.0) * 0.95
	return absf(l.y / -l.z) < ty and absf(l.x / -l.z) < ty * 16.0 / 9.0


func _run() -> void:
	print("== C93 fitting room test ==")
	GameState.save_path = "user://c93_fit_game.json"
	HubState.save_path = "user://c93_fit_hub.json"
	LootVault.save_path = "user://c93_fit_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.set_profile({"callsign": "Bobbin Fan", "headset": 0, "visor": 0, "jacket": 0, "created": true})
	HubState.profile["created"] = true
	var hub: Hub = HubScript.new()
	add_child(hub)
	await frames(10)
	var m: Node3D = hub.module("vendors")
	check(m != null and m.tailor != null, "vendors module has a fitting room")
	if m == null or m.tailor == null:
		_done()
		return
	var fr: Node3D = m.tailor

	# --- E at the counter: camera, not a menu
	(m.interactables["tailor"] as HubInteractable).trigger()
	await frames(3)
	check(not hub.is_panel_open(), "tailor no longer opens a popup menu")
	check(hub.is_focused() and hub.focus_owner == fr, "E focuses the camera on the fitting room")
	await get_tree().create_timer(1.0).timeout   # the pan takes 0.8 s
	await frames(2)
	var cam_local: Vector3 = fr.to_local(hub.focus_cam.global_position)
	check(cam_local.x > m.COUNTER_X and cam_local.x < fr.PLAT.x, "camera sits inside the shop, in front of the platform")
	var look: Vector3 = fr.global_basis.inverse() * (-hub.focus_cam.global_basis.z)
	check(look.x > 0.8, "camera looks at the mirror and turntable")
	# Headless windows are square, so check against a 16:9 frame by angle.
	check(on_screen(hub.focus_cam, fr.to_global(fr.PLAT + Vector3(0, 1.2, 0))), "the pilot on the turntable is in frame")
	var all_in := true
	for s in fr.slots:
		all_in = all_in and on_screen(hub.focus_cam, (s["root"] as Node3D).global_position)
	check(all_in, "every bust on the try-on rack is in frame")
	check(on_screen(hub.focus_cam, fr.bell_click.global_position), "the lectern bell is in frame")
	for k in fr.plaques:
		all_in = all_in and on_screen(hub.focus_cam, (fr.plaques[k]["root"] as Node3D).global_position)
	check(all_in, "the three kind plaques are in frame")
	check((fr.keeper["root"] as Node3D).position.distance_to(fr.KEEPER_SPOT) < 0.05, "Bobbin walks over to the fitting platform")

	# --- headsets: one bust each, and they all look different (HUB-11)
	check(fr.kind == "headset" and fr.slots.size() == HubState.HEADSET_STYLES.size(), "rack shows one bust per headset (%d)" % fr.slots.size())
	var sigs := {}
	for s in fr.slots:
		sigs[look_sig(s["root"])] = true
	check(sigs.size() == fr.slots.size(), "every headset bust looks different (%d distinct)" % sigs.size())
	var card0 := String((fr.slots[0]["card"] as Label3D).text)
	check(card0.contains("VISOR") and card0.contains("WEARING"), "worn headset's card says WEARING")
	# The assembled pilot only has the Visor headset so far: the others say SOON.
	check(String((fr.slots[2]["card"] as Label3D).text).contains("SOON"), "a headset with no model on the new pilot yet says SOON")
	check(String((fr.slots[3]["click"] as HubClickable).tooltip).contains("no model"), "its tooltip says there is no model yet")

	# --- try on: the big pilot is the assembled one, nothing is charged
	check(_piece_count(fr.mannequin) >= 7, "the pilot on the turntable is the assembled pilot")
	var cr0 := HubState.credits
	(fr.slots[2]["click"] as HubClickable).click()
	await frames(2)
	check(fr.sel == 2 and _piece_count(fr.mannequin) >= 7, "clicking the Halo bust keeps the assembled pilot on the turntable")
	check(HubState.credits == cr0 and int(HubState.profile["headset"]) == 0, "trying on is free and doesn't change your look")
	check(String(fr.card.text).contains("HALO") and String(fr.card.text).contains("No model"), "lectern card says there is no model for the Halo yet")
	check(String(fr.keeper["last_line"]).contains("Halo"), "Bobbin comments on what you try")
	# --- bell: an option with no model yet is never sold
	HubState.credits = 5000
	check(not fr.confirm() and int(HubState.profile["headset"]) == 0 and HubState.credits == 5000, "bell won't sell a headset with no model yet")
	check(not VendorCosmetics.is_unlocked("headset", 2), "nothing was unlocked")

	# --- kinds via plaques and keys
	(fr.plaques["visor"]["click"] as HubClickable).click()
	await frames(2)
	check(fr.kind == "visor" and fr.slots.size() == HubState.VISOR_COLORS.size(), "VISORS plaque fills the rack with 8 busts")
	var vs := {}
	for s in fr.slots:
		vs[look_sig(s["root"])] = true
	check(vs.size() == fr.slots.size(), "each visor bust glows its own colour")
	check(String((fr.slots[1]["card"] as Label3D).text).contains("SOON"), "visor colours say SOON (no model on the new pilot yet)")
	fr.handle_key(KEY_S)
	await frames(1)
	check(fr.kind == "jacket", "S moves to the next plaque (jackets)")
	var bust_ok: bool = fr.slots.size() == HubState.JACKET_COLORS.size()
	var bust_meshes := {}
	for bs in fr.slots:
		var jm: Mesh = _jacket_mesh(bs["root"])
		bust_ok = bust_ok and jm != null and _piece_count(bs["root"]) == 0   # level 0 is not used for busts
		for mi in (bs["root"] as Node).find_children("*", "MeshInstance3D", true, false):
			if mi.has_meta("pilot_piece") and int(mi.get_meta("pilot_level", -1)) == 1:
				bust_meshes[(mi as MeshInstance3D).get_instance_id()] = true
	check(bust_ok, "every jacket bust is the assembled pilot's jacket at a light detail level")
	var pieces_per_bust := bust_meshes.size() / maxi(1, fr.slots.size())
	check(pieces_per_bust <= 4, "a bust carries only head and torso pieces (%d)" % pieces_per_bust)
	var cloth_0 := _jacket_mesh(fr.mannequin)
	fr.try_on(5)
	await frames(1)
	check(_jacket_mesh(fr.mannequin) != null and _jacket_mesh(fr.mannequin) != cloth_0, "pilot tries on the Bone jacket (the assembled jacket changes colour)")
	# Jackets are sold: pick one that is neither owned nor rank-locked.
	var buy_i := -1
	for i in VendorCosmetics.option_count("jacket"):
		if not VendorCosmetics.is_unlocked("jacket", i) and VendorCosmetics.rank_lock("jacket", i) == "":
			buy_i = i
			break
	check(buy_i >= 0, "a jacket colour can be bought")
	if buy_i >= 0:
		fr.try_on(buy_i)
		HubState.credits = 0
		check(not fr.confirm() and int(HubState.profile["jacket"]) == 0, "bell refuses when you can't afford it")
		HubState.credits = 100000
		check(fr.confirm(), "bell buys and wears the jacket colour")
		await frames(2)
		check(VendorCosmetics.is_unlocked("jacket", buy_i) and int(HubState.profile["jacket"]) == buy_i, "jacket bought and worn")
		check(String((fr.slots[buy_i]["card"] as Label3D).text).contains("WEARING"), "rack card updates to WEARING")
		fr.try_on(0)
		check(fr.confirm() and int(HubState.profile["jacket"]) == 0, "ringing for an owned jacket wears it, free")
	fr.handle_key(KEY_1)
	check(fr.kind == "headset", "1 jumps back to headsets")


	# --- leave
	fr.try_on(1)
	hub.end_focus(0.0)
	await get_tree().create_timer(0.8).timeout   # Bobbin's walk back
	check(not hub.is_focused() and hub.pilot.controls_enabled, "Esc returns you to the street")
	check(fr.sel == int(HubState.profile["headset"]), "turntable goes back to what you wear")
	check((fr.keeper["root"] as Node3D).position.distance_to(fr.keeper["home"]) < 0.05, "Bobbin goes back behind the counter")
	_done()


func _done() -> void:
	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
