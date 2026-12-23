class_name BossBar
extends Control
## HUD boss bar (C32), top centre under the raid clock. Self-contained: the
## HUD adds it with one line ("# C32:" in scripts/ui/hud.gd) and it finds
## the nearest engaged boss on its own (enemies with meta "boss" that carry
## a BossFight node, see scripts/combat/boss_fight.gd).
##   line 1: boss name, current phase tag, total HP numbers
##   line 2: total HP bar (with a trailing "recent damage" chip)
##   line 3: one pip per fitted part (L ARM, R ARM, LOCOMOTION, ...) coloured
##           by that part's health, crossed out once destroyed
## While the signature move winds up it flashes "LOCKDOWN SLAM: MOVE!". It
## stays up a few seconds after the boss falls ("DOWN") then hides.

const W := 640.0
const H := 92.0
const SCAN_EVERY := 0.4
const SCAN_IDLE := 0.1   # looking for a boss while none is shown
const DOWN_SHOW := 3.0
const C_GOLD := Color(1.0, 0.75, 0.15)
const C_RED := Color(1.0, 0.22, 0.15)
const C_DIM := Color(0.42, 0.42, 0.45)
const TAGS := {"chassis": "CHASSIS", "head": "HEAD", "legs": "LOCOMOTION", "weapon_l": "L ARM", "weapon_r": "R ARM", "core": "CORE", "chip": "CHIP"}
const PHASE_COLORS := {"guard": Color(0.55, 0.95, 1.0), "enraged": Color(1.0, 0.35, 0.9), "anchored": Color(1.0, 0.8, 0.3), "exposed": Color(1.0, 0.5, 0.2)}

var player: Node
var boss: Robot
var fight: BossFight
var shown_ratio: float = 1.0     # trailing chip
var _scan_t: float = 0.0
var _down_t: float = -1.0   # < 0: not counting down
var _font: Font
## What the last draw showed; see _state_key().
var _drawn_key: Array = []
var _was_timed := false


static func create(p: Node) -> BossBar:
	var w := BossBar.new()
	w.player = p
	w.name = "BossBar"
	return w


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	offset_left = -W * 0.5
	offset_right = W * 0.5
	offset_top = CompassStrip.TOP
	offset_bottom = CompassStrip.TOP + H
	visible = false


## The boss the bar is showing (null when hidden). Tests read this.
func current() -> Robot:
	return boss if visible else null


func _process(delta: float) -> void:
	_scan_t -= delta
	if boss != null and (not is_instance_valid(boss) or not boss.is_inside_tree()):
		boss = null
		fight = null
	if boss != null and boss.dead:
		if _down_t < 0.0:
			_down_t = DOWN_SHOW
		_down_t -= delta
		if _down_t <= 0.0:
			boss = null
			fight = null
			_down_t = -1.0
	# No boss shown: look ten times a second (a few dozen has_meta checks) so
	# the bar still pops up within a few frames of a fight starting;
	# otherwise re-pick now and then.
	if _scan_t <= 0.0 and (boss == null or not boss.dead):
		_scan_t = SCAN_IDLE if boss == null else SCAN_EVERY
		_pick()
	visible = boss != null and (boss.dead or (fight != null and fight.engaged()))
	if not visible:
		return
	var top := CompassStrip.stack_top(get_parent())  # C105: under the compass strip (and the raid clock panel)
	if absf(offset_top - top) > 0.5:
		offset_top = top
		offset_bottom = top + H
	var ratio := fight.hp_ratio() if fight else 0.0
	shown_ratio = ratio if ratio > shown_ratio else move_toward(shown_ratio, ratio, delta * 0.35)
	# Any hit, phase change, shield tick or slam wind-up shows the same frame;
	# a quiet bar (boss between attacks) is not rebuilt.
	var key := _state_key()
	var timed := fight != null and (fight.winding_up() or fight.phase_flash > 0.0)
	# One more redraw on the frame a timed cue ends, so its last frame is cleared.
	if key != _drawn_key or timed or _was_timed:
		_drawn_key = key
		queue_redraw()
	_was_timed = timed


