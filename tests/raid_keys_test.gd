extends Node
## Raid keys (playtest 12-18 #4): a sealed room opens only with the key of
## its exact tier. A higher key never opens, or is spent on, a lower door;
## named quest keys are unchanged. Tier ids compare by equality, so a tier
## inserted later (purple between blue and orange) can't leak.
##
## Run headless:  godot --headless --path . res://tests/raid_keys_test.tscn
## Uses separate save files, so your real save is untouched.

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
	print("== Raid keys test ==")
	GameState.save_path = "user://raid_keys_test_save.json"
	LootVault.save_path = "user://raid_keys_test_loot.json"
	HubState.set("save_path", "user://raid_keys_test_hub.json")
	HubState.new_game()
	GameState.new_game()
	LootVault.new_game()
	Loot.reload()
	_keyring()
	_inserted_tier()
	_rooms()
	_text()
	LootVault.items.clear()
	LootVault.run_reset()
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _reset() -> void:
	LootVault.items.clear()
	LootVault.run_reset()


func _keyring() -> void:
	_reset()
	LootVault.add_item("ember_sigil", 1)
	LootVault.add_item("gilded_key", 1)
	for t in [1, 2, 3, 4, 5]:
		check(Keyring.key_for_tier(t) != "ember_sigil", "an Ember Sigil doesn't fit a tier %d room" % t)
	check(Keyring.key_for_tier(6) == "ember_sigil", "an Ember Sigil fits an Ember Sanctum (tier 6 with Elite inserted)")
	check(Keyring.key_for_tier(1) == "" and Keyring.key_for_tier(3) == "", "higher keys don't open lower rooms")
	check(Keyring.key_for_tier(5) == "gilded_key", "the Gilded Key fits its own tier (5)")
	LootVault.add_item("rust_key", 1)
	check(Keyring.key_for_tier(1) == "rust_key", "with the matching key held, that key is used")
	check(Keyring.key_for_tier(2) == "", "a lower key doesn't open a higher room")
	check(Keyring.fits("rust_key", 1) and not Keyring.fits("rust_key", 2) and not Keyring.fits("brass_key", 1), "fits() is exact")
	check(not Keyring.fits("foremans_key", 4), "named quest keys never count as tier keys")
	check(Keyring.same_tier(2, 2.0) and not Keyring.same_tier(2, 3) and Keyring.same_tier("purple", "purple") and not Keyring.same_tier("3", 4), "tier ids compare by equality (int/float/string)")
	_reset()


## A new tier id slotted in (e.g. purple between blue and orange) must only
## open its own rooms, and neighbours must not open it.
func _inserted_tier() -> void:
	_reset()
	var items := Loot.section("items")
	items["test_purple_key"] = {"name": "Test Purple Key", "type": "key", "tier": 3, "opens_tier": "purple"}
	LootVault.add_item("test_purple_key", 1)
	LootVault.add_item("ember_sigil", 1)
	check(Keyring.key_for_tier("purple") == "test_purple_key", "an inserted tier's key opens its own rooms")
	check(Keyring.key_for_tier(3) == "" and Keyring.key_for_tier(2) == "", "an inserted tier's key opens no numbered tier")
	check(Keyring.key_name_for_tier("purple") == "Test Purple Key", "an inserted tier names its own key")
	items.erase("test_purple_key")
	_reset()


func _make_room(tier: Variant, def: Dictionary = {}) -> LockedRoom:
	var b := {"center": Vector3(0, 0, 0), "size": Vector3(10, 4, 8), "rot": 0.0, "doors": [Vector3(5, 0, 0)]}
	var d := def.duplicate()
	if not d.has("name"):
		d["name"] = "Padlocked Storeroom"
	var r := LockedRoom.create(b, int(tier), d, "rustfield", "outer")
	add_child(r)
	return r


func _rooms() -> void:
	_reset()
	var room := _make_room(1)
	var door: Node = room.doors[0]
	LootVault.run_add_item("ember_sigil", 1)
	LootVault.add_item("brass_key", 1)
	var prompt := String(door.call("interact_prompt", null))
	check(prompt.begins_with("Sealed: Padlocked Storeroom. Needs Rust Key"), "holding only higher keys: the prompt asks for the matching key ('%s')" % prompt)
	check(prompt.contains("own tier"), "the prompt says keys only fit their own tier")
	check(not prompt.contains("or better"), "no 'or better' left in the prompt")
	check(float(door.call("interact_time", null)) < 0.0, "no hold timer without the matching key")
	check(not room.unlock(null) and not room.is_open, "a higher key doesn't unlock a lower door")
	check(Keyring.count("ember_sigil") == 1 and Keyring.count("brass_key") == 1, "and the higher keys are not spent")
	LootVault.run_add_item("rust_key", 1)
	prompt = String(door.call("interact_prompt", null))
	check(prompt.contains("Hold [E] to unlock Padlocked Storeroom with Rust Key"), "with the matching key the prompt offers it ('%s')" % prompt)
	check(room.unlock(null) and room.is_open, "the matching key opens the door")
	check(Keyring.count("rust_key") == 0 and Keyring.count("ember_sigil") == 1 and Keyring.count("brass_key") == 1, "only the matching key is spent")
	room.queue_free()
	_reset()
	var bare := _make_room(2, {"name": "Brass-Bolted Office"})
	var p2 := String((bare.doors[0] as Node).call("interact_prompt", null))
	check(p2 == "Sealed: Brass-Bolted Office. Needs Brass Key", "no keys at all: plain 'Needs' line ('%s')" % p2)
	check((bare.doors[0] as Node).find_children("*", "Label3D", true, false).all(func(l: Label3D) -> bool: return l.text in ["SEALED", "LOCKED"]), "no text hangs over a sealed door: the prompt names it")
	bare.queue_free()
	# Quest rooms: named key only, unchanged.
	_reset()
	var q := _make_room(4, {"name": "Foreman's Office", "quest": "foreman", "key": "foremans_key"})
	LootVault.add_item("gilded_key", 1)
	LootVault.add_item("ember_sigil", 1)
	check(not q.unlock(null), "tier keys (even same-tier) don't open a quest room")
	check(String((q.doors[0] as Node).call("interact_prompt", null)) == "Sealed: Foreman's Office. Needs Foreman's Key", "a quest door asks for its named key")
	LootVault.add_item("foremans_key", 1)
	check(q.unlock(null) and Keyring.count("foremans_key") == 0 and Keyring.count("gilded_key") == 1, "the named key opens it and only it is spent")
	q.queue_free()
	_reset()


func _text() -> void:


	var src := FileAccess.get_file_as_string("res://scripts/ui/field_manual.gd") + FileAccess.get_file_as_string("res://scripts/ui/tips.gd") + FileAccess.get_file_as_string("res://data/loot/treasure.json")
	check(not src.contains("or higher ([b]Rust Key") and not src.contains("matches or exceeds") and not src.contains("tier >= room tier"), "help text, tips and data notes no longer promise higher keys fit lower doors")
	check(src.contains("own tier") or src.contains("exact tier"), "help text explains keys fit their own tier")
