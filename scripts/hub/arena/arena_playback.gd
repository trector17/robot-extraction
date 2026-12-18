class_name ArenaPlayback
extends Node3D
## Plays an ArenaSim result back in the 3D ring: both robots built with
## RobotBuilder, movement and facing from the sampled frames, tracers for
## ranged shots, lunges for melee, sparks on hits, destroyed parts going dark
## or dropping off, and a KO collapse.
##
## Ambient mode (spectating = false) just plays in the ring for the crowd.
## Spectating takes the camera (drone / robot POV / stands, C to switch),
## shows a HUD overlay (names, part health, heat, timer) and can be skipped
## (Esc). Afterwards the pilot camera and controls are restored.
##
## Place this node at the ring centre on the ring floor.

signal finished(pb: ArenaPlayback)
signal impact(strength: float)
## Big moments ("HAZARDS LIVE") for whoever shows them (big screen, PA).
signal callout(text: String)

const ShotFx := preload("res://scripts/combat/combat_fx.gd")
const CombatCfg := preload("res://scripts/combat/combat_config.gd")
const SLOT_SHORT := {"chassis": "Chassis", "head": "Head", "legs": "Legs", "weapon_l": "L arm", "weapon_r": "R arm", "core": "Core", "chip": "Chip"}
const SPEEDS: Array[float] = [1.0, 2.0, 4.0]
## Render layers 12 / 13 hold each side's own body (see pov_cull_mask).
const POV_LAYERS: Array[int] = [1 << 11, 1 << 12]
const ALL_LAYERS := 0xFFFFF
const SIDE_COLORS: Array[Color] = [Color(0.4, 0.95, 1.0), Color(1.0, 0.45, 0.35)]

var hub: Hub
var fight: Dictionary = {}
var result: Dictionary = {}
var names: Array = ["Red", "Blue"]
var title: String = ""
var spectating: bool = false
var t: float = 0.0
var speed_i: int = 0
var done: bool = false
var ending: bool = false
var end_timer: float = 0.0
var cam_mode: int = 0
var ev_i: int = 0
var bots: Array = []
var camera: Camera3D
var overlay: Control
var ui: Dictionary = {}
var on_done: Callable
var stands_offset: Vector3 = Vector3(11.5, 6.5, 8.5)
var _orbit: float = 0.0
var _last_tick: float = 0.0
var _effects: int = 0
## Entrance: for `intro` seconds both robots roll in from their gates
## (gate_from, local positions outside the ring) to their start marks.
var intro: float = 0.0
var intro_t: float = 0.0
var gate_from: Array = [Vector3(-10.0, 0, 0), Vector3(10.0, 0, 0)]


## fight: {result (ArenaSim.simulate output), names [a, b], title, kind}
func setup(p_hub: Hub, p_fight: Dictionary) -> void:
	hub = p_hub
	fight = p_fight
	result = p_fight["result"]
	names = p_fight.get("names", ["Red", "Blue"])
	title = String(p_fight.get("title", ""))
	var los: Array = result["loadouts"]
	for side in 2:
		var root := Node3D.new()
		root.name = "Bot%d" % side
		add_child(root)
		var visual := Node3D.new()
		root.add_child(visual)
		var lo: Dictionary = los[side]
		var mx: Dictionary = (result["max_hp"][side] as Dictionary) if result.has("max_hp") else ArenaSim.max_hp(lo)
		var info := RobotBuilder.build(visual, lo, "player" if side == 0 else "enemy")
		var oh := Label3D.new()
		oh.text = "OVERHEAT"
		oh.font_size = 64
		oh.pixel_size = 0.01
		oh.modulate = Color(1.0, 0.5, 0.1)
		oh.outline_size = 10
		oh.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		oh.position = Vector3(0, float(info["chest_height"]) + 1.6, 0)
		oh.visible = false
		root.add_child(oh)
		var tag := Label3D.new()
		tag.text = String(names[side])
		tag.font_size = 48
		tag.pixel_size = 0.01
		tag.modulate = SIDE_COLORS[side]
		tag.outline_size = 10
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.position = Vector3(0, float(info["chest_height"]) + 1.2, 0)
		root.add_child(tag)
		# Robot POV cams: this robot's own body (chassis, head, core) lives only
		# on its POV layer, so its camera can see past its own glowing visor.
		for slot in ["chassis", "head", "core"]:
			var sl: Dictionary = (info["slots"] as Dictionary).get(slot, {})
			if sl.has("pivot"):
				_set_layers(sl["pivot"], POV_LAYERS[side])
		bots.append({
			"root": root, "visual": visual, "info": info, "loadout": lo,
			"max": mx.duplicate(), "hp": mx.duplicate(), "destroyed": {},
			"oh_label": oh, "tag": tag, "oh_until": -1.0, "ko": false, "tw": null,
		})
	_apply_frame(0.0)


