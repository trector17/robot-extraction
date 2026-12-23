extends RefCounted
## The off-screen recorder and real-time viewer sample the same shot in seconds.
## Stage animation is manual. There is no second clock or physics dependency.

const FRAMES := {"port": 144, "foundry": 144, "annex": 216, "relay": 144, "grid": 222, "pilot": 192, "route": 336,
	"pod": 240, "lift": 240, "traffic": 336, "departure": 336, "drive": 240}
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
var controls: Transform3D
var controls_fov: float


static func fps(site: String) -> float:
	return 30.0 if site == "drive" else FPS


func _init(scene: Variant, site: String, fx: Node3D) -> void:
	stage = scene
	camera = stage.camera
	location = site
	effects = fx
	duration = FRAMES[location] / fps(location)
	if location in ["port", "foundry", "annex"]:
		stage.set_view("hero")
	match location:
		"foundry":
			effects.show()
		"grid": _between("walk", "meter")
		"pilot": _between("medium", "portrait")
		"pod":
			stage.set_view("controls")
			controls = camera.transform
			controls_fov = camera.fov
			_between("hero", "visor")
		"lift": _between("hero", "detail")
		"relay":
			stage.set_view("radio")
		"route", "traffic", "drive":
			stage.set_view("follow")


func _between(first: String, last: String) -> void:
	stage.set_view(first)
	start = camera.transform
	lens_start = camera.fov
	stage.set_view(last)
	finish = camera.transform
	lens_finish = camera.fov


func _aim(eye: Vector3, target: Vector3, fov: float) -> void:
	camera.position = stage.anchor + eye
	camera.look_at(stage.anchor + target)
	camera.fov = fov


func last_frame() -> float:
	return duration - 1.0 / fps(location)


func sample(elapsed: float) -> void:
	# Clamp to the final recorded sample. Hold that pose for its full frame.
	var time := clampf(elapsed, 0.0, last_frame())
	var t := time / last_frame()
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
		"grid", "pilot", "pod", "lift":
			var weight := 0.0
			match location:
				"grid":
					weight = smoothstep(0.80, 4.25, time) - smoothstep(5.52, 8.57, time)
					stage.pose("Grid_Rounds", time)
				"pilot":
					weight = smoothstep(0.0, 0.92, t)
					stage.pose("Preflight", time)
				"pod":
					stage.pose("Pod_Link", time)
					# Cut to the finger as it pushes the switch. The 10 mm
					# travel would otherwise be lost in the full-body view.
					if time >= 1.0 and time < 2.25:
						camera.transform = controls
						camera.fov = controls_fov + 2.0 - 2.5 * smoothstep(0.75, 2.5, time)
						return
					if time < 1.0:
						weight = 0.16 * smoothstep(-0.25, 1.4, time)
					else:
						weight = 0.81 + 0.19 * smoothstep(2.13, 4.25, time) - smoothstep(5.87, 9.83, time)
				"lift":
					weight = smoothstep(-0.6, 4.36, time) - smoothstep(5.51, 10.44, time)
					stage.pose("Pallet_Lift", time)
			camera.transform = start.interpolate_with(finish, weight)
			camera.fov = lerpf(lens_start, lens_finish, weight)
		"route", "traffic", "departure", "drive":
			stage.seek_route(time, true)
