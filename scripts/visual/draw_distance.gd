class_name DrawDistance
extends Node
## C52: draw distance with a fade on static world geometry (map chunks,
## buildings, props, signs) in the deploy world and the hub.
##
## DrawDistance.attach(root) adds one of these under `root`. After a frame
## (so hub modules and the world generator have finished building) it walks
## the subtree once and gives every GeometryInstance3D a visibility range
## sized by how big it is in the world:
##   longer than LARGE_M (map chunks, building shells, roofs): the full draw distance
##   MEDIUM .. LARGE (props, crates, cars, signs):               MEDIUM_SHARE of it
##   shorter than SMALL_M (small clutter, lamps, cups):           SMALL_SHARE of it
## (the two smaller shares times detail_scale), never below MIN_END. Text
## and glowing pieces count as medium at least.
## Things longer than HUGE_M (the ground, merged road / glow meshes, sky)
## are never ranged: their centre is far from the player even when he stands
## on them. Robots (RobotLOD handles them), the hub pilot, billboarded or
## always-on-top markers (loot tags, nameplates) and anything that already
## set its own visibility range are left alone, and a node with meta
## "draw_lod" = false opts itself and its children out.
##
## The distance comes from Settings.draw_distance_m() (graphics menu, C51)
## and follows Settings.draw_distance_changed live. Without that API (older
## Settings) it falls back to FALLBACK_M, the pilot camera's far plane.

const FALLBACK_M := 400.0
const FADE_SHARE := 0.12      # fade band, as a share of the range
const HUGE_M := 200.0
const LARGE_M := 8.0
const SMALL_M := 1.5
const MEDIUM_SHARE := 0.65
const SMALL_SHARE := 0.35
const MIN_END := 30.0         # never cull anything closer than this
## A mesh with this meta (metres) never draws beyond it, whatever the draw
## distance (loot containers sleep at 150 m).
const CAP_META := "draw_cap_m"

## Perf A/B switch (tests/perf_report): false clears every range we set.
static var enabled := true

var target: Node3D
## Scales the medium / small shares: the hub is ~100 m across, so it uses
## a smaller scale than the 480 m yards (see Hub._ready).
var detail_scale := 1.0
var _items: Array = []        # [GeometryInstance3D, share]
var _meters := FALLBACK_M


static func attach(root: Node3D, p_detail_scale: float = 1.0) -> DrawDistance:
	var dd := DrawDistance.new()
	dd.name = "DrawDistance"
	dd.target = root
	dd.detail_scale = p_detail_scale
	root.add_child(dd)
	return dd


## The draw distance in metres from Settings, or FALLBACK_M.
static func meters() -> float:
	var tree := Engine.get_main_loop() as SceneTree
	var s: Node = tree.root.get_node_or_null("/root/Settings") if tree else null
	if s and s.has_method("draw_distance_m"):
		return float(s.call("draw_distance_m"))
	return FALLBACK_M


## Visibility range end for a world-space size (longest side, metres) at a
## draw distance; 0 = never ranged.
static func end_for(size: float, draw_m: float, p_detail_scale: float = 1.0) -> float:
	var share := share_for(size)
	if share > 0.0 and share < 1.0:
		share *= p_detail_scale
	return maxf(MIN_END, draw_m * share) if share > 0.0 else 0.0


## Share of the draw distance for a world-space size; 0 = never ranged.
static func share_for(size: float) -> float:
	if size >= HUGE_M or size <= 0.0:
		return 0.0
	return 1.0 if size >= LARGE_M else (MEDIUM_SHARE if size >= SMALL_M else SMALL_SHARE)


func _ready() -> void:
	var s := get_node_or_null("/root/Settings")
	if s:
		if s.has_signal("draw_distance_changed"):
			s.connect("draw_distance_changed", _on_draw_distance_changed)
		elif s.has_signal("changed"):
			s.connect("changed", _on_setting_changed)
	_meters = meters()
	_collect_later.call_deferred()


func _collect_later() -> void:
	await get_tree().process_frame
	if not is_instance_valid(target):
		return
	collect()
	apply()


## Walks `target` and records every rangeable geometry with its share.
## Sizes are per assembly, not per mesh: the highest node whose whole
## subtree is shorter than LARGE_M (a crowd walker, a lamp, a crate) is one
## unit, so all its meshes fade together instead of losing limbs one by one.
func collect() -> void:
	_items.clear()
	var info := {}
	_gather(target, info)
	_assign(target, info)


