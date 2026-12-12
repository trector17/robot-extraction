class_name ItemIcons
extends Node
## Inventory art: renders each grid item's 3D model (ItemModels / part
## previews) once in a small offscreen photo studio and caches the picture.
##
##   var tex := ItemIcons.icon("part", "scrap_rifle", Vector2i(1, 2))
##   # null the first time: the render is queued, and ItemIcons.ready
##   # emits icon_ready(key) a frame or two later. Redraw then.
##
## Icons are rendered for an item's base footprint (w x h cells) so a long
## rifle fills a 1x2 tile; a rotated grid item draws its icon turned 90°.
## Headless runs (tests, CI) never render and always get null.

signal icon_ready(key: String)

const PX_PER_CELL := 160
const MAX_PX := 384
const PER_FRAME := 3

static var _node: ItemIcons = null
static var _cache: Dictionary = {}     # key -> Texture2D
static var _queued: Dictionary = {}    # key -> true
static var _fails: Dictionary = {}     # key -> failed renders so far
const MAX_TRIES := 3

var _jobs: Array = []                  # [{key, kind, id, cells}]
var _busy: int = 0


## The shared renderer (created on first use, lives under the tree root).
static func node() -> ItemIcons:
	if _node != null and is_instance_valid(_node):
		return _node
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return null
	_node = ItemIcons.new()
	_node.name = "ItemIcons"
	tree.root.add_child.call_deferred(_node)
	return _node


static func enabled() -> bool:
	return DisplayServer.get_name() != "headless"


static func key_for(kind: String, id: String, cells: Vector2i, tier: int = -1) -> String:
	return "%s:%s:%dx%d:t%d" % [kind, id, cells.x, cells.y, tier]


## Cached icon or null (and a render is queued). `cells` = base footprint.
## `tier` = rarity look to render (a refined part instance); -1 = the item's own.
static func icon(kind: String, id: String, cells: Vector2i, tier: int = -1) -> Texture2D:
	var key := key_for(kind, id, cells, tier)
	if _cache.has(key):
		return _cache[key]
	if not enabled() or id == "":
		return null
	if not _queued.has(key):
		var n := node()
		if n == null:
			return null
		_queued[key] = true
		n._jobs.append({"key": key, "kind": kind, "id": id, "cells": cells, "tier": tier})
	return null


## Icon for a grid entry (InvItems format).
static func for_entry(e: Dictionary) -> Texture2D:
	if e.is_empty():
		return null
	var kind := String(e.get("kind", ""))
	var t := -1
	if kind == "part":
		var own := int(PartDB.get_part(String(e.get("id", ""))).get("tier", 0))
		var shown := InvItems.tier_of(e)
		t = shown if shown != own else -1  # refined instances look their tier
	return icon(kind, String(e.get("id", "")), e.get("size", Vector2i.ONE), t)


## Number of icons still waiting to render (screenshot tools wait on 0).
static func pending() -> int:
	if _node == null or not is_instance_valid(_node):
		return 0
	return _node._jobs.size() + _node._busy


static func clear_cache() -> void:
	_cache.clear()
	_queued.clear()
	_fails.clear()


func _process(_delta: float) -> void:
	var started := 0
	while not _jobs.is_empty() and started < PER_FRAME:
		var job: Dictionary = _jobs.pop_front()
		started += 1
		_render(job)


func _render(job: Dictionary) -> void:
	_busy += 1
	var cells: Vector2i = job["cells"]
	var px := Vector2i(cells.x * PX_PER_CELL, cells.y * PX_PER_CELL)
	var longest := maxi(px.x, px.y)
	if longest > MAX_PX:
		px = Vector2i(px.x * MAX_PX / longest, px.y * MAX_PX / longest)
	var vp := SubViewport.new()
	vp.size = px
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var cam := _studio(vp)
	var holder := ItemModels.build(vp.get_child(0) as Node3D, String(job["kind"]), String(job["id"]), 1.0, int(job.get("tier", -1)))
	_pose(holder, cam, String(job["kind"]), cells)
	# Two frames: one to compile materials and draw, one to be safe on
	# software renderers that lag a frame behind.
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	var key := String(job["key"])
	vp.queue_free()
	_busy -= 1
	if img != null and not img.is_empty():
		_cache[key] = ImageTexture.create_from_image(img)
		_fails.erase(key)
		icon_ready.emit(key)
		return
	# Failed: allow a retry on a later request, a few times only. No
	# icon_ready here, or the redraw would re-request it every frame; the
	# tile keeps its glyph fallback.
	_fails[key] = int(_fails.get(key, 0)) + 1
	if int(_fails[key]) < MAX_TRIES:
		_queued.erase(key)


## Lights, camera and an environment that keeps the background clear.
func _studio(vp: SubViewport) -> Camera3D:
	var root := Node3D.new()
	vp.add_child(root)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.58, 0.66)
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.1
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	var key := DirectionalLight3D.new()
	key.light_color = Color(1.0, 0.95, 0.88)
	key.light_energy = 1.35
	key.rotation = Vector3(-0.85, 0.55, 0)
	root.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.light_color = Color(0.55, 0.75, 1.0)
	rim.light_energy = 1.1
	rim.rotation = Vector3(-0.3, PI + 0.6, 0)
	root.add_child(rim)
	var fill := OmniLight3D.new()
	fill.light_color = Color(1.0, 0.8, 0.6)
	fill.light_energy = 0.6
	fill.omni_range = 6.0
	fill.position = Vector3(-1.6, -0.4, 1.8)
	root.add_child(fill)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.position = Vector3(1.3, 1.05, 2.3)
	root.add_child(cam)
	cam.look_at_from_position(cam.position, Vector3.ZERO, Vector3.UP)
	cam.current = true
	return cam


## Turns the model so its long side follows the tile's long side, then
## frames it tightly with the orthographic camera.
func _pose(holder: Node3D, cam: Camera3D, _kind: String, cells: Vector2i) -> void:
	var aspect := float(cells.x) / float(cells.y)
	var ext := _screen_extent(holder, cam)
	var wide := ext.size.x >= ext.size.y
	if (aspect < 0.99 and wide) or (aspect > 1.01 and not wide):
		# Roll the model a quarter turn around the view axis.
		var axis := -cam.global_transform.basis.z
		holder.global_transform = Transform3D(Basis(axis, PI / 2), Vector3.ZERO) * holder.global_transform
		ext = _screen_extent(holder, cam)
	var margin := 1.12
	var need_h := maxf(ext.size.y, ext.size.x / aspect) * margin
	cam.size = maxf(need_h, 0.05)
	var c := ext.get_center()
	cam.h_offset = c.x
	cam.v_offset = c.y


## Bounding rect of the model's meshes in camera space (x right, y up).
func _screen_extent(holder: Node3D, cam: Camera3D) -> Rect2:
	var inv := cam.global_transform.affine_inverse()
	var first := true
	var r := Rect2()
	for mi in holder.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if not m.visible:
			continue
		var xf := inv * m.global_transform
		var b := m.get_aabb()
		for i in 8:
			var p := xf * b.get_endpoint(i)
			var p2 := Vector2(p.x, p.y)
			if first:
				r = Rect2(p2, Vector2.ZERO)
				first = false
			else:
				r = r.expand(p2)
	return r
