class_name LockedCrate
extends Node3D
## A heavy locked crate lying in the world. The player hauls it out to put
## it in the Vault (opened later at base with a cracking tool). Hold [E]
## for PICKUP_TIME to lift it; while carried the bot moves at
## CARRY_SPEED_MULT, its right arm is busy, and [G] drops it. Only one
## crate can be carried at a time. Carry logic lives in LootInteract.

const GROUP := "locked_crates"
const PICKUP_TIME := 1.0
const CARRY_SPEED_MULT := 0.7
const DROP_ACTION := "drop_crate"
const BOX_SIZE := Vector3(1.0, 0.7, 0.75)

var tier: int = 1
var display_name: String = "Crate"
var carried: bool = false
var carrier: Node3D = null

var _light: OmniLight3D
var _glow: Array[MeshInstance3D] = []
var _body: StaticBody3D
var _label: Label3D
var _t: float = 0.0


static func create(p_tier: int) -> LockedCrate:
	ensure_input()
	var c := LockedCrate.new()
	c.tier = clampi(p_tier, 1, 4)
	c.display_name = String(Loot.crate_info(c.tier).get("name", "Locked Crate"))
	c.name = "LockedCrate_T%d" % c.tier
	return c


## Adds the "drop_crate" action ([G]) if nothing defined it yet.
static func ensure_input() -> void:
	if InputMap.has_action(DROP_ACTION):
		return
	InputMap.add_action(DROP_ACTION)
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_G
	InputMap.action_add_event(DROP_ACTION, ev)


func rarity_color() -> Color:
	return Loot.tier_color(tier + 1)


func _ready() -> void:
	add_to_group(GROUP)
	var col: Array = Loot.crate_info(tier).get("color", [0.5, 0.4, 0.3])
	var base := Color(float(col[0]), float(col[1]), float(col[2]))
	var rc := rarity_color()
	var h := BOX_SIZE.y
	RobotBuilder.add_box(self, BOX_SIZE, Vector3(0, h * 0.5, 0), base)
	# reinforced edges
	var edge := base.darkened(0.5)
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			RobotBuilder.add_box(self, Vector3(0.12, h + 0.04, 0.12), Vector3(sx * BOX_SIZE.x * 0.46, h * 0.5, sz * BOX_SIZE.z * 0.46), edge)
	RobotBuilder.add_box(self, Vector3(BOX_SIZE.x + 0.04, 0.1, BOX_SIZE.z + 0.04), Vector3(0, h * 0.08, 0), edge)
	RobotBuilder.add_box(self, Vector3(BOX_SIZE.x + 0.04, 0.1, BOX_SIZE.z + 0.04), Vector3(0, h * 0.92, 0), edge)
	# tier stripes on the front and top, glowing in the rarity colour
	for i in tier:
		var off := (i - (tier - 1) * 0.5) * 0.14
		_glow.append(RobotBuilder.add_box(self, Vector3(0.07, h * 0.6, 0.02), Vector3(off, h * 0.5, BOX_SIZE.z * 0.5 + 0.01), rc, true))
		_glow.append(RobotBuilder.add_box(self, Vector3(0.07, 0.02, BOX_SIZE.z * 0.6), Vector3(off, h + 0.01, 0), rc, true))
	# lock plate
	RobotBuilder.add_box(self, Vector3(0.2, 0.18, 0.04), Vector3(BOX_SIZE.x * 0.32, h * 0.55, BOX_SIZE.z * 0.5 + 0.02), Color(0.7, 0.68, 0.6))
	_light = OmniLight3D.new()
	_light.light_color = rc
	_light.omni_range = 4.0
	_light.light_energy = 1.5
	_light.position = Vector3(0, h + 0.4, 0)
	add_child(_light)
	_body = StaticBody3D.new()
	_body.collision_layer = 1
	_body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = BOX_SIZE
	cs.shape = bs
	cs.position = Vector3(0, h * 0.5, 0)
	_body.add_child(cs)
	add_child(_body)
	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.pixel_size = 0.007
	_label.font_size = 40
	_label.outline_size = 8
	_label.modulate = rc
	_label.position = Vector3(0, h + 0.7, 0)
	_label.text = "%s\nTier %d locked crate" % [display_name, tier]
	add_child(_label)


## Lifts the crate onto `bot` (a Robot). Returns false if already carried.
func attach_to(bot: Node3D, height: float) -> bool:
	if carried:
		return false
	carried = true
	carrier = bot
	_body.collision_layer = 0
	_label.visible = false
	if get_parent():
		get_parent().remove_child(self)
	bot.add_child(self)
	position = Vector3(0, height, 0)
	rotation = Vector3.ZERO
	return true


## Puts the crate down on the ground at `world_pos` under `world_parent`.
func drop_at(world_parent: Node, world_pos: Vector3) -> void:
	carried = false
	carrier = null
	if get_parent():
		get_parent().remove_child(self)
	world_parent.add_child(self)
	global_position = Vector3(world_pos.x, 0.0, world_pos.z)
	rotation = Vector3(0, randf_range(-0.4, 0.4), 0)
	if _body:
		_body.collision_layer = 1
	if _label:
		_label.visible = true


func _process(delta: float) -> void:
	_t += delta
	var pulse := 0.5 + 0.5 * sin(_t * 3.0)
	if _light:
		_light.light_energy = 0.8 + 1.6 * pulse
	for g in _glow:
		(g.material_override as StandardMaterial3D).emission_energy_multiplier = 1.0 + 2.5 * pulse
