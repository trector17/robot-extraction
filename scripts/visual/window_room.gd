extends RefCounted
## Window panes with a room behind them (window_room.gdshader): one shared
## material, any number of panes. Lay it on a pane whose +Z side faces out
## (BoxMesh, QuadMesh or a MultiMesh of either). Null on low quality, where
## the caller keeps its plain lit pane.
##
##   lit     share of rooms with the light on
##   warm    share of the lit ones with warm light
##   energy  brightness of the rooms

static var _mats := {}


static func material(lit: float = 0.68, warm: float = 0.62, energy: float = 0.95) -> ShaderMaterial:
	if not PostFX.detail_textures():
		return null
	var key := "%.2f %.2f %.2f" % [lit, warm, energy]
	if not _mats.has(key):
		var m := ShaderMaterial.new()
		m.shader = load("res://scripts/visual/window_room.gdshader")
		m.set_shader_parameter("lit", lit)
		m.set_shader_parameter("warm", warm)
		m.set_shader_parameter("energy", energy)
		_mats[key] = m
	return _mats[key]
