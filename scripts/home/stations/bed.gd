class_name HomeBunk
extends Node3D
## Home BUNK (scripts/home/stations/bed.gd): sleep before a run and the
## next run earns bonus pilot XP (HomeBase.rest() arms it, RunTracker takes
## it with HomeBase.take_rested_bonus()). Can't stack: once rested, the
## bonus waits for the next run.
##
## In-world: a steel-frame bunk with a mattress, quilted blanket, pillow,
## a headboard status LED (RESTED / not), a nightstand with a lamp, and a
## little wall shelf. E (Lie down): the camera drops onto the pillow and
## looks up, the room lights dim, "zZz" rises, the screen fades out; you
## wake with the bonus armed and the LED green.

signal slept

const LEN := 2.1
const WIDTH := 0.95
const BED_X := 0.1          # bed centre (local x)
const BED_Z := -0.42        # bed centre (local z); the wall is behind (-z)
const DECK_Y := 0.42        # top of the mattress
const PILLOW := Vector3(-0.72, DECK_Y + 0.08, BED_Z)

## Tests: scale every sleep timing (0 = instant).
static var time_scale: float = 1.0

var slot: HomeStationSlot
var hub: Hub
var sleeping: bool = false
var led_mat: StandardMaterial3D
var led_label: Label3D
var lamp_mat: StandardMaterial3D
var lamp_light: OmniLight3D
var interact: HubInteractable
var _fade: ColorRect
var _tw: Tween
var _lights: Array[OmniLight3D] = []
var _light_energy: Array[float] = []


static func build(p_slot: HomeStationSlot, _level: int) -> void:
	var b := HomeBunk.new()
	b.name = "Bunk"
	b.slot = p_slot
	b.hub = p_slot.hub
	p_slot.content.add_child(b)


func _ready() -> void:
	HomeKit.collider(self, Vector3(3.0, 0.6, 1.0), Vector3(-0.2, 0.3, BED_Z))
	_build_frame()
	_build_bedding()
	_build_nightstand()
	_build_shelf()
	HomeKit.plaque(self, slot, Vector3(BED_X + LEN / 2 + 0.02, 0.5, BED_Z + 0.2), Vector3(0, PI / 2, 0))
	interact = HubInteractable.make("Lie down on the bunk", lie_down, 2.0)
	interact.position = Vector3(BED_X, 1.0, 0.8)
	interact.locked_reason = func() -> String:
		return "Already rested: the bonus waits for your next run" if HomeBase.is_rested() else ""
	add_child(interact)
	HomeBase.events.changed.connect(refresh)
	refresh()


func _exit_tree() -> void:
	if HomeBase.events.changed.is_connected(refresh):
		HomeBase.events.changed.disconnect(refresh)
	_restore_room()


