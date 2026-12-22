class_name FarSleep
extends Node
## Raid lag: puts loot containers to sleep when the player is far away.
## Two parts of "asleep" for a container:
##   - drawing: every mesh and the label stop drawing at LootContainer.SLEEP_M
##     (GPU side visibility ranges with a fade, so nothing pops near you);
##   - scripts: a container with blinking lights stops its per-frame blink
##     script past that range (this node flips it twice a second).
## Bots and drones sleep through EnemyDirector's own LOD (Robot.sync_extras
## switches their walk animation and limp scripts off with it). A sleeping bot
## keeps its hitboxes and its meshes, so long shots, scopes and Echo Ping
## still see and hit it.
##
## FarSleep.attach(world) adds one under the deploy world.

const INTERVAL := 0.5
const WAKE_MARGIN := 10.0   # hysteresis: wake again at SLEEP_M - margin

var world: Node3D
var _t := 0.0
var _asleep := {}           # LootContainer -> true


static func attach(p_world: Node3D) -> FarSleep:
	var f := FarSleep.new()
	f.name = "FarSleep"
	f.world = p_world
	p_world.add_child(f)
	return f


func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0:
		return
	_t = INTERVAL
	update()


## Sleeps / wakes containers by distance from the player. Public for tests.
func update() -> void:
	var p: Variant = world.get("player") if world else null
	if p == null or not is_instance_valid(p):
		return
	var pp: Vector3 = (p as Node3D).global_position
	var sleep_sq := LootContainer.SLEEP_M * LootContainer.SLEEP_M
	var wake := LootContainer.SLEEP_M - WAKE_MARGIN
	var wake_sq := wake * wake
	for n in get_tree().get_nodes_in_group(LootContainer.GROUP):
		var c := n as LootContainer
		if c == null or not is_instance_valid(c):
			continue
		var d := c.global_position.distance_squared_to(pp)
		if _asleep.has(c):
			if d < wake_sq:
				_asleep.erase(c)
				c.set_asleep(false)
		elif d > sleep_sq:
			_asleep[c] = true
			c.set_asleep(true)


func is_asleep(c: LootContainer) -> bool:
	return _asleep.has(c)
