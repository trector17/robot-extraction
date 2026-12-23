extends Node
## The dummy renderer does not retain instance buffers. Record the poses
## passed to the real batches so a full cycle can be checked headlessly.
const Fx := preload("res://tests/visual/foundry_fx.gd")
var checks := 0
var failed := 0


class Recorder extends Fx:
	var poses: Array[Transform3D] = []
	var heat: Array[float] = []
	var clouds: Array[Vector3] = []

	func seek(time: float) -> void:
		poses.clear()
		heat.clear()
		clouds.clear()
		sample(time)

	func _puff(at: Vector3, width: float, angle: float, tint: Color) -> void:
		clouds.append(at)
		super(at, width, angle, tint)

	func _piece(index: int, pose: Transform3D, intensity: float) -> void:
		poses.append(pose)
		heat.append(intensity)
		super(index, pose, intensity)


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failed += 1
	print("  PASS  " if ok else "  FAIL  ", label)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var stage := Node3D.new()
	add_child(stage)
	var empty := Fx.new()
	check(empty.attach(stage) == ERR_INVALID_DATA and not empty.get_parent(), "missing service yard rejected")
	var yard := Node3D.new()
	yard.name = "ServiceYard"
	stage.add_child(yard)
	check(empty.attach(stage) == ERR_INVALID_DATA and not empty.get_parent(), "missing sockets rejected")
	empty.free()
	var pipe := Node3D.new()
	pipe.name = "pipe_skid"
	pipe.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(167)), Vector3(2.78, 0, 1.05))
	yard.add_child(pipe)
	var tug := Node3D.new()
	tug.name = "yard_wreck"
	tug.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(133)), Vector3(-1.98, 0, -0.62))
	yard.add_child(tug)
	for preset in 4:
		Settings.apply_preset(preset, false)
		var tag := PostFX.quality() + " "
		var fx := Recorder.new()
		check(fx.attach(stage) == OK and fx.attach(stage) == ERR_ALREADY_IN_USE, tag + "attaches once")
		check(fx.get_child_count() == 2 and fx.get_child(0).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			and fx.get_child(1).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, tag + "two shadowless batches")
		yard.hide()
		check(not fx.is_visible_in_tree(), tag + "follows the proposal switch")
		yard.show()
		fx.seek(1.1)
		check(fx.poses.is_empty() and fx.clouds[0].distance_to(Vector3(2.9274, 2.492, 1.3584)) < 0.001,
			tag + "relief stream begins over the separator cap")
		fx.seek(2.0)
		check(fx.poses[0].origin.distance_to(Vector3(-0.985, 0.539, -2.82792)) < 0.001,
			tag + "pulse starts on the broken headlamp contact")
		fx.seek(2.24)
		var snapshot := fx.poses.duplicate()
		check(snapshot.size() == [8, 14, 23, 31][preset] and fx.heat.max() > 0.8, tag + "preset fragment budget")
		var valid := true
		var bounced := false
		var last_y := INF
		for frame in 180:
			fx.seek(frame / 30.0)
			valid = valid and fx.poses.size() == fx._metal.visible_instance_count
			valid = valid and fx.clouds.size() == fx._mist.visible_instance_count
			for pose in fx.poses:
				valid = valid and pose.is_finite() and pose.origin.y >= 0 and pose.origin.y < 1.5
			if not fx.poses.is_empty():
				var y := fx.poses[0].origin.y
				bounced = bounced or (last_y < 0.08 and y > last_y + 0.002)
				last_y = y
		check(valid and bounced, tag + "bounded motion and a ground bounce")
		check(fx.clouds.is_empty() and fx.poses.is_empty(), tag + "cycle returns to rest")
		fx.seek(3.5)
		check(fx.heat.max() == 0.0 and not fx.clouds.is_empty(), tag + "smoke outlasts hot metal")
		fx.seek(2.24)
		check(snapshot == fx.poses, tag + "exact poses after scrubbing backward")
		fx.seek(8.24)
		check(fx.poses[0].is_equal_approx(snapshot[0]), tag + "six second loop")
		fx.free()
	stage.free()
	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed else 0)
