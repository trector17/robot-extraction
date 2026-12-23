extends RefCounted
## The off-screen recorder and real-time viewer sample the same shot in seconds.
## Stage animation is manual. There is no second clock or physics dependency.

const FRAMES := {"port": 144, "foundry": 144, "annex": 216, "relay": 144, "grid": 222, "pilot": 192, "route": 336}
const FPS := 24.0
var stage: Variant
var effects: Variant
var camera: Camera3D
var location: String
var duration: float
var start: Transform3D
var finish: Transform3D
var lens_start: float
var lens_finish: float


func _init(scene: Variant, site: String, fx: Node3D) -> void:
	stage = scene
	camera = stage.camera
	location = site
	effects = fx
	duration = FRAMES[location] / FPS
	if location in ["port", "foundry", "annex"]:
		stage.set_view("hero")
	match location:
		"foundry":
			effects.show()
		"grid", "pilot":
			stage.set_view("walk" if location == "grid" else "medium")
			start = camera.transform
			lens_start = camera.fov
			stage.set_view("meter" if location == "grid" else "portrait")
			finish = camera.transform
			lens_finish = camera.fov
		"relay":
			stage.set_view("radio")
		"route":
			stage.set_view("follow")


func _aim(eye: Vector3, target: Vector3, fov: float) -> void:
	camera.position = stage.anchor + eye
	camera.look_at(stage.anchor + target)
	camera.fov = fov


func sample(elapsed: float) -> void:
	# Clamp to the final recorded sample. The following 1/24 s is its hold.
	var time := clampf(elapsed, 0.0, duration - 1.0 / FPS)
	var t := time / (duration - 1.0 / FPS)
	var u := smoothstep(-0.2, 1.2, t)
	match location:
		"port":
			_aim(Vector3(-3.11 + 5.4 * u, 2.75 - 1.26 * u, -10.24 + 2.67 * u),
				Vector3(0.42 - 0.70 * u, 1.23 - 0.045 * u, -0.41 - 0.42 * u), 39.5 + 2.25 * u)
		"foundry":
			_aim(Vector3(2.28 - 4.72 * u, 1.87 + 1.02 * u, -9.67 + 1.44 * u),
				Vector3(-0.64 * u, 1.19, -0.20), 39.0)
			effects.sample(time)
		"annex":
			# Ease onto the middle of the clear aisle before entering. Pan
			# toward the pump as the camera passes the first wheel.
			var approach := smoothstep(-0.18, 0.56, t)
			var inside := smoothstep(0.49, 0.99, t)
			var through := smoothstep(-0.23, 1.04, t)
			var eye := Vector3(-6.4 + 6.24 * approach, 4.7 - 2.97 * approach, -17.68 + 19.90 * through)
			var yaw := lerpf(0.33, -0.045, approach) + 1.93 * inside
			var target := eye + Vector3(sin(yaw), lerpf(-0.105, -0.055, approach), cos(yaw))
			_aim(eye, target, 36.2 + approach * 28.0)
		"relay":
			stage.pose("Radio_Check", time)
		"grid", "pilot":
			var weight := smoothstep(0.80, 4.25, time) - smoothstep(5.52, 8.57, time)
			if location == "pilot":
				weight = smoothstep(0.0, 0.92, t)
			stage.pose("Grid_Rounds" if location == "grid" else "Preflight", time)
			camera.transform = start.interpolate_with(finish, weight)
			camera.fov = lerpf(lens_start, lens_finish, weight)
		"route":
			stage.seek_route(time, true)
