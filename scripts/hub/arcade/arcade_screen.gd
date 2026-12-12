extends Control
## A cabinet screen: runs one arcade game's logic and draws it with _draw
## at 640x480. States:
##   attract - an autopilot demo loops behind the title (free)
##   play    - the player's paid game
##   over    - score, tickets and rank; Space plays again
## In the 3D world every screen lives in a SubViewport on a cabinet (see
## arcade_cabinet.gd). Playable cabinets set coin_mode = true: a game starts
## only from start_play() (the coin slot), and the cabinet forwards keys with
## set_key() / action_pressed(). Tests drive it with tick(dt) and
## action_pressed() / hold_move.

signal finished(score: int, result: Dictionary)
signal play_refused

const ArcadeLogic := preload("res://scripts/hub/arcade/arcade_logic.gd")
const StackerLogic := preload("res://scripts/hub/arcade/arcade_stacker.gd")
const RivetLogic := preload("res://scripts/hub/arcade/arcade_rivet.gd")
const CoreLogic := preload("res://scripts/hub/arcade/arcade_core.gd")

const SCREEN := Vector2(640, 480)
const RIVET_ORIGIN := Vector2(20, 60)

var game_id: String = "stacker"
var interactive: bool = true
var state: String = "attract"
var game: RefCounted
var rng := RandomNumberGenerator.new()
var t: float = 0.0
var demo_restart: float = 0.0
var message: String = ""
var message_t: float = 0.0
var last_result: Dictionary = {}
var last_score: int = 0
var hold_move: Vector2 = Vector2.ZERO   # extra movement input (tests)
var coin_mode: bool = false             # in-world cabinet: games start from the coin slot
var focused: bool = false               # the player is standing at this cabinet
var _keys: Dictionary = {}              # keycode -> pressed
var _font: Font


static func create(p_game: String, p_interactive: bool, seed_value: int = 1) -> Control:
	var s: Control = (load("res://scripts/hub/arcade/arcade_screen.gd") as GDScript).new()
	s.set("game_id", p_game)
	s.set("interactive", p_interactive)
	(s.get("rng") as RandomNumberGenerator).seed = seed_value
	return s


func _ready() -> void:
	_font = ThemeDB.fallback_font
	custom_minimum_size = SCREEN
	size = SCREEN
	clip_contents = true
	focus_mode = Control.FOCUS_ALL if interactive else Control.FOCUS_NONE
	mouse_filter = Control.MOUSE_FILTER_STOP if interactive else Control.MOUSE_FILTER_IGNORE
	_new_logic()


func _new_logic() -> void:
	match game_id:
		"rivet": game = RivetLogic.new()
		"core": game = CoreLogic.new()
		_: game = StackerLogic.new()
	game.call("reset", rng.randi())


func is_over() -> bool:
	return bool(game.get("over"))


func score() -> int:
	return int(game.get("score"))


# ------------------------------------------------------------------ flow
## Pays and starts a game. Returns false if the player is broke.
func start_play() -> bool:
	if not ArcadeLogic.charge_play():
		flash("NOT ENOUGH CREDITS  (%d Cr per play)" % ArcadeLogic.PLAY_COST)
		play_refused.emit()
		return false
	_new_logic()
	state = "play"
	last_result = {}
	_keys.clear()
	flash("GO!")
	return true


func flash(text: String) -> void:
	message = text
	message_t = 1.6


## Back to the attract loop (idle cabinet).
func to_attract() -> void:
	state = "attract"
	_keys.clear()
	hold_move = Vector2.ZERO
	_new_logic()


## Ends a running game now (the player walked away): it is booked as is.
func force_finish() -> void:
	if state == "play":
		game.set("over", true)
		_finish()


## Forwarded key state from the cabinet (arrows / WASD held).
func set_key(keycode: int, pressed: bool) -> void:
	_keys[keycode] = pressed


