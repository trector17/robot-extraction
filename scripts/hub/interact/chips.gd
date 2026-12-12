class_name HubChips
extends RefCounted
## Physical casino chips. Builds stacks of 3D chips for an amount, using the
## fewest chips per denomination, so bets read at a glance on the felt.

const DENOMS: Array[int] = [1000, 500, 100, 25, 5, 1]
const COLORS := {
	1: Color(0.92, 0.92, 0.9), 5: Color(0.85, 0.15, 0.15), 25: Color(0.15, 0.6, 0.25),
	100: Color(0.08, 0.08, 0.1), 500: Color(0.5, 0.2, 0.7), 1000: Color(0.95, 0.75, 0.15),
}
const RADIUS := 0.022
const THICK := 0.0065

static var _mats: Dictionary = {}
static var _mesh: CylinderMesh
static var _stripe: CylinderMesh


## [500, 100, 100, 25, 1] for 726.
static func breakdown(amount: int) -> Array[int]:
	var out: Array[int] = []
	var left := maxi(0, amount)
	for d in DENOMS:
		while left >= d:
			out.append(d)
			left -= d
	return out


static func color_of(denom: int) -> Color:
	return COLORS.get(denom, Color.WHITE)


static func _mat(denom: int) -> StandardMaterial3D:
	if not _mats.has(denom):
		var m := StandardMaterial3D.new()
		m.albedo_color = color_of(denom)
		m.roughness = 0.45
		_mats[denom] = m
	return _mats[denom]


## One chip (a cylinder with a white edge stripe), centred on its base.
static func make_chip(denom: int, scale: float = 1.0) -> Node3D:
	if _mesh == null:
		_mesh = CylinderMesh.new()
		_mesh.top_radius = RADIUS
		_mesh.bottom_radius = RADIUS
		_mesh.height = THICK
		_mesh.radial_segments = 16
		_stripe = CylinderMesh.new()
		_stripe.top_radius = RADIUS * 0.62
		_stripe.bottom_radius = RADIUS * 0.62
		_stripe.height = THICK * 1.04
		_stripe.radial_segments = 16
	var root := Node3D.new()
	root.scale = Vector3.ONE * scale
	var body := MeshInstance3D.new()
	body.mesh = _mesh
	body.material_override = _mat(denom)
	body.position.y = THICK / 2
	root.add_child(body)
	var inner := MeshInstance3D.new()
	inner.mesh = _stripe
	inner.material_override = _mat(1 if denom != 1 else 5)
	inner.position.y = THICK / 2
	root.add_child(inner)
	root.set_meta("denom", denom)
	return root


## A neat stack (or a few side-by-side columns past 12 chips) for an amount.
## Returns the stack root; its meta "amount" holds the value.
static func build_stack(parent: Node3D, amount: int, pos: Vector3, scale: float = 1.0) -> Node3D:
	var stack := Node3D.new()
	stack.position = pos
	stack.set_meta("amount", amount)
	parent.add_child(stack)
	var chips := breakdown(amount)
	var per_col := 12
	for i in chips.size():
		var col := i / per_col
		var row := i % per_col
		var c := make_chip(chips[i], 1.0)
		c.position = Vector3(col * RADIUS * 2.1, row * THICK, 0) + Vector3(randf_range(-0.0015, 0.0015), 0, randf_range(-0.0015, 0.0015))
		stack.add_child(c)
	stack.scale = Vector3.ONE * scale
	return stack


## Chip value of a stack built by build_stack.
static func stack_amount(stack: Node3D) -> int:
	return int(stack.get_meta("amount", 0)) if stack else 0


## Slides a stack to a new local position (and optionally frees it after).
static func slide(stack: Node3D, to: Vector3, duration: float = 0.45, free_after: bool = false) -> Tween:
	var tw := stack.create_tween()
	tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(stack, "position", to, duration)
	if free_after:
		tw.tween_callback(stack.queue_free)
	return tw


## Drops a stack in from above with a little bounce.
static func drop_in(stack: Node3D, height: float = 0.25) -> void:
	var target := stack.position
	stack.position = target + Vector3(0, height, 0)
	var tw := stack.create_tween()
	tw.tween_property(stack, "position", target, 0.22).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
