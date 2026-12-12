class_name DamageNumber
extends Label3D
## Floating damage readout at an impact point. Rises, pops when more damage
## is merged into it (rapid fire aggregation) and fades out.

const RISE_SPEED := 1.6
const LIFETIME := 0.9
const FADE_START := 0.45
const POP_SCALE := 1.45
const MERGE_WINDOW := 0.15   # seconds (real time) to merge hits on one target

var total: float = 0.0
var target_id: int = 0
var last_merge_msec: int = 0
var _age: float = 0.0
var _pop: float = 0.0
var _base_color: Color = Color.WHITE
var _suffix: String = ""


func setup(amount: float, color: Color, target: Object, suffix: String = "") -> void:
	billboard = BaseMaterial3D.BILLBOARD_ENABLED
	no_depth_test = true
	fixed_size = true
	pixel_size = 0.0009
	font_size = 44
	outline_size = 10
	outline_modulate = Color(0, 0, 0, 0.9)
	render_priority = 10
	outline_render_priority = 9
	_base_color = color
	modulate = color
	target_id = target.get_instance_id() if target else 0
	_suffix = suffix
	add_to_group("damage_numbers")
	add(amount, suffix)


func can_merge(target: Object) -> bool:
	return target != null and target.get_instance_id() == target_id \
		and Time.get_ticks_msec() - last_merge_msec <= int(MERGE_WINDOW * 1000.0) \
		and _age < FADE_START


func add(amount: float, suffix: String = "") -> void:
	total += amount
	if suffix != "":
		_suffix = suffix
	last_merge_msec = Time.get_ticks_msec()
	text = "%d%s" % [maxi(1, roundi(total)), _suffix]
	_pop = 1.0
	_age = minf(_age, 0.1)


func set_color(c: Color) -> void:
	_base_color = c


func _process(delta: float) -> void:
	_age += delta
	_pop = maxf(0.0, _pop - delta * 6.0)
	position.y += RISE_SPEED * delta * (1.0 - _age / LIFETIME)
	var s := 1.0 + (POP_SCALE - 1.0) * _pop
	scale = Vector3(s, s, s)
	var a := 1.0
	if _age > FADE_START:
		a = clampf(1.0 - (_age - FADE_START) / (LIFETIME - FADE_START), 0.0, 1.0)
	modulate = Color(_base_color, a)
	outline_modulate = Color(0, 0, 0, 0.9 * a)
	if _age >= LIFETIME:
		queue_free()