func _build_frame() -> void:
	var frame := HomeKit.paint(Color(0.22, 0.25, 0.3), 0.35)
	var x0 := BED_X - LEN / 2
	var x1 := BED_X + LEN / 2
	var z0 := BED_Z - WIDTH / 2
	var z1 := BED_Z + WIDTH / 2
	# Legs with rubber feet.
	for x in [x0 + 0.04, x1 - 0.04]:
		for z in [z0 + 0.04, z1 - 0.04]:
			HomeKit.box(self, Vector3(0.06, 0.3, 0.06), Vector3(x, 0.15, z), frame)
			HomeKit.cyl(self, 0.04, 0.02, Vector3(x, 0.01, z), HomeKit.rubber())
	# Side and end rails, slats.
	for z in [z0 + 0.02, z1 - 0.02]:
		HomeKit.box(self, Vector3(LEN, 0.1, 0.04), Vector3(BED_X, 0.25, z), frame)
	for x in [x0 + 0.02, x1 - 0.02]:
		HomeKit.box(self, Vector3(0.04, 0.1, WIDTH), Vector3(x, 0.25, BED_Z), frame)
	for i in 9:
		HomeKit.box(self, Vector3(0.07, 0.02, WIDTH - 0.08), Vector3(x0 + 0.15 + i * 0.225, 0.29, BED_Z), HomeKit.wood("birch"))
	# Underbed storage drawer with a pull.
	HomeKit.box(self, Vector3(0.9, 0.16, 0.04), Vector3(BED_X + 0.35, 0.12, z1 - 0.06), HomeKit.wood("walnut"))
	HomeKit.box(self, Vector3(0.18, 0.02, 0.03), Vector3(BED_X + 0.35, 0.14, z1 - 0.03), HomeKit.chrome())
	# Headboard: padded panel in a steel frame, with the status LED.
	var hx := x0 - 0.02
	HomeKit.box(self, Vector3(0.06, 1.0, WIDTH + 0.06), Vector3(hx, 0.5, BED_Z), frame)
	HomeKit.box(self, Vector3(0.05, 0.5, WIDTH - 0.12), Vector3(hx + 0.035, 0.72, BED_Z), HomeKit.leather(Color(0.32, 0.2, 0.14)))
	for i in 3:
		for j in 2:
			HomeKit.sphere(self, 0.015, Vector3(hx + 0.06, 0.6 + j * 0.24, BED_Z - 0.28 + i * 0.28), HomeKit.metal("brass"))
	HomeKit.box(self, Vector3(0.06, 0.4, 0.04), Vector3(x1 + 0.01, 0.45, z0 + 0.04), frame)
	HomeKit.box(self, Vector3(0.06, 0.4, 0.04), Vector3(x1 + 0.01, 0.45, z1 - 0.04), frame)
	HomeKit.box(self, Vector3(0.05, 0.05, WIDTH), Vector3(x1 + 0.01, 0.63, BED_Z), frame)
	# Status LED + label on the headboard's room-facing edge.
	HomeKit.box(self, Vector3(0.03, 0.12, 0.16), Vector3(hx, 1.0, z1 + 0.02), HomeKit.metal("dark"))
	led_mat = HomeKit.own_glow(Color(0.9, 0.3, 0.2), 2.0)
	HomeKit.sphere(self, 0.018, Vector3(hx + 0.01, 1.02, z1 + 0.105), led_mat)
	led_label = HomeKit.label(self, Vector3(hx + 0.01, 1.2, z1 + 0.1), "", Color.WHITE, 24, 0.0016)
	led_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED


func _build_bedding() -> void:
	var mat := HomeKit.fabric(Color(0.86, 0.86, 0.82))
	HomeKit.box(self, Vector3(LEN - 0.08, 0.13, WIDTH - 0.08), Vector3(BED_X, DECK_Y - 0.065, BED_Z), mat, Vector3.ZERO, 0.05)
	# Blanket: quilted panels with a folded-back band near the pillow.
	var blanket := HomeKit.fabric(Color(0.2, 0.36, 0.52))
	var bx0 := BED_X - LEN / 2 + 0.55
	var bl := LEN - 0.55
	HomeKit.box(self, Vector3(bl, 0.05, WIDTH + 0.02), Vector3(bx0 + bl / 2, DECK_Y + 0.01, BED_Z), blanket, Vector3.ZERO, 0.02)
	for z in [BED_Z - WIDTH / 2 - 0.0, BED_Z + WIDTH / 2]:
		HomeKit.box(self, Vector3(bl, 0.24, 0.03), Vector3(bx0 + bl / 2, DECK_Y - 0.1, z), blanket, Vector3.ZERO, 0.012)
	var stitch := HomeKit.fabric(Color(0.14, 0.27, 0.4))
	for i in 4:
		HomeKit.box(self, Vector3(0.012, 0.004, WIDTH), Vector3(bx0 + 0.35 + i * 0.35, DECK_Y + 0.037, BED_Z), stitch)
	HomeKit.box(self, Vector3(bl, 0.004, 0.012), Vector3(bx0 + bl / 2, DECK_Y + 0.037, BED_Z), stitch)
	HomeKit.box(self, Vector3(0.22, 0.07, WIDTH + 0.03), Vector3(bx0 + 0.08, DECK_Y + 0.03, BED_Z), HomeKit.fabric(Color(0.92, 0.9, 0.84)), Vector3(0, 0, -0.12), 0.03)
	# Pillow: squashed rounded cushion.
	var pm := HomeKit.fabric(Color(0.95, 0.94, 0.9))
	var p := HomeKit.sphere(self, 0.2, PILLOW, pm, 0.32)
	p.scale = Vector3(0.95, 1.0, 1.6)
	# A folded spare jacket at the foot.
	HomeKit.box(self, Vector3(0.28, 0.05, 0.4), Vector3(BED_X + LEN / 2 - 0.25, DECK_Y + 0.06, BED_Z + 0.05), HomeKit.fabric(Color(0.55, 0.32, 0.12)), Vector3(0, 0.2, 0), 0.02)


