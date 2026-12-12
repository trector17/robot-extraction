extends Node
## Persistent player state: stash (owned parts), current loadout, Scrap,
## run history. Also owns build-budget math and scene switching.
## Saved to user://scrapline_save.json after every change.

signal scene_change_requested(scene_name: String)

const DEFAULT_SAVE_PATH := "user://scrapline_save.json"
const SAVE_VERSION := 2

var save_path: String = DEFAULT_SAVE_PATH
var inventory: Array = []        # owned part instances (see add_part)
var equipped: Dictionary = {}    # slot -> instance uid ("" = empty)
var loadout: Dictionary = {}     # slot -> part id, mirror of `equipped`
var next_uid: int = 1
var research_done: Array = []    # completed research project ids
var companion: Dictionary = {}   # companion bot build + logic chip rules
var scrap: int = 0
var runs: int = 0
var extracts: int = 0
var scrap_banked: int = 0       # lifetime Scrap banked from extracted runs (contracts)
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
## Build math lives in scripts/builder/build_stats.gd. Pass instances
## (slot -> owned instance) to include condition, stars, refine and affixes.
func compute_stats(lo: Dictionary, instances: Dictionary = {}) -> Dictionary:
	return BuildStats.compute(lo, instances)


# ------------------------------------------------------- part instances
## Every owned part is a unique instance:
##   {"uid": "p_12", "id": "ion_laser", "condition": 0.0-1.0,
##    "stars": 0, "refine": 0, "affixes": []}
## `equipped` maps slot -> uid. `loadout` (slot -> part id) is a mirror kept
## in sync by _sync_loadout() so robots and older code can keep using ids.

## Builds a fresh instance dict (not yet in the stash).
func make_instance(id: String, condition: float = 1.0) -> Dictionary:
	return {"uid": "", "id": id, "condition": clampf(condition, 0.0, 1.0), "stars": 0, "refine": 0, "affixes": []}


## Adds a part to the stash. Accepts a part id or an instance dict (for
## example from Loot.make_instance). Returns the new uid.
func add_part(part: Variant, condition: float = 1.0) -> String:
	var inst: Dictionary
	if part is Dictionary:
		inst = (part as Dictionary).duplicate(true)
		for k in ["condition", "stars", "refine", "affixes"]:
			if not inst.has(k):
				inst[k] = make_instance("")[k]
	else:
		inst = make_instance(String(part), condition)
	if String(PartDB.get_part(String(inst.get("id", ""))).get("slot", "")) == "chip":
		inst["condition"] = 1.0  # chips don't wear (see Workshop.is_upgradable)
	if not PartDB.parts.has(String(inst.get("id", ""))):
		push_warning("GameState.add_part: unknown part %s" % inst.get("id", ""))
		return ""
	if String(inst.get("uid", "")) == "" or get_instance(String(inst["uid"])).size() > 0:
		inst["uid"] = "p_%d" % next_uid
		next_uid += 1
	inventory.append(inst)
	return String(inst["uid"])


## Removes an instance from the stash (unequipping it first).
func remove_part(uid: String) -> Dictionary:
	for i in inventory.size():
		if String(inventory[i]["uid"]) == uid:
			for slot in equipped:
				if String(equipped[slot]) == uid:
					equipped[slot] = ""
			_sync_loadout()
			return inventory.pop_at(i)
	return {}


func get_instance(uid: String) -> Dictionary:
	if uid == "":
		return {}
	for inst in inventory:
		if String(inst["uid"]) == uid:
			return inst
	return {}


func instances_of(id: String) -> Array:
	return inventory.filter(func(inst: Dictionary) -> bool: return String(inst["id"]) == id)


func owned(id: String) -> int:
	return instances_of(id).size()


func equipped_slot(uid: String) -> String:
	for slot in equipped:
		if uid != "" and String(equipped[slot]) == uid:
			return String(slot)
	return ""


func is_equipped(uid: String) -> bool:
	return equipped_slot(uid) != ""


