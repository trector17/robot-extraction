extends Node3D
## One pair of local, unshadowed study lights follows the selected district.
## Its anchors stay fixed while the camera moves so A/B comparisons line up.

var _key := SpotLight3D.new()
var _rim := SpotLight3D.new()


static func starts_enabled(hub: bool, options: Dictionary) -> bool:
	return (hub or options.has("study-light")) and not options.has("base-light")


func _ready() -> void:
	for light in [_key, _rim]:
		light.shadow_enabled = false
		light.spot_attenuation = 1.4
		light.spot_angle = 43.0
		light.spot_angle_attenuation = 0.9
		add_child(light)


func aim(area: Dictionary, night: bool, hub: bool, mark: int = 0) -> void:
	var lens: Transform3D = area.views[0].transform
	var target: Vector3 = area.focus
	# The first pair shares a fixed dolly. Secondary marks can be across
	# the room, for example the link chair behind the relay bench.
	if mark >= 2:
		lens = area.views[mark].transform
		target = area.views[mark].get("focus", lens * Vector3(0, 0, -3.0 if hub else -4.5))
	var radius := clampf(lens.origin.distance_to(target) * 0.48, 1.6, 4.5 if hub else 8.0)
	var forward := lens.basis.z.slide(Vector3.UP).normalized()
	if forward.is_zero_approx():
		forward = Vector3.BACK
	var right := Vector3.UP.cross(forward)
	var key := (forward * 0.6 - right * 0.72 + Vector3.UP).normalized()
	var rim := (-forward * 0.82 + right * 0.65 + Vector3.UP * 0.66).normalized()
	_key.look_at_from_position(target + key * radius, target, Vector3.UP)
	_rim.look_at_from_position(target + rim * radius, target, Vector3.UP)
	var high := PostFX.quality() in ["high", "ultra"]
	_rim.visible = high
	if hub:
		_key.light_color = Color("ffcd8e")
		_rim.light_color = Color("84ccff")
		_key.light_energy = (2.4 if night else 3.2) * radius
		_rim.light_energy = (2.9 if night else 2.3) * radius
	else:
		# A faint warm fill makes worn faces legible without a glossy edge.
		_key.light_color = Color("d9b68f")
		_rim.light_color = Color("bcaa93")
		_key.light_energy = (0.80 if night else 0.55) * radius
		_rim.light_energy = (0.38 if night else 0.28) * radius
	for light in [_key, _rim]:
		light.light_specular = 0.18 if hub else 0.01
		light.spot_range = radius * 2.15
		light.distance_fade_enabled = true
		light.distance_fade_begin = maxf(18.0, lens.origin.distance_to(target) * 1.5)
		light.distance_fade_length = 10.0