## Space / Enter / click.
func action_pressed() -> void:
	match state:
		"attract", "over":
			if coin_mode:
				flash("INSERT COIN  (%d CREDITS)" % ArcadeLogic.PLAY_COST)
			elif interactive:
				start_play()
		"play":
			_game_action()


func _game_action() -> void:
	if game_id == "stacker":
		var ok := bool(game.call("drop"))
		if ok and bool(game.get("last_perfect")):
			flash("PERFECT!")
	elif game_id == "core":
		var hit := bool(game.call("press"))
		if hit and int(game.get("combo")) >= 2:
			flash("COMBO x%d" % int(game.call("multiplier")))


func move_input() -> Vector2:
	var v := hold_move
	if _keys.get(KEY_LEFT, false) or _keys.get(KEY_A, false):
		v.x -= 1
	if _keys.get(KEY_RIGHT, false) or _keys.get(KEY_D, false):
		v.x += 1
	if _keys.get(KEY_UP, false) or _keys.get(KEY_W, false):
		v.y -= 1
	if _keys.get(KEY_DOWN, false) or _keys.get(KEY_S, false):
		v.y += 1
	return v.limit_length(1.0)


## Advances the screen by dt (called from _process; tests call it directly).
func tick(dt: float) -> void:
	t += dt
	message_t = maxf(0.0, message_t - dt)
	match state:
		"play":
			game.call("step", dt, move_input())
			if is_over():
				_finish()
		"attract", "over":
			_tick_demo(dt)


func _tick_demo(dt: float) -> void:
	if state == "over":
		game.call("step", dt, Vector2.ZERO)  # let debris settle
		return
	if is_over():
		demo_restart += dt
		game.call("step", dt, Vector2.ZERO)
		if demo_restart > 1.5:
			demo_restart = 0.0
			_new_logic()
		return
	if game_id == "rivet":
		game.call("step", dt, game.call("bot_move", rng))
	else:
		game.call("step", dt, Vector2.ZERO)
		if bool(game.call("bot_wants_action", rng)):
			if game_id == "stacker":
				game.call("drop")
			else:
				game.call("press")


func _finish() -> void:
	state = "over"
	message_t = 0.0
	last_score = score()
	last_result = ArcadeLogic.record_result(game_id, last_score)
	finished.emit(last_score, last_result)


# ----------------------------------------------------------------- input
func _process(dt: float) -> void:
	if interactive and not is_visible_in_tree():
		return
	tick(dt)
	queue_redraw()


func _input(event: InputEvent) -> void:
	if not interactive or coin_mode or not is_visible_in_tree():
		return
	var k := event as InputEventKey
	if k:
		if k.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_A, KEY_D, KEY_W, KEY_S]:
			_keys[k.keycode] = k.pressed
			get_viewport().set_input_as_handled()
		elif k.pressed and not k.echo and (k.keycode == KEY_SPACE or k.keycode == KEY_ENTER or k.keycode == KEY_KP_ENTER):
			action_pressed()
			get_viewport().set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	if coin_mode:
		return
	var mb := event as InputEventMouseButton
	if mb and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		grab_focus()
		action_pressed()
		accept_event()


# --------------------------------------------------------------- drawing
func _text(pos: Vector2, s: String, fsize: int, col: Color, centered: bool = false) -> void:
	if centered:
		draw_string(_font, Vector2(0, pos.y) + Vector2(2, 2), s, HORIZONTAL_ALIGNMENT_CENTER, SCREEN.x, fsize, Color(0, 0, 0, 0.7))
		draw_string(_font, Vector2(0, pos.y), s, HORIZONTAL_ALIGNMENT_CENTER, SCREEN.x, fsize, col)
	else:
		draw_string(_font, pos + Vector2(2, 2), s, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, Color(0, 0, 0, 0.7))
		draw_string(_font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)