## Camera cull mask for robot side's POV: everything but its own body.
static func pov_cull_mask(side: int) -> int:
	return ALL_LAYERS & ~int(POV_LAYERS[clampi(side, 0, 1)])


static func _set_layers(n: Node, layers: int) -> void:
	if n is VisualInstance3D:
		(n as VisualInstance3D).layers = layers
	for ch in n.get_children():
		_set_layers(ch, layers)


func current_tick() -> int:
	return int(t * ArenaSim.TICK_RATE)


func in_intro() -> bool:
	return intro_t < intro and not done


## 0..1 health of one part (-1 if the robot has no such part).
func part_fraction(side: int, slot: String) -> float:
	var b: Dictionary = bots[side]
	var mx: Dictionary = b["max"]
	if not mx.has(slot):
		return -1.0
	return clampf(float((b["hp"] as Dictionary)[slot]) / maxf(1.0, float(mx[slot])), 0.0, 1.0)


func heat_fraction(side: int) -> float:
	return clampf(float((bots[side] as Dictionary).get("heat", 0.0)) / 100.0, 0.0, 1.0)


func speed() -> float:
	return SPEEDS[speed_i]


# ------------------------------------------------------------ spectating
func set_spectating(on: bool) -> void:
	if on == spectating:
		return
	spectating = on
	if on:
		if hub.is_panel_open():
			hub.close_panel()
		camera = Camera3D.new()
		camera.fov = 65
		camera.near = 0.05
		camera.far = 300
		add_child(camera)
		camera.current = true
		hub.pilot.controls_enabled = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_build_overlay()
		_update_camera(1.0)
		_update_overlay()
	else:
		_restore()


func _restore() -> void:
	if camera and is_instance_valid(camera):
		camera.current = false
		camera.queue_free()
	camera = null
	if overlay and is_instance_valid(overlay):
		overlay.queue_free()
	overlay = null
	ui = {}
	if hub and hub.pilot:
		hub.pilot.camera.current = true
		hub.pilot.controls_enabled = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func cycle_camera() -> void:
	cam_mode = (cam_mode + 1) % 4
	for side in 2:
		(bots[side]["tag"] as Label3D).visible = cam_mode == 0 or cam_mode == 3
	if camera:
		camera.fov = 80 if cam_mode == 1 or cam_mode == 2 else 65
	_update_camera(1.0)
	_update_overlay()


func cycle_speed() -> void:
	speed_i = (speed_i + 1) % SPEEDS.size()
	_update_overlay()


func camera_name() -> String:
	match cam_mode:
		1: return "POV " + String(names[0])
		2: return "POV " + String(names[1])
		3: return "Stands"
	return "Drone"


## Jumps to the end of the fight and finishes at once.
func skip() -> void:
	if done:
		return
	intro_t = intro
	var events: Array = result["events"]
	while ev_i < events.size():
		_apply_event(events[ev_i], false)
		ev_i += 1
	t = float(result["ticks"]) / ArenaSim.TICK_RATE
	_apply_frame(float(result["ticks"]))
	_finish()