func _build_nightstand() -> void:
	var nx := BED_X - LEN / 2 - 0.42
	var nz := BED_Z - 0.05
	var w := HomeKit.wood("walnut")
	HomeKit.box(self, Vector3(0.5, 0.55, 0.45), Vector3(nx, 0.275, nz), w)
	HomeKit.box(self, Vector3(0.44, 0.2, 0.02), Vector3(nx, 0.38, nz + 0.23), HomeKit.wood("oak"))
	HomeKit.box(self, Vector3(0.12, 0.02, 0.025), Vector3(nx, 0.38, nz + 0.245), HomeKit.metal("brass"))
	HomeKit.box(self, Vector3(0.54, 0.03, 0.49), Vector3(nx, 0.565, nz), HomeKit.wood("oak"))
	# Lamp: weighted base, stem, fabric shade, glowing bulb (emissive only).
	HomeKit.cyl(self, 0.07, 0.03, Vector3(nx - 0.08, 0.595, nz - 0.06), HomeKit.metal("brass"))
	HomeKit.cyl(self, 0.012, 0.3, Vector3(nx - 0.08, 0.76, nz - 0.06), HomeKit.metal("brass"))
	lamp_mat = HomeKit.own_glow(Color(1.0, 0.82, 0.55), 3.0)
	lamp_light = Hub.light(self, Vector3(nx - 0.08, 1.05, nz + 0.1), Color(1.0, 0.78, 0.5), 1.2, 4.0)
	lamp_light.shadow_enabled = false
	HomeKit.sphere(self, 0.035, Vector3(nx - 0.08, 0.9, nz - 0.06), lamp_mat)
	var shade := HomeKit.cone(self, 0.13, 0.08, 0.16, Vector3(nx - 0.08, 0.95, nz - 0.06), HomeKit.fabric(Color(0.95, 0.85, 0.65)))
	shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Alarm clock with a glowing face, and a mug.
	HomeKit.box(self, Vector3(0.12, 0.07, 0.06), Vector3(nx + 0.12, 0.615, nz + 0.05), HomeKit.paint(Color(0.15, 0.15, 0.17), 0.3), Vector3(0, -0.3, 0))
	var clock := HomeKit.label(self, Vector3(nx + 0.137, 0.618, nz + 0.082), "07:00", Color(1.0, 0.35, 0.25), 24, 0.001, Vector3(0, -0.3, 0))
	clock.outline_size = 0
	HomeKit.cyl(self, 0.03, 0.07, Vector3(nx + 0.14, 0.615, nz - 0.12), HomeKit.paint(Color(0.85, 0.85, 0.8), 0.3))
	HomeKit.torus(self, 0.008, 0.018, Vector3(nx + 0.175, 0.62, nz - 0.12), HomeKit.paint(Color(0.85, 0.85, 0.8), 0.3), Vector3(PI / 2, 0, 0))


