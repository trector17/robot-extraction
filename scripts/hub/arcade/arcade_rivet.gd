extends RefCounted
## "Rivet Rush" game logic (no rendering). Top-down arena: steer a small
## robot to collect rivets while patrol drones bounce around, speeding up
## over time. A drone hit or the 45-second timer ends the run.
## Score = rivets collected. Units are arena pixels.

const ARENA := Vector2(600, 400)
const DURATION := 45.0
const PLAYER_SPEED := 230.0
const PLAYER_R := 12.0
const RIVET_R := 8.0
const DRONE_R := 14.0
const DRONE_SPEED := 85.0
const RIVETS_ON_FIELD := 3
const START_DRONES := 2
const MAX_DRONES := 7
const DRONE_EVERY := 9.0

var rng := RandomNumberGenerator.new()
var player: Vector2 = ARENA / 2.0
var facing: Vector2 = Vector2.RIGHT
var rivets: Array = []        # Array of Vector2
var drones: Array = []        # Array of {"pos": Vector2, "vel": Vector2}
var time_left: float = DURATION
var elapsed: float = 0.0
var spawn_timer: float = 0.0
var score: int = 0
var over: bool = false
var hit: bool = false
var pickup_flash: float = 0.0


func _init() -> void:
	reset(1)


func reset(seed_value: int = 1) -> void:
	rng.seed = seed_value
	player = ARENA / 2.0
	facing = Vector2.RIGHT
	rivets = []
	drones = []
	time_left = DURATION
	elapsed = 0.0
	spawn_timer = 0.0
	score = 0
	over = false
	hit = false
	pickup_flash = 0.0
	for i in RIVETS_ON_FIELD:
		rivets.append(free_spot(80.0))
	for i in START_DRONES:
		add_drone()


## Drones speed up as the clock runs.
func speed_mult() -> float:
	return 1.0 + elapsed / 22.0


func add_drone() -> void:
	var v := Vector2.from_angle(rng.randf() * TAU) * DRONE_SPEED
	drones.append({"pos": free_spot(170.0), "vel": v})


## Random point in the arena at least min_d from the player.
func free_spot(min_d: float) -> Vector2:
	var m := 24.0
	var p := Vector2.ZERO
	for i in 40:
		p = Vector2(rng.randf_range(m, ARENA.x - m), rng.randf_range(m, ARENA.y - m))
		if p.distance_to(player) >= min_d:
			return p
	return p


func step(dt: float, move: Vector2 = Vector2.ZERO) -> void:
	pickup_flash = maxf(0.0, pickup_flash - dt)
	if over:
		return
	elapsed += dt
	time_left -= dt
	if move.length() > 1.0:
		move = move.normalized()
	if move.length() > 0.05:
		facing = move.normalized()
	player += move * PLAYER_SPEED * dt
	player.x = clampf(player.x, PLAYER_R, ARENA.x - PLAYER_R)
	player.y = clampf(player.y, PLAYER_R, ARENA.y - PLAYER_R)

	var sm := speed_mult()
	for d in drones:
		var p: Vector2 = d["pos"]
		var v: Vector2 = d["vel"]
		p += v * sm * dt
		if p.x < DRONE_R or p.x > ARENA.x - DRONE_R:
			v.x = -v.x
			p.x = clampf(p.x, DRONE_R, ARENA.x - DRONE_R)
		if p.y < DRONE_R or p.y > ARENA.y - DRONE_R:
			v.y = -v.y
			p.y = clampf(p.y, DRONE_R, ARENA.y - DRONE_R)
		d["pos"] = p
		d["vel"] = v

	spawn_timer += dt
	if spawn_timer >= DRONE_EVERY:
		spawn_timer -= DRONE_EVERY
		if drones.size() < MAX_DRONES:
			add_drone()

	for i in rivets.size():
		var r: Vector2 = rivets[i]
		if r.distance_to(player) < PLAYER_R + RIVET_R:
			score += 1
			pickup_flash = 0.25
			rivets[i] = free_spot(90.0)

	for d in drones:
		var dp: Vector2 = d["pos"]
		if dp.distance_to(player) < PLAYER_R + DRONE_R * 0.85:
			over = true
			hit = true
			return

	if time_left <= 0.0:
		time_left = 0.0
		over = true


## Attract-mode autopilot: chase the nearest rivet, shy away from drones.
func bot_move(_rng: RandomNumberGenerator) -> Vector2:
	var best := Vector2.ZERO
	var bd := INF
	for r in rivets:
		var rv: Vector2 = r
		var d := rv.distance_to(player)
		if d < bd:
			bd = d
			best = rv
	var dir := (best - player).normalized()
	for d in drones:
		var dp: Vector2 = d["pos"]
		var away := player - dp
		if away.length() < 80.0:
			dir += away.normalized() * (80.0 - away.length()) / 30.0
	return dir.normalized()