func _finish() -> void:
	if done:
		return
	done = true
	if spectating:
		spectating = false
		_restore()
	if on_done.is_valid():
		on_done.call(self)
	finished.emit(self)
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if not spectating or done:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).physical_keycode
		if k == KEY_C:
			cycle_camera()
			get_viewport().set_input_as_handled()
		elif k == KEY_F:
			cycle_speed()
			get_viewport().set_input_as_handled()
		elif k == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			skip()


# ---------------------------------------------------------------- playback
func _process(delta: float) -> void:
	if done:
		return
	_orbit += delta
	if in_intro():
		intro_t += delta
		_apply_intro(clampf(intro_t / maxf(0.01, intro), 0.0, 1.0))
		_update_camera(delta)
		return
	if ending:
		end_timer -= delta
		_update_camera(delta)
		if end_timer <= 0.0:
			_finish()
		return
	t += delta * speed()
	var last := float(result["ticks"])
	var tf := minf(t * ArenaSim.TICK_RATE, last)
	_apply_frame(tf)
	var events: Array = result["events"]
	while ev_i < events.size() and float(events[ev_i]["t"]) <= tf:
		_apply_event(events[ev_i], true)
		ev_i += 1
	_last_tick = tf
	for side in 2:
		var b: Dictionary = bots[side]
		(b["oh_label"] as Label3D).visible = tf < float(b["oh_until"])
	if tf >= last:
		ending = true
		end_timer = 3.0 if spectating else 5.0
		_show_banner(_end_text())
	_update_camera(delta)
	_update_overlay()


func _end_text() -> String:
	var w := int(result["winner"])
	if String(result["method"]) == "KO":
		return "KO!  %s WINS" % String(names[w]).to_upper()
	return "JUDGES' DECISION:  %s" % String(names[w]).to_upper()


func _apply_intro(k: float) -> void:
	_apply_frame(0.0)
	var e := ease(k, -1.8)
	for side in 2:
		var root: Node3D = bots[side]["root"]
		var start := root.position
		var from: Vector3 = gate_from[side]
		root.position = from.lerp(start, e)
		if k < 0.85:
			var d := start - from
			root.rotation.y = atan2(-d.x, -d.z)
		# a little suspension bob while rolling in
		(bots[side]["visual"] as Node3D).position.y = absf(sin(k * 30.0)) * 0.04 * (1.0 - k)


func _apply_frame(tf: float) -> void:
	var frames: PackedFloat32Array = result["frames"]
	var i := int(floor(tf))
	var frac := tf - float(i)
	for side in 2:
		var f0 := ArenaSim.frame_of(frames, i, side)
		var f1 := ArenaSim.frame_of(frames, i + 1, side)
		var p := (f0["pos"] as Vector2).lerp(f1["pos"], frac)
		var fa := lerp_angle(float(f0["facing"]), float(f1["facing"]), frac)
		var root: Node3D = bots[side]["root"]
		root.position = Vector3(p.x, 0.0, p.y)
		root.rotation.y = atan2(-cos(fa), -sin(fa))
		bots[side]["heat"] = lerpf(float(f0["heat"]), float(f1["heat"]), frac)


