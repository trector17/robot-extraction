class_name UiScale
extends RefCounted
## Screen-size scaling for full-screen menus. The project renders UI at
## native pixels (no stretch mode), so a menu laid out for 1600x900 looks
## tiny on a 1440p or 4K screen. A scaled frame fixes that per menu:
##
##   var frame := UiScale.frame(self)   # full-screen Control, scaled
##   frame.add_child(my_layout)          # lay out as if the screen were ~1600x900
##
## The frame tracks window resizes. Settings may add "ui_scale" (0.75..1.5)
## as a user multiplier; it is read if present.

const BASE := Vector2(1600, 900)


static func factor(vp_size: Vector2) -> float:
	var f := minf(vp_size.x / BASE.x, vp_size.y / BASE.y)
	f = clampf(f, 1.0, 3.0)
	var tree := Engine.get_main_loop() as SceneTree
	var settings := tree.root.get_node_or_null("Settings") if tree else null
	if settings != null and settings.has_method("get_value"):
		var v: Variant = settings.call("get_value", "ui_scale")
		if v is float or v is int:
			f *= clampf(float(v), 0.75, 1.5)
	return maxf(f, 0.75)


## Adds a full-screen Control to `owner` whose children are laid out at
## (screen / factor) and drawn scaled up by factor.
static func frame(owner: Control) -> Control:
	var f := Control.new()
	f.name = "ScaledFrame"
	f.mouse_filter = Control.MOUSE_FILTER_IGNORE
	owner.add_child(f)
	var apply := func() -> void:
		if not is_instance_valid(f):
			return
		var vs := f.get_viewport_rect().size
		var k := factor(vs)
		f.scale = Vector2(k, k)
		f.position = Vector2.ZERO
		f.size = vs / k
	apply.call()
	f.get_viewport().size_changed.connect(apply)
	f.tree_exiting.connect(func() -> void:
		if f.get_viewport() and f.get_viewport().size_changed.is_connected(apply):
			f.get_viewport().size_changed.disconnect(apply))
	return f
