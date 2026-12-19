class_name LevelFeatures
extends RefCounted


static func build_below(g, cfg: Dictionary) -> void:
	pass


static func build_above(g, cfg: Dictionary) -> void:
	pass


static func surface_y(info: Dictionary, p: Vector3) -> float:
	return TerrainRelief.height_at(info, p)