func _apply_event(ev: Dictionary, visuals: bool) -> void:
	match String(ev["k"]):
		"shot":
			var by := int(ev["by"])
			var shooter: Dictionary = bots[by]
			var target: Dictionary = bots[1 - by]
			var hit := bool(ev["hit"])
			if hit:
				_set_hp(target, String(ev["part"]), float(ev["hp"]))
			if not visuals:
				return
			var slot := String(ev["slot"])
			var aim := _part_pos(target, String(ev.get("part", "chassis")))
			if not hit:
				aim += Vector3(randf_range(-1.4, 1.4), randf_range(-0.3, 1.0), randf_range(-1.4, 1.4))
			if bool(ev["melee"]):
				_lunge(shooter, slot)
			else:
				var muzzles: Dictionary = shooter["info"]["muzzles"]
				var muzzle: Node3D = muzzles.get(slot)
				var from := muzzle.global_position if muzzle else _part_pos(shooter, "chassis")
				var weapon := PartDB.get_part(String(shooter["loadout"].get(slot, "")))
				var profile := CombatCfg.profile(weapon)
				match String(profile.get("behaviour", "")):
					"beam":
						var beam := ShotFx.make_beam(self, weapon, float(profile.get("beam_width", 0.09)))
						ShotFx.update_beam(beam, from, aim, Time.get_ticks_msec() * 0.001)
						get_tree().create_timer(0.15, false).timeout.connect(beam.queue_free)
					"flame":
						if muzzle:
							var flame := ShotFx.make_flame(muzzle, float(profile.get("cone_deg", 28.0)) * 0.5, minf(from.distance_to(aim), float(profile.get("range", 8.0))), weapon)
							flame.direction = flame.global_basis.inverse() * (aim - from).normalized()
							flame.one_shot = true
							flame.explosiveness = 0.65
							flame.emitting = true
							get_tree().create_timer(flame.lifetime * 1.5, false).timeout.connect(flame.queue_free)
					_:
						ShotFx.spawn_tracer(self, from, aim, String(ev["dtype"]), float(profile.get("tracer_width", 0.07)), weapon)
						ShotFx.muzzle_flash(muzzle, String(ev["dtype"]), weapon)
			if hit:
				_sparks(aim, Color(1.0, 0.75, 0.3) if String(ev["dtype"]) != "energy" else Color(0.5, 0.9, 1.0), 4)
				impact.emit(float(ev["dmg"]))
		"splash":
			var hit_bot: Dictionary = bots[int(ev["who"])]
			_set_hp(hit_bot, String(ev["part"]), float(ev["hp"]))
			if visuals:
				_sparks(_part_pos(hit_bot, String(ev["part"])), Color(1.0, 0.55, 0.2), 5)
		"hazard":
			var who: Dictionary = bots[int(ev["who"])]
			_set_hp(who, String(ev["part"]), float(ev["hp"]))
			if visuals and randf() < 0.35:
				_sparks(_part_pos(who, String(ev["part"])), Color(1.0, 0.4, 0.1) if String(ev["kind"]) == "flame" else Color(1, 1, 0.8), 3)
		"destroyed":
			var who: Dictionary = bots[int(ev["who"])]
			_destroy_part(who, String(ev["part"]), visuals)
			if visuals:
				impact.emit(8.0)
		"overheat":
			var who: Dictionary = bots[int(ev["who"])]
			who["oh_until"] = float(ev["t"]) + ArenaSim.SHUTDOWN_TICKS
			if visuals:
				_sparks(_part_pos(who, "core"), Color(0.9, 0.9, 0.95), 6)
		"hazards_on":
			if visuals:
				_show_banner("HAZARDS LIVE", 2.0)
		"ko":
			var who: Dictionary = bots[int(ev["who"])]
			who["ko"] = true
			var vis: Node3D = who["visual"]
			for slot in who["info"]["slots"]:
				_tint(who, String(slot), 0.65)
			if visuals:
				var tw := create_tween()
				tw.tween_property(vis, "rotation", Vector3(-0.35, 0, 0.25), 0.6).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
				tw.parallel().tween_property(vis, "position:y", -0.25, 0.6)
				_sparks(_part_pos(who, "core"), Color(1, 0.6, 0.2), 10)
				impact.emit(20.0)
			else:
				vis.rotation = Vector3(-0.35, 0, 0.25)
				vis.position.y = -0.25


