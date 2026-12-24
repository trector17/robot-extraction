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
var fixtures: Array[Light3D] = []
var strengths := PackedFloat32Array()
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
	var lens := CylinderMesh.new()
	lens.top_radius = 0.095
	lens.bottom_radius = 0.095
	lens.height = 0.074
	lens.radial_segments = 10
	lens.rings = 1
	lens.material = glass
	var cap := CylinderMesh.new()
	cap.top_radius = 0.092
	cap.bottom_radius = 0.13
	cap.height = 0.06
	cap.radial_segments = 10
	cap.rings = 1
	cap.material = SurfaceMats.family("steel", false)
	var candidates: PackedVector3Array = aprons.get_parent().get_meta("lamp_positions", PackedVector3Array())
	var used := {}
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
		_wash(sites[id].frame, id, lens, cap)
		_street(sites[id].frame.origin, candidates, used)
		var lamp := SpotLight3D.new()
		lamp.position = Vector3(0, 0.20, -0.03)
		var wide: bool = id in ["container_port", "old_foundry"]
		lamp.rotation.x = 0.20
		if wide:
			# The low left beacon already grazes the freight or the pipe
			# skid. Aim the other lamp across the wider aisle to the
			# vehicle on the right without moving either fixture.
			var aim := Vector3(2.19, 1.04, 0.64) - mark
			lamp.basis = Basis.looking_at(item.basis.inverse() * (sites[id].frame.basis * aim))
		lamp.spot_range = 9.3 if wide else 6.9
		lamp.spot_angle = 71.0 if wide else 65.0
		lamp.spot_attenuation = 0.72
		lamp.light_color = Color("ffdab1")
		lamp.light_specular = 0.08
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 26.0
		lamp.distance_fade_length = 12.0
		lamp.shadow_enabled = false
		item.add_child(lamp)
		fixtures.append(lamp)
		strengths.append(2.26 if wide else 1.68)
	aprons.add_child(self)
	weather.weather_changed.connect(_on_weather_changed)
	_update_lamps()


## A lower, broader pool helps the eye follow the ground past the work
## light. Place it on the existing left hazard post, or on a low guarded
## lamp at the edge of the port and foundry bays, which have no posts.
func _wash(frame: Transform3D, id: String, lens: Mesh, cap: Mesh) -> void:
	var point := Vector3(-2.63, 1.209, 1.68)
	if id in ["crusher_heap", "scrap_hills"]:
		point = Vector3(-2.23, 1.209, 1.74)
	elif id in ["container_port", "old_foundry"]:
		point = Vector3(-3.57, 0.18, 2.29)
		_piece(cap, frame.translated_local(point + Vector3.DOWN * 0.071))
		_piece(cap, frame.translated_local(point + Vector3.DOWN * 0.131))
	_piece(lens, frame.translated_local(point))
	_piece(cap, frame.translated_local(point + Vector3.UP * 0.065))
	var pool := OmniLight3D.new()
	pool.position = frame * (point + Vector3(0.0, 0.0, 0.23))
	var broad: bool = id in ["container_port", "old_foundry"]
	pool.omni_range = 9.8 if broad else 8.1
	pool.omni_attenuation = 1.12 if broad else 1.34
	_track(pool, 1.61 if broad else 1.29)


func _piece(mesh: Mesh, at: Transform3D) -> void:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.transform = at
	part.visibility_range_end = 42.0
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.set_meta("no_auto_surface", true)
	add_child(part)


## Use only two nearby street fixtures, and only when a generated mast
## is actually present. Do not light the whole map or a lane twice.
func _street(at: Vector3, posts: PackedVector3Array, used: Dictionary) -> void:
	for i in 2:
		var best := -1
		var limit := 26.0 * 26.0
		for k in posts.size():
			var dist := posts[k].distance_squared_to(at)
			if dist < limit and not used.has(k):
				best = k
				limit = dist
		if best < 0:
			break
		used[best] = true
		var beam := SpotLight3D.new()
		beam.position = posts[best] + Vector3(0.5, 5.63, 0)
		beam.rotation.x = -PI * 0.5
		beam.spot_angle = 53.0
		beam.spot_range = 13.0
		beam.spot_attenuation = 0.68
		beam.spot_angle_attenuation = 1.1
		_track(beam, 2.86)


func _track(light: Light3D, strength: float) -> void:
	light.light_color = Color("f6d4a9")
	light.light_specular = 0.09
	light.shadow_enabled = false
	light.distance_fade_enabled = true
	light.distance_fade_begin = 24.0
	light.distance_fade_length = 14.0
	add_child(light)
	fixtures.append(light)
	strengths.append(strength)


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
	for i in fixtures.size():
		fixtures[i].visible = intensity > 0.01
		fixtures[i].light_energy = intensity * strengths[i]
