class_name FarGate
extends RefCounted
## Throttle for decorative per-frame animation in a hub venue the pilot is far
## from (the hub is ~200 m across; the casino, arcade and ring are 100 m+ from
## the Pilot Bay). Near the zone (or with no pilot, as in tests) step() hands
## back the real delta every frame. Far away it returns -1 on most frames and
## the banked delta on every EVERY-th frame, so animation runs at a quarter of
## the work with the same long-run motion.

const FAR_M := 40.0   # metres beyond the zone's rectangle
const EVERY := 4

var zone := ""
var margin := FAR_M
var every := EVERY
var _n := 0
var _acc := 0.0


func _init(p_zone: String, p_margin: float = FAR_M, p_every: int = EVERY) -> void:
	zone = p_zone
	margin = p_margin
	every = maxi(1, p_every)


## True when the pilot is farther than `margin` from the zone's rectangle.
func is_far(hub: Node) -> bool:
	var pilot: Node3D = hub.get("pilot") if hub != null else null
	if pilot == null or not Hub.ZONES.has(zone):
		return false
	var p := pilot.global_position
	return not (Hub.ZONES[zone] as Rect2).grow(margin).has_point(Vector2(p.x, p.z))


## delta to animate with this frame, or -1.0 to skip the frame.
func step(hub: Node, delta: float) -> float:
	if not is_far(hub):
		_acc = 0.0
		return delta
	_acc += delta
	_n += 1
	if _n % every != 0:
		return -1.0
	var d := minf(_acc, 0.25)
	_acc = 0.0
	return d
