class_name DashFx
extends Node3D
## The world half of the dash look (the camera half is PilotCamera's dash feel,
## the body half is RobotAnim's dash lean and afterburners). One DashFx per
## dash, spawned from PlayerRobot's `dashed` signal:
##   - a kick of dust at the launch point and a flare of thruster light
##   - a light-streak ribbon (two crossed, faded quads, so it reads from any
##     angle) that stretches from where the dash began to the bot's chest and
##     then fades, marking the path it just covered
## Cheap on purpose (the game has a frame-rate budget): two meshes, a flash
## quad and one small puff burst per dash, nothing per frame but moving the
## ribbon, skipped entirely on Low graphics apart from the ribbon.

const TRAIL_COLOR := Color(0.55, 0.85, 1.0)
const MAX_LEN := 7.0
const FADE := 0.3
const HEIGHT := 1.0        # ribbon sheet height (m)

static var _tex: Texture2D = null
static var _mat: StandardMaterial3D = null
## Dashes spawned this process (tests read it).
static var spawned: int = 0

var robot: Node3D
var start := Vector3.ZERO
var dir := Vector3.FORWARD
var _sheets: Array[MeshInstance3D] = []
var _age: float = 0.0
var _track_for: float = 0.3     # seconds the head follows the bot
var _len: float = 0.0
var _fade_age: float = 0.0


## Hooks the bot's `dashed` signal.
static func attach(r: Node3D) -> void:
	if r.has_signal("dashed"):
		r.connect("dashed", func(d: Vector3) -> void: spawn(r, d))


static func spawn(r: Node3D, d: Vector3) -> DashFx:
	if r == null or not r.is_inside_tree():
		return null
	var host: Node = r.get_tree().get_first_node_in_group("yard")
	if host == null:
		host = r.get_parent()
	if host == null:
		return null
	spawned += 1
	var fx := DashFx.new()
	fx.name = "DashFx"
	fx.robot = r
	fx.dir = Vector3(d.x, 0.0, d.z).normalized() if Vector2(d.x, d.z).length() > 0.01 else Vector3.FORWARD
	host.add_child(fx)
	fx.global_position = r.global_position
	fx.start = r.global_position
	fx._launch(host)
	return fx


static func texture() -> Texture2D:
	if _tex == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0.35), Color(1, 1, 1, 1)])
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill_from = Vector2(0, 0.5)   # tail (transparent) -> head (bright), along the bot's heading
		t.fill_to = Vector2(1, 0.5)
		t.width = 64
		t.height = 8
		_tex = t
	return _tex


static func material() -> StandardMaterial3D:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mat.albedo_color = Color(TRAIL_COLOR.r, TRAIL_COLOR.g, TRAIL_COLOR.b, 0.5)
		_mat.albedo_texture = texture()
		_mat.disable_receive_shadows = true
		_mat.set_meta("no_auto_surface", true)
	return _mat


func _launch(host: Node) -> void:
	var low := PostFX.quality() == "low"
	var ground := Vector3(start.x, start.y + 0.1, start.z)
	if not low:
		# Dust thrown out behind the launch, and a flare of thruster light.
		var wet := clampf(SurfaceMats.wetness, 0.0, 1.0)
		var c := FootfallDust.DRY.lerp(FootfallDust.WET, wet)
		var p := VfxKit.puffs(host, ground - dir * 0.4, 9, 0.8, FootfallDust.ramp(c), 3.2, 1.5, 0.3)
		if p:
			p.material_override = FootfallDust.material()
			p.direction = -dir * 0.8 + Vector3(0, 0.25, 0)
			p.spread = 55.0
			p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		VfxKit.flash_quad(host, start + Vector3(0, 1.0, 0) - dir * 0.7, TRAIL_COLOR, 2.4, 0.28)
	# Ribbon: a vertical sheet and a flat sheet along the heading.
	for i in 2:
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(1.0, HEIGHT if i == 0 else 0.7)
		mi.mesh = q
		mi.material_override = material()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		add_child(mi)
		_sheets.append(mi)


func _process(delta: float) -> void:
	_age += delta
	var head := start + dir * _len
	if is_instance_valid(robot) and _age < _track_for:
		head = robot.global_position   # the head of the ribbon rides the bot
	_len = clampf((head - start).dot(dir), _len, MAX_LEN)
	if _age >= _track_for:
		_fade_age += delta
	var fade := clampf(1.0 - _fade_age / FADE, 0.0, 1.0)
	var show := _len > 0.3 and fade > 0.0
	var mid := start + dir * (_len * 0.5)
	mid.y = start.y + 1.15
	# QuadMesh: +X along its width, +Z the face normal. X runs along the
	# heading; the second sheet is laid flat so the streak reads from any angle.
	var b := Basis(dir, Vector3.UP, dir.cross(Vector3.UP))
	for i in _sheets.size():
		var mi := _sheets[i]
		mi.visible = show
		if not show:
			continue
		var bi := b if i == 0 else b * Basis(Vector3.RIGHT, PI * 0.5)
		mi.global_transform = Transform3D(bi, mid)
		mi.scale = Vector3(_len, 1.0, 1.0)
		mi.transparency = 1.0 - fade
	if _fade_age >= FADE:
		queue_free()
