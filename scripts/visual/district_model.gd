extends RefCounted
## The Windows preset exports the imported scenes and textures. Their original
## filenames resolve through ResourceLoader in the embedded pack.

const RUSTFIELD := "res://art/rustfield"
const HUB := "res://art/hub"


static func instantiate(path: String, required_textures: int) -> Node3D:
	# A stale editor import can survive deletion of its source file.
	var from_source := FileAccess.file_exists("res://project.godot")
	if (from_source and not FileAccess.file_exists(path)) or not ResourceLoader.exists(path, "PackedScene"):
		return null
	# A clean import with a missing PNG can still produce a scene, silently
	# omitting that dependency. Check the minimum before covering any scenery.
	var dependencies := ResourceLoader.get_dependencies(path)
	if dependencies.size() < required_textures:
		return null
	for dependency in dependencies:
		# Godot returns a path or uid::type::fallback_path.
		var texture := dependency.split("::")[-1]
		if (from_source and not FileAccess.file_exists(texture)) or not ResourceLoader.exists(texture):
			return null
	var scene := load(path) as PackedScene
	return scene.instantiate() as Node3D if scene else null
