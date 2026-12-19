class_name HeatHazard
extends Node
## Smelter Row's "Hazard: Heat" (C42). Molten slag canals radiate heat:
## any bot on a slag bridge or within `radius` metres of a slag canal's
## edge gains heat every second through the normal heat system
## (Robot.add_heat), and its heat can't cool below `heat_floor` there, so
## the HUD heat bar sits part-full and a few shots overheat the build.
## Strongest on the bridges and at the canal head under the Slag Falls
## ladle; both fade out across the band. Enemies cook too.
##
## Data: data/maps.json map "heat_hazard":
##   {radius, heat_per_second, heat_floor, falls_radius,
##    falls_heat_per_second, falls_heat_floor}
## The canals themselves come from WorldGen's world_info["water"] (style
## "slag"), so the hot ground is exactly where the slag is drawn.

const TICK := 0.25          # seconds between heat pulses
const WARN_EVERY := 25.0    # seconds between log warnings for the player

var world: Node
var cfg: Dictionary = {}
var segments: Array = []    # [[Vector2 a, Vector2 b, half_width]]
var falls: Vector2 = Vector2.INF
var _acc: float = 0.0
var _warn_cd: float = 0.0
var player_hot: bool = false   # tests / HUD: the player is in the heat now


## Adds the hazard to a DeployWorld when its map has a heat_hazard block and
## slag canals. Returns null otherwise (Rustfield).
static func attach(w: Node) -> HeatHazard:
	var map_id := String(w.get("map_id"))
	var c: Variant = MapDB.get_map(map_id).get("heat_hazard", null)
	if not (c is Dictionary):
		return null
	var h := HeatHazard.new()
	h.name = "HeatHazard"
	h.world = w
	h.cfg = c
	h.read_canals(w.get("world_info") as Dictionary)
	if h.segments.is_empty():
		h.free()
		return null
	w.add_child(h)
	return h


func read_canals(info: Dictionary) -> void:
	segments.clear()
	var first := true
	for wv in info.get("water", []):
		var wd: Dictionary = wv
		if String(wd.get("style", "")) != "slag":
			continue
		var pts: Array = wd.get("points", [])
		var hw := float(wd.get("width", 10.0)) * 0.5
		for i in pts.size() - 1:
			var a: Vector3 = pts[i]
			var b: Vector3 = pts[i + 1]
			segments.append([Vector2(a.x, a.z), Vector2(b.x, b.z), hw])
		if first and pts.size() > 0:
			var hd: Vector3 = pts[0]
			falls = Vector2(hd.x, hd.z)
			first = false


## Metres from the nearest slag canal edge (negative = over the slag, i.e.
## on a bridge).
func edge_distance(pos: Vector3) -> float:
	var p := Vector2(pos.x, pos.z)
	var best := INF
	for s in segments:
		var q := Geometry2D.get_closest_point_to_segment(p, s[0], s[1])
		best = minf(best, p.distance_to(q) - float(s[2]))
	return best


## Heat per second at a position (0 outside the hot band).
func heat_rate_at(pos: Vector3) -> float:
	return _at(pos, "heat_per_second", 12.0, "falls_heat_per_second", 18.0)


## Lowest heat a bot can cool to at a position (0 outside the hot band).
func heat_floor_at(pos: Vector3) -> float:
	return _at(pos, "heat_floor", 0.0, "falls_heat_floor", 0.0)


func _at(pos: Vector3, key: String, def: float, falls_key: String, falls_def: float) -> float:
	var radius := float(cfg.get("radius", 8.0))
	var d := edge_distance(pos)
	var out := 0.0
	if d < radius:
		# full on the bank and bridges, fading to a third at the band's edge
		out = float(cfg.get(key, def)) * lerpf(1.0, 0.33, clampf(d / radius, 0.0, 1.0))
	if falls != Vector2.INF:
		var fr := float(cfg.get("falls_radius", 18.0))
		var fd := Vector2(pos.x, pos.z).distance_to(falls)
		if fd < fr:
			out = maxf(out, float(cfg.get(falls_key, falls_def)) * lerpf(1.0, 0.4, fd / fr))
	return out


func _physics_process(delta: float) -> void:
	_warn_cd = maxf(0.0, _warn_cd - delta)
	_acc += delta
	if _acc < TICK:
		return
	var dt := _acc
	_acc = 0.0
	var player: Node = world.get("player") if world else null
	var hot_now := false
	for n in get_tree().get_nodes_in_group(Robot.GROUP):
		var r := n as Robot
		if r == null or r.dead or not r.is_inside_tree():
			continue
		var rate := heat_rate_at(r.global_position)
		if rate <= 0.0:
			continue
		var amount := rate * dt
		var floor_h := heat_floor_at(r.global_position)
		if r.heat + r.heat_pct(amount) < floor_h:
			amount = (floor_h - r.heat) / r.heat_pct(1.0)
		r.add_heat(amount)
		if r == player:
			hot_now = true
	if hot_now and not player_hot and _warn_cd <= 0.0 and world and world.has_method("log_msg"):
		world.call("log_msg", "FURNACE HEAT: the slag is cooking your bot (heat rising). Get off the bridges and away from the canal to cool down.")
		_warn_cd = WARN_EVERY
	player_hot = hot_now
