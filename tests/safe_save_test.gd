extends Node
## Crash-safe saves (C35, SafeSave):
##   - writes go through a .tmp file and keep a .bak of the previous save
##   - a corrupt / empty / missing main save is restored from the .bak, and
##     the player gets a notice (shown as a hub toast)
##   - a finished .tmp left by a crash before the swap wins over the .bak
##   - GameState, HubState, LootVault, Settings and Customize all load
##     through it (corrupting each real save restores its last good copy,
##     including the in-run guard record GameState.active_run)
## Run headless:  godot --headless --path . res://tests/safe_save_test.tscn
## Uses throwaway user://safe_save_test_* files.

var failures: int = 0
var checks: int = 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _corrupt(path: String, text: String = "{\"version\": 3, \"inventory\": [ {\"id\": \"chas") -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _run() -> void:
	print("== Safe save test ==")
	SafeSave.take_notices()
	_test_helper()
	_test_autoloads()
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_helper() -> void:
	var p := "user://safe_save_test_plain.json"
	SafeSave.remove_all(p)
	check(SafeSave.read_dict(p) == null, "no save yet: read_dict returns null")
	check(SafeSave.take_notices().is_empty(), "a missing save on first boot is not a restore")

	check(SafeSave.write_json(p, {"n": 1}), "first write succeeds")
	check(FileAccess.file_exists(p) and not FileAccess.file_exists(p + ".tmp"), "the temp file was swapped in")
	check(not FileAccess.file_exists(p + ".bak"), "first write has nothing to back up")
	SafeSave.write_json(p, {"n": 2})
	check(int(SafeSave.read_dict(p).get("n", 0)) == 2, "second write is the live save")
	check(int(JSON.parse_string(FileAccess.get_file_as_string(p + ".bak")).get("n", 0)) == 1, ".bak holds the previous save")

	# Crash mid-write: the main file is torn.
	_corrupt(p)
	var d: Variant = SafeSave.read_dict(p, "Test save")
	check(d is Dictionary and int(d.get("n", 0)) == 1, "torn main save: restored from .bak")
	var notes := SafeSave.take_notices()
	check(notes.size() == 1 and notes[0].contains("Test save") and notes[0].contains("restored"), "player is told the save was restored: %s" % [notes])
	check(FileAccess.file_exists(p + ".corrupt"), "the damaged file is kept as .corrupt")
	# The next save must not rotate the torn file over the good backup.
	SafeSave.write_json(p, {"n": 3})
	check(int(JSON.parse_string(FileAccess.get_file_as_string(p + ".bak")).get("n", 0)) == 1, "saving after a restore keeps the good .bak")
	check(int(SafeSave.read_dict(p).get("n", 0)) == 3, "and the new save is live")

	# Empty file (power cut right after truncate).
	_corrupt(p, "")
	check(int(SafeSave.read_dict(p).get("n", 0)) == 1, "empty main save: restored from .bak")
	SafeSave.take_notices()

	# Crash between the backup copy and the swap: main gone, .tmp complete.
	SafeSave.remove_all(p)
	SafeSave.write_json(p, {"n": 4})
	SafeSave.write_json(p, {"n": 5})
	DirAccess.remove_absolute(p)
	var f := FileAccess.open(p + ".tmp", FileAccess.WRITE)
	f.store_string(JSON.stringify({"n": 6}))
	f.close()
	check(int(SafeSave.read_dict(p).get("n", 0)) == 6, "missing main save with a finished .tmp: the .tmp wins")
	check(FileAccess.file_exists(p) and not FileAccess.file_exists(p + ".tmp"), "the recovered .tmp is promoted to the main save")
	# The next write crashes partway: a truncated .tmp that never got swapped in.
	f = FileAccess.open(p + ".tmp", FileAccess.WRITE)
	f.store_string("{\"n\": 7, \"inv")
	f.close()
	check(int(SafeSave.read_dict(p).get("n", 0)) == 6, "a crash in the write after a .tmp recovery keeps the recovered save")
	SafeSave.remove_all(p)
	SafeSave.write_json(p, {"n": 4})
	SafeSave.write_json(p, {"n": 5})
	DirAccess.remove_absolute(p)
	check(int(SafeSave.read_dict(p).get("n", 0)) == 4, "missing main save, no .tmp: restored from .bak")
	SafeSave.take_notices()

	# No backup at all: start fresh, keep the damaged file, say so.
	SafeSave.remove_all(p)
	_corrupt(p)
	check(SafeSave.read_dict(p, "Test save") == null, "damaged with no backup: nothing to load")
	notes = SafeSave.take_notices()
	check(notes.size() == 1 and notes[0].contains("starting fresh"), "player is told it started fresh")
	SafeSave.remove_all(p)