func _draw() -> void:
	if game == null or _font == null:
		return
	var accent := ArcadeLogic.game_color(game_id)
	draw_rect(Rect2(Vector2.ZERO, SCREEN), Color(0.02, 0.02, 0.05))
	# drifting background grid
	var gc := Color(accent.r, accent.g, accent.b, 0.07)
	var off := fmod(t * 20.0, 40.0)
	for i in 18:
		draw_line(Vector2(i * 40 - off, 0), Vector2(i * 40 - off, SCREEN.y), gc, 1.0)
	for j in 13:
		draw_line(Vector2(0, j * 40 + off), Vector2(SCREEN.x, j * 40 + off), gc, 1.0)

	match game_id:
		"rivet": _draw_rivet(accent)
		"core": _draw_core(accent)
		_: _draw_stacker(accent)

	# HUD
	_text(Vector2(16, 30), ArcadeLogic.game_title(game_id), 22, accent)
	_text(Vector2(470, 30), "SCORE %d" % score(), 22, Color.WHITE)

	if state == "attract":
		draw_rect(Rect2(Vector2.ZERO, SCREEN), Color(0, 0, 0, 0.45))
		var pulse := 0.6 + 0.4 * sin(t * 4.0)
		_text(Vector2(0, 190), ArcadeLogic.game_title(game_id), 54, accent, true)
		_text(Vector2(0, 240), "NEON NOOK ARCADE", 20, Color(0.7, 0.9, 1.0), true)
		if coin_mode:
			_text(Vector2(0, 320), "INSERT COIN", 34, Color(1, 1, 0.6, pulse), true)
			_text(Vector2(0, 360), "CLICK THE COIN SLOT OR PRESS ENTER" if focused else "%d CREDITS A PLAY" % ArcadeLogic.PLAY_COST, 18, Color(0.85, 0.9, 1.0, 0.8), true)
			_draw_mini_scores(accent)
		elif interactive:
			_text(Vector2(0, 320), "PRESS SPACE  -  %d CREDITS" % ArcadeLogic.PLAY_COST, 26, Color(1, 1, 1, pulse), true)
		else:
			_text(Vector2(0, 320), "INSERT COIN", 30, Color(1, 1, 0.6, pulse), true)
	elif state == "over":
		draw_rect(Rect2(Vector2.ZERO, SCREEN), Color(0, 0, 0, 0.6))
		_text(Vector2(0, 170), "GAME OVER", 56, HubUI.BAD, true)
		_text(Vector2(0, 225), "SCORE %d" % last_score, 34, Color.WHITE, true)
		_text(Vector2(0, 268), "+%d TICKETS" % int(last_result.get("tickets", 0)), 26, HubUI.ACCENT, true)
		var rank := int(last_result.get("rank", -1))
		if rank >= 0:
			var c := Color.from_hsv(fmod(t, 1.0), 0.6, 1.0)
			_text(Vector2(0, 306), "NEW HIGH SCORE  #%d" % (rank + 1), 26, c, true)
		var again := "INSERT COIN TO PLAY AGAIN    ESC: LEAVE" if coin_mode else "SPACE: PLAY AGAIN (%d Cr)    ESC: LEAVE" % ArcadeLogic.PLAY_COST
		_text(Vector2(0, 380), again, 20, Color(1, 1, 1, 0.6 + 0.4 * sin(t * 4.0)), true)

	if message_t > 0.0 and message != "":
		_text(Vector2(0, 110), message, 26, Color(1, 1, 0.5, minf(1.0, message_t * 2.0)), true)

	# scanlines + vignette frame
	for y in range(0, int(SCREEN.y), 4):
		draw_line(Vector2(0, y), Vector2(SCREEN.x, y), Color(0, 0, 0, 0.18), 1.0)
	draw_rect(Rect2(Vector2(2, 2), SCREEN - Vector2(4, 4)), Color(accent.r, accent.g, accent.b, 0.8), false, 3.0)


