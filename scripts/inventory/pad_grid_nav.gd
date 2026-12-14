class_name PadGridNav
extends RefCounted
## C34: gamepad control of the item grids in the Tab inventory (cargo bag /
## stash and a chassis hold) and the loot window (loot, bag, hold).
##
##   D-pad / left stick  move the cursor one cell (or past the item under it);
##                       stepping off the left / right edge jumps to the next
##                       grid on that side
##   LB / RB             previous / next grid
##   A                   pick up / put down (same as a mouse click)
##   X                   quick move (same as a right-click: send it across,
##                       wear a part, mount a mod, take it out of a hold)
##   Y                   rotate the held item; with nothing held, open or
##                       close a chassis hold (same as a double-click)
##   View                the screen's extra action (take all / drop)
##   R3 / L3             C85: sort / auto-pack (inventory); best value /
##                       pack the bag (loot window)
##   B                   cancel the held item, then close the hold, then
##                       close the window
## Menu / Start is left alone (pause menu).
##
## The owner calls handle(event) from its _input (before any GUI control can
## eat A / the D-pad) and process(delta) every frame for held-direction
## repeat. Mouse users never notice it: the cursor only shows once a pad
## button or stick is used, and moving the mouse hides it again.

const PadInputScript := preload("res://scripts/input/pad_input.gd")

const STICK_ON := 0.55
const STICK_OFF := 0.35
const REPEAT_FIRST := 0.36
const REPEAT_NEXT := 0.11

## () -> Array of GridView controls that can take the cursor right now.
var grids_fn: Callable
## () -> void : B with nothing held (screen decides: close hold, then window).
var on_back: Callable
## () -> bool : true while the screen holds an item (A places, B cancels).
var is_holding_fn: Callable
## () -> void : rotate the held item.
var on_rotate: Callable
## (grid, cell, key) -> void : View. Optional.
var on_extra: Callable
## () -> void : R3 (right stick click). Optional (C85 sort / best value).
var on_sort: Callable
## () -> void : L3 (left stick click). Optional (C85 auto-pack).
var on_pack: Callable

var grid: Control = null
var cell: Vector2i = Vector2i.ZERO
var _dir: Vector2i = Vector2i.ZERO
var _repeat: float = 0.0
var _stick_dir: Vector2i = Vector2i.ZERO


## Returns true when the event was a pad input this helper used (the caller
## then marks it handled).
func handle(event: InputEvent) -> bool:
	if event is InputEventJoypadMotion:
		var m := event as InputEventJoypadMotion
		if m.axis != JOY_AXIS_LEFT_X and m.axis != JOY_AXIS_LEFT_Y:
			return false
		var v := Vector2(Input.get_joy_axis(m.device, JOY_AXIS_LEFT_X), Input.get_joy_axis(m.device, JOY_AXIS_LEFT_Y))
		var d := Vector2i.ZERO
		if v.length() >= STICK_ON:
			d = Vector2i(int(signf(v.x)), 0) if absf(v.x) >= absf(v.y) else Vector2i(0, int(signf(v.y)))
		elif v.length() > STICK_OFF and _stick_dir != Vector2i.ZERO:
			d = _stick_dir
		if d != _stick_dir:
			_stick_dir = d
			if d != Vector2i.ZERO:
				PadInputScript.note_event(event)
				press_dir(d)
			elif _dir != Vector2i.ZERO:
				_dir = Vector2i.ZERO
		return true
	if not (event is InputEventJoypadButton):
		return false
	var b := event as InputEventJoypadButton
	if b.button_index == JOY_BUTTON_START or b.button_index == JOY_BUTTON_GUIDE:
		return false
	var dir := _button_dir(b.button_index)
	if not b.pressed:
		if dir != Vector2i.ZERO and dir == _dir:
			_dir = Vector2i.ZERO
		return true
	PadInputScript.note_event(event)
	if dir != Vector2i.ZERO:
		press_dir(dir)
		return true
	match b.button_index:
		JOY_BUTTON_A:
			click()
		JOY_BUTTON_X:
			quick()
		JOY_BUTTON_Y:
			alt()
		JOY_BUTTON_B:
			back()
		JOY_BUTTON_LEFT_SHOULDER:
			switch_grid(-1)
		JOY_BUTTON_RIGHT_SHOULDER:
			switch_grid(1)
		JOY_BUTTON_BACK:
			if on_extra.is_valid() and _ensure():
				on_extra.call(grid, cell, key())
		JOY_BUTTON_RIGHT_STICK:
			if on_sort.is_valid():
				on_sort.call()
		JOY_BUTTON_LEFT_STICK:
			if on_pack.is_valid():
				on_pack.call()
		_:
			return true
	return true


## Held-direction repeat (D-pad or stick).
func process(delta: float) -> void:
	if _dir == Vector2i.ZERO:
		return
	_repeat -= delta
	if _repeat <= 0.0:
		_repeat = REPEAT_NEXT
		move(_dir)


func press_dir(d: Vector2i) -> void:
	_dir = d
	_repeat = REPEAT_FIRST
	move(d)


static func _button_dir(b: int) -> Vector2i:
	match b:
		JOY_BUTTON_DPAD_UP: return Vector2i(0, -1)
		JOY_BUTTON_DPAD_DOWN: return Vector2i(0, 1)
		JOY_BUTTON_DPAD_LEFT: return Vector2i(-1, 0)
		JOY_BUTTON_DPAD_RIGHT: return Vector2i(1, 0)
	return Vector2i.ZERO