func _build_shelf() -> void:
	var sy := 1.45
	var sz := -0.88
	var sx := BED_X + 0.15
	HomeKit.box(self, Vector3(1.1, 0.035, 0.22), Vector3(sx, sy, sz), HomeKit.wood("oak"))
	for x in [-0.45, 0.45]:
		HomeKit.box(self, Vector3(0.03, 0.12, 0.2), Vector3(sx + x, sy - 0.07, sz - 0.01), HomeKit.metal("dark"))
	# Books (leaning row), a small plant, a framed photo and a toy robot.
	var cols := [Color(0.6, 0.15, 0.12), Color(0.15, 0.35, 0.55), Color(0.8, 0.65, 0.2), Color(0.2, 0.45, 0.3), Color(0.35, 0.2, 0.45)]
	for i in 5:
		var h := 0.17 + 0.03 * ((i * 7) % 3)
		HomeKit.box(self, Vector3(0.035, h, 0.15), Vector3(sx - 0.42 + i * 0.04, sy + 0.02 + h / 2, sz), HomeKit.leather(cols[i]), Vector3(0, 0, -0.25 if i == 4 else 0.0), 0.006)
	HomeKit.cyl(self, 0.045, 0.08, Vector3(sx + 0.05, sy + 0.06, sz), HomeKit.paint(Color(0.75, 0.4, 0.25), 0.6))
	for i in 5:
		var a := float(i) / 5.0 * TAU
		HomeKit.sphere(self, 0.04, Vector3(sx + 0.05 + cos(a) * 0.03, sy + 0.13 + (i % 2) * 0.03, sz + sin(a) * 0.03), HomeKit.paint(Color(0.25, 0.5, 0.25), 0.8))
	HomeKit.box(self, Vector3(0.14, 0.18, 0.02), Vector3(sx + 0.25, sy + 0.11, sz - 0.04), HomeKit.metal("brass"), Vector3(-0.15, 0, 0))
	HomeKit.box(self, Vector3(0.11, 0.14, 0.004), Vector3(sx + 0.25, sy + 0.112, sz - 0.027), HomeKit.paint(Color(0.45, 0.6, 0.75), 0.3), Vector3(-0.15, 0, 0))
	var bot := Node3D.new()
	bot.position = Vector3(sx + 0.42, sy + 0.02, sz)
	add_child(bot)
	HomeKit.box(bot, Vector3(0.06, 0.06, 0.05), Vector3(0, 0.08, 0), HomeKit.paint(HubUI.ACCENT, 0.35))
	HomeKit.box(bot, Vector3(0.045, 0.04, 0.04), Vector3(0, 0.13, 0), HomeKit.metal("steel"))
	HomeKit.box(bot, Vector3(0.03, 0.008, 0.004), Vector3(0, 0.135, 0.021), HomeKit.glow(HubUI.CYAN, 2.0))
	for x in [-0.018, 0.018]:
		HomeKit.box(bot, Vector3(0.018, 0.05, 0.02), Vector3(x, 0.025, 0), HomeKit.metal("dark"))


## LED + label show whether the rest bonus is armed.
func refresh() -> void:
	if led_mat == null:
		return
	var pct := int(round(HomeBase.station_value("bed", "xp_bonus", 0.1) * 100.0))
	if HomeBase.is_rested():
		led_mat.albedo_color = Color(0.3, 1.0, 0.45)
		led_mat.emission = Color(0.3, 1.0, 0.45)
		led_mat.emission_energy_multiplier = 3.0
		led_label.text = "RESTED  +%d%% XP next run" % pct
		led_label.modulate = Color(0.55, 1.0, 0.6)
	else:
		led_mat.albedo_color = Color(0.9, 0.3, 0.2)
		led_mat.emission = Color(0.9, 0.3, 0.2)
		led_mat.emission_energy_multiplier = 1.2
		led_label.text = "SLEEP: +%d%% XP next run" % pct
		led_label.modulate = Color(1.0, 0.75, 0.6)


