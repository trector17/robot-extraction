class_name Flashlight
extends Node
## The pilot's flashlight (Tyler 12/23: "for night time lets add a flashlight
## mechanic"). One per player robot in a raid, attached by DeployWorld.
##
##   T (action `flashlight`) toggles it | pad: hold View + R3 (PadChords)
##
## It is a spot light fixed to the robot's optics head and aimed where the
## pilot looks (headset or drone feed), so it lights what the crosshair is on.
## Two costs keep it a choice rather than a free brightness slider:
##   - Battery: it drains while lit and slowly refills while off. Run it dry
##     and it cuts out and stays dead until the cell is back above
##     battery.lockout_until. The last stretch flickers as a warning.
##   - Visibility: a lit beam in the dark is seen from farther away. Enemy
##     sight range against you is multiplied by stealth.lit_detect_mult,
##     scaled by how dark it is (no effect in full daylight). Hooked in
##     ModFx.detect_mult, which the enemy brain and target picker already use.
## "How dark" comes from Weather.daylight(): dusk, night and the Underworks
## are dark; golden hour and day are not. Tuning: data/mechanics/flashlight.json.
## The HUD chip is scripts/ui/flashlight_chip.gd.

const ACTION := "flashlight"
const NODE_NAME := "Flashlight"
const CONFIG_PATH := "res://data/mechanics/flashlight.json"

signal toggled(on: bool)

static var _cfg: Dictionary = {}
static var _cfg_loaded: bool = false

var robot: Node3D = null
var world: Node = null
var on: bool = false
## Charge left, in seconds of light.
var charge: float = 0.0
## True after the cell ran dry, until it recharges past lockout_until.
var locked_out: bool = false
## 0 (bright day) .. 1 (full dark), refreshed twice a second.
var darkness: float = 0.0
var light: SpotLight3D = null
## True once the "it is dark, press T" prompt has been offered this raid.
var hint_shown: bool = false

var _dark_t: float = 0.0
var _time: float = 0.0


# ------------------------------------------------------------------ setup
static func attach(r: Node3D, p_world: Node = null) -> Flashlight:
	var existing := of(r)
	if existing != null:
		return existing
	var f := Flashlight.new()
	f.name = NODE_NAME
	f.robot = r
	f.world = p_world
	r.add_child(f)
	return f


static func of(r: Object) -> Flashlight:
	var n := r as Node
	if n == null or not is_instance_valid(n):
		return null
	return n.get_node_or_null(NODE_NAME) as Flashlight


## Registers the toggle action (keyboard T, pad R3 via the View chord), like
## AbilityInput. Idempotent; a rebind from Settings is left alone.
static func ensure_actions() -> void:
	if InputMap.has_action(ACTION):
		return
	InputMap.add_action(ACTION)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_T
	InputMap.action_add_event(ACTION, key)


static func cfg() -> Dictionary:
	if not _cfg_loaded:
		_cfg_loaded = true
		if FileAccess.file_exists(CONFIG_PATH):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
			if parsed is Dictionary:
				_cfg = parsed
	return _cfg


## Tests: swap the tuning (pass {} to go back to the file).
static func set_cfg(d: Dictionary) -> void:
	_cfg = d
	_cfg_loaded = not d.is_empty()


static func num(section: String, key: String, fallback: float) -> float:
	var s: Variant = cfg().get(section, {})
	if s is Dictionary and (s as Dictionary).has(key):
		return float((s as Dictionary)[key])
	return fallback


static func capacity() -> float:
	return maxf(1.0, num("battery", "seconds", 90.0))


## Multiplier on an enemy's sight range against `target` (1.0 when it has no
## lit flashlight or the day is bright).
static func detect_mult(target: Object) -> float:
	var f := of(target)
	if f == null or not f.on:
		return 1.0
	return lerpf(1.0, maxf(1.0, num("stealth", "lit_detect_mult", 1.4)), f.darkness)


## Darkness (0..1) for a Weather daylight value (1 = full day).
static func darkness_for(daylight: float) -> float:
	return clampf(1.0 - daylight, 0.0, 1.0)


# ------------------------------------------------------------- lifecycle
func _ready() -> void:
	ensure_actions()
	charge = capacity()
	_build_light()
	_sample_darkness()


func _build_light() -> void:
	light = SpotLight3D.new()
	light.name = "Beam"
	light.top_level = true
	light.visible = false
	light.spot_range = num("beam", "range", 42.0)
	light.spot_angle = num("beam", "angle_deg", 30.0)
	light.spot_angle_attenuation = num("beam", "angle_attenuation", 1.25)
	light.spot_attenuation = num("beam", "attenuation", 1.1)
	light.light_energy = num("beam", "energy", 9.0)
	var c: Variant = (cfg().get("beam", {}) as Dictionary).get("color", [1.0, 0.95, 0.82])
	if c is Array and (c as Array).size() >= 3:
		light.light_color = Color(float(c[0]), float(c[1]), float(c[2]))
	# Shadows are a budget (AGENTS.md): only on the High and Ultra presets.
	_refresh_shadows()
	add_child(light)


