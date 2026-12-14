class_name UiMotion
extends RefCounted
## Shared UI motion (C106): small tweens that make menus feel physical.
##
##   Buttons    every Button grows a little on hover / focus and dips on
##              press (SoundKit hooks each one as it enters the tree, next to
##              its hover / click sounds, so no screen needs code for it).
##   Panels     UiMotion.open(panel) fades and settles a window in, with the
##              "ui_open" whoosh; UiMotion.close(panel, done) plays "ui_close",
##              fades it out, then calls `done` (usually queue_free / hide).
##              Used by the pause menu, hub panels (vendors, terminals,
##              casino, arcade), the run HUD's inventory and loot windows and
##              the mech bay's stash grid and salvage bay.
##   Tabs       a tab page fades in when its TabContainer switches to it.
##
## Settings > Accessibility > "Reduce motion" sets UiMotion.reduced: nothing
## scales or slides, windows appear and vanish at once (sounds still play).
## Headless runs (tests, CI) also skip the tweens so callbacks run on the
## same frame as before; `force` turns them back on for the C106 test.
## A Control with meta "no_motion" is left alone.

const HOVER_SCALE := 1.04
const PRESS_SCALE := 0.94
const HOVER_TIME := 0.08
const PRESS_TIME := 0.05
const OPEN_TIME := 0.16
const CLOSE_TIME := 0.10
const OPEN_FROM_SCALE := 0.96
const TAB_TIME := 0.12
const _HOOKED := "_ui_motion_hooked"
const _TWEEN := "_ui_motion_tween"
const _CLOSING := "_ui_motion_closing"
const _PMODE := "_ui_motion_pmode"

## Settings "reduce_motion" (Accessibility).
static var reduced: bool = false
## Run the tweens even headless (tests).
static var force: bool = false
## Tweens started so far (tests read it; motion off starts none).
static var started: int = 0


## True when tweens should run at all.
static func animates() -> bool:
	if reduced:
		return false
	return force or DisplayServer.get_name() != "headless"


static func _skip(c: Control) -> bool:
	return c == null or not is_instance_valid(c) or c.has_meta("no_motion") or not c.is_inside_tree()


static func _kill(c: Control) -> void:
	if not c.has_meta(_TWEEN):
		return
	var t: Variant = c.get_meta(_TWEEN)
	if t is Tween and (t as Tween).is_valid():
		(t as Tween).kill()


## A tween owned by the SceneTree (not the node), so it still runs while the
## node is disabled for input and while the game is paused.
static func _tween(c: Control) -> Tween:
	_kill(c)
	var t := c.get_tree().create_tween()
	t.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	t.set_parallel(true)
	c.set_meta(_TWEEN, t)
	started += 1
	return t


static func _center_pivot(c: Control) -> void:
	c.pivot_offset = c.size * 0.5


# ------------------------------------------------------------ buttons
## Wires hover / focus / press motion onto a button (idempotent). Check
## boxes and toggles in a settings list stay still: only push buttons move.
static func hook_button(b: BaseButton) -> void:
	if b == null or b.has_meta(_HOOKED) or not b is Button or b is CheckBox or b is CheckButton:
		return
	b.set_meta(_HOOKED, true)
	b.mouse_entered.connect(hover.bind(b, true))
	b.mouse_exited.connect(hover.bind(b, false))
	b.focus_entered.connect(hover.bind(b, true))
	b.focus_exited.connect(hover.bind(b, false))
	b.button_down.connect(press.bind(b, true))
	b.button_up.connect(press.bind(b, false))


static func hover(c: Control, on: bool) -> void:
	if _skip(c):
		return
	if c is BaseButton and (c as BaseButton).disabled:
		on = false
	var target := Vector2.ONE * (HOVER_SCALE if on else 1.0)
	if not animates():
		c.scale = Vector2.ONE
		return
	_center_pivot(c)
	_tween(c).tween_property(c, "scale", target, HOVER_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


static func press(c: Control, down: bool) -> void:
	if _skip(c):
		return
	if not animates():
		c.scale = Vector2.ONE
		return
	_center_pivot(c)
	var hovered := c.get_global_rect().has_point(c.get_global_mouse_position())
	var target := Vector2.ONE * (PRESS_SCALE if down else (HOVER_SCALE if hovered else 1.0))
	_tween(c).tween_property(c, "scale", target, PRESS_TIME if down else HOVER_TIME * 1.5) \
		.set_trans(Tween.TRANS_BACK if not down else Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


# ------------------------------------------------------------ panels
## A window appears: whoosh, then fade in from a slightly smaller scale.
## `sound` false for a window that already makes its own sound.
static func open(c: Control, sound: bool = true) -> void:
	if c == null or not is_instance_valid(c):
		return
	_kill(c)
	_unclose(c)   # reopened mid-fade: the close is cancelled below
	if sound:
		_ui_sound("open")
	if _skip(c) or not animates():
		c.modulate.a = 1.0
		c.scale = Vector2.ONE
		return
	_center_pivot(c)
	c.modulate.a = 0.0
	c.scale = Vector2.ONE * OPEN_FROM_SCALE
	var t := _tween(c)
	t.tween_callback(_center_pivot.bind(c))   # again once containers laid it out
	t.tween_property(c, "modulate:a", 1.0, OPEN_TIME).set_ease(Tween.EASE_OUT)
	t.tween_property(c, "scale", Vector2.ONE, OPEN_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## A window goes away: "ui_close", a short fade, then `done` runs. With
## motion off `done` runs at once. Input to the closing window is blocked.
static func close(c: Control, done: Callable = Callable(), sound: bool = true) -> void:
	if c == null or not is_instance_valid(c) or c.has_meta(_CLOSING):
		return
	if sound:
		_ui_sound("close")
	if _skip(c) or not animates():
		if done.is_valid():
			done.call()
		return
	c.set_meta(_CLOSING, true)
	_block_input(c)
	_center_pivot(c)
	var t := _tween(c)
	t.tween_property(c, "modulate:a", 0.0, CLOSE_TIME).set_ease(Tween.EASE_IN)
	t.tween_property(c, "scale", Vector2.ONE * OPEN_FROM_SCALE, CLOSE_TIME).set_ease(Tween.EASE_IN)
	t.chain().tween_callback(func() -> void:
		if is_instance_valid(c):
			_unclose(c)
			c.modulate.a = 1.0
			c.scale = Vector2.ONE
		if done.is_valid():
			done.call())


## Fades a page in (tab switch, page change inside a window). No sound.
static func reveal(c: Control) -> void:
	if _skip(c) or not animates() or c.has_meta(_CLOSING):
		if c != null and is_instance_valid(c):
			c.modulate.a = 1.0
		return
	c.modulate.a = 0.35
	_tween(c).tween_property(c, "modulate:a", 1.0, TAB_TIME)


static func is_closing(c: Control) -> bool:
	return c != null and is_instance_valid(c) and c.has_meta(_CLOSING)


## A disabled node gets no _input / _gui_input, so a click during the fade
## can't press a button in a window that is already going away.
static func _block_input(c: Control) -> void:
	c.set_meta(_PMODE, c.process_mode)
	c.process_mode = Node.PROCESS_MODE_DISABLED


static func _unclose(c: Control) -> void:
	if c.has_meta(_PMODE):
		c.process_mode = c.get_meta(_PMODE)
		c.remove_meta(_PMODE)
	c.remove_meta(_CLOSING)


static func _ui_sound(kind: String) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var sk: Node = tree.root.get_node_or_null("SoundKit") if tree else null
	if sk != null and sk.has_method("ui"):
		sk.call("ui", kind)