## Everything _draw() reads except the timed pulses (slam border, phase chip
## flash), which _process handles by redrawing every frame while they run.
func _state_key() -> Array:
	var key: Array = [boss.get_instance_id(), boss.dead, snappedf(shown_ratio, 0.001), offset_top]
	for s in boss.parts:  # exact hp: it only changes when something hits the boss
		var p: Dictionary = boss.parts[s]
		key.append(s)
		key.append(float(p["hp"]))
		key.append(bool(p["destroyed"]))
	if fight != null:
		key.append(fight.phase)
		key.append(fight.shield_hp > 0.0)
		key.append(snappedf(fight.shield_ratio(), 0.001) if fight.shield_hp > 0.0 else 0.0)
		key.append(fight.winding_up())
	return key


## Nearest engaged boss to the player.
func _pick() -> void:
	var best: Robot = null
	var best_d := INF
	var from := (player as Node3D).global_position if player is Node3D and is_instance_valid(player) else Vector3.ZERO
	for n in get_tree().get_nodes_in_group("enemies"):
		var r := n as Robot
		if r == null or r.dead or not r.has_meta("boss"):
			continue
		var f := BossFight.of(r)
		if f == null or not f.engaged():
			continue
		var d := r.global_position.distance_to(from)
		if d < best_d:
			best_d = d
			best = r
	if best != boss:
		boss = best
		fight = BossFight.of(best) if best else null
		shown_ratio = fight.hp_ratio() if fight else 1.0
		_down_t = -1.0