# ---------------------------------------------------------------- sleep
## E: lie down. Pillow camera looking up, lights dim, zZz, fade, wake rested.
func lie_down() -> void:
	if hub == null or sleeping:
		return
	if HomeBase.is_rested():
		hub.announce("Already rested. The bonus waits for your next run.", 2.5, HubUI.ACCENT)
		return
	sleeping = true
	var eye := to_global(PILLOW + Vector3(0.12, 0.16, 0.0))
	var up := to_global(PILLOW + Vector3(1.6, 1.5, 0.9))
	hub.focus_view(self, Hub.view(eye, up), "Sleeping...   Esc  get up", _on_exit, 1.0 * time_scale)
	_dim_room()
	_tw = create_tween()
	_tw.tween_interval(0.9 * time_scale)
	for i in 3:
		_tw.tween_callback(func() -> void:
			HubFX.float_text(self, PILLOW + Vector3(0.35 + i * 0.12, 0.25 + i * 0.1, 0.1), "z" if i < 2 else "Z", Color(0.75, 0.85, 1.0), 40 + i * 12, 0.5, 1.8))
		_tw.tween_interval(0.45 * time_scale)
	_tw.tween_callback(_fade_to.bind(1.0, 1.0 * time_scale))
	_tw.tween_interval(1.6 * time_scale)
	_tw.tween_callback(wake)


## Finishes sleeping: arms the bonus, lights back up, camera back.
func wake() -> void:
	if not sleeping:
		return
	sleeping = false
	if _tw and _tw.is_valid():
		_tw.kill()
	var why := HomeBase.rest()
	_restore_room()
	_fade_to(0.0, 0.8 * time_scale)
	if hub and hub.focus_owner == self:
		hub.end_focus(0.6 * time_scale)
	if why == "" and hub:
		var pct := int(round(HomeBase.station_value("bed", "xp_bonus", 0.1) * 100.0))
		hub.announce("Rested. Your next run earns +%d%% pilot XP." % pct, 3.0, HubUI.GOOD)
		HubFX.float_text(self, Vector3(BED_X - LEN / 2, 1.3, BED_Z + 0.6), "RESTED", Color(0.5, 1.0, 0.6), 44, 0.35, 1.8)
	slept.emit()


## Esc while sleeping: get up without the bonus.
func _on_exit() -> void:
	if not sleeping:
		return
	sleeping = false
	if _tw and _tw.is_valid():
		_tw.kill()
	_restore_room()
	_fade_to(0.0, 0.3 * time_scale)


func _dim_room() -> void:
	_lights.clear()
	_light_energy.clear()
	var room := _room()
	if room:
		for c in room.get_children():
			if c is OmniLight3D:
				_lights.append(c)
				_light_energy.append((c as OmniLight3D).light_energy)
				create_tween().tween_property(c, "light_energy", (c as OmniLight3D).light_energy * 0.15, 1.2 * time_scale)
	lamp_mat.emission_energy_multiplier = 0.0
	lamp_light.visible = false


func _restore_room() -> void:
	for i in _lights.size():
		if is_instance_valid(_lights[i]):
			_lights[i].light_energy = _light_energy[i]
	_lights.clear()
	_light_energy.clear()
	if lamp_mat:
		lamp_mat.emission_energy_multiplier = 3.0
	if lamp_light:
		lamp_light.visible = true


func _room() -> Node3D:
	var n: Node = self
	while n and not (n is HubBaseRoom):
		n = n.get_parent()
	return n as Node3D


func _fade_to(a: float, secs: float) -> void:
	if hub == null or hub.ui_layer == null:
		return
	if _fade == null or not is_instance_valid(_fade):
		_fade = ColorRect.new()
		_fade.color = Color(0.01, 0.01, 0.03, 0.0)
		_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
		hub.ui_layer.add_child(_fade)
	if secs <= 0.0:
		_fade.color.a = a
	else:
		_fade.create_tween().tween_property(_fade, "color:a", a, secs)
	if a <= 0.0:
		var f := _fade
		_fade = null
		get_tree().create_timer(maxf(secs, 0.0) + 0.05).timeout.connect(func() -> void:
			if is_instance_valid(f):
				f.queue_free())
