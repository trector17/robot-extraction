extends RefCounted
## "Scrap Stacker" game logic (no rendering). A bar of scrap slides
## left-right above the stack; drop() lands it, the overhang is cut off,
## and the next bar is the width of what survived and moves faster.
## Missing the stack completely ends the game. Score = layers stacked.
## Units: the field is FIELD_W wide; bars are Vector2(left_x, width).

const FIELD_W := 20.0
const START_W := 8.0
const START_SPEED := 9.0      # field units per second
const SPEED_UP := 1.07        # per layer
const MAX_SPEED := 40.0
const PERFECT := 0.25         # within this distance the drop snaps (no cut)

var stack: Array = []         # Array of Vector2(x, w); index 0 is the base
var cur_x: float = 0.0
var cur_w: float = START_W
var dir: float = 1.0
var speed: float = START_SPEED
var score: int = 0
var over: bool = false
var perfect_streak: int = 0
var last_perfect: bool = false
var debris: Array = []        # [{x, w, row, t}] cut-off pieces falling (for the renderer)


func _init() -> void:
	reset(0)


func reset(_seed_value: int = 0) -> void:
	stack = [Vector2((FIELD_W - START_W) / 2.0, START_W)]
	cur_w = START_W
	cur_x = 0.0
	dir = 1.0
	speed = START_SPEED
	score = 0
	over = false
	perfect_streak = 0
	last_perfect = false
	debris = []


func top() -> Vector2:
	return stack[stack.size() - 1]


func step(dt: float, _move: Vector2 = Vector2.ZERO) -> void:
	for d in debris:
		d["t"] = float(d["t"]) + dt
	debris = debris.filter(func(d: Dictionary) -> bool: return float(d["t"]) < 1.6)
	if over:
		return
	cur_x += dir * speed * dt
	var max_x := FIELD_W - cur_w
	if cur_x < 0.0:
		cur_x = minf(-cur_x, max_x)
		dir = 1.0
	elif cur_x > max_x:
		cur_x = maxf(2.0 * max_x - cur_x, 0.0)
		dir = -1.0


## Drops the moving bar. Returns true if it landed on the stack.
func drop() -> bool:
	if over:
		return false
	var t := top()
	last_perfect = false
	if absf(cur_x - t.x) <= PERFECT and cur_w >= t.y - 0.001:
		cur_x = t.x
		last_perfect = true
	var lo := maxf(cur_x, t.x)
	var hi := minf(cur_x + cur_w, t.x + t.y)
	var row := stack.size()
	if hi - lo <= 0.0001:
		debris.append({"x": cur_x, "w": cur_w, "row": row, "t": 0.0})
		over = true
		return false
	if cur_x < lo - 0.0001:
		debris.append({"x": cur_x, "w": lo - cur_x, "row": row, "t": 0.0})
	if cur_x + cur_w > hi + 0.0001:
		debris.append({"x": hi, "w": cur_x + cur_w - hi, "row": row, "t": 0.0})
	stack.append(Vector2(lo, hi - lo))
	score += 1
	perfect_streak = perfect_streak + 1 if last_perfect else 0
	cur_w = hi - lo
	speed = minf(speed * SPEED_UP, MAX_SPEED)
	if score % 2 == 0:
		cur_x = 0.0
		dir = 1.0
	else:
		cur_x = FIELD_W - cur_w
		dir = -1.0
	return true


## Attract-mode autopilot: action when roughly lined up.
func bot_wants_action(rng: RandomNumberGenerator) -> bool:
	return absf(cur_x - top().x) < rng.randf_range(0.05, 0.9)