func _draw() -> void:
	if boss == null or not is_instance_valid(boss) or _font == null:
		return
	var t := Time.get_ticks_msec() / 1000.0
	var down := boss.dead
	var winding := fight != null and fight.winding_up()
	var border := C_RED.lerp(Color.WHITE, 0.4 * (0.5 + 0.5 * sin(t * 18.0))) if winding else C_GOLD
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.03, 0.03, 0.04, 0.78)
	bg.border_color = Color(border, 0.9)
	bg.set_border_width_all(2)
	bg.border_width_top = 3
	bg.set_corner_radius_all(6)
	draw_style_box(bg, Rect2(Vector2.ZERO, Vector2(W, H)))

	# Line 1: skull pip + name, phase, numbers
	var hp := 0.0
	var mx := 0.0
	for s in boss.parts:
		hp += maxf(0.0, float(boss.parts[s]["hp"]))
		mx += float(boss.parts[s]["max_hp"])
	_text(Vector2(14, 24), "BOSS", 13, Color(C_GOLD, 0.75))
	_text(Vector2(54, 26), boss.display_name.to_upper(), 20, C_GOLD)
	var right := "DOWN" if down else "%d / %d" % [int(ceil(hp)), int(mx)]
	_text(Vector2(W - 14 - _w(right, 16), 25), right, 16, C_RED if down else Color(1, 1, 1, 0.9))
	if fight != null and fight.has_signature() and not down:
		var pc: Color = PHASE_COLORS.get(fight.phase, Color.WHITE)
		var ptxt := fight.phase_name()
		if fight.phase_flash > 0.0 and int(fight.phase_flash * 8.0) % 2 == 0:
			pc = Color.WHITE
		var px := W - 14 - _w(right, 16) - 18 - _w(ptxt, 13)
		var pr := Rect2(Vector2(px - 6, 10), Vector2(_w(ptxt, 13) + 12, 20))
		var pb := StyleBoxFlat.new()
		pb.bg_color = Color(pc, 0.18)
		pb.border_color = pc
		pb.set_border_width_all(1)
		pb.set_corner_radius_all(3)
		draw_style_box(pb, pr)
		_text(Vector2(px, 25), ptxt, 13, pc)

	# Line 2: total HP bar with trailing chip
	var bar := Rect2(Vector2(14, 36), Vector2(W - 28, 16))
	draw_rect(bar, Color(0, 0, 0, 0.6))
	var ratio := 0.0 if down else (hp / maxf(1.0, mx))
	var chip := clampf(shown_ratio, ratio, 1.0)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * chip, bar.size.y)), Color(1.0, 0.95, 0.8, 0.75))
	var fill_c := C_RED.lerp(Color(1.0, 0.55, 0.1), ratio)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), fill_c)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, 4)), Color(1, 1, 1, 0.22))
	for i in range(1, 4):  # quarter ticks
		var x := bar.position.x + bar.size.x * i / 4.0
		draw_line(Vector2(x, bar.position.y), Vector2(x, bar.end.y), Color(0, 0, 0, 0.55), 2.0)
	draw_rect(bar, Color(1, 1, 1, 0.25), false, 1.0)
	if fight != null and fight.shield_hp > 0.0 and not down:  # boss energy shield (EnemyScaling)
		var sr := clampf(fight.shield_ratio(), 0.0, 1.0)
		draw_rect(Rect2(bar.position + Vector2(0, bar.size.y - 6), Vector2(bar.size.x * sr, 6)), Color(0.35, 0.85, 1.0, 0.95))
		var stxt := "SHIELD"
		_text(Vector2(bar.position.x + 4, bar.position.y + 13), stxt, 12, Color(0.85, 0.97, 1.0, 0.95))

	# Line 3: part pips
	var slots: Array = []
	for s in PartDB.SLOTS:
		if boss.parts.has(s):
			slots.append(s)
	var gap := 6.0
	var pw := (W - 28 - gap * (slots.size() - 1)) / maxf(1.0, float(slots.size()))
	for i in slots.size():
		var s := String(slots[i])
		var p: Dictionary = boss.parts[s]
		var r := Rect2(Vector2(14 + i * (pw + gap), 60), Vector2(pw, 22))
		var pr2 := clampf(float(p["hp"]) / maxf(1.0, float(p["max_hp"])), 0.0, 1.0)
		var dead_part := bool(p["destroyed"])
		var pc2 := C_DIM if dead_part else Color(1.0, 0.25, 0.2).lerp(Color(0.35, 1.0, 0.45), pr2)
		draw_rect(r, Color(0, 0, 0, 0.55))
		if not dead_part:
			draw_rect(Rect2(r.position + Vector2(0, r.size.y - 4), Vector2(r.size.x * pr2, 4)), pc2)
		draw_rect(r, Color(pc2, 0.8), false, 1.0)
		var tag := String(TAGS.get(s, s.to_upper()))
		_text(Vector2(r.position.x + (r.size.x - _w(tag, 13)) * 0.5, r.position.y + 15), tag, 13, pc2)
		if dead_part:
			draw_line(r.position + Vector2(4, 4), r.end - Vector2(4, 4), Color(C_RED, 0.8), 2.0)
			draw_line(Vector2(r.position.x + 4, r.end.y - 4), Vector2(r.end.x - 4, r.position.y + 4), Color(C_RED, 0.8), 2.0)

	# Telegraph callout under the bar
	if winding:
		var msg := "LOCKDOWN SLAM: GET OUT OF THE RED CIRCLE!"
		var a := 0.8 + 0.2 * sin(t * 20.0)
		var mw := _w(msg, 22)
		var mr := Rect2(Vector2((W - mw) * 0.5 - 12, H + 6), Vector2(mw + 24, 32))
		var mb := StyleBoxFlat.new()
		mb.bg_color = Color(0.35, 0.03, 0.02, 0.8 * a)
		mb.border_color = Color(C_RED, a)
		mb.set_border_width_all(2)
		mb.set_corner_radius_all(4)
		draw_style_box(mb, mr)
		_text(Vector2((W - mw) * 0.5, H + 30), msg, 22, Color(1.0, 0.85, 0.7, a))


func _w(s: String, size: int) -> float:
	return _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


func _text(pos: Vector2, s: String, size: int, c: Color) -> void:
	draw_string_outline(_font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, Color(0, 0, 0, 0.85 * c.a))
	draw_string(_font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, c)
