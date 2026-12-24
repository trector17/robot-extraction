extends Node3D
## One louvred inspection light per service apron. A shallow fixture sits
## inside the reserved bay, just behind the clear approach, and grazes the
## working surface. The light fades with daylight and has no gameplay effect.
const UNITS := {
	"rust_town": Vector2(1.67, 2.19), "container_port": Vector2(-1.71, 2.91),
	"scrap_hills": Vector2(-1.67, 2.33), "old_foundry": Vector2(-0.58, 2.57),
	"pike_street": Vector2(1.81, 1.91), "vault_works": Vector2(1.96, 2.27),
	"redline_row": Vector2(-1.71, 2.44), "crusher_heap": Vector2(1.71, 2.42),
}
var weather: Weather
var fixtures: Array[SpotLight3D] = []
var glass: StandardMaterial3D
var last := -1.0
var elapsed := 0.0


func install(aprons: Node3D, sites: Dictionary, sky: Weather) -> void:
	name = "InspectionLights"
	weather = sky
	var body := WorldGen._Geo.new()
	body.box(Transform3D(Basis(), Vector3(0, 0.011, 0)), Vector3(0.72, 0.066, 0.31), Color("39312a"))
	for i in 5:
		body.box(Transform3D(Basis(), Vector3(0.119 * (i - 2), 0.05, -0.04)),
			Vector3(0.018, 0.021, 0.19), Color("665640"))
	var steel := StandardMaterial3D.new()
	steel.vertex_color_use_as_albedo = true
	steel.roughness = 0.92
	var shell := body.to_mesh(steel)
	glass = StandardMaterial3D.new()
	glass.albedo_color = Color("846e50")
	glass.emission_enabled = true
	glass.emission = Color("ffd497")
	glass.roughness = 0.9
	var strip := BoxMesh.new()
	strip.material = glass
	strip.size = Vector3(0.57, 0.008, 0.145)
	for id in UNITS:
		if not sites.has(id):
			continue
		var at: Vector2 = UNITS[id]
		var mark := Vector3(at.x, 0.0, at.y)
		var dir := Vector3(-at.x * 0.71, 0, 0.19 - at.y).normalized()
		var item := MeshInstance3D.new()
		item.mesh = shell
		item.name = id
		item.transform = sites[id].frame * Transform3D(Basis.looking_at(dir), mark)
		item.set_meta("no_auto_surface", true)
		item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		item.visibility_range_end = 43.0
		add_child(item)
		var pane := MeshInstance3D.new()
		pane.position = Vector3(0, 0.049, -0.04)
		pane.mesh = strip
		pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pane.visibility_range_end = 42.0
		pane.set_meta("no_auto_surface", true)
		item.add_child(pane)
		if not PostFX.detail_textures():
			continue
		var lamp := SpotLight3D.new()
		lamp.position = Vector3(0, 0.20, -0.03)
		lamp.rotation.x = 0.20
		lamp.spot_range = 5.9 if id != "old_foundry" else 6.8
		lamp.spot_angle = 56.0
		lamp.spot_attenuation = 0.72
		lamp.light_color = Color("ffdab1")
		lamp.light_specular = 0.08
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 26.0
		lamp.distance_fade_length = 12.0
		lamp.shadow_enabled = false
		item.add_child(lamp)
		fixtures.append(lamp)
	aprons.add_child(self)
	weather.weather_changed.connect(_on_weather_changed)
	_update_lamps()


func _on_weather_changed(_id: String, _title: String, _details: String) -> void:
	_update_lamps()


func _process(delta: float) -> void:
	elapsed += delta
	if elapsed >= 0.25:
		elapsed = 0.0
		_update_lamps()


func _update_lamps() -> void:
	if not is_instance_valid(weather):
		set_process(false)
		return
	var intensity := 1.0 - smoothstep(0.32, 0.74, weather.daylight())
	if is_equal_approx(last, intensity):
		return
	last = intensity
	glass.emission_energy_multiplier = 0.88 * intensity
	for lamp in fixtures:
		lamp.visible = intensity > 0.01
		lamp.light_energy = intensity * 3.6
