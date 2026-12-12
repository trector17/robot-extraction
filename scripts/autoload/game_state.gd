extends Node
## Persistent player state: stash (owned parts), current loadout, Scrap,
## run history. Also owns build-budget math and scene switching.
## Saved to user://scrapline_save.json after every change.

signal scene_change_requested(scene_name: String)

const DEFAULT_SAVE_PATH := "user://scrapline_save.json"
const SAVE_VERSION := 1

var save_path: String = DEFAULT_SAVE_PATH
var inventory: Dictionary = {}   # part_id -> owned count
var loadout: Dictionary = {}     # slot -> part_id ("" = empty)
var scrap: int = 0
var runs: int = 0
var extracts: int = 0
var last_report: String = ""
var deploying_junk: bool = false  # set by the garage just before deploying


func _ready() -> void:
	_setup_input()
	load_game()


# ---------------------------------------------------------------- input map
func _setup_input() -> void:
	_add_key("move_forward", KEY_W)
	_add_key("move_back", KEY_S)
	_add_key("move_left", KEY_A)
	_add_key("move_right", KEY_D)
	_add_key("boost", KEY_SHIFT)
	_add_key("interact", KEY_E)
	_add_key("release_mouse", KEY_ESCAPE)
	_add_mouse("fire_left", MOUSE_BUTTON_LEFT)
	_add_mouse("fire_right", MOUSE_BUTTON_RIGHT)


func _add_key(action: String, key: Key) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	InputMap.action_add_event(action, ev)


func _add_mouse(action: String, button: MouseButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)


# ------------------------------------------------------------ scene control
func request_scene(scene_name: String) -> void:
	scene_change_requested.emit(scene_name)


func deploy(junk: bool) -> void:
	deploying_junk = junk
	request_scene("yard")


func active_loadout() -> Dictionary:
	return PartDB.junkyard_loadout.duplicate() if deploying_junk else loadout.duplicate()


# --------------------------------------------------------- budgets / stats
## Computes build budgets for any loadout. Used by the garage UI and by
## robots at spawn, so the numbers you see are the numbers you get.
func compute_stats(lo: Dictionary) -> Dictionary:
	var weight := 0.0
	var draw := 0.0
	var total_hp := 0.0
	var rating := 0
	for slot in PartDB.SLOTS:
		var p := PartDB.get_part(String(lo.get(slot, "")))
		if p.is_empty():
			continue
		weight += float(p.get("weight", 0))
		draw += float(p.get("power", 0))
		total_hp += float(p.get("health", 0))
		rating += int(p.get("tier", 0))
	var chassis := PartDB.get_part(String(lo.get("chassis", "")))
	var legs := PartDB.get_part(String(lo.get("legs", "")))
	var core := PartDB.get_part(String(lo.get("core", "")))
	var capacity := float(chassis.get("capacity", 0))
	var output := float(core.get("output", 0))
	var base_speed := float(legs.get("speed", 0))

	# Overweight never blocks deploy; each 10% over costs 15% speed (min 40%).
	var speed_mult := 1.0
	var over_steps := 0
	if capacity > 0.0 and weight > capacity:
		over_steps = int(ceil((weight / capacity - 1.0) / 0.1))
		speed_mult = maxf(0.4, 1.0 - 0.15 * over_steps)

	var errors: Array[String] = []
	if chassis.is_empty():
		errors.append("No chassis fitted.")
	if legs.is_empty():
		errors.append("No locomotion fitted.")
	if core.is_empty():
		errors.append("No core fitted.")
	if String(lo.get("weapon_l", "")) == "" and String(lo.get("weapon_r", "")) == "":
		errors.append("Fit at least one weapon.")
	if draw > output:
		errors.append("Power over budget (%d / %d). Swap a part or fit a bigger core." % [int(draw), int(output)])

	return {
		"weight": weight,
		"capacity": capacity,
		"power_draw": draw,
		"power_output": output,
		"cooling": float(core.get("cooling", 10)),
		"speed": base_speed * speed_mult,
		"speed_mult": speed_mult,
		"over_steps": over_steps,
		"total_hp": total_hp,
		"cargo": int(chassis.get("cargo", 6)),
		"rating": rating,
		"errors": errors,
	}


func owned(id: String) -> int:
	return int(inventory.get(id, 0))


static func count_in_loadout(lo: Dictionary, id: String) -> int:
	var n := 0
	for slot in lo:
		if String(lo[slot]) == id:
			n += 1
	return n


