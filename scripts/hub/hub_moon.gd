class_name HubMoon
extends Node
## The hub's moonlight. Two cheap tricks (lag report 12/22, cause 4):
## - its shadows only reach SHADOW_M metres (further out the street is lit
##   but flat, which reads fine at night);
## - inside a roofed room (casino, arcade, base, pilot bay) the moon is
##   switched off completely. The roof already kept its light out, so the
##   room looks the same, but the shadow pass for the whole hub is skipped.
##
## The hub calls enter_zone() whenever the pilot changes zone.

const SHADOW_M := 40.0
const INDOOR_ZONES: Array[String] = ["casino", "arcade", "base", "pilot_bay"]
const FADE_S := 0.35

var moon: DirectionalLight3D
var base_energy := 0.35
var indoors := false
var _tween: Tween


## Wraps the hub's moon light: shortens its shadows and remembers its energy.
func setup(light: DirectionalLight3D) -> void:
	moon = light
	base_energy = light.light_energy
	PostFX.tune_sun(light, SHADOW_M)


func enter_zone(zone: String) -> void:
	var inside := zone in INDOOR_ZONES
	if moon == null or inside == indoors:
		return
	indoors = inside
	if _tween:
		_tween.kill()
	if inside:
		_tween = create_tween()
		_tween.tween_property(moon, "light_energy", 0.0, FADE_S)
		_tween.tween_callback(func() -> void: moon.visible = false)
	else:
		moon.visible = true
		_tween = create_tween()
		_tween.tween_property(moon, "light_energy", base_energy, FADE_S)


static func is_indoor(zone: String) -> bool:
	return zone in INDOOR_ZONES
