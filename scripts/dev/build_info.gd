class_name BuildInfo
extends RefCounted
## Build stamp (C56): which build a screenshot, save or bug report came from.
##
##   version   application/config/version in project.godot
##   commit    short git commit
##   date      build date (UTC, YYYY-MM-DD)
##   branch    git branch
##   profile   economy profile of this session (SaveProfile)
##
## The CI export (.github/workflows/playtest-build.yml) writes
## data/build_info.json ({commit, date, branch, run}) before exporting, and
## export_presets.cfg ships every data/*.json. A dev run from the editor has
## no such file (it is git-ignored), so the commit is read from .git/HEAD
## when the project folder has one, else it reads "dev".

## Var (not const) so tests can point it at a throwaway file.
static var info_path: String = "res://data/build_info.json"
## Var so tests can point the dev fallback at a fake .git.
static var git_dir: String = "res://.git"

static var _cache: Dictionary = {}


## {version, commit, date, branch, source}. source is "ci" (build_info.json),
## "git" (.git/HEAD of a dev checkout) or "dev" (nothing found).
static func info() -> Dictionary:
	if _cache.is_empty():
		_cache = _resolve()
	return _cache


## Forget the cached info (tests).
static func reset_cache() -> void:
	_cache = {}


static func version() -> String:
	return String(ProjectSettings.get_setting("application/config/version", "0.0.0"))


## Short profile name for the stamp.
static func profile_label() -> String:
	if SaveProfile.is_real():
		return "Real economy"
	return "Playtest" if PlaytestMode.enabled() else "Playtest (no bankroll)"


## One line, e.g. "v0.1.0 · a1b2c3d · 2026-12-14 · Playtest".
static func stamp() -> String:
	var i := info()
	var parts: Array[String] = ["v" + String(i["version"]), String(i["commit"])]
	if String(i["date"]) != "":
		parts.append(String(i["date"]))
	parts.append(profile_label())
	return " · ".join(parts)


## Small faint label anchored to the bottom-right of its parent Control.
static func corner_label(font_size: int = 12, alpha: float = 0.55) -> Label:
	var l := Label.new()
	l.name = "BuildStamp"
	l.text = stamp()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", Color(0.75, 0.8, 0.85, alpha))
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, alpha))
	l.add_theme_constant_override("outline_size", 3)
	l.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 10)
	l.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	l.grow_vertical = Control.GROW_DIRECTION_BEGIN
	return l


static func _resolve() -> Dictionary:
	var out := {"version": version(), "commit": "dev", "date": "", "branch": "", "source": "dev"}
	if FileAccess.file_exists(info_path):
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(info_path))
		if d is Dictionary and String(d.get("commit", "")) != "":
			out["commit"] = String(d["commit"]).substr(0, 7)
			out["date"] = String(d.get("date", "")).substr(0, 10)
			out["branch"] = String(d.get("branch", ""))
			if d.has("run"):
				out["run"] = str(d["run"])
			out["source"] = "ci"
			return out
	var g := _git_head()
	if not g.is_empty():
		out["commit"] = String(g["commit"]).substr(0, 7) if String(g["commit"]) != "" else "dev"
		out["branch"] = String(g["branch"])
		out["source"] = "git"
	return out


## {commit, branch} from a dev checkout's .git, or {} when there is none.
## Handles worktrees (.git is a "gitdir: ..." file) and packed refs.
static func _git_head() -> Dictionary:
	var gd := git_dir
	if FileAccess.file_exists(gd):  # worktree / submodule: .git is a file
		var line := FileAccess.get_file_as_string(gd).strip_edges()
		if not line.begins_with("gitdir:"):
			return {}
		gd = line.trim_prefix("gitdir:").strip_edges()
		if gd.is_relative_path():
			gd = git_dir.get_base_dir().path_join(gd)
	var head_path := gd.path_join("HEAD")
	if not FileAccess.file_exists(head_path):
		return {}
	var head := FileAccess.get_file_as_string(head_path).strip_edges()
	if not head.begins_with("ref:"):
		return {"commit": head, "branch": "(detached)"}
	var ref := head.trim_prefix("ref:").strip_edges()
	var branch := ref.trim_prefix("refs/heads/")
	# Worktrees keep shared refs in the common dir.
	var dirs: Array[String] = [gd]
	var common := gd.path_join("commondir")
	if FileAccess.file_exists(common):
		var c := FileAccess.get_file_as_string(common).strip_edges()
		dirs.append(c if not c.is_relative_path() else gd.path_join(c).simplify_path())
	for d in dirs:
		var rp := d.path_join(ref)
		if FileAccess.file_exists(rp):
			return {"commit": FileAccess.get_file_as_string(rp).strip_edges(), "branch": branch}
	for d in dirs:
		var packed := d.path_join("packed-refs")
		if FileAccess.file_exists(packed):
			for l in FileAccess.get_file_as_string(packed).split("\n"):
				if l.ends_with(" " + ref):
					return {"commit": l.get_slice(" ", 0), "branch": branch}
	return {"commit": "", "branch": branch}