## Top three of the cabinet's table, shown under INSERT COIN.
func _draw_mini_scores(accent: Color) -> void:
	var tbl := ArcadeLogic.table(game_id)
	for i in mini(3, tbl.size()):
		var e: Dictionary = tbl[i]
		_text(Vector2(0, 405 + i * 22), "%d. %s  %d" % [i + 1, String(e["name"]), int(e["score"])], 17, accent.lightened(0.3) if i == 0 else Color(0.8, 0.8, 0.9, 0.85), true)


func _draw_stacker(accent: Color) -> void:
	var g: RefCounted = game
	var stack: Array = g.get("stack")
	var field_px := 400.0
	var ox := (SCREEN.x - field_px) / 2.0
	var unit := field_px / StackerLogic.FIELD_W
	var row_h := 22.0
	var base_y := SCREEN.y - 40.0
	var scroll := maxi(0, stack.size() - 14)
	draw_rect(Rect2(ox - 4, 50, field_px + 8, base_y - 50 + 4), Color(1, 1, 1, 0.03))
	draw_line(Vector2(ox - 4, base_y + 2), Vector2(ox + field_px + 4, base_y + 2), accent, 2.0)
	for i in stack.size():
		if i < scroll:
			continue
		var b: Vector2 = stack[i]
		var y := base_y - (i - scroll + 1) * row_h
		var c := Color.from_hsv(fmod(0.08 + i * 0.035, 1.0), 0.75, 0.95)
		draw_rect(Rect2(ox + b.x * unit, y, b.y * unit, row_h - 3), c)
		draw_rect(Rect2(ox + b.x * unit, y, b.y * unit, 4), c.lightened(0.4))
	if not is_over():
		var cy := base_y - (stack.size() - scroll + 1) * row_h
		var cc := Color.from_hsv(fmod(0.08 + stack.size() * 0.035, 1.0), 0.75, 1.0)
		var cx := float(g.get("cur_x"))
		var cw := float(g.get("cur_w"))
		draw_rect(Rect2(ox + cx * unit - 2, cy - 2, cw * unit + 4, row_h + 1), Color(cc.r, cc.g, cc.b, 0.3))
		draw_rect(Rect2(ox + cx * unit, cy, cw * unit, row_h - 3), cc)
	for d in g.get("debris") as Array:
		var dt := float(d["t"])
		var y := base_y - (int(d["row"]) - scroll + 1) * row_h + dt * dt * 400.0
		draw_rect(Rect2(ox + float(d["x"]) * unit, y, float(d["w"]) * unit, row_h - 3), Color(0.8, 0.3, 0.2, maxf(0.0, 1.0 - dt / 1.6)))
	_text(Vector2(16, 60), "HEIGHT %d" % stack.size(), 16, HubUI.DIM)