func _test_autoloads() -> void:
	var old_paths := [GameState.save_path, HubState.save_path, LootVault.save_path, Settings.save_path, Customize.save_path]
	GameState.save_path = "user://safe_save_test_game.json"
	HubState.save_path = "user://safe_save_test_hub.json"
	LootVault.save_path = "user://safe_save_test_loot.json"
	Settings.save_path = "user://safe_save_test_settings.json"
	Customize.save_path = "user://safe_save_test_custom.json"
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path, Settings.save_path, Customize.save_path]:
		SafeSave.remove_all(p)

	# GameState: a known pilot with an in-run guard record.
	GameState.new_game()
	GameState.scrap = 777
	GameState.active_run = {"map": "junkyard", "zone": "outer"}
	GameState.save_game()
	GameState.scrap = 900
	GameState.save_game()  # .bak now holds scrap 777
	_corrupt(GameState.save_path)
	GameState.load_game()
	check(GameState.scrap == 777, "GameState: corrupt save restored from .bak (scrap %d)" % GameState.scrap)
	check(String(GameState.active_run.get("map", "")) == "junkyard", "GameState: the in-run guard record survives the restore")
	GameState.active_run = {}

	HubState.new_game()
	HubState.credits = 4242
	HubState.save_game()
	HubState.credits = 5000
	HubState.save_game()
	_corrupt(HubState.save_path)
	HubState.load_game()
	check(HubState.credits == 4242, "HubState: corrupt save restored from .bak (credits %d)" % HubState.credits)

	LootVault.new_game()
	LootVault.fallback_credits = 31
	LootVault.save_game()
	LootVault.fallback_credits = 99
	LootVault.save_game()
	_corrupt(LootVault.save_path)
	LootVault.load_game()
	check(LootVault.fallback_credits == 31, "LootVault: corrupt save restored from .bak (%d)" % LootVault.fallback_credits)

	Settings.reset_all()
	Settings.values["fov"] = 88.0
	Settings.save_settings()
	Settings.values["fov"] = 70.0
	Settings.save_settings()
	_corrupt(Settings.save_path)
	Settings.load_settings()
	check(is_equal_approx(float(Settings.values.get("fov", 0.0)), 88.0), "Settings: corrupt file restored from .bak (fov %s)" % Settings.values.get("fov"))

	Customize.load_custom()
	Customize.save_custom()
	Customize.save_custom()
	_corrupt(Customize.save_path)
	Customize.load_custom()
	check(FileAccess.file_exists(Customize.save_path + ".corrupt"), "Customize: loads through SafeSave too")

	var notes := SafeSave.take_notices()
	check(notes.size() == 5, "one restore notice per damaged save (%d)" % notes.size())
	for n in notes:
		print("    notice: ", n)

	for p in [GameState.save_path, HubState.save_path, LootVault.save_path, Settings.save_path, Customize.save_path]:
		SafeSave.remove_all(p)
	GameState.save_path = old_paths[0]
	HubState.save_path = old_paths[1]
	LootVault.save_path = old_paths[2]
	Settings.save_path = old_paths[3]
	Customize.save_path = old_paths[4]
