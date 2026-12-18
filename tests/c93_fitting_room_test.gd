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
	check(String((fr.slots[2]["card"] as Label3D).text).contains("450"), "locked headset card shows its price")
	check(String((fr.slots[3]["click"] as HubClickable).tooltip).contains("rank"), "rank-locked headset says which rank")

	# --- try on: the big pilot changes, nothing is charged
	var before := look_sig(fr.mannequin)
	var cr0 := HubState.credits
	(fr.slots[2]["click"] as HubClickable).click()
	await frames(2)
	check(fr.sel == 2 and look_sig(fr.mannequin) != before, "clicking the Halo bust dresses the pilot on the turntable")
	check(HubState.credits == cr0 and int(HubState.profile["headset"]) == 0, "trying on is free and doesn't change your look")
	check(String(fr.card.text).contains("HALO") and String(fr.card.text).contains("450"), "lectern card shows name and price")
	check(String(fr.keeper["last_line"]).contains("Halo"), "Bobbin comments on what you try")

	# --- bell: can't afford, then buy + wear
	HubState.credits = 100
	check(not fr.confirm() and int(HubState.profile["headset"]) == 0 and HubState.credits == 100, "bell refuses when you can't afford it")
	HubState.credits = 1000
	check(fr.confirm(), "bell buys and wears the Halo")
	await frames(2)
	check(HubState.credits == 550 and VendorCosmetics.is_unlocked("headset", 2), "Halo bought for 450 Cr")
	check(int(HubState.profile["headset"]) == 2, "Halo now worn")
	check(String((fr.slots[2]["card"] as Label3D).text).contains("WEARING"), "rack card updates to WEARING")
	check(fr.slots[0]["card"].text.contains("OWNED"), "old headset shows OWNED")
	# rank lock (Crown)
	fr.handle_key(KEY_D)
	check(fr.sel == 3, "D steps to the next bust")
	var cr1 := HubState.credits
	check(not fr.confirm() and int(HubState.profile["headset"]) == 2 and HubState.credits == cr1, "rank-locked Crown can't be bought")
	check(String(fr.keeper["last_line"]).contains("rank"), "Bobbin says which rank it needs")
	# owned: wear back for free
	fr.try_on(0)
	check(fr.confirm() and int(HubState.profile["headset"]) == 0 and HubState.credits == cr1, "ringing for an owned headset wears it, free")

	# --- kinds via plaques and keys
	(fr.plaques["visor"]["click"] as HubClickable).click()
	await frames(2)
	check(fr.kind == "visor" and fr.slots.size() == HubState.VISOR_COLORS.size(), "VISORS plaque fills the rack with 8 busts")
	var vs := {}
	for s in fr.slots:
		vs[look_sig(s["root"])] = true
	check(vs.size() == fr.slots.size(), "each visor bust glows its own colour")
	fr.handle_key(KEY_S)
	await frames(1)
	check(fr.kind == "jacket", "S moves to the next plaque (jackets)")
	fr.try_on(5)
	check(jacket_of(fr.mannequin).is_equal_approx(HubState.JACKET_COLORS[5]), "pilot tries on the Bone jacket")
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