func _set_hp(b: Dictionary, slot: String, hp: float) -> void:
	var hpd: Dictionary = b["hp"]
	if not hpd.has(slot):
		return
	hpd[slot] = hp
	var mx := float((b["max"] as Dictionary).get(slot, 1.0))
	if not (b["destroyed"] as Dictionary).has(slot):
		_tint(b, slot, (1.0 - clampf(hp / maxf(1.0, mx), 0.0, 1.0)) * 0.6)


func _destroy_part(b: Dictionary, slot: String, visuals: bool) -> void:
	(b["destroyed"] as Dictionary)[slot] = true
	(b["hp"] as Dictionary)[slot] = 0.0
	var slots: Dictionary = b["info"]["slots"]
	if not slots.has(slot):
		return
	var pv: Node3D = slots[slot]["pivot"]
	if slot == "chassis" or slot == "core":
		_tint(b, slot, 0.85)
		if visuals:
			_sparks(pv.global_position, Color(1, 0.5, 0.2), 8)
		return
	if visuals:
		_debris(pv.global_position, RobotBuilder.part_color(PartDB.get_part(String(b["loadout"].get(slot, ""))), "enemy"))
	pv.visible = false


func _tint(b: Dictionary, slot: String, darken: float) -> void:
	var slots: Dictionary = b["info"]["slots"]
	if not slots.has(slot):
		return
	var pv: Node3D = slots[slot]["pivot"]
	RobotBuilder.tint_pivot(pv, darken)


func _part_pos(b: Dictionary, slot: String) -> Vector3:
	var slots: Dictionary = b["info"]["slots"]
	if slots.has(slot):
		return (slots[slot]["pivot"] as Node3D).global_position + Vector3(0, 0.05, 0)
	return (b["root"] as Node3D).global_position + Vector3(0, float(b["info"]["chest_height"]), 0)


func _lunge(b: Dictionary, slot: String) -> void:
	var vis: Node3D = b["visual"]
	if bool(b["ko"]):
		return
	var old: Tween = b["tw"]
	if old and old.is_valid():
		old.kill()
	vis.position = Vector3.ZERO
	var tw := create_tween()
	tw.tween_property(vis, "position", Vector3(0, 0, -0.55), 0.07)
	tw.tween_property(vis, "position", Vector3.ZERO, 0.16)
	b["tw"] = tw
	var slots: Dictionary = b["info"]["slots"]
	if slots.has(slot):
		var pv: Node3D = slots[slot]["pivot"]
		var base := pv.position
		base.z = 0.0
		var t2 := create_tween()
		t2.tween_property(pv, "position", base + Vector3(0, 0, -0.5), 0.06)
		t2.tween_property(pv, "position", base, 0.12)


func _sparks(pos: Vector3, color: Color, n: int) -> void:
	if _effects > 60:
		return
	for i in n:
		var m := RobotBuilder.add_box(self, Vector3(0.08, 0.08, 0.08), Vector3.ZERO, color, true)
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.global_position = pos
		_effects += 1
		var tw := m.create_tween()
		var to := pos + Vector3(randf_range(-0.8, 0.8), randf_range(0.1, 0.9), randf_range(-0.8, 0.8))
		tw.tween_property(m, "global_position", to, 0.25)
		tw.parallel().tween_property(m, "scale", Vector3.ONE * 0.05, 0.25)
		tw.tween_callback(m.queue_free)
		tw.tween_callback(_effect_done)


func _effect_done() -> void:
	_effects -= 1


func _debris(pos: Vector3, color: Color) -> void:
	for i in 4:
		var sz := randf_range(0.15, 0.3)
		var m := RobotBuilder.add_box(self, Vector3(sz, sz, sz), Vector3.ZERO, color.darkened(0.3))
		m.global_position = pos
		var land := pos + Vector3(randf_range(-0.9, 0.9), 0, randf_range(-0.9, 0.9))
		land.y = global_position.y + sz * 0.5
		var tw := m.create_tween()
		tw.tween_property(m, "global_position", land, 0.45).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(m, "rotation", Vector3(randf() * 3, randf() * 3, randf() * 3), 0.45)