## Fits an owned instance into a slot (or clears it with uid ""). Returns
## an error message, or "" on success. Moving a part between the two arm
## slots is allowed.
func equip(slot: String, uid: String) -> String:
	if not PartDB.SLOT_TYPES.has(slot):
		return "Unknown slot %s." % slot
	if uid == "":
		equipped[slot] = ""
		_sync_loadout()
		return ""
	var inst := get_instance(uid)
	if inst.is_empty():
		return "You don't own that part."
	var p := PartDB.get_part(String(inst["id"]))
	if String(p.get("slot", "")) != String(PartDB.SLOT_TYPES[slot]):
		return "%s doesn't fit the %s slot." % [p.get("name", "?"), PartDB.SLOT_LABELS[slot]]
	var other := equipped_slot(uid)
	if other != "" and other != slot:
		equipped[other] = ""
	equipped[slot] = uid
	_sync_loadout()
	return ""


## Fits the best-condition owned copy of a part id (used by tests and presets).
func equip_id(slot: String, id: String) -> String:
	if id == "":
		return equip(slot, "")
	var best := ""
	var best_score := -1.0
	for inst in instances_of(id):
		var u := String(inst["uid"])
		var free := not is_equipped(u) or equipped_slot(u) == slot
		if not free:
			continue
		var score := float(inst["condition"]) + int(inst["stars"]) + int(inst["refine"])
		if score > best_score:
			best = u
			best_score = score
	if best == "":
		return "You don't own a spare %s." % PartDB.part_name(id)
	return equip(slot, best)


## After loading, fit the best owned part into any required slot left
## empty (e.g. a saved part no longer exists), so deploy isn't stuck.
func _fill_empty_required_slots() -> void:
	for slot in PartDB.SLOTS:
		if PartDB.OPTIONAL_SLOTS.has(slot) or String(equipped.get(slot, "")) != "":
			continue
		var best := ""
		var best_tier := -1
		for inst in inventory:
			var p := PartDB.get_part(String(inst["id"]))
			if String(p.get("slot", "")) == String(PartDB.SLOT_TYPES[slot]) and not is_equipped(String(inst["uid"])) and int(p.get("tier", 0)) > best_tier:
				best = String(inst["uid"])
				best_tier = int(p.get("tier", 0))
		if best != "":
			equip(slot, best)


func _sync_loadout() -> void:
	for slot in PartDB.SLOTS:
		var uid := String(equipped.get(slot, ""))
		var inst := get_instance(uid)
		if inst.is_empty():
			equipped[slot] = ""
			loadout[slot] = ""
		else:
			loadout[slot] = String(inst["id"])


## slot -> instance for the build that is about to deploy (empty for junk).
func active_instances() -> Dictionary:
	if deploying_junk:
		return {}
	return equipped_instances()


func equipped_instances() -> Dictionary:
	var out := {}
	for slot in equipped:
		var inst := get_instance(String(equipped[slot]))
		if not inst.is_empty():
			out[slot] = inst
	return out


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


## Condition lost by each equipped part after a run.
const WEAR_EXTRACTED := 0.06
const WEAR_SEVERED := 0.25
## Salvage comes home damaged (design doc: stripped parts need repairs).
const SALVAGE_CONDITION := Vector2(0.55, 0.9)


func apply_wear(amount: float) -> void:
	for inst in equipped_instances().values():
		if String(PartDB.get_part(String(inst["id"])).get("slot", "")) == "chip":
			continue
		inst["condition"] = maxf(0.0, float(inst["condition"]) - amount)


