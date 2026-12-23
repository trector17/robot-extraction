extends Node
## C103: robot-silhouette damage display (H47) and minimap marker shapes +
## a complete tactical-map legend (H49, playtest SMELTER-5 / REDYARD-12).
## Run headless:  godot --headless --path . res://tests/c103_hud_map_test.tscn

const Fakes := preload("res://tests/minimap_fakes.gd")

var checks := 0
var failed := 0


class FakeBody extends Node:
	var dead := false
	var parts := {}


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failed += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _part(hp: float, max_hp: float = 100.0, destroyed: bool = false) -> Dictionary:
	return {"id": "x", "hp": hp, "max_hp": max_hp, "destroyed": destroyed}


func _run() -> void:
	print("== C103 HUD silhouette + map legend test ==")
	await _test_silhouette()
	await _test_legend()
	A11y.palette = A11y.PALETTE_STANDARD
	A11y.reduce_flashing = false
	print("C103 test: %d checks, %d failed" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)


func _test_silhouette() -> void:
	var body := FakeBody.new()
	body.parts = {"chassis": _part(100), "head": _part(60), "legs": _part(50), "weapon_l": _part(0, 80, true),
		"weapon_r": _part(80, 80), "core": _part(20), "chip": _part(10, 10)}
	add_child(body)
	var layer := CanvasLayer.new()
	add_child(layer)
	var sil := DamageSilhouette.create(body)
	layer.add_child(sil)
	check(sil.custom_minimum_size == Vector2(DamageSilhouette.W, DamageSilhouette.H), "silhouette has its fixed box")
	for slot in PartDB.SLOTS:
		check(DamageSilhouette.SEGMENTS.has(slot) or slot == "core", "every slot has a segment: %s" % slot)
	check(is_equal_approx(sil.ratio("chassis"), 1.0) and is_equal_approx(sil.ratio("legs"), 0.5), "ratios follow part hp")
	check(sil.ratio("weapon_l") == 0.0, "destroyed part reads 0")
	check(sil.is_critical("core") and not sil.is_critical("chassis"), "core under 30% is critical, healthy chassis is not")
	body.parts["weapon_r"]["hp"] = 5.0
	check(not sil.is_critical("weapon_r"), "arms never trigger the vital pulse")
	body.parts.erase("chip")
	check(sil.ratio("chip") < 0.0 and not sil.has_slot("chip"), "unfitted slot reads -1 (drawn dashed)")

	# Colour ramp: full / half / empty differ, and the colour-blind ramp
	# swaps green for blue (C55).
	A11y.palette = A11y.PALETTE_STANDARD
	var full_std := DamageSilhouette.health_color(1.0)
	var empty_std := DamageSilhouette.health_color(0.0)
	check(full_std.g > full_std.r and empty_std.r > empty_std.g, "standard ramp: green when whole, red when empty")
	A11y.palette = A11y.PALETTE_CB
	var full_cb := DamageSilhouette.health_color(1.0)
	check(full_cb.b > full_cb.g and full_cb.b > full_cb.r, "colour-blind ramp: blue when whole (%s)" % full_cb)
	check(DamageSilhouette.health_color(0.5).is_equal_approx(DamageSilhouette.RAMP_CB[1]), "colour-blind ramp: yellow at half")
	check(absf(full_cb.get_luminance() - DamageSilhouette.health_color(0.0).get_luminance()) > 0.05 or full_cb.b - DamageSilhouette.health_color(0.0).b > 0.5,
		"colour-blind ends sit apart on the blue-yellow axis")

	# Hit flash decays; draws without errors in both modes.
	sil.flash("core")
	check(sil.flash_left("core") > 0.4, "hit flashes the segment")
	await _frames(3)
	A11y.reduce_flashing = true
	await _frames(3)
	A11y.reduce_flashing = false
	check(sil.flash_left("core") < DamageSilhouette.FLASH_TIME, "flash decays over time")
	body.dead = true
	check(not sil.is_critical("core"), "no critical pulse once dead")
	sil.queue_free()
	body.queue_free()
	layer.queue_free()
	await _frames(1)


func _test_legend() -> void:
	var world := Fakes.FakeWorld.new()
	world.world_info = Fakes.sample_info()
	var player := Fakes.FakePlayer.new()
	world.player = player
	world.add_child(player)
	add_child(world)
	var layer := CanvasLayer.new()
	add_child(layer)
	var mm := Minimap.new()
	layer.add_child(mm)
	mm.bind(world)
	var rows: Array = mm.legend_rows()
	var by_kind := {}
	var labels := {}
	for r in rows:
		by_kind["%s:%s" % [r[0], r[1]]] = String(r[2])
		labels[String(r[2])] = true
	check(labels.size() == rows.size(), "legend labels are unique (%d rows)" % rows.size())
	# Playtest: locked crates, hack terminals and lifts were missing.
	for k in ["blip:crate", "event:terminal", "extract:idle", "event:uplink", "blip:my_wreck", "event:drop",
			"blip:enemy", "blip:rival", "blip:wreck", "event:reveal", "blip:pickup", "blip:room", "blip:dig",
			"extract:open", "extract:calling", "extract:locked", "wall:wall"]:
		check(by_kind.has(k), "legend has %s (%s)" % [k, by_kind.get(k, "missing")])
	check(not by_kind.has("blip:container"), "containers are no longer drawn on the map (Survey Terminal reveals them)")
	check("Last Lift" in String(by_kind.get("event:drop", "")), "Last Lift named in the legend (C63)")
	check("Courier Uplink" in String(by_kind.get("event:uplink", "")), "Courier Uplink named in the legend (C59)")
	check("lift" in String(by_kind.get("extract:idle", "")).to_lower(), "Red Yard call-in lift named in the legend")

	# Full map draws with the two-column legend inside the panel.
	mm.set_full_open(true)
	await _frames(3)
	var full: Control = mm.get_node("FullMap")
	var vs := Vector2(1600, 900)  # the virtual canvas (project.godot)
	var panel := Rect2(vs * 0.1, vs * 0.8)
	# Side panel at 1600x900: map 656 px, legend starts 60 px right of it.
	var side_w := panel.end.x - (panel.position.x + 24.0 + minf(panel.size.x - 330.0, panel.size.y - 64.0) + 60.0) - 24.0
	check(Minimap.legend_columns(side_w) == 2, "the side panel takes a two-column legend (%d px wide)" % int(side_w))
	var h2 := mm.legend_height(side_w)
	check(h2 < panel.size.y * 0.45, "two-column legend leaves room for EXTRACTS and CONDITIONS (%d of %d px)" % [int(h2), int(panel.size.y)])
	check(mm.legend_height(240.0) > h2, "narrow panels fall back to one column")
	check(UiFont.size(11) >= 13, "legend text respects the 13 px floor (C125)")
	mm.set_full_open(false)
	await _frames(2)
	layer.queue_free()
	world.queue_free()
	await _frames(1)