# ------------------------------------------------------------------ camera
func _update_camera(delta: float) -> void:
	if camera == null or not is_instance_valid(camera) or not camera.is_inside_tree():
		return
	var tg := camera_target(cam_mode)
	var pos: Vector3 = tg[0]
	var look: Vector3 = tg[1]
	if bool(tg[2]) or delta >= 1.0:
		camera.global_position = pos
	else:
		camera.global_position = camera.global_position.lerp(pos, clampf(delta * 3.0, 0.0, 1.0))
	if camera.global_position.distance_to(look) > 0.1:
		camera.look_at(look, Vector3.UP)


## [eye, look_at, snap] for a camera mode: 0 drone, 1/2 robot POV, 3 stands.
## Also used by the hub's focus camera when watching from the stands.
func camera_target(mode: int) -> Array:
	var pa: Vector3 = (bots[0]["root"] as Node3D).global_position
	var pb: Vector3 = (bots[1]["root"] as Node3D).global_position
	var mid := (pa + pb) * 0.5 + Vector3(0, 1.0, 0)
	match mode:
		1, 2:
			var me: Dictionary = bots[mode - 1]
			var other: Dictionary = bots[2 - mode]
			var root: Node3D = me["root"]
			var bs: Vector3 = me["info"]["body_size"]
			var fwd := -root.global_transform.basis.z
			var pos := root.global_position + Vector3(0, bs.y - 0.2, 0) + fwd * ((bs.z - 0.5) * 0.15 + 0.32)
			var look := (other["root"] as Node3D).global_position + Vector3(0, float(other["info"]["chest_height"]), 0)
			return [pos, look, true]
		3:
			return [global_position + stands_offset, mid, false]
	var ang := _orbit * 0.22
	return [global_position + Vector3(cos(ang) * 10.5, 5.5, sin(ang) * 10.5), mid, false]


# ----------------------------------------------------------------- overlay
func _build_overlay() -> void:
	overlay = Control.new()
	overlay.name = "ArenaOverlay"
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hub.hud_root.add_child(overlay)

	var top := HubUI.vbox(2)
	top.set_anchors_preset(Control.PRESET_CENTER_TOP)
	top.offset_left = -300
	top.offset_right = 300
	top.offset_top = 52
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(top)
	var tl := HubUI.label(title, 18, HubUI.ACCENT)
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top.add_child(tl)
	var vs := HubUI.label("%s  vs  %s" % [names[0], names[1]], 26)
	vs.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top.add_child(vs)
	ui["timer"] = HubUI.label("0:00 / 3:00", 34, Color.WHITE)
	(ui["timer"] as Label).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top.add_child(ui["timer"])
	ui["status"] = HubUI.label("", 16, HubUI.BAD)
	(ui["status"] as Label).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top.add_child(ui["status"])

	for side in 2:
		var panel := PanelContainer.new()
		panel.add_theme_stylebox_override("panel", HubUI.style_box(Color(0.03, 0.04, 0.06, 0.8), SIDE_COLORS[side], 2, 6))
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if side == 0:
			panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
			panel.offset_left = 16
			panel.offset_top = 150
		else:
			panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
			panel.offset_left = -296
			panel.offset_right = -16
			panel.offset_top = 150
		overlay.add_child(panel)
		var v := HubUI.vbox(4)
		v.custom_minimum_size = Vector2(240, 0)
		panel.add_child(v)
		v.add_child(HubUI.label(String(names[side]), 20, SIDE_COLORS[side]))
		var bars := {}
		var mx: Dictionary = bots[side]["max"]
		for slot in PartDB.SLOTS:
			if not mx.has(slot):
				continue
			var row := HubUI.hbox(6)
			var l := HubUI.label(String(SLOT_SHORT[slot]), 13, HubUI.DIM)
			l.custom_minimum_size = Vector2(60, 0)
			row.add_child(l)
			var bar := _bar(Color(0.4, 1.0, 0.5))
			row.add_child(bar)
			v.add_child(row)
			bars[slot] = bar
		var hrow := HubUI.hbox(6)
		var hl := HubUI.label("Heat", 13, HubUI.ACCENT)
		hl.custom_minimum_size = Vector2(60, 0)
		hrow.add_child(hl)
		var hb := _bar(Color(1.0, 0.55, 0.15))
		hrow.add_child(hb)
		v.add_child(hrow)
		ui["bars%d" % side] = bars
		ui["heat%d" % side] = hb

	var bottom := HubUI.hbox(10)
	bottom.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bottom.offset_left = -330
	bottom.offset_right = 330
	bottom.offset_top = -64
	bottom.alignment = BoxContainer.ALIGNMENT_CENTER
	overlay.add_child(bottom)
	ui["cam_btn"] = HubUI.button("Camera: Drone  [C]", cycle_camera, 210)
	ui["speed_btn"] = HubUI.button("Speed x1  [F]", cycle_speed, 150)
	bottom.add_child(ui["cam_btn"])
	bottom.add_child(ui["speed_btn"])
	bottom.add_child(HubUI.button("Skip  [Esc]", skip, 140))

	var banner := HubUI.label("", 54, HubUI.ACCENT)
	banner.set_anchors_preset(Control.PRESET_CENTER)
	banner.offset_left = -600
	banner.offset_right = 600
	banner.offset_top = -60
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.visible = false
	overlay.add_child(banner)
	ui["banner"] = banner


