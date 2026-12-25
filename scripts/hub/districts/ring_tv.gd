extends Node3D
## Ring TV's live feed (districts.gd, Screen Square): a small SubViewport
## camera slowly circling the Ring, shown on the big screen, plus a ticker
## that repeats the Ring's own big-screen headline.
## Cheap on a laptop: the feed is 384x216 and only redraws a few times a
## second (FPS) while a pilot is near enough to watch (WATCH_DIST) or is
## sitting watching; otherwise the screen keeps its last frame.

const RES := Vector2i(384, 216)
const FPS := 8.0
const WATCH_DIST := 42.0
const ORBIT_R := 11.0
const ORBIT_Y := 6.5
const TICK := 1.0

var hub: Hub
var viewport: SubViewport
var cam: Camera3D
var screen: MeshInstance3D
var ticker: Label3D
var watching := false
var frames_drawn := 0       # feed redraws asked for (tests)
var _ang := 0.0
var _draw_t := 0.0
var _tick_t := 0.0


func build(p_hub: Hub, size: Vector2, center: Vector3) -> void:
	hub = p_hub
	viewport = SubViewport.new()
	viewport.name = "FeedViewport"
	viewport.size = RES
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport.msaa_3d = Viewport.MSAA_DISABLED
	viewport.positional_shadow_atlas_size = 0
	add_child(viewport)
	cam = Camera3D.new()
	cam.name = "FeedCamera"
	cam.fov = 52
	cam.near = 0.1
	cam.far = 80
	# The TV is seen through the hub camera, which will already add glow
	# and grade the picture. A second pass here washes out the near ropes.
	var city := get_world_3d().environment
	if city:
		var feed := city.duplicate() as Environment
		feed.glow_enabled = false
		feed.adjustment_enabled = false
		feed.tonemap_exposure = 1.0
		# Keep the tiny, low-rate feed independent of screen-space effects.
		feed.ssao_enabled = false
		feed.ssil_enabled = false
		feed.ssr_enabled = false
		cam.environment = feed
	viewport.add_child(cam)
	cam.current = true
	screen = MeshInstance3D.new()
	screen.name = "Screen"
	var q := QuadMesh.new()
	q.size = size
	screen.mesh = q
	screen.position = center
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = viewport.get_texture()
	m.albedo_color = Color(0.87, 0.87, 0.87)
	m.disable_fog = true
	screen.material_override = m
	screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	screen.set_meta("draw_lod", false)
	add_child(screen)
	_aim()
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE   # a first frame


func ring_center() -> Vector3:
	var arena := hub.module("arena") if hub else null
	var c: Variant = arena.get("center") if arena else null
	return c if c is Vector3 else Hub.zone_center("arena")


func _aim() -> void:
	var c := ring_center()
	var eye := c + Vector3(sin(_ang) * ORBIT_R, ORBIT_Y, cos(_ang) * ORBIT_R)
	cam.look_at_from_position(eye, c + Vector3(0, 0.8, 0), Vector3.UP)


## True while someone is close enough to watch (the feed redraws).
func live() -> bool:
	if watching:
		return true
	if hub == null or hub.pilot == null or screen == null:
		return false
	return hub.pilot.global_position.distance_to(screen.global_position) < WATCH_DIST


func _process(delta: float) -> void:
	if viewport == null:
		return
	_tick_t -= delta
	if _tick_t <= 0.0:
		_tick_t = TICK
		_update_ticker()
	if not live():
		return
	_ang += delta * 0.12
	_draw_t -= delta
	if _draw_t <= 0.0:
		_draw_t = 1.0 / FPS
		_aim()
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		frames_drawn += 1


## The Ring's big-screen headline (its first line), fitted to the ticker.
func _update_ticker() -> void:
	if ticker == null:
		return
	var arena := hub.module("arena") if hub else null
	var src: Variant = arena.get("screen_now") if arena else null
	var line := ""
	if src is Label3D:
		for l in (src as Label3D).text.split("\n"):
			if l.strip_edges() != "":
				line = l.strip_edges()
				break
	var text := ("LIVE  -  " + line.to_upper()) if line != "" else "THE RING  -  RANKED FIGHTS NIGHTLY"
	if text == ticker.text:
		return
	ticker.text = text
	var b: Vector2 = ticker.get_meta("sign_board", Vector2(8.0, 0.5))
	ticker.font_size = SignKit.fit_size(text, b.x * SignKit.MARGIN, b.y * SignKit.MARGIN, 72, ticker.pixel_size)
