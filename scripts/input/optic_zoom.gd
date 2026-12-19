extends RefCounted
## Optic zoom (playtest 12/18): with a working gun arm that has a mod in its
## Optic socket, wheel up / down (actions zoom_in / zoom_out, rebindable)
## zooms the pilot's view in steps. Without one the actions do nothing.
##
## `level` is the step the pilot picked, `value` eases toward it; both are
## magnifications, 1 = normal view. PilotCamera narrows its lens by `value`
## and PlayerRobot divides look speed by it. Tuning: controls.json "zoom".

const ControlsConfig := preload("res://scripts/input/controls_config.gd")
const ACTIONS: Array[String] = ["zoom_in", "zoom_out"]
const SNAP := 0.005

var level: float = 1.0
var value: float = 1.0


## True while `robot` has a gun arm that still works with an optic on it.
static func has_optic(robot: Robot) -> bool:
	for slot in ["weapon_l", "weapon_r"]:
		if not robot.has_weapon(slot) or String(robot.weapon_data(slot).get("kind", "ranged")) == "melee":
			continue
		var inst: Variant = robot.part_instances.get(slot, {})
		if inst is Dictionary and Attachments.mods_of(inst).has("optic"):
			return true
	return false


## Field of view (degrees) that magnifies `base_fov` by `zoom`.
static func zoomed_fov(base_fov: float, zoom: float) -> float:
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(base_fov) * 0.5) / maxf(1.0, zoom)))


## Steps the zoom for a zoom_in / zoom_out press. False when the event isn't
## one, or when the player bound that same input to another action: a wheel
## already used for, say, Dash keeps that job and never zooms as well.
func handle(event: InputEvent) -> bool:
	var dir := 0.0
	if event.is_action_pressed("zoom_in"):
		dir = 1.0
	elif event.is_action_pressed("zoom_out"):
		dir = -1.0
	if dir == 0.0 or _used_elsewhere(event):
		return false
	var top := maxf(1.0, ControlsConfig.num("zoom", "max", 4.0))
	level = clampf(level * pow(maxf(1.01, ControlsConfig.num("zoom", "step", 1.26)), dir), 1.0, top)
	if level < 1.01:
		level = 1.0
	return true


static func _used_elsewhere(event: InputEvent) -> bool:
	for row in Settings.REBINDABLE:
		var a := String(row[0])
		if not a in ACTIONS and InputMap.has_action(a) and event.is_action(a):
			return true
	return false


## Eases toward the picked step. `allowed` false (no optic, dead, a menu or
## window open) drops the pick, so the view eases back to normal.
func tick(delta: float, allowed: bool) -> void:
	if not allowed:
		level = 1.0
	value = lerpf(value, level, 1.0 - exp(-ControlsConfig.num("zoom", "rate", 14.0) * delta))
	if absf(value - level) < SNAP:
		value = level


## Back to the normal view at once (pausing freezes the easing).
func reset() -> void:
	level = 1.0
	value = 1.0
