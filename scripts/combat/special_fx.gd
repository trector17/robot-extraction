extends RefCounted
## Cheap visuals and sound cues for the weapon specials that step 2 of C30
## added: pierce (exit sparks), chain (arc flash), shred (metal shavings),
## emp (a crackling pulse that stays on a jammed bot). All static, safe
## headless. A global cap keeps a flurry of tick hits from piling up nodes,
## and nothing is drawn mid-screen on the player's own HUD: these are 3D
## effects on the bots.

const MAX_LIVE := 20

static var _live: int = 0


# ------------------------------------------------------------- sparks
## One-shot spray of tiny additive streaks at `pos` (shred shavings, pierce
## exits, chain landings). Returns the emitter or null when over the cap.
static func sparks(parent: Node, pos: Vector3, tint: Color, amount: int = 8, speed: float = 5.0, life: float = 0.32) -> CPUParticles3D:
	if parent == null or not parent.is_inside_tree() or _live >= MAX_LIVE:
		return null
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = amount
	p.lifetime = life
	var q := QuadMesh.new()
	q.size = Vector2(0.07, 0.07)
	p.mesh = q
	p.material_override = VfxKit.additive_mat(tint, VfxKit.soft_dot(), 4.0, BaseMaterial3D.BILLBOARD_PARTICLES)
	p.direction = Vector3.UP
	p.spread = 75.0
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -9.0, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	_track(p, life + 0.15)
	return p


## A small bright flash where a hit passes through or an arc lands.
static func flash(parent: Node, pos: Vector3, tint: Color, size: float = 0.7, time: float = 0.14) -> void:
	if parent == null or not parent.is_inside_tree() or _live >= MAX_LIVE:
		return
	var mi := VfxKit.flash_quad(parent, pos, tint, size, time)
	if mi != null:
		_track(mi, time + 0.05)


static func _track(n: Node, seconds: float) -> void:
	_live += 1
	n.get_tree().create_timer(seconds, false).timeout.connect(func() -> void:
		_live = maxi(0, _live - 1)
		if is_instance_valid(n):
			n.queue_free())


# ---------------------------------------------------------------- emp
const EMP_TINT := Color(0.45, 0.85, 1.0)


## EMP hit: a flash at the target's chest plus crackling sparks that ride on
## the bot for `jam_time` s, so you can see who is jammed. Re-uses the same
## emitter when the bot is hit again.
static func emp_pulse(target: Robot, jam_time: float) -> void:
	if target == null or not target.is_inside_tree():
		return
	flash(target.get_parent(), target.chest_point(), EMP_TINT, 1.4, 0.2)
	var node := target.get_node_or_null("EmpSparks") as CPUParticles3D
	if node == null:
		node = CPUParticles3D.new()
		node.name = "EmpSparks"
		node.amount = 10
		node.lifetime = 0.28
		var q := QuadMesh.new()
		q.size = Vector2(0.06, 0.06)
		node.mesh = q
		node.material_override = VfxKit.additive_mat(EMP_TINT, VfxKit.soft_dot(), 5.0, BaseMaterial3D.BILLBOARD_PARTICLES)
		node.direction = Vector3.UP
		node.spread = 180.0
		node.initial_velocity_min = 1.0
		node.initial_velocity_max = 3.5
		node.gravity = Vector3.ZERO
		node.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		node.emission_sphere_radius = 0.55
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		target.add_child(node)
	node.position = Vector3(0, target.chest_height, 0)
	node.emitting = true
	var tw := node.create_tween()
	tw.tween_interval(jam_time)
	tw.tween_callback(func() -> void:
		if is_instance_valid(node):
			node.queue_free())


# -------------------------------------------------------------- sound
## Positional cue for a special landing; SoundKit throttles repeats.
static func cue(where: Variant, sound: String, volume_db: float = -4.0, gap: float = 0.25) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var sk := tree.root.get_node_or_null("SoundKit")
	if sk:
		sk.call("cue_at", sound, where, volume_db, 40.0, gap)
