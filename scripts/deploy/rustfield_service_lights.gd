extends Node3D
## One louvred inspection light per service apron. A shallow fixture sits
## inside the reserved bay, just behind the clear approach, and grazes the
## working surface. The light fades with daylight and has no gameplay effect.
const UNITS := {
	"rust_town": Vector2(1.67, 2.19), "container_port": Vector2(-1.71, 2.91),
	"scrap_hills": Vector2(-2.23, 1.74), "old_foundry": Vector2(-0.58, 2.57),
	"pike_street": Vector2(1.81, 1.91), "vault_works": Vector2(1.96, 2.27),
	"redline_row": Vector2(-1.71, 2.44), "crusher_heap": Vector2(1.71, 2.42),
}
# Centre of the guarded lamp on the non-driving side of each loading apron.
# Keep the port fixture in front of the rotated container, clear of its doors.
const LENS_HEIGHT := 1.06
const LOADING_LAMPS := {
	"container_port": Vector3(-3.40, LENS_HEIGHT, 3.12),
	"old_foundry": Vector3(-4.39, LENS_HEIGHT, 1.38),
}
# Local targets on the opposite side of each wide or uneven work surface.
# Only change the pattern of the existing lights. Keep yard, route and
# street light counts independent of the optional equipment.
const AIMS := {
	"pike_street": Vector3(-1.86, 1.49, 0.31),
	"container_port": Vector3(2.19, 1.04, 0.64),
	"old_foundry": Vector3(2.19, 1.04, 0.64),
	"scrap_hills": Vector3(2.32, 0.75, 0.89),
	"crusher_heap": Vector3(-1.43, 0.34, 1.01),
	"vault_works": Vector3(1.28, 1.86, 0.79),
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
	var bollard := _loading_post() if PostFX.detail_textures() else null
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
		if id == "scrap_hills":
			# A cross beam on the left bollard reaches over the rail.
			# Its lens faces the far motor, the other light grazes the shoe.
			mark.y = 1.326
			var tilt := Basis.looking_at(AIMS[id] - mark) * Basis(Vector3.RIGHT, -PI * 0.5)
			item.transform = sites[id].frame * Transform3D(tilt, mark)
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
		_wash(sites[id].frame, id, lens, cap, bollard)
		_street(sites[id].frame.origin, candidates, used)
		var lamp := SpotLight3D.new()
		lamp.position = Vector3(0, 0.20, -0.03)
		var wide := AIMS.has(id)
		lamp.rotation.x = 0.20
		if wide:
			var local: Vector3 = item.transform.affine_inverse() * (sites[id].frame * AIMS[id])
			lamp.basis = Basis.looking_at(local - lamp.position)
		lamp.spot_range = 9.3 if wide else 6.9
		lamp.spot_angle = 71.0 if wide else 65.0
		lamp.spot_attenuation = 0.72
		lamp.light_color = Color("ffdab1")
		lamp.light_specular = 0.035 if wide else 0.08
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


## Cast socket, chipped sleeve and four ribs share one mesh. Coordinates
## are relative to the lens. Reuse the existing bulb and light budget.
func _loading_post() -> ArrayMesh:
	var g := WorldGen._Geo.new()
	var foot := Transform3D(Basis.IDENTITY, Vector3.DOWN * LENS_HEIGHT)
	var dark := Color("433f37")
	var rust := Color("74432d")
	g.box(foot.translated_local(Vector3.UP * 0.032), Vector3(0.36, 0.102, 0.36), dark)
	for x in [-0.131, 0.131]:
		for z in [-0.131, 0.131]:
			g.cyl(foot.translated_local(Vector3(x, 0.095, z)), 0.024, 0.021, 0.026, rust, 6)
	g.cyl(foot.translated_local(Vector3.UP * 0.176), 0.132, 0.091, 0.19, rust)
	g.cyl(foot.translated_local(Vector3.UP * 0.583), 0.081, 0.072, 0.63, dark)
	for y in [0.356, 0.708]:
		g.cyl(foot.translated_local(Vector3.UP * y), 0.084, 0.082, 0.099, Color("966736"))
	g.cyl(foot.translated_local(Vector3.UP * 0.951), 0.078, 0.125, 0.14, rust)
	for i in 4:
		var frame := Transform3D(Basis(Vector3.UP, i * PI / 2.0), Vector3.ZERO)
		g.box(frame.translated_local(Vector3(0.105, 0, 0)), Vector3(0.016, 0.10, 0.022), dark)
	g.cyl(Transform3D(Basis.IDENTITY, Vector3.UP * 0.067), 0.142, 0.097, 0.067, dark)
	return g.to_mesh(SurfaceMats.family("steel", false))


## Raise the two loading lights to cast a soft pool across the tire marks.
## Elsewhere the existing hazard posts already support the lights.
func _wash(frame: Transform3D, id: String, lens: Mesh, cap: Mesh, bollard: Mesh) -> void:
	var broad := LOADING_LAMPS.has(id)
	var point := Vector3(-2.63, 1.209, 1.68)
	if id == "scrap_hills":
		point = Vector3(2.32, 1.209, 2.73)
	elif id == "crusher_heap":
		point = Vector3(-2.23, 1.209, 1.74)
	elif broad:
		point = LOADING_LAMPS[id]
	_piece(lens, frame.translated_local(point))
	if broad:
		_piece(bollard, frame.translated_local(point))
	else:
		_piece(cap, frame.translated_local(point + Vector3.UP * 0.065))
	var pool := OmniLight3D.new()
	pool.position = frame * (point + (Vector3(0.18, 0, 0.16) if broad else Vector3(0, 0, 0.23)))
	var wide := AIMS.has(id)
	pool.omni_range = 11.4 if wide else 8.1
	pool.omni_attenuation = 0.86 if wide else 1.34
	if id == "scrap_hills":
		pool.omni_attenuation = 0.68
		_track(pool, 1.96)
	else:
		_track(pool, 1.85 if broad else 1.29)
	if wide:
		pool.light_specular = 0.025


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
