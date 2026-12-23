extends "res://tests/visual/annex_field_review.gd"
## Optional viewing angles for two recorded journeys on the M-08 set.
## The export contains the poses and visual geometry. No live driver runs.

const Optics := preload("res://scripts/input/pilot_camera.gd")
const Playback := preload("res://tests/visual/pump_house_playback.gd")
const TRACKS := "res://review/pump_tracks.res"
const DURATION := 8.0

var playback: Playback
var angle := "follow"
var invalid := false


func setup(models_dir: String, hour: float = 15.25) -> bool:
	if not super.setup(models_dir, hour) or not ResourceLoader.exists(TRACKS):
		return false
	playback = Playback.new()
	return playback.attach(self, load(TRACKS)) == OK


func cue(view: String) -> float:
	match view:
		"approach": return 1.75
		"door": return 3.18
		"aisle": return 3.82
	return 0.0


func set_view(view: String) -> void:
	if not playback:
		# The parent chooses a fixed camera before the replay is attached.
		super.set_view(view)
		return
	playback.reset()
	angle = view
	match view:
		"approach":
			_watch(Vector3(5.1, 4.25, -13.1), Vector3(-0.2, 1.45, -4.4), 52.0)
		"door":
			_watch(Vector3(-1.55, 3.12, -5.7), Vector3(-0.2, 1.15, -2.30), 69.0)
		"aisle":
			_watch(Vector3(0.84, 3.05, 3.14), Vector3(-0.24, 1.36, -0.82), 68.0)


func _watch(eye: Vector3, target: Vector3, fov: float) -> void:
	camera.position = anchor + eye
	camera.look_at(anchor + target)
	camera.fov = fov


func seek_route(seconds: float, track_camera: bool = true) -> void:
	var feed := "switch" if angle == "switch" else "chase"
	var follow := track_camera and angle in ["follow", "switch"]
	if not invalid and playback.seek(feed, clampf(seconds, 0.0, DURATION), follow) != OK:
		invalid = true
		push_error("The recorded pump house drive could not be played.")
	if not invalid and not follow:
		inspect_hull()


func inspect_hull() -> void:
	# Right-drag can start inside the recorded cockpit. Keep the head and
	# hull out of the lens until the free camera is clear of the chassis.
	var centre := playback.actor.global_position + Vector3.UP
	var outside := camera.global_position.distance_squared_to(centre) > 1.8 * 1.8
	if outside:
		camera.cull_mask |= Optics.OWN_BODY_LAYER
	else:
		camera.cull_mask &= ~Optics.OWN_BODY_LAYER