## Post-order: node -> [world AABB of its rangeable geometry, stands out].
func _gather(n: Node, info: Dictionary) -> void:
	if n != target and _skip(n):
		return
	var ab := AABB()
	var has := false
	var loud := false
	if n is GeometryInstance3D and _eligible(n as GeometryInstance3D):
		ab = _world_aabb(n as GeometryInstance3D)
		has = true
		loud = _stands_out(n as GeometryInstance3D)
	for c in n.get_children():
		_gather(c, info)
		if info.has(c):
			var ci: Array = info[c]
			ab = ab.merge(ci[0]) if has else ci[0]
			has = true
			loud = loud or bool(ci[1])
	if has:
		info[n] = [ab, loud]


func _assign(n: Node, info: Dictionary) -> void:
	if not info.has(n):
		return
	var ni: Array = info[n]
	var size := (ni[0] as AABB).get_longest_axis_size()
	if n != target and size < LARGE_M:
		_add_unit(n, info, _share(size, bool(ni[1])))
		return
	if n is GeometryInstance3D and _eligible(n as GeometryInstance3D):
		var gi := n as GeometryInstance3D
		_add(gi, _share(_world_aabb(gi).get_longest_axis_size(), _stands_out(gi)))
	for c in n.get_children():
		_assign(c, info)


func _add_unit(n: Node, info: Dictionary, share: float) -> void:
	if not info.has(n):
		return
	if n is GeometryInstance3D and _eligible(n as GeometryInstance3D):
		_add(n as GeometryInstance3D, share)
	for c in n.get_children():
		_add_unit(c, info, share)


func _add(gi: GeometryInstance3D, share: float) -> void:
	if share > 0.0:
		_items.append([gi, share])


func _share(size: float, loud: bool) -> float:
	var share := share_for(size)
	if share > 0.0 and share < MEDIUM_SHARE and loud:
		share = MEDIUM_SHARE
	if share > 0.0 and share < 1.0:
		share *= detail_scale   # as in end_for()
	return share


static func _eligible(gi: GeometryInstance3D) -> bool:
	return gi.visibility_range_end <= 0.0 and gi.visibility_range_begin <= 0.0 and not _is_marker(gi)


static func _skip(n: Node) -> bool:
	if n.has_meta("draw_lod") and not bool(n.get_meta("draw_lod")):
		return true
	if n.has_meta(RobotLOD.META):   # a robot: RobotLOD owns its ranges
		return true
	return n is CharacterBody3D or n is Camera3D or n is DrawDistance


## Billboarded / always-on-top labels and sprites are markers the game
## shows and hides itself (loot tags, beacons, nameplates): left alone.
static func _is_marker(gi: GeometryInstance3D) -> bool:
	if gi is SpriteBase3D:
		var sb := gi as SpriteBase3D
		return sb.billboard != BaseMaterial3D.BILLBOARD_DISABLED or sb.no_depth_test or sb.fixed_size
	if gi is Label3D:
		var l := gi as Label3D
		return l.billboard != BaseMaterial3D.BILLBOARD_DISABLED or l.no_depth_test or l.fixed_size
	return false


## Text and glowing bits (screens, neon, lamps) read from far away, so
## they are never treated as small clutter.
static func _stands_out(gi: GeometryInstance3D) -> bool:
	if gi is Label3D:
		return true
	var m := gi.material_override as BaseMaterial3D
	return m != null and m.emission_enabled


static func _world_aabb(gi: GeometryInstance3D) -> AABB:
	var ab := gi.get_aabb()
	if gi.is_inside_tree():
		ab = gi.global_transform * ab
	return ab


## (Re)applies the current draw distance to everything collected.
func apply() -> void:
	for it in _items:
		var gi: GeometryInstance3D = it[0]
		if not is_instance_valid(gi):
			continue
		if not enabled:
			gi.visibility_range_end = 0.0
			gi.visibility_range_end_margin = 0.0
			gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
			continue
		var end := maxf(MIN_END, _meters * float(it[1]))  # == end_for()
		if gi.has_meta(CAP_META):
			end = minf(end, float(gi.get_meta(CAP_META)))
		gi.visibility_range_end = end
		gi.visibility_range_end_margin = end * FADE_SHARE
		gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF


func ranged_count() -> int:
	return _items.size()


func set_meters(m: float) -> void:
	_meters = m
	apply()


func _on_draw_distance_changed(m: float) -> void:
	set_meters(m)


func _on_setting_changed(key: String) -> void:
	if key == "draw_distance":
		set_meters(meters())
