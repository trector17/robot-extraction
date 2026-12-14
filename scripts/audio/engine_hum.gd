class_name EngineHum
extends Node
## C107 (H56): the player mech's drive engine. A looped procedural drone
## (SoundSynth "engine") whose pitch and level follow how fast the bot is
## moving: a low idle chug standing still, a rising growl at full stride,
## a little extra on a dash. Plays in the headset (SFX bus), so the SFX
## slider and mute cover it. Headless / no sound device: nothing plays, but
## `level` and `pitch` still update so tests can check the curve.
##
## DeployWorld hook: `EngineHum.attach(player)`.

const IDLE_DB := -30.0       # engine level standing still
const FULL_DB := -17.0       # at full stride
const IDLE_PITCH := 0.72
const FULL_PITCH := 1.3
const OVER_PITCH := 1.55     # dashing / pushed past move speed
const RISE := 2.4            # throttle units per second, spooling up
const FALL := 1.2            # spooling down

var robot: CharacterBody3D = null
## Smoothed throttle 0..1.3 (speed / move speed).
var throttle: float = 0.0
var level_db: float = IDLE_DB
var pitch: float = IDLE_PITCH
var _player: AudioStreamPlayer = null


static func attach(r: CharacterBody3D) -> EngineHum:
	var e := EngineHum.new()
	e.name = "EngineHum"
	e.robot = r
	r.add_child(e)
	return e


## Pure curve: target (pitch, dB) for a speed ratio (speed / move speed).
static func curve(ratio: float) -> Vector2:
	var r := clampf(ratio, 0.0, 1.3)
	var p := lerpf(IDLE_PITCH, FULL_PITCH, minf(r, 1.0)) + maxf(r - 1.0, 0.0) / 0.3 * (OVER_PITCH - FULL_PITCH)
	var db := lerpf(IDLE_DB, FULL_DB, sqrt(minf(r, 1.0))) + maxf(r - 1.0, 0.0) * 6.0
	return Vector2(p, db)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # so a pause can silence it
	var sk := _kit()
	if sk:
		sk.call("_queue", ["engine"])


func _kit() -> Node:
	return get_node_or_null("/root/SoundKit")


func _exit_tree() -> void:
	if _player:
		_player.stop()


func _process(delta: float) -> void:
	if robot == null or not is_instance_valid(robot):
		return
	var v := robot.velocity
	var horiz := Vector2(v.x, v.z).length()
	var ms := 6.0
	if robot.has_method("move_speed"):
		ms = maxf(float(robot.call("move_speed")), 0.5)
	var target := clampf(horiz / ms, 0.0, 1.3)
	if get_tree().paused:
		target = throttle
	var dead: bool = robot.get("dead") == true
	if dead:
		target = 0.0
	throttle = move_toward(throttle, target, (RISE if target > throttle else FALL) * delta)
	var c := curve(throttle)
	pitch = c.x
	level_db = c.y if not dead else -80.0
	var sk := _kit()
	if sk == null or bool(sk.get("silent")):
		return
	if _player == null:
		if not SoundKit.buffers.has("engine"):
			return
		_player = AudioStreamPlayer.new()
		_player.bus = "SFX"
		_player.stream = SoundKit.buffers["engine"]
		add_child(_player)
	_player.pitch_scale = pitch
	_player.volume_db = level_db
	var paused := get_tree().paused
	if dead or paused:
		if _player.playing:
			_player.stop()
	elif not _player.playing:
		_player.play()