func _bar(color: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.value = 1.0
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(160, 14)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.15, 0.15, 0.18)
	bar.add_theme_stylebox_override("fill", fill)
	bar.add_theme_stylebox_override("background", bg)
	return bar


func _update_overlay() -> void:
	if overlay == null or ui.is_empty():
		return
	var tf := _last_tick
	(ui["timer"] as Label).text = "%s / 3:00" % ArenaSim.clock(tf / ArenaSim.TICK_RATE)
	var st := ""
	if ArenaSim.hazards_live(int(tf)):
		st = "HAZARDS LIVE" + ("   FLAME VENTS" if ArenaSim.vent_active(int(tf)) else "")
	(ui["status"] as Label).text = st
	for side in 2:
		var b: Dictionary = bots[side]
		var bars: Dictionary = ui["bars%d" % side]
		for slot in bars:
			var bar: ProgressBar = bars[slot]
			var mx := float((b["max"] as Dictionary)[slot])
			var v := clampf(float((b["hp"] as Dictionary)[slot]) / maxf(1.0, mx), 0.0, 1.0)
			bar.value = v
			var fill := bar.get_theme_stylebox("fill") as StyleBoxFlat
			if fill:
				fill.bg_color = Color(0.4, 1.0, 0.5).lerp(Color(1.0, 0.3, 0.25), 1.0 - v) if v > 0.0 else Color(0.3, 0.3, 0.3)
		(ui["heat%d" % side] as ProgressBar).value = clampf(float(b.get("heat", 0.0)) / 100.0, 0.0, 1.0)
	(ui["cam_btn"] as Button).text = "Camera: %s  [C]" % camera_name()
	(ui["speed_btn"] as Button).text = "Speed x%d  [F]" % int(speed())


func _show_banner(text: String, seconds: float = 0.0) -> void:
	callout.emit(text)
	if not ui.has("banner"):
		return
	var b: Label = ui["banner"]
	b.text = text
	b.visible = true
	if seconds > 0.0:
		var tw := b.create_tween()
		tw.tween_interval(seconds)
		tw.tween_callback(_hide_banner_if.bind(text))


func _hide_banner_if(text: String) -> void:
	var b: Label = ui.get("banner")
	if b and is_instance_valid(b) and b.text == text:
		b.visible = false