func _draw_rivet(accent: Color) -> void:
	var g: RefCounted = game
	var o := RIVET_ORIGIN
	draw_rect(Rect2(o, RivetLogic.ARENA), Color(0.05, 0.08, 0.06))
	draw_rect(Rect2(o, RivetLogic.ARENA), accent, false, 2.0)
	# timer bar
	var frac := float(g.get("time_left")) / RivetLogic.DURATION
	draw_rect(Rect2(o.x, 44, RivetLogic.ARENA.x * frac, 8), accent if frac > 0.25 else HubUI.BAD)
	_text(Vector2(250, 30), "%02d s" % int(ceil(float(g.get("time_left")))), 20, Color.WHITE)
	for r in g.get("rivets") as Array:
		var rp: Vector2 = o + (r as Vector2)
		var pulse := 1.0 + 0.2 * sin(t * 8.0 + rp.x)
		draw_circle(rp, RivetLogic.RIVET_R * 1.8 * pulse, Color(1, 0.8, 0.2, 0.15))
		draw_circle(rp, RivetLogic.RIVET_R, Color(1, 0.85, 0.3))
		draw_circle(rp, RivetLogic.RIVET_R * 0.45, Color(0.6, 0.45, 0.1))
	for d in g.get("drones") as Array:
		var dp: Vector2 = o + (d["pos"] as Vector2)
		draw_circle(dp, RivetLogic.DRONE_R * 1.6, Color(1, 0.2, 0.2, 0.12))
		draw_circle(dp, RivetLogic.DRONE_R * 0.8, Color(0.9, 0.2, 0.25))
		for k in 4:
			var a := t * 18.0 + k * PI / 2.0
			draw_line(dp, dp + Vector2.from_angle(a) * RivetLogic.DRONE_R * 1.3, Color(1, 0.6, 0.6, 0.8), 2.0)
		draw_circle(dp, 3.0, Color(1, 1, 0.6))
	var pp: Vector2 = o + (g.get("player") as Vector2)
	var f: Vector2 = g.get("facing")
	var pc := Color(0.4, 0.95, 1.0) if not bool(g.get("hit")) else HubUI.BAD
	if float(g.get("pickup_flash")) > 0.0:
		draw_circle(pp, RivetLogic.PLAYER_R * 2.2, Color(1, 0.9, 0.3, 0.35))
	draw_rect(Rect2(pp - Vector2(RivetLogic.PLAYER_R, RivetLogic.PLAYER_R), Vector2.ONE * RivetLogic.PLAYER_R * 2), pc)
	draw_rect(Rect2(pp - Vector2(RivetLogic.PLAYER_R, RivetLogic.PLAYER_R) * 0.6, Vector2.ONE * RivetLogic.PLAYER_R * 1.2), pc.darkened(0.5))
	draw_circle(pp + f * 6.0, 3.5, Color(1, 1, 1))


func _draw_core(accent: Color) -> void:
	var g: RefCounted = game
	var c := Vector2(320, 255)
	var r := 160.0
	var zc := float(g.get("zone_center"))
	var zh := float(g.get("zone_half"))
	var ang := float(g.get("angle"))
	var hitf := float(g.get("flash_hit"))
	var missf := float(g.get("flash_miss"))
	draw_circle(c, r + 18, Color(0.08, 0.04, 0.1))
	draw_arc(c, r, 0, TAU, 96, Color(0.3, 0.25, 0.35), 18.0)
	for i in 24:
		var a := i * TAU / 24.0
		draw_line(c + Vector2.from_angle(a) * (r - 30), c + Vector2.from_angle(a) * (r - 20), Color(1, 1, 1, 0.25), 2.0)
	draw_arc(c, r, zc - zh, zc + zh, 32, Color(0.3, 1.0, 0.45), 18.0)
	draw_arc(c, r + 14, zc - zh, zc + zh, 32, Color(0.3, 1.0, 0.45, 0.3), 6.0)
	var core_col := accent.lerp(Color(0.4, 1, 0.5), hitf / 0.3).lerp(HubUI.BAD, missf / 0.4)
	draw_circle(c, 46 + 6 * sin(t * 6.0), Color(core_col.r, core_col.g, core_col.b, 0.25))
	draw_circle(c, 34, core_col)
	var tip := c + Vector2.from_angle(ang) * (r + 8)
	draw_line(c, tip, Color(1, 1, 1), 4.0)
	draw_circle(tip, 6, Color(1, 1, 0.7))
	var mult := int(g.call("multiplier")) if int(g.get("combo")) > 0 else 0
	_text(Vector2(0, 262), "x%d" % mult if mult > 0 else "", 22, Color(0.05, 0.05, 0.08), true)
	for i in CoreLogic.START_LIVES:
		var alive := i < int(g.get("lives"))
		draw_circle(Vector2(30 + i * 30, 60), 10, HubUI.BAD if alive else Color(0.25, 0.2, 0.22))
	_text(Vector2(470, 60), "COMBO %d" % int(g.get("combo")), 16, HubUI.DIM)