## Re-read the graphics preset: the governor or the player can change it mid-raid.
func _refresh_shadows() -> void:
	if light == null:
		return
	var from := String((cfg().get("beam", {}) as Dictionary).get("shadows_from", "high"))
	var order := ["low", "medium", "high", "ultra"]
	light.shadow_enabled = order.find(PostFX.quality()) >= order.find(from)


func _process(delta: float) -> void:
	_time += delta
	if robot == null or not is_instance_valid(robot):
		return
	if bool(robot.get("dead")):
		if on:
			set_on(false)
		return
	if Input.is_action_just_pressed(ACTION) and _can_toggle():
		toggle()
	tick(delta)
	_dark_t -= delta
	if _dark_t <= 0.0:
		_dark_t = 0.5
		_sample_darkness()
	_place_light()


## Battery step (also what the test drives directly).
func tick(delta: float) -> void:
	var cap := capacity()
	if on:
		charge = maxf(0.0, charge - delta)
		if charge <= 0.0:
			locked_out = true
			set_on(false)
	else:
		charge = minf(cap, charge + delta * num("battery", "recharge_per_second", 0.6))
		if locked_out and charge >= cap * num("battery", "lockout_until", 0.2):
			locked_out = false
	if light != null and on:
		light.light_energy = num("beam", "energy", 9.0) * _flicker()


## 0..1 of the cell left.
func fraction() -> float:
	return clampf(charge / capacity(), 0.0, 1.0)


func _flicker() -> float:
	var below := num("battery", "flicker_below", 0.15)
	if fraction() >= below:
		return 1.0
	var wob := 0.5 + 0.5 * sin(_time * 31.0) * sin(_time * 17.0 + 1.3)
	return lerpf(0.25, 1.0, clampf(wob, 0.0, 1.0))


func _can_toggle() -> bool:
	if robot.has_method("input_active") and not bool(robot.call("input_active")):
		return false
	return true


func toggle() -> void:
	set_on(not on)


func set_on(v: bool) -> void:
	if v and (locked_out or charge <= 0.0):
		_cue("deny")
		return
	if v == on:
		return
	on = v
	if light != null:
		light.visible = on
		light.light_energy = num("beam", "energy", 9.0)
	_cue("confirm" if on else "back")
	toggled.emit(on)


func _cue(kind: String) -> void:
	var sk: Node = get_node_or_null("/root/SoundKit")
	if sk != null and sk.has_method("ui"):
		sk.call("ui", kind)


## Beam origin: the optics head, a little right and down so it does not sit
## on the crosshair line; aimed along the view (headset or drone feed).
func _place_light() -> void:
	if light == null or not on:
		return
	var pc: Variant = robot.get("pilot_cam")
	var basis := robot.global_transform.basis
	var origin := robot.global_position + Vector3(0, 1.6, 0)
	if pc is Node3D and is_instance_valid(pc):
		basis = (pc.get("aim_transform") as Transform3D).basis
		var body := Basis(Vector3.UP, robot.rotation.y)
		origin = robot.global_position + body * (pc.get("head_offset") as Vector3)
	var o: Variant = (cfg().get("beam", {}) as Dictionary).get("offset", [0.2, -0.12, 0.0])
	var off := Vector3(float(o[0]), float(o[1]), float(o[2])) if o is Array and (o as Array).size() >= 3 else Vector3.ZERO
	var pos := origin + basis * off
	var beam_basis := basis.orthonormalized()
	# In drone view the camera sits behind and above the robot, so a beam copied
	# from its basis runs parallel to the crosshair ray. Aim at the crosshair hit
	# point instead (the same point the weapons converge on).
	if robot.has_method("get_aim_point"):
		var target: Vector3 = robot.call("get_aim_point")
		var d := target - pos
		if d.length() > 2.0 and absf(d.normalized().dot(Vector3.UP)) < 0.98:
			beam_basis = Basis.looking_at(d.normalized(), Vector3.UP)
	light.global_transform = Transform3D(beam_basis, pos)


func _sample_darkness() -> void:
	_refresh_shadows()
	var w: Variant = world.get("weather") if world != null else null
	if w is Object and is_instance_valid(w) and (w as Object).has_method("daylight"):
		darkness = darkness_for(float((w as Object).call("daylight")))
	_offer_hint()


## One quiet log line the first time it is dark enough to want the light (not
## on a new pilot's first raid, which keeps the minimal HUD).
func _offer_hint() -> void:
	if hint_shown or on or not wants_hint() or world == null or not world.has_method("log_msg"):
		return
	var h: Variant = world.get("hud")
	if h is Object and bool((h as Object).get("minimal")):
		return
	hint_shown = true
	world.call("log_msg", "Getting dark. %s switches your flashlight on (a lit beam is seen from farther)." % FlashlightChip.key_label(ControlHints.PadInputScript.using_gamepad))


## True when it is dark enough that the HUD should mention the flashlight.
func wants_hint() -> bool:
	return darkness >= 1.0 - num("darkness", "hint_below", 0.5)
