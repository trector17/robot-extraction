extends RefCounted
## "Core Breach" game logic (no rendering). A needle sweeps around a dial;
## press() while it is inside the green zone to score. Each hit shrinks the
## zone, speeds the needle and grows the combo multiplier. A miss (pressing
## outside, or letting the needle sweep a full turn past the zone) costs a
## life and resets the combo. 3 lives. Score = sum of combo multipliers.
## Angles are radians, 0..TAU.

const START_SPEED := 2.4                 # rad/s
const SPEED_UP := 1.06
const MAX_SPEED := 9.0
const START_HALF := 0.45                 # zone half-width (rad), about 26 deg
const MIN_HALF := 0.1
const SHRINK := 0.9
const MAX_MULT := 8
const START_LIVES := 3

var rng := RandomNumberGenerator.new()
var angle: float = 0.0
var speed: float = START_SPEED
var dir: float = 1.0
var zone_center: float = PI
var zone_half: float = START_HALF
var lives: int = START_LIVES
var combo: int = 0
var best_combo: int = 0
var hits: int = 0
var score: int = 0
var over: bool = false
var swept: float = 0.0                   # how far the needle travelled since the zone appeared
var flash_hit: float = 0.0
var flash_miss: float = 0.0


func _init() -> void:
	reset(1)


func reset(seed_value: int = 1) -> void:
	rng.seed = seed_value
	angle = 0.0
	speed = START_SPEED
	dir = 1.0
	zone_half = START_HALF
	lives = START_LIVES
	combo = 0
	best_combo = 0
	hits = 0
	score = 0
	over = false
	flash_hit = 0.0
	flash_miss = 0.0
	new_zone()


func multiplier() -> int:
	return clampi(combo, 1, MAX_MULT)


func in_zone() -> bool:
	return absf(wrapf(angle - zone_center, -PI, PI)) <= zone_half


func new_zone() -> void:
	zone_center = wrapf(angle + dir * rng.randf_range(PI * 0.6, PI * 1.5), 0.0, TAU)
	swept = 0.0


func step(dt: float, _move: Vector2 = Vector2.ZERO) -> void:
	flash_hit = maxf(0.0, flash_hit - dt)
	flash_miss = maxf(0.0, flash_miss - dt)
	if over:
		return
	var d := speed * dt
	angle = wrapf(angle + dir * d, 0.0, TAU)
	swept += d
	if swept > TAU + 2.0 * zone_half:
		miss()


## Player pressed the button. Returns true on a hit.
func press() -> bool:
	if over:
		return false
	if in_zone():
		combo += 1
		best_combo = maxi(best_combo, combo)
		hits += 1
		score += multiplier()
		zone_half = maxf(MIN_HALF, zone_half * SHRINK)
		speed = minf(speed * SPEED_UP, MAX_SPEED)
		if hits % 4 == 0:
			dir = -dir
		flash_hit = 0.3
		new_zone()
		return true
	miss()
	return false


func miss() -> void:
	lives -= 1
	combo = 0
	flash_miss = 0.4
	if lives <= 0:
		lives = 0
		over = true
	new_zone()


## Attract-mode autopilot: press near the zone centre, sometimes fumble.
func bot_wants_action(rng_bot: RandomNumberGenerator) -> bool:
	return absf(wrapf(angle - zone_center, -PI, PI)) < zone_half * 0.4 and rng_bot.randf() < 0.5
