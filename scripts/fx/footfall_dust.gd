class_name FootfallDust
extends RefCounted
## C107 (H56): a little dust kicked up where a mech foot lands. RobotAnim's
## footfall (the same beat SoundKit's footsteps use) calls
## FootfallDust.spawn(robot, foot_pos, kind, stride). Only in a yard (deploy
## maps, the old yard, the Ring), only near the camera, and scaled by the
## graphics settings:
##   - particle count follows Settings "vfx" (Settings scales every new
##     CPUParticles3D by vfx_scale, so the amounts here are High's)
##   - Low quality: only the player's own feet, and fewer puffs
##   - a global budget caps bursts per second, so a big fight stays cheap
## Wet ground (rain) throws darker, heavier, shorter-lived spray.
## Uses VfxKit.puffs, so it shares the one baked smoke-puff texture.

const RANGE := 38.0           # m from the camera
const LOW_RANGE := 0.0        # Low quality: player only
const BUDGET_PER_S := 14      # bursts a second, all bots together
const DRY := Color(1.0, 0.9, 0.74)
const WET := Color(0.45, 0.46, 0.48)

static var _mat: StandardMaterial3D = null
static var _window_t: float = -1.0
static var _window_n: int = 0
## Bursts spawned this process (tests read it).
static var spawned: int = 0


## Puffs per burst for this stride, quality and vfx scale (0 = none).
static func amount_for(kind: String, stride: float, quality: String) -> int:
	var base := 8 if kind == "biped" else (6 if kind == "quad" else 3)
	base = int(round(base * lerpf(0.6, 1.2, clampf(stride, 0.0, 1.0))))
	if quality == "low":
		base = int(base * 0.5)
	return maxi(0, base)


## One shared, LIT dust material (VfxKit's puffs are unshaded, which reads
## as grey smoke next to sunlit HDR ground): per-vertex shading so the dust
## takes the same sun / ambient / weather as the yard, with backlight so it
## glows a little when the sun is behind it, like real dust.
static func material() -> StandardMaterial3D:
	if _mat == null:
		_mat = VfxKit.alpha_mat(VfxKit.smoke_puff()).duplicate() as StandardMaterial3D
		_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
		_mat.backlight_enabled = true
		_mat.backlight = Color(0.55, 0.5, 0.42)
		_mat.roughness = 1.0
		_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		_mat.set_meta("no_auto_surface", true)
	return _mat


## Dust colour over life: denser than VfxKit.dust_ramp at the start (a foot
## slams harder than a bullet), thinning out as it settles.
static func ramp(c: Color) -> Gradient:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	g.colors = PackedColorArray([Color(c.r, c.g, c.b, 0.85), Color(c.r, c.g, c.b, 0.55), Color(c.r, c.g, c.b, 0.0)])
	return g


static func spawn(robot: Node3D, foot_pos: Vector3, kind: String, stride: float) -> CPUParticles3D:
	if robot == null or not robot.is_inside_tree():
		return null
	var tree := robot.get_tree()
	var yard := tree.get_first_node_in_group("yard")
	if yard == null or not yard.is_ancestor_of(robot):
		return null
	var is_player := robot.get_script() != null and (robot.get_script() as Script).get_global_name() == &"PlayerRobot"
	var q := PostFX.quality()
	var cam := robot.get_viewport().get_camera_3d()
	var reach := RANGE if q != "low" else LOW_RANGE
	if not is_player and (cam == null or cam.global_position.distance_to(foot_pos) > reach):
		return null
	var now := Time.get_ticks_msec() / 1000.0
	if now - _window_t >= 1.0:
		_window_t = now
		_window_n = 0
	if _window_n >= BUDGET_PER_S and not is_player:
		return null
	var n := amount_for(kind, stride, q)
	if n <= 0:
		return null
	_window_n += 1
	spawned += 1
	var wet := clampf(SurfaceMats.wetness, 0.0, 1.0)
	var c := DRY.lerp(WET, wet)
	var size := (0.8 if kind == "spider" else 1.35) * lerpf(0.8, 1.2, clampf(stride, 0.0, 1.0))
	var ground := Vector3(foot_pos.x, robot.global_position.y + 0.08, foot_pos.z)
	var p := VfxKit.puffs(yard, ground, n, lerpf(1.1, 0.6, wet), ramp(c),
			1.6 * (1.0 - 0.4 * wet), size, lerpf(0.35, -0.6, wet))
	if p:
		p.name = "FootfallDust"
		p.material_override = material()
		p.spread = 80.0
		p.direction = Vector3(0, 0.35, 0)
		p.set_meta("draw_lod", false)
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p