# ------------------------------------------------------------- run results
## Called by the yard when a run ends.
## extracted: haul goes to the stash. Otherwise the haul is lost
## ("link severed"); equipped parts come home damaged (Outer Yard rule).
## lost_equipped: [{slot, id}] equipped parts that leave the stash (Red Yard
## death rule, decided by the deployment from data/maps.json).
func finish_run(extracted: bool, cargo_parts: Array, cargo_scrap: int, junk: bool, lost_equipped: Array = [], zone_name: String = "") -> void:
	runs += 1
	var names: Array[String] = []
	for part in cargo_parts:
		names.append(PartDB.part_name(String(part["id"]) if part is Dictionary else String(part)))
	var haul := ", ".join(names) if names.size() > 0 else "no parts"
	if extracted:
		extracts += 1
		for part in cargo_parts:
			if part is Dictionary:
				add_part(part)
			else:
				add_part(String(part), randf_range(SALVAGE_CONDITION.x, SALVAGE_CONDITION.y))
		scrap += cargo_scrap
		scrap_banked += cargo_scrap
		if not junk:
			apply_wear(WEAR_EXTRACTED)
		last_report = "EXTRACTED. Banked %s and %d Scrap." % [haul, cargo_scrap]
	else:
		last_report = "LINK SEVERED. Lost the haul: %s and %d Scrap." % [haul, cargo_scrap]
		if junk:
			last_report += " The junkyard bot cost nothing."
		elif lost_equipped.is_empty():
			last_report += " Your equipped parts were recovered but badly worn (%s rule)." % (zone_name if zone_name != "" else "Outer Yard")
			apply_wear(WEAR_SEVERED)
		else:
			# Red Yard rule: the fitted instance in each lost slot leaves the stash.
			var equipped_real := 0
			for es in loadout:
				var ep := PartDB.get_part(String(loadout[es]))
				if not ep.is_empty() and not bool(ep.get("junk", false)):
					equipped_real += 1
			var lost_names: Array[String] = []
			for e in lost_equipped:
				var lid := String(e.get("id", ""))
				var lslot := String(e.get("slot", ""))
				lost_names.append(PartDB.part_name(lid))
				var uid := String(equipped.get(lslot, ""))
				if uid == "" or String(get_instance(uid).get("id", "")) != lid:
					var copies := instances_of(lid)
					uid = String(copies[0]["uid"]) if copies.size() > 0 else ""
				if uid != "":
					remove_part(uid)
			apply_wear(WEAR_SEVERED)
			last_report += " %s rule: equipped parts lost: %s." % [zone_name if zone_name != "" else "Red Yard", ", ".join(lost_names)]
			if equipped_real > lost_equipped.size():
				last_report += " Recall Tags saved the rest."
	if junk:
		last_report = "[Junkyard bot] " + last_report
	var lv := get_node_or_null("/root/LootVault")  # loot: valuables and crates
	if lv:
		last_report += String(lv.call("bank_run", extracted))
	save_game()


# ------------------------------------------------------------------ saving
func new_game() -> void:
	inventory = []
	equipped = {}
	loadout = {}
	next_uid = 1
	research_done = []
	companion = {}
	var ids: Array = PartDB.starter_inventory.keys()
	ids.sort()
	for id in ids:
		for i in int(PartDB.starter_inventory[id]):
			add_part(String(id))
	for slot in PartDB.SLOTS:
		equip_id(slot, String(PartDB.starter_loadout.get(slot, "")))
	_sync_loadout()
	scrap = 0
	runs = 0
	extracts = 0
	scrap_banked = 0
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
		"equipped": equipped,
		"next_uid": next_uid,
		"research_done": research_done,
		"companion": companion,
		"scrap": scrap,
		"runs": runs,
		"extracts": extracts,
		"scrap_banked": scrap_banked,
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
	inventory = []
	equipped = {}
	loadout = {}
	next_uid = int(data.get("next_uid", 1))
	research_done = data.get("research_done", [])
	companion = data.get("companion", {})
	var inv: Variant = data.get("inventory", [])
	if inv is Dictionary:
		# Save version 1: {part_id: count} + loadout of ids. Migrate to instances.
		for id in inv:
			if PartDB.parts.has(String(id)):
				for i in int(inv[id]):
					add_part(String(id))
		var old_lo: Dictionary = data.get("loadout", {})
		for slot in PartDB.SLOTS:
			equip_id(slot, String(old_lo.get(slot, "")))
		# Parts new in v2 (the starter AI chip) are granted so upgraded
		# pilots match new ones.
		for id in PartDB.starter_inventory:
			var p := PartDB.get_part(String(id))
			if String(p.get("slot", "")) == "chip" and owned(String(id)) == 0:
				add_part(String(id))
		if String(equipped.get("chip", "")) == "":
			equip_id("chip", String(PartDB.starter_loadout.get("chip", "")))
	else:
		for inst in inv:
			if inst is Dictionary and PartDB.parts.has(String(inst.get("id", ""))):
				inventory.append(inst)
				var n := String(inst.get("uid", "")).trim_prefix("p_").to_int()
				next_uid = maxi(next_uid, n + 1)
		# Re-fit through equip() so a bad save can't put a part in the wrong
		# slot or fit one uid twice.
		var eq: Dictionary = data.get("equipped", {})
		for slot in PartDB.SLOTS:
			if equip(slot, String(eq.get(slot, ""))) != "":
				equipped[slot] = ""
	_fill_empty_required_slots()
	_sync_loadout()
	scrap = int(data.get("scrap", 0))
	runs = int(data.get("runs", 0))
	extracts = int(data.get("extracts", 0))
	scrap_banked = int(data.get("scrap_banked", 0))
	last_report = String(data.get("last_report", ""))

