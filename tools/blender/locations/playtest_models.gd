extends Node
## Temporary playtest autoload. Only the builder fills this manifest.
const FILES := {}
var options := PackedStringArray()


func _ready() -> void:
	var base := OS.get_executable_path().get_base_dir().path_join("Models")
	if OS.has_feature("editor"):
		base = ProjectSettings.globalize_path("res://").path_join("../Models").simplify_path()
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--models="):
				base = arg.trim_prefix("--models=")
	if not base.is_absolute_path() or "://" in base or base.replace("\\", "/").begins_with("//") or FILES.is_empty():
		return _fallback("Models")
	base = base.simplify_path()
	for key in FILES:
		var path := base.path_join(key)
		if not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != FILES[key]:
			return _fallback(key)
	for site in ["hub", "rustfield"]:
		options.append("--%s-art=%s" % [site, base.path_join(site)])
	print("DISTRICT_PLAYTEST_READY ", FILES.size())


func _fallback(file: String) -> void:
	var reason := "Missing or changed file in Models (%s). Both locations will use the original artwork. Extract the full playtest folder and restart to see the district artwork." % file
	push_warning(reason)
	if DisplayServer.get_name() != "headless":
		OS.alert(reason, "Scrapline District Playtest")
