class_name UiScale
extends RefCounted
## Screen-size scaling for full-screen menus. The project now uses
## stretch mode canvas_items + expand (C1), so the canvas is always at least
## 1600x900 virtual pixels and menus laid out for that size fit any window.
## A scaled frame is kept for menus that want it:
##
##   var frame := UiScale.frame(self)   # full-screen Control, scaled
##   frame.add_child(my_layout)          # lay out as if the screen were ~1600x900
##
## The frame tracks window resizes. The Settings "ui_scale" multiplier is
## applied once, globally, through root.content_scale_factor, so it is not
## applied again here.

const BASE := Vector2(1600, 900)


static func factor(vp_size: Vector2) -> float:
	return clampf(minf(vp_size.x / BASE.x, vp_size.y / BASE.y), 1.0, 3.0)


## Adds a full-screen Control to `owner` whose children are laid out at
## (screen / factor) and drawn scaled up by factor.
static func frame(owner: Control, fit_owner: bool = false) -> Control:
	var f := Control.new()
	f.name = "ScaledFrame"
	f.mouse_filter = Control.MOUSE_FILTER_IGNORE
	owner.add_child(f)
	# fit_owner: size to the owner's rect instead of the whole screen (a
	# screen embedded as a mech-bay tab under the top bar).
	var apply := func() -> void:
		if not is_instance_valid(f):
			return
		var vs := f.get_viewport_rect().size
		var k := factor(vs)
		f.scale = Vector2(k, k)
		f.position = Vector2.ZERO
		f.size = (owner.size if fit_owner else vs) / k
	apply.call()
	f.get_viewport().size_changed.connect(apply)
	if fit_owner:
		owner.resized.connect(apply)
	f.tree_exiting.connect(func() -> void:
		if f.get_viewport() and f.get_viewport().size_changed.is_connected(apply):
			f.get_viewport().size_changed.disconnect(apply))
	return f
