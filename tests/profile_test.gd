extends Node
## Economy profiles (scripts/dev/save_profile.gd): Playtest keeps the original
## save files and the bankroll; Real economy has its own saves, the normal
## start and no bankroll; switching reloads every progress autoload.
##
## Run headless:  godot --headless --path . res://tests/profile_test.tscn
## Points SaveProfile at throwaway user://profile_test_* files, so real saves
## and your profile choice are untouched.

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


func _run() -> void:
	print("== Economy profile test ==")
	# Defaults keep the original save paths for the playtest profile.
	check(SaveProfile.path_for("user://scrapline_save.json", "playtest") == "user://scrapline_save.json", "playtest keeps the original save file")
	check(SaveProfile.path_for("user://scrapline_save.json", "real") == "user://profiles/real/scrapline_save.json", "real economy saves under user://profiles/real/")

	# Sandbox every path this test touches.
	SaveProfile.choice_path = "user://profile_test_choice.json"
	SaveProfile.playtest_dir = "user://profile_test_play_"
	SaveProfile.real_dir = "user://profile_test_real/"
	if FileAccess.file_exists(SaveProfile.choice_path):
		DirAccess.remove_absolute(SaveProfile.choice_path)
	for f in ["scrapline_save.json", "scrapline_hub.json", "scrapline_loot.json"]:
		for p in [SaveProfile.playtest_dir + f, SaveProfile.real_dir + f]:
			if FileAccess.file_exists(p):
				DirAccess.remove_absolute(p)
	SaveProfile.reset_cache()
	check(SaveProfile.active() == "playtest", "no choice saved: defaults to playtest")
	SaveProfile.reload_saves()
	check(GameState.save_path == "user://profile_test_play_scrapline_save.json", "GameState follows the playtest profile")
	check(String(HubState.get("save_path")) == "user://profile_test_play_scrapline_hub.json", "HubState follows the playtest profile")
	check(LootVault.save_path == "user://profile_test_play_scrapline_loot.json", "LootVault follows the playtest profile")
	check(PlaytestMode.real_game(), "profile save files count as the real game")

	var bankroll_on := bool(PlaytestMode.config().get("enabled", false))
	if bankroll_on:
		check(PlaytestMode.enabled(), "bankroll is on in the playtest profile")
		PlaytestMode.apply()
		check(HubState.balance("credits") >= int(PlaytestMode.config()["credits"]), "playtest profile gets the bankroll")
	GameState.scrap = 4321
	GameState.save_game()
	var play_credits := HubState.balance("credits")

	# Switch to real economy: fresh pilot, own files, no bankroll.
	check(SaveProfile.switch_to("real"), "switch_to(real) changes the profile")
	check(not SaveProfile.switch_to("real"), "switching to the active profile is a no-op")
	check(SaveProfile.is_real(), "real economy is active")
	check(GameState.save_path == "user://profile_test_real/scrapline_save.json", "GameState now saves under the real profile")
	check(FileAccess.file_exists("user://profile_test_real/scrapline_hub.json"), "real profile wrote its own hub save")
	check(not PlaytestMode.enabled(), "bankroll is off in real economy")
	check(not PlaytestMode.apply(), "apply() does nothing in real economy")
	check(not HomeBase.ignore_level, "home base level gates are back on")
	check(HubState.balance("credits") == HubState.START_CREDITS, "real economy starts at %d Cr (has %d)" % [HubState.START_CREDITS, HubState.balance("credits")])
	check(GameState.scrap != 4321, "real economy doesn't see the playtest pilot's scrap")
	check(Progression.level() == 1, "real economy starts a level 1 pilot")
	var locked := 0
	for m in MapDB.map_ids():
		if not GameState.map_unlocked(String(m)):
			locked += 1
	check(locked > 0, "maps unlock by extracts again (%d locked)" % locked)
	HubState.change("credits", 50, "test")
	var real_credits := HubState.balance("credits")

	# The choice is remembered across launches.
	SaveProfile.reset_cache()
	check(SaveProfile.active() == "real", "choice persists in the profile file")

	# And back: the playtest pilot is exactly as left.
	check(SaveProfile.switch_to("playtest"), "switch back to playtest")
	check(GameState.scrap == 4321, "playtest pilot's scrap is intact")
	check(HubState.balance("credits") == play_credits, "playtest wallet intact")
	SaveProfile.switch_to("real")
	check(HubState.balance("credits") == real_credits, "real economy wallet intact after a round trip")

	# Clean up and restore defaults.
	for f in ["scrapline_save.json", "scrapline_hub.json", "scrapline_loot.json"]:
		for p in [SaveProfile.playtest_dir + f, SaveProfile.real_dir + f]:
			if FileAccess.file_exists(p):
				DirAccess.remove_absolute(p)
	DirAccess.remove_absolute(SaveProfile.choice_path)
	DirAccess.remove_absolute(SaveProfile.real_dir)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