## True if the stash owns enough copies for every part in the loadout.
func loadout_fits_inventory(lo: Dictionary) -> bool:
	for slot in lo:
		var id := String(lo[slot])
		if id != "" and count_in_loadout(lo, id) > owned(id):
			return false
	return true


# ------------------------------------------------------------- run results
## Called by the yard when a run ends.
## extracted: haul goes to the stash. Otherwise the haul is lost
## ("link severed"); equipped parts come home damaged (Outer Yard rule).
## lost_equipped: [{slot, id}] equipped parts that leave the stash (Red Yard
## death rule, decided by the deployment from data/maps.json).
func finish_run(extracted: bool, cargo_parts: Array, cargo_scrap: int, junk: bool, lost_equipped: Array = [], zone_name: String = "") -> void:
	runs += 1
	var names: Array[String] = []
	for id in cargo_parts:
		names.append(PartDB.part_name(String(id)))
	var haul := ", ".join(names) if names.size() > 0 else "no parts"
	if extracted:
		extracts += 1
		for id in cargo_parts:
			inventory[String(id)] = owned(String(id)) + 1
		scrap += cargo_scrap
		last_report = "EXTRACTED. Banked %s and %d Scrap." % [haul, cargo_scrap]
	else:
		last_report = "LINK SEVERED. Lost the haul: %s and %d Scrap." % [haul, cargo_scrap]
		if junk:
			last_report += " The junkyard bot cost nothing."
		elif lost_equipped.is_empty():
			last_report += " Your equipped parts were recovered (%s rule)." % (zone_name if zone_name != "" else "Outer Yard")
		else:
			var equipped_real := 0
			for es in loadout:
				var ep := PartDB.get_part(String(loadout[es]))
				if not ep.is_empty() and not bool(ep.get("junk", false)):
					equipped_real += 1
			var lost_names: Array[String] = []
			for e in lost_equipped:
				var lid := String(e.get("id", ""))
				lost_names.append(PartDB.part_name(lid))
				inventory[lid] = maxi(0, owned(lid) - 1)
				var lslot := String(e.get("slot", ""))
				if loadout.get(lslot, "") == lid and owned(lid) < count_in_loadout(loadout, lid):
					loadout[lslot] = ""
			last_report += " %s rule: equipped parts lost: %s." % [zone_name if zone_name != "" else "Red Yard", ", ".join(lost_names)]
			if equipped_real > lost_equipped.size():
				last_report += " Recall Tags saved the rest."
	if junk:
		last_report = "[Junkyard bot] " + last_report
	save_game()


# ------------------------------------------------------------------ saving
func new_game() -> void:
	inventory = {}
	for id in PartDB.starter_inventory:
		inventory[String(id)] = int(PartDB.starter_inventory[id])
	loadout = {}
	for slot in PartDB.SLOTS:
		loadout[slot] = String(PartDB.starter_loadout.get(slot, ""))
	scrap = 0
	runs = 0
	extracts = 0
	last_report = "New pilot registered. Starter parts are in your stash."
	save_game()


func save_game() -> void:
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f == null:
		push_error("GameState: cannot write save to %s" % save_path)
		return
	f.store_string(JSON.stringify({
		"version": SAVE_VERSION,
		"inventory": inventory,
		"loadout": loadout,
		"scrap": scrap,
		"runs": runs,
		"extracts": extracts,
		"last_report": last_report,
	}, "  "))


func load_game() -> void:
	if not FileAccess.file_exists(save_path):
		new_game()
		return
	var f := FileAccess.open(save_path, FileAccess.READ)
	var data: Variant = JSON.parse_string(f.get_as_text()) if f else null
	if typeof(data) != TYPE_DICTIONARY:
		push_warning("GameState: save unreadable, starting a new game")
		new_game()
		return
	inventory = {}
	var inv: Dictionary = data.get("inventory", {})
	for id in inv:
		if PartDB.parts.has(String(id)):
			inventory[String(id)] = int(inv[id])
	loadout = {}
	var lo: Dictionary = data.get("loadout", {})
	for slot in PartDB.SLOTS:
		loadout[slot] = String(lo.get(slot, ""))
	scrap = int(data.get("scrap", 0))
	runs = int(data.get("runs", 0))
	extracts = int(data.get("extracts", 0))
	last_report = String(data.get("last_report", ""))
	if not loadout_fits_inventory(loadout):
		loadout = PartDB.starter_loadout.duplicate()
