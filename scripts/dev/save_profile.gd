class_name SaveProfile
extends RefCounted
## Economy profiles with separate save files.
##
##   "playtest"  The default. Uses the original save files (user://scrapline_*.json)
##               and the playtest bankroll from data/playtest.json, so features
##               can be checked quickly with everything affordable.
##   "real"      Real economy. Its own save files under user://profiles/real/,
##               a fresh pilot with the normal 750 Cr start, and the playtest
##               bankroll, open maps and any-level home base all switched off.
##
## Pick the profile in Esc > Settings > Gameplay > Economy profile (switches
## live and is remembered), or launch with "--profile=real" / "--profile=playtest"
## after "--" on the command line (Playtest-Real.bat does this). A command-line
## profile wins for that session only. Settings and robot paint stay shared.

const PLAYTEST := "playtest"
const REAL := "real"
const IDS := [PLAYTEST, REAL]
const NAMES := {PLAYTEST: "Playtest (test bankroll)", REAL: "Real economy (separate save)"}
## Vars (not consts) so tests can point them at throwaway files.
static var choice_path: String = "user://scrapline_profile.json"
static var real_dir: String = "user://profiles/real/"
static var playtest_dir: String = "user://"
## Progress autoloads and their playtest (original) save files. Settings and
## Customize (paint) are shared between profiles on purpose.
const DEFAULT_PATHS := {
	"GameState": "user://scrapline_save.json",
	"HubState": "user://scrapline_hub.json",
	"LootVault": "user://scrapline_loot.json",
}

static var _active: String = ""
static var _from_cmdline: bool = false


## The active profile id ("playtest" or "real").
static func active() -> String:
	if _active == "":
		_active = _resolve()
	return _active


static func is_real() -> bool:
	return active() == REAL


static func display_name(id: String = "") -> String:
	return String(NAMES.get(id if id != "" else active(), id))


## Where a save file lives for the active profile. Playtest keeps the original
## paths (so existing saves carry on); real economy gets its own folder.
static func path_for(default_path: String, profile: String = "") -> String:
	var p := profile if profile != "" else active()
	if p == PLAYTEST:
		return default_path if playtest_dir == "user://" else playtest_dir + default_path.get_file()
	DirAccess.make_dir_recursive_absolute(real_dir)
	return real_dir + default_path.get_file()


## True when the profile came from the command line (not saved as the choice).
static func from_command_line() -> bool:
	active()
	return _from_cmdline


## Switches profile while the game runs: remembers the choice, points every
## progress save (GameState, HubState, LootVault) at the profile's files and
## reloads them. A profile with no files yet starts a new pilot. Returns true
## if the profile changed.
static func switch_to(id: String) -> bool:
	if not IDS.has(id) or id == active():
		return false
	_active = id
	_from_cmdline = false
	_store_choice(id)
	if is_real():
		HomeBase.ignore_level = false  # PlaytestMode.apply() sets it again on playtest
	reload_saves()
	return true


## Re-points the three progress autoloads at the active profile and loads them.
static func reload_saves() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	for n in DEFAULT_PATHS:
		var node := tree.root.get_node_or_null("/root/" + n)
		if node == null:
			continue
		node.set("save_path", path_for(String(DEFAULT_PATHS[n])))
		node.call("load_game")
	var hub := tree.root.get_node_or_null("/root/HubState")
	if hub:
		hub.emit_signal("wallet_changed")
		hub.emit_signal("profile_changed")
	var lv := tree.root.get_node_or_null("/root/LootVault")
	if lv:
		lv.emit_signal("changed")


## Test hook: forget the cached profile so the next active() re-resolves.
static func reset_cache() -> void:
	_active = ""
	_from_cmdline = false


static func _resolve() -> String:
	for arg in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		var a := String(arg)
		if a.begins_with("--profile="):
			var id := a.get_slice("=", 1).strip_edges().to_lower()
			if id == "real_economy" or id == "real-economy":
				id = REAL
			if IDS.has(id):
				_from_cmdline = true
				return id
	if FileAccess.file_exists(choice_path):
		var f := FileAccess.open(choice_path, FileAccess.READ)
		var d: Variant = JSON.parse_string(f.get_as_text()) if f else null
		if d is Dictionary and IDS.has(String(d.get("profile", ""))):
			return String(d["profile"])
	return PLAYTEST


static func _store_choice(id: String) -> void:
	var f := FileAccess.open(choice_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"profile": id}, "  "))