# ------------------------------------------------------------------ cursor
func grids() -> Array:
	var out: Array = []
	if grids_fn.is_valid():
		for g in grids_fn.call():
			if g != null and is_instance_valid(g) and (g as Control).is_visible_in_tree() and g.get("bag") != null:
				out.append(g)
	# Left to right on screen, so the D-pad crosses edges the way it looks.
	out.sort_custom(func(a: Control, b: Control) -> bool: return a.get_global_rect().get_center().x < b.get_global_rect().get_center().x)
	return out


## Makes sure the cursor sits on a live grid (first use, a grid closed, the
## bag shrank). Returns false when there is no grid at all.
func _ensure() -> bool:
	var gs := grids()
	if gs.is_empty():
		grid = null
		return false
	if grid == null or not gs.has(grid):
		var first: Control = gs[0]
		for g in gs:
			if bool(g.get_meta("pad_default", false)):
				first = g
		_set_grid(first, Vector2i.ZERO)
	elif not grid.in_grid(cell):
		_set_grid(grid, cell.clamp(Vector2i.ZERO, _dims(grid) - Vector2i.ONE))
	elif grid.pad_cursor != cell:
		grid.set_pad_cursor(cell)
	return true


func _dims(g: Control) -> Vector2i:
	var b: GridBag = g.get("bag")
	return Vector2i(b.width, b.height)


func _set_grid(g: Control, c: Vector2i) -> void:
	if grid != null and is_instance_valid(grid) and grid != g:
		grid.set_pad_cursor(Vector2i(-1, -1))
	grid = g
	cell = c.clamp(Vector2i.ZERO, _dims(g) - Vector2i.ONE)
	grid.set_pad_cursor(cell)
	_scroll_into_view()


func key() -> String:
	return grid.bag.key_at(cell) if grid != null and grid.in_grid(cell) else ""


func move(d: Vector2i) -> void:
	if not _ensure():
		return
	if grid.pad_cursor == Vector2i(-1, -1):
		grid.set_pad_cursor(cell)  # first press after the mouse: just show it
		return
	var holding := _holding()
	var from_key := "" if holding else key()
	var c := cell
	var dims := _dims(grid)
	while true:
		c += d
		if c.x < 0 or c.x >= dims.x:
			if _cross(d.x, c.y):
				return
			c.x = clampi(c.x, 0, dims.x - 1)
			break
		if c.y < 0 or c.y >= dims.y:
			c.y = clampi(c.y, 0, dims.y - 1)
			break
		# Skip the rest of a multi-cell item so one press reaches the next thing.
		if from_key == "" or grid.bag.key_at(c) != from_key:
			break
	if grid.bag.key_at(c) == from_key and from_key != "":
		return  # the item reaches the edge: stay put
	cell = c
	grid.set_pad_cursor(cell)
	_scroll_into_view()


## Off the left / right edge: the neighbouring grid on that side, same row
## (as far as it goes). False when there is none.
func _cross(dx: int, row: int) -> bool:
	var gs := grids()
	var i := gs.find(grid)
	var j := i + (1 if dx > 0 else -1)
	if i < 0 or j < 0 or j >= gs.size():
		return false
	var g: Control = gs[j]
	var dims := _dims(g)
	_set_grid(g, Vector2i(0 if dx > 0 else dims.x - 1, mini(row, dims.y - 1)))
	return true


func switch_grid(step: int) -> void:
	if not _ensure():
		return
	var gs := grids()
	if gs.size() < 2:
		return
	var g: Control = gs[posmod(gs.find(grid) + step, gs.size())]
	_set_grid(g, Vector2i(0, mini(cell.y, _dims(g).y - 1)))


func _scroll_into_view() -> void:
	var sc := grid.get_parent() as ScrollContainer
	if sc == null:
		return
	var px: int = grid.cell_px
	# Content-space top of the cell. Not grid.position.y: the ScrollContainer
	# already moves its child up by the scroll offset, so adding that would
	# count the scroll twice (and it is stale until the next sort anyway).
	var top := cell.y * px
	if top < sc.scroll_vertical:
		sc.scroll_vertical = int(top)
	elif top + px > sc.scroll_vertical + sc.size.y:
		sc.scroll_vertical = int(top + px - sc.size.y)


func _holding() -> bool:
	return is_holding_fn.is_valid() and bool(is_holding_fn.call())


# ----------------------------------------------------------------- actions
func click() -> void:
	if _ensure():
		grid.cell_clicked.emit(cell, key())
		_ensure()


func quick() -> void:
	if _ensure():
		grid.cell_right_clicked.emit(cell, key())
		_ensure()


func alt() -> void:
	if _holding():
		if on_rotate.is_valid():
			on_rotate.call()
		return
	if _ensure() and key() != "" and not grid.cell_double_clicked.get_connections().is_empty():
		grid.cell_double_clicked.emit(cell, key())
		_ensure()


func back() -> void:
	if _holding():
		# A right-click with something held cancels it on every grid.
		if _ensure():
			grid.cell_right_clicked.emit(cell, key())
		return
	if on_back.is_valid():
		on_back.call()


## Pad help line for the screen's hint label.
static func hint(extra: String = "") -> String:
	var t := "Pad: D-pad / LS move · A pick up / put down · X quick move · Y rotate (or open a chassis hold) · LB / RB switch grid · B back"
	return t + (" · " + extra if extra != "" else "")
