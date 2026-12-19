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
var blueprints: Array = []       # C83: part ids learned by tearing parts down (scripts/builder/blueprints.gd)
## Starter parts for slots added after launch (AI chip, head) already given
## to this pilot, so older saves get them exactly once.
var starters_granted: Array = []
var _loading: bool = false   # true while load_game() re-fits saved parts (skips the home tier gate)
const LATE_STARTER_SLOTS: Array[String] = ["chip", "head"]
var companion: Dictionary = {}   # companion bot build + logic chip rules
## Loose attachments in the stash ({uid "a_N", id}). Mounted ones live in
## their part instance's "mods" (see scripts/inventory/attachments.gd).
var attachments: Array = []
var next_att_uid: int = 1
## Garage stash grid layout: {key: [x, y, rot]} (scripts/inventory/grid_bag.gd).
var stash_layout: Dictionary = {}
var scrap: int = 0
var runs: int = 0
var extracts: int = 0
var scrap_banked: int = 0       # lifetime Scrap banked from extracted runs (contracts)
var last_report: String = ""   # full LAST RUN text (base board, plaza talk)
var last_run_brief: Dictionary = {}  # {extracted, items, scrap, junk}: hub arrival one-liner (hub_report)
var deploying_junk: bool = false  # set by the garage just before deploying
# gadgets: spare gadgets {id: count} and the 4-slot belt [{id, count}] (scripts/gadgets/gadget_stock.gd)
var gadgets: Dictionary = {}
var gadget_belt: Array = []
## C84 loadout bag: stash uids packed into the cargo bag for the next run
## (scripts/garage/loadout_bag.gd). Lost on a sever, kept on extract.
var packed_bag: Array = []
var deploy_map: String = ""       # map picked in the mech bay ("" = default map); DeployWorld reads it
## Run integrity (scripts/deploy/run_guard.gd): the run in progress, saved the
## moment a deployment starts and cleared by finish_run. If the save still has
## one on boot, the game was closed mid-run and the link counts as severed.
## {map, zone, zone_name, junk, committed_red}
var active_run: Dictionary = {}
## Recall Tags clipped onto build slots in the mech bay (C7), in the order
## they were clipped. A Red Yard death keeps the parts in these slots first;
## any tags left over still go to the highest-tier parts.
var recall_slots: Array = []
## C57: wrecks of lost bots still lying in a map (scripts/deploy/wreck_recovery.gd).
var lost_wrecks: Array = []
var _boot_save_path: String = ""   # the save the boot-time settle belongs to


func _ready() -> void:
	_setup_input()
	save_path = SaveProfile.path_for(DEFAULT_SAVE_PATH)  # economy profile (scripts/dev/save_profile.gd)
	load_game()
	_boot_save_path = save_path
	# After every autoload (LootVault, HubState) is up: settle a run the game
	# was closed in the middle of.
	(func() -> void:
		if save_path == _boot_save_path:  # tests swap in their own save first
			settle_abandoned_run()).call_deferred()


# ---------------------------------------------------------------- input map
func _setup_input() -> void:
	# Keyboard, mouse and gamepad bindings live in the controls module.
	load("res://scripts/input/input_setup.gd").register_actions()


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


## Maps unlock when every ladder rule in data/maps.json is met: lifetime
## extractions, Fame rank, pilot level, extractions on the previous map and
## its boss key (C42 + C65, rules and lock text in MapAccess).
## Everything is open while the playtest bankroll is on.
func map_unlocked(map_id: String) -> bool:
	if MapDB.get_map(map_id).is_empty():
		return false
	if PlaytestMode.enabled() and PlaytestMode.real_game():
		return true
	return MapAccess.requirements_met(map_id)


## The map the next deployment goes to (falls back to the default map).
# ----------------------------------------------------------- Recall Tags (C7)
## How many Recall Tags a Red Yard death on `map_id` can use: the zone's free
## tags plus spare tags in the vault (capped, see RunGuard).
func recall_capacity(map_id: String = "") -> int:
	var mid := map_id if map_id != "" else current_deploy_map()
	return int(MapDB.death_rules(mid, "red").get("recall_tags", 0)) + RunGuard.spare_tags()


## Clips a Recall Tag onto `slot`, or unclips it if one is there.
## Returns "" on success, or why it can't (no tags left, empty slot, junk part).
func toggle_recall(slot: String) -> String:
	if recall_slots.has(slot):
		recall_slots.erase(slot)
		save_game()
		return ""
	if not PartDB.SLOTS.has(slot):
		return "That isn't a build slot."
	var id := String(loadout.get(slot, ""))
	if id == "":
		return "Fit a part to %s before clipping a Recall Tag to it." % PartDB.SLOT_LABELS.get(slot, slot)
	if bool(PartDB.get_part(id).get("junk", false)):
		return "Junk parts are never lost, so they don't need a Recall Tag."
	var cap := recall_capacity()
	if cap <= 0:
		return "You have no Recall Tags for this map. Buy spares at the Quartermaster."
	# Dead clips (the slot is now empty or holds a junk part) free their tag.
	recall_slots = active_recall_slots()
	if recall_slots.size() >= cap:
		if cap == 1:
			return "Your Recall Tag is already clipped on. Click its TAG to unclip it first, or buy spares at the Quartermaster."
		return "All %d Recall Tags are clipped on. Click a tagged slot's TAG to move one." % cap
	recall_slots.append(slot)
	save_game()
	return ""


## Tagged slots that actually hold a part a tag can save, in priority order.
func active_recall_slots() -> Array:
	var out: Array = []
	for sl in recall_slots:
		var id := String(loadout.get(sl, ""))
		if id != "" and not bool(PartDB.get_part(id).get("junk", false)):
			out.append(sl)
	return out


func current_deploy_map() -> String:
	return deploy_map if deploy_map != "" and map_unlocked(deploy_map) else MapDB.default_map()


func set_deploy_map(map_id: String) -> bool:
	if not map_unlocked(map_id):
		return false
	deploy_map = map_id
	save_game()
	return true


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
	inst.erase("jury")  # C123: a part entering the stash isn't fitted (equip() sets it again)
	PartCodex.note_owned(String(inst["id"]), _loading)  # C92: owning a part discovers it
	if String(inst.get("uid", "")) == "" or get_instance(String(inst["uid"])).size() > 0:
		inst["uid"] = "p_%d" % next_uid
		next_uid += 1
	inventory.append(inst)
	return String(inst["uid"])


## Removes an instance from the stash (unequipping it first). Attachments
## mounted on it go back to the loose stash unless keep_mods is false (the
## part is lost with everything on it, e.g. the Red Yard death rule).
func remove_part(uid: String, keep_mods: bool = true) -> Dictionary:
	for i in inventory.size():
		if String(inventory[i]["uid"]) == uid:
			for slot in equipped:
				if String(equipped[slot]) == uid:
					equipped[slot] = ""
			_sync_loadout()
			var inst: Dictionary = inventory.pop_at(i)
			if keep_mods:
				for a in Attachments.mods_of(inst).values():
					add_attachment(a)
				inst["mods"] = {}
				Holds.dump_to_stash(inst)  # a chassis hold empties into the stash too
			stash_layout.erase(uid)
			return inst
	return {}


## C40 lock flag: a locked copy can't be sold, fenced, broken down, recycled
## or used up as fusion fodder. Returns the new state.
func toggle_lock(uid: String) -> bool:
	var inst := get_instance(uid)
	if inst.is_empty():
		return false
	inst["locked"] = not bool(inst.get("locked", false))
	if not bool(inst["locked"]):
		inst.erase("locked")
	save_game()
	return is_locked(uid)


func is_locked(uid: String) -> bool:
	return bool(get_instance(uid).get("locked", false))


const LOCKED_WHY := "Locked: unlock it in the Workshop (Break down tab) first."


# ------------------------------------------------------------ storage bays
## Robot Storage (Customize loadouts): a part fitted to a robot standing in a
## storage bay belongs to that robot. While it isn't on the active robot it is
## "stored": hidden from the stash and it can't be sold, broken down,
## recycled, used as fuse fodder or fitted to another robot (Tyler 12/17).
## Only a bay that is built holds a robot. A loadout saved in the mech bay
## under a number with no built bay is a template: it names parts but owns
## none, so its parts stay in the stash.

## apply_loadout(i) sets this so bay i's own parts can be fitted.
var fit_bay: int = -1


## True if saved loadout `i` is only a template (no storage bay built for it).
func is_template(i: int) -> bool:
	return i >= int(HomeBase.station_value("storage", "bays", 0))


## Index of the storage bay whose robot `uid` is fitted to, or -1.
## `templates`: look through template loadouts too.
func stored_bay(uid: String, templates: bool = false) -> int:
	if uid == "":
		return -1
	for i in Customize.LOADOUT_SLOTS:
		if not templates and is_template(i):
			continue
		var eq: Variant = Customize.get_loadout(i).get("equipped", {})
		if eq is Dictionary:
			for s in eq:
				if String(eq[s]) == uid:
					return i
	return -1


## The bay the active robot came from: the bay that claims most of its
## fitted parts (lowest index on a tie), or -1.
func active_bay(templates: bool = false) -> int:
	var counts := {}
	for s in equipped:
		var b := stored_bay(String(equipped[s]), templates)
		if b >= 0:
			counts[b] = int(counts.get(b, 0)) + 1
	var best := -1
	for b in counts:
		if best < 0 or int(counts[b]) > int(counts[best]) or (int(counts[b]) == int(counts[best]) and int(b) < best):
			best = int(b)
	return best


## True if `uid` is fitted to a robot in a storage bay and is not on the
## active robot.
func is_stored(uid: String) -> bool:
	return uid != "" and not is_equipped(uid) and stored_bay(uid) >= 0


## True if the part is on the active robot or on a stored robot.
func is_in_use(uid: String) -> bool:
	return is_equipped(uid) or is_stored(uid)


func stored_why(uid: String) -> String:
	var b := stored_bay(uid)
	if b < 0:
		return ""
	var inst := get_instance(uid)
	return "%s is fitted to the robot in storage bay %d. Make that robot active or clear the bay first." % [PartDB.part_name(String(inst.get("id", ""))), b + 1]


# ------------------------------------------------------------ attachments
## Adds a loose attachment to the stash (an id or an instance). Returns uid.
func add_attachment(att: Variant) -> String:
	var a: Dictionary = (att as Dictionary).duplicate(true) if att is Dictionary else {"uid": "", "id": String(att)}
	if not Attachments.exists(String(a.get("id", ""))):
		push_warning("GameState.add_attachment: unknown attachment %s" % a.get("id", ""))
		return ""
	a.erase("found")
	var uid := String(a.get("uid", ""))
	if _att_uid_num(uid) <= 0 or not get_attachment(uid).is_empty() or _mounted_uid_exists(uid):
		a["uid"] = "a_%d" % next_att_uid
		next_att_uid += 1
	attachments.append(a)
	return String(a["uid"])


func get_attachment(uid: String) -> Dictionary:
	for a in attachments:
		if String(a["uid"]) == uid:
			return a
	return {}


func remove_attachment(uid: String) -> Dictionary:
	for i in attachments.size():
		if String(attachments[i]["uid"]) == uid:
			stash_layout.erase(uid)
			return attachments.pop_at(i)
	return {}


## A fresh stash uid for an attachment ("a_N").
func claim_att_uid() -> String:
	next_att_uid += 1
	return "a_%d" % (next_att_uid - 1)


## N for a stash uid "a_N", else 0 (run-made uids get a stash uid on banking).
static func _att_uid_num(uid: String) -> int:
	var n := uid.trim_prefix("a_")
	return n.to_int() if uid.begins_with("a_") and n.is_valid_int() else 0


func _mounted_uid_exists(uid: String) -> bool:
	for inst in inventory:
		for a in Attachments.mods_of(inst).values():
			if String(a.get("uid", "")) == uid:
				return true
	return false


## Mounts a loose stash attachment on an owned part. Returns "" or an error.
func attach_mod(part_uid: String, socket: String, att_uid: String) -> String:
	var inst := get_instance(part_uid)
	if inst.is_empty():
		return "You don't own that part."
	var a := get_attachment(att_uid)
	if a.is_empty():
		return "That attachment isn't in your stash."
	var err := Attachments.mount(inst, socket, a)
	if err == "":
		remove_attachment(att_uid)
		save_game()
	return err


## Takes the attachment out of a part's socket and puts it in the stash.
func detach_mod(part_uid: String, socket: String) -> String:
	var inst := get_instance(part_uid)
	if inst.is_empty():
		return "You don't own that part."
	var a := Attachments.unmount(inst, socket)
	if a.is_empty():
		return "Nothing in that socket."
	add_attachment(a)
	save_game()
	return ""


## Tyler 12/18: a part taken off the robot goes to the stash bare; each
## attachment on it comes off as its own loose stash item. Returns how many
## came off. A part still fitted to a robot in a storage bay keeps its mods
## (it isn't going to the stash), and so does a part that's still equipped.
## An attachment the game no longer knows stays mounted rather than vanish.
func strip_mods(uid: String) -> int:
	var inst := get_instance(uid)
	if inst.is_empty() or is_in_use(uid):
		return 0
	var n := 0
	for socket in Attachments.mods_of(inst).keys():
		var a: Dictionary = Attachments.mods_of(inst)[socket]
		if not Attachments.exists(String(a.get("id", ""))):
			continue
		Attachments.unmount(inst, String(socket))
		if add_attachment(a) != "":
			n += 1
	return n


## Strips the mods (strip_mods) off every part that was fitted in `before`
## (a copy of `equipped`) and no longer is. Returns the total moved.
func strip_removed_mods(before: Dictionary) -> int:
	var n := 0
	for slot in before:
		var u := String(before[slot])
		if u != "" and not is_equipped(u):
			n += strip_mods(u)
	return n


## "3 attachments moved to stash" (or "" for none), for status lines.
static func mods_moved_text(n: int) -> String:
	if n <= 0:
		return ""
	return "%d attachment%s moved to stash" % [n, "" if n == 1 else "s"]


## Breaks a loose attachment down for Scrap. Returns the Scrap gained (0 = failed).
func break_down_attachment(uid: String) -> int:
	var a := remove_attachment(uid)
	if a.is_empty():
		return 0
	var gain := Attachments.scrap_value(String(a["id"]))
	scrap += gain
	save_game()
	return gain


func _grant_starter_attachments() -> void:
	for id in Attachments.data().get("starter", []):
		add_attachment(String(id))


# gadgets: loot / rewards can drop gadgets into the stash with this.
func add_gadget(id: String, n: int = 1) -> bool:
	return GadgetStock.add(id, n)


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
## The assembly tier lock is always enforced (playtest mode too). Pass
## jury = true to fit a part one tier over your assembly "jury-rigged":
## its affixes are off and its condition counts as at most 60%
## (HomeBase.JURY_*, applied in BuildStats.effective_part).
## C123: a fresh jury-rig costs Scrap (HomeBase.jury_cost, data/home);
## pay = false re-fits one already paid for (field settle).
func equip(slot: String, uid: String, jury: bool = false, pay: bool = true) -> String:
	if not PartDB.SLOT_TYPES.has(slot):
		return "Unknown slot %s." % slot
	if uid == "":
		_clear_jury(String(equipped.get(slot, "")))
		equipped[slot] = ""
		_sync_loadout()
		return ""
	var inst := get_instance(uid)
	if inst.is_empty():
		return "You don't own that part."
	# A part on a robot in a storage bay fits only that robot.
	if not _loading and not is_equipped(uid):
		var bay := stored_bay(uid)
		if bay >= 0 and bay != fit_bay and bay != active_bay():
			return stored_why(uid)
	var p := PartDB.get_part(String(inst["id"]))
	if String(p.get("slot", "")) != String(PartDB.SLOT_TYPES[slot]):
		return "%s doesn't fit the %s slot." % [p.get("name", "?"), PartDB.SLOT_LABELS[slot]]
	# home: part tiers above your assembly (Pilot Bay frame / home Robot Assembly) can't be fitted.
	# Skipped while loading a save: HubState (home progress) loads after GameState,
	# and parts that were fitted when saved stay fitted.
	var tier := int(p.get("tier", 1))
	var tier_why := "" if _loading else HomeBase.tier_block_reason(tier)
	if tier_why != "" and equipped_slot(uid) == "":
		if not jury:
			return tier_why
		if not HomeBase.can_jury_rig(tier):
			return "Too far over your assembly to jury-rig. " + tier_why
		# Not fitted, so this is a fresh fit: a "jury" flag left on a stashed
		# part (jury-rigged in the field, bagged, extracted) is no receipt.
		if pay:
			var short := HomeBase.jury_pay_block(tier)
			if short != "":
				return short
			HomeBase.pay_jury(tier, String(p.get("name", "")))
		inst["jury"] = true
	elif tier_why == "" and not _loading:
		inst.erase("jury")  # fits properly now (assembly upgraded)
	var other := equipped_slot(uid)
	if other != "" and other != slot:
		equipped[other] = ""
	var prev := String(equipped.get(slot, ""))
	if prev != uid:
		_clear_jury(prev)
	equipped[slot] = uid
	# A worn chassis is the cargo bag, not a container: its hold empties
	# into the stash (inventory: Holds).
	if not _loading and not Holds.is_empty(inst):
		Holds.dump_to_stash(inst)
	_sync_loadout()
	return ""



## A part taken off the robot is no longer jury-rigged.
func _clear_jury(uid: String) -> void:
	if uid == "":
		return
	var inst := get_instance(uid)
	if not inst.is_empty():
		inst.erase("jury")


## True if this owned part is fitted jury-rigged (over-tier, see equip()).
func is_jury_rigged(uid: String) -> bool:
	var inst := get_instance(uid)
	return is_equipped(uid) and BuildStats.is_jury(String(inst.get("id", "")), inst)


## Trades the two arm weapons (either arm may be empty). Returns "" on
## success or a message when there is nothing to swap.
func swap_arms() -> String:
	var l := String(equipped.get("weapon_l", ""))
	var r := String(equipped.get("weapon_r", ""))
	if l == "" and r == "":
		return "No weapons fitted to swap."
	equipped["weapon_l"] = r
	equipped["weapon_r"] = l
	_sync_loadout()
	# A Recall Tag clipped to an arm follows its weapon (playtest 2 TAGBJ-2).
	for i in recall_slots.size():
		if recall_slots[i] == "weapon_l":
			recall_slots[i] = "weapon_r"
		elif recall_slots[i] == "weapon_r":
			recall_slots[i] = "weapon_l"
	return ""


## Fits the best-condition owned copy of a part id (used by tests and presets).
func equip_id(slot: String, id: String) -> String:
	if id == "":
		return equip(slot, "")
	var best := ""
	var best_score := -1.0
	for inst in instances_of(id):
		var u := String(inst["uid"])
		var free := (not is_equipped(u) and not is_stored(u)) or equipped_slot(u) == slot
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
		# Highest tier first; fall back to lower tiers if equip() refuses one
		# (e.g. the part is above the pilot's assembly tier).
		var cands: Array = []
		for inst in inventory:
			var p := PartDB.get_part(String(inst["id"]))
			if String(p.get("slot", "")) == String(PartDB.SLOT_TYPES[slot]) and not is_in_use(String(inst["uid"])):
				cands.append({"uid": String(inst["uid"]), "tier": int(p.get("tier", 0))})
		cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["tier"]) > int(b["tier"]))
		for c in cands:
			if equip(slot, String(c["uid"])) == "":
				break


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
## A game that closed mid-run (crash, power cut, kill) in the Outer Yard: the
## haul is still lost, but the parts take less wear than a combat death, so a
## crash-prone PC can't spiral a new pilot's kit to 0% (playtest 2 NEWBIE-1).
## The Red Yard rule (parts lost) is unchanged.
const WEAR_LINK_DROP := 0.10
## Salvage comes home damaged (design doc: stripped parts need repairs).
const SALVAGE_CONDITION := Vector2(0.55, 0.9)


func apply_wear(amount: float) -> void:
	amount *= Perks.mult("wear")  # progression: Wear Guard perk
	for inst in equipped_instances().values():
		if String(PartDB.get_part(String(inst["id"])).get("slot", "")) == "chip":
			continue
		var a := amount
		if BuildStats.is_jury(String(inst["id"]), inst):
			a *= HomeBase.jury_wear_mult()  # C123: jury-rigged parts strain harder
		inst["condition"] = maxf(0.0, float(inst["condition"]) - a)


# ------------------------------------------------------------- run results
## Called by the yard when a run ends.
## extracted: haul goes to the stash. Otherwise the haul is lost
## ("link severed"); equipped parts come home damaged (Outer Yard rule).
## lost_equipped: [{slot, id}] equipped parts that leave the stash (Red Yard
## death rule, decided by the deployment from data/maps.json).
func finish_run(extracted: bool, cargo_parts: Array, cargo_scrap: int, junk: bool, lost_equipped: Array = [], zone_name: String = "", sever_wear: float = WEAR_SEVERED) -> void:
	var packed_run: Array = active_run.get("packed", [])  # C84: loadout bag parts that rode along
	active_run = {}
	runs += 1
	var names: Array[String] = []
	for part in cargo_parts:
		var pname := PartDB.part_name(String(part["id"]) if part is Dictionary else String(part))
		if part is Dictionary and not Holds.is_empty(part):
			pname += " [holding %s]" % Holds.contents_text(part)  # chassis hold contents
		names.append(pname)
	var haul := ", ".join(names) if names.size() > 0 else "no parts"
	var item_count := 0
	for part in cargo_parts:
		item_count += 1 + (Holds.count(part) if part is Dictionary else 0)
	last_run_brief = {"extracted": extracted, "items": item_count, "scrap": cargo_scrap, "junk": junk}
	if extracted:
		extracts += 1
		for part in cargo_parts:
			if part is Dictionary:
				add_part(part)
			else:
				add_part(String(part), randf_range(SALVAGE_CONDITION.x, SALVAGE_CONDITION.y))
		scrap += cargo_scrap
		scrap_banked += cargo_scrap
		Trophies.note_extract(cargo_parts)  # C88: first Refined / Legendary / Mystic for the trophy wall
		if not junk:
			apply_wear(WEAR_EXTRACTED)
		last_report = "EXTRACTED. Banked %s and %d Scrap." % [haul, cargo_scrap]
	else:
		last_report = "LINK SEVERED. Lost the haul: %s and %d Scrap." % [haul, cargo_scrap]
		if junk:
			last_report += " The junkyard bot cost nothing."
		elif lost_equipped.is_empty():
			var how := "badly worn" if sever_wear >= WEAR_SEVERED else "lightly worn"
			last_report += " Your equipped parts were recovered but %s (-%d%%, %s rule)." % [how, int(round(sever_wear * Perks.mult("wear") * 100.0)), zone_name if zone_name != "" else "Outer Yard"]
			apply_wear(sever_wear)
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
				var fitted := uid != "" and String(get_instance(uid).get("id", "")) == lid
				if not fitted:
					var copies := instances_of(lid).filter(func(c: Dictionary) -> bool: return not is_stored(String(c["uid"])))
					uid = String(copies[0]["uid"]) if copies.size() > 0 else ""
				if uid != "":
					# The fitted part is lost with its mods; a fallback copy
					# from the stash gives its mods back.
					remove_part(uid, not fitted)
			apply_wear(WEAR_SEVERED)
			last_report += " %s rule: equipped parts lost: %s." % [zone_name if zone_name != "" else "Red Yard", ", ".join(lost_names)]
			if equipped_real > lost_equipped.size():
				var saved := RunGuard.saved_names(loadout, lost_equipped)
				last_report += (" Recall Tag%s saved: %s." % ["" if saved.size() == 1 else "s", ", ".join(saved)]) if not saved.is_empty() else " Recall Tags saved the rest."
	if junk:
		last_report = "[Junkyard bot] " + last_report
	var lv := get_node_or_null("/root/LootVault")  # loot: valuables and crates
	if lv:
		last_report += String(lv.call("bank_run", extracted))
	last_report += GadgetStock.on_run_end(extracted, junk)  # gadgets: belt lost on a sever, kept on extract; junk runs never touch it
	last_report += LoadoutBag.on_run_end(extracted, junk, packed_run)  # C84: packed spares lost on a sever
	save_game()


## Hub arrival toast (Tyler 12/18: "we don't need all this at the end of a
## raid"): one short line, no item names. The full text stays in last_report
## (base LAST RUN board); the debrief screen has the details.
const HUB_REPORT_MAX := 140

func hub_report() -> String:
	if last_report == "":
		return ""
	var b := last_run_brief
	if b.is_empty():  # old save: first sentence only
		var first := "Last run: " + last_report.get_slice(". ", 0)
		return first.left(HUB_REPORT_MAX - 3) + "..." if first.length() > HUB_REPORT_MAX else first
	var items := int(b.get("items", 0))
	var what := "%d item%s" % [items, "" if items == 1 else "s"]
	var msg := ""
	if bool(b.get("extracted", false)):
		msg = "Extracted: %s banked, +%d Scrap" % [what, int(b.get("scrap", 0))]
		var fame := RegEx.create_from_string("\\+(\\d+) Fame").search(last_report)
		if fame:
			msg += ", +%s Fame" % fame.get_string(1)
	else:
		var why := ""
		if last_report.contains("[Raid timer expired]"):
			why = " (timer expired)"
		elif last_report.contains("[Quit mid-run]") or last_report.contains("[Game closed mid-run]"):
			why = " (quit mid-run)"
		msg = "Lost in raid%s: %s and %d Scrap" % [why, what, int(b.get("scrap", 0))]
	if bool(b.get("junk", false)):
		msg = "[Junkyard bot] " + msg
	var hi := _hub_report_highlight()
	if hi != "" and (msg + ". " + hi + ".").length() <= HUB_REPORT_MAX:
		return msg + ". " + hi + "."
	return msg + "."


## One highlight for hub_report: rank up, nemesis destroyed, or the killer.
func _hub_report_highlight() -> String:
	var m := RegEx.create_from_string("FAME RANK UP: ([A-Z][A-Z ]*[A-Z])").search(last_report)
	if m:
		return "Rank up: " + m.get_string(1)
	m = RegEx.create_from_string("(?:Nemesis: |; )([^;.]+?) destroyed \\(rank").search(last_report)
	if m:
		return "Nemesis %s destroyed" % m.get_string(1)
	m = RegEx.create_from_string("Nemesis: ([^;.]+?) killed you").search(last_report)
	if m:
		return "%s is your nemesis now" % m.get_string(1)
	m = RegEx.create_from_string("Killed by ([^(.]+)").search(last_report)
	if m:
		return "Killed by " + m.get_string(1).strip_edges()
	return ""


# ------------------------------------------------------------ run integrity
## Called by DeployWorld once a run has started. Saves at once so a crash
## from here on is settled as a severed link on the next boot.
func begin_run(info: Dictionary) -> void:
	active_run = info.duplicate()
	active_run["committed_red"] = bool(info.get("committed_red", false))
	save_game()


## Called by DeployWorld when the pilot changes zone (the death rule follows
## the zone). Once committed to the Red Yard it stays committed.
func set_run_zone(zone: String, zone_name: String, committed_red: bool = false, pos: Variant = null) -> void:
	if active_run.is_empty():
		return
	if pos is Vector3:  # C57: last known spot, for a crash wreck
		active_run["pos"] = [(pos as Vector3).x, (pos as Vector3).z]
	active_run["zone"] = zone
	active_run["zone_name"] = zone_name
	if committed_red:
		active_run["committed_red"] = true
	save_game()


func in_run() -> bool:
	return not active_run.is_empty()


## A run that never finished (crash, kill, power cut): apply the zone's death
## rule now, as if the link was severed where the pilot was. The haul was
## never banked, so it is simply gone; equipped parts follow the zone rule
## (Red Yard: lost except Recall Tags), the gadget belt is lost, and LAST RUN
## says what happened. Returns true if a run was settled.
func settle_abandoned_run() -> bool:
	if active_run.is_empty():
		return false
	var run := active_run.duplicate()
	var map_id := String(run.get("map", MapDB.default_map()))
	if MapDB.get_map(map_id).is_empty():
		map_id = MapDB.default_map()
	var zone := "red" if bool(run.get("committed_red", false)) else String(run.get("zone", "outer"))
	var zname := String(run.get("zone_name", MapDB.zone(map_id, zone).get("name", zone)))
	if zone == "red":
		zname = String(MapDB.zone(map_id, "red").get("name", "Red Yard"))
	var junk := bool(run.get("junk", false))
	var lost: Array = []
	if not junk:
		lost = RunGuard.death_losses(map_id, zone, loadout)["lost"]
	var lv := get_node_or_null("/root/LootVault")
	if lv and lv.has_method("run_reset"):
		lv.call("run_reset")  # nothing from that run was ever banked
	ExtractStreak.settle(false, junk)  # C58: a crash mid-run counts as a severed link
	# C57 / D7: a crash leaves a wreck like any severed link, at the last
	# known spot (the haul was never saved, so only the lost parts are in it).
	var wreck := {}
	if not junk:
		var last_pos: Array = run.get("pos", MapDB.get_map(map_id).get("spawn", [0, 0]))
		var wpos := Vector3(float(last_pos[0]), 0.0, float(last_pos[last_pos.size() - 1]))
		wreck = WreckRecovery.build_record(map_id, zone, zname, wpos, 0.0, loadout, WreckRecovery.lost_instances(lost), [], 0)
	finish_run(false, [], 0, junk, lost, zname, WEAR_LINK_DROP)
	last_report = "[Game closed mid-run] " + last_report.replace("Lost the haul: no parts and 0 Scrap.", "Lost the haul.")
	last_report += WreckRecovery.after_run(wreck)
	save_game()
	return true


# ------------------------------------------------------------------ saving
## Gives an older save the starter part of each slot added since (e.g. the
## Scrap Visor head) if the pilot owns nothing of that type, and fits it.
func _grant_late_starters() -> void:
	for slot in LATE_STARTER_SLOTS:
		var id := String(PartDB.starter_loadout.get(slot, ""))
		if id == "" or starters_granted.has(id) or not PartDB.parts.has(id):
			continue
		starters_granted.append(id)
		var ptype := String(PartDB.SLOT_TYPES[slot])
		var has_type := inventory.any(func(i: Dictionary) -> bool: return String(PartDB.get_part(String(i["id"])).get("slot", "")) == ptype)
		if has_type:
			continue
		var uid := add_part(id)
		if String(equipped.get(slot, "")) == "":
			equip(slot, uid)


func new_game() -> void:
	PartCodex.reset()  # C92: a new pilot starts with an empty codex
	Progression.reset()  # progression: new pilot starts at level 1
	NemesisRoster.new_game()  # nemesis: new pilot, no grudges, fresh rivals
	inventory = []
	equipped = {}
	loadout = {}
	next_uid = 1
	research_done = []
	blueprints = []
	starters_granted = []
	for slot in LATE_STARTER_SLOTS:
		if String(PartDB.starter_loadout.get(slot, "")) != "":
			starters_granted.append(String(PartDB.starter_loadout[slot]))
	companion = {}
	attachments = []
	next_att_uid = 1
	stash_layout = {}
	_grant_starter_attachments()
	GadgetStock.new_game()  # gadgets: starter belt
	packed_bag = []  # C84
	# Part uids restart, so stored robots' saved uids would point at the
	# new starter copies: drop them (fitting then picks the best copy).
	if Customize.is_node_ready():
		Customize.forget_part_uids()
	var ids: Array = PartDB.starter_inventory.keys()
	ids.sort()
	for id in ids:
		for i in int(PartDB.starter_inventory[id]):
			add_part(String(id))
	for slot in PartDB.SLOTS:
		equip_id(slot, String(PartDB.starter_loadout.get(slot, "")))
	_sync_loadout()
	PartCodex.unseen = {}  # C92: starter parts are known, not NEW
	scrap = 0
	runs = 0
	extracts = 0
	scrap_banked = 0
	deploy_map = ""
	active_run = {}
	recall_slots = []
	lost_wrecks = []
	last_report = "New pilot registered. Starter parts are in your stash."
	FieldTips.reset()  # C25: a new pilot sees the first-time tips again
	# C89: no milestone check yet: HubState may still hold the old pilot's
	# stats and Fame (the Garage reset runs HubState.new_game() after this).
	# The next save after both are reset picks up whatever is really earned.
	save_game(false)


func save_game(check_milestones: bool = true) -> void:
	if check_milestones:
		Milestones.check(false)  # C89: lifetime milestones (saved below with the progression)
	SafeSave.write_json(save_path, {
		"version": SAVE_VERSION,
		"inventory": _inventory_for_save(),
		"equipped": equipped,
		"next_uid": next_uid,
		"research_done": research_done,
		"blueprints": blueprints,  # C83
		"starters_granted": starters_granted,
		"companion": companion,
		"attachments": attachments,
		"next_att_uid": next_att_uid,
		"stash_layout": stash_layout,
		"scrap": scrap,
		"runs": runs,
		"extracts": extracts,
		"scrap_banked": scrap_banked,
		"last_report": last_report,
		"last_run_brief": last_run_brief,
		"gadgets": GadgetStock.save_dict(),  # gadgets:
		"packed_bag": packed_bag,  # C84: loadout bag
		"progression": Progression.to_dict(),  # progression: pilot XP, perks, challenges
		"deploy_map": deploy_map,
		"active_run": active_run,  # run integrity: non-empty = closed mid-run
		"recall_slots": recall_slots,  # C7: slots the Recall Tags are clipped to
		"lost_wrecks": lost_wrecks,  # C57: wrecks waiting to be recovered
		"nemesis": NemesisRoster.to_dict(),  # nemesis: rival pilot roster
		"tips_seen": FieldTips.to_list(),  # C25: first-time tips already shown
		"codex": PartCodex.to_dict(),  # C92: parts discovered / times found
	})


## Inventory without mods that were mounted mid-run and aren't secured
## ("found"), so quitting before the run ends can't keep them.
func _inventory_for_save() -> Array:
	var out: Array = []
	for inst in inventory:
		var mods := Attachments.mods_of(inst)
		var unsecured := false
		for a in mods.values():
			if bool(a.get("found", false)):
				unsecured = true
		if not unsecured:
			out.append(inst)
			continue
		var copy: Dictionary = inst.duplicate(true)
		var kept := {}
		for socket in mods:
			if not bool(mods[socket].get("found", false)):
				kept[socket] = mods[socket]
		copy["mods"] = kept
		out.append(copy)
	return out


func load_game() -> void:
	# C35: falls back to the .bak (and tells the player) if the save is damaged.
	var data: Variant = SafeSave.read_dict(save_path, "Pilot save")
	if typeof(data) != TYPE_DICTIONARY:
		new_game()
		return
	PartCodex.load_from(data.get("codex"))  # C92: before any add_part below
	inventory = []
	equipped = {}
	loadout = {}
	next_uid = int(data.get("next_uid", 1))
	research_done = data.get("research_done", [])
	var bp: Variant = data.get("blueprints", [])
	blueprints = bp if bp is Array else []
	companion = data.get("companion", {})
	attachments = []
	next_att_uid = int(data.get("next_att_uid", 1))
	var sl: Variant = data.get("stash_layout", {})
	stash_layout = sl if sl is Dictionary else {}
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
	else:
		for inst in inv:
			if inst is Dictionary and PartDB.parts.has(String(inst.get("id", ""))):
				inventory.append(inst)
				var n := String(inst.get("uid", "")).trim_prefix("p_").to_int()
				next_uid = maxi(next_uid, n + 1)
		# Re-fit through equip() so a bad save can't put a part in the wrong
		# slot or fit one uid twice.
		var eq: Dictionary = data.get("equipped", {})
		_loading = true
		for slot in PartDB.SLOTS:
			if equip(slot, String(eq.get(slot, ""))) != "":
				equipped[slot] = ""
		_loading = false
		for inst in inventory:
			if not is_equipped(String(inst.get("uid", ""))):
				inst.erase("jury")  # stale flag from an older save (C123)
	# Slots added after a save was made (AI chip, head): grant their starter part once.
	var sg: Variant = data.get("starters_granted", [])
	starters_granted = sg if sg is Array else []
	_grant_late_starters()
	# Attachments (added after save version 2): older saves get the starters.
	for inst in inventory:
		for a in Attachments.mods_of(inst).values():
			next_att_uid = maxi(next_att_uid, _att_uid_num(String(a.get("uid", ""))) + 1)
		# Things stored inside a chassis hold (inventory: Holds) keep their uids.
		var hold: Variant = inst.get("hold")
		if hold is Dictionary:
			for a in (hold as Dictionary).get("atts", []):
				next_att_uid = maxi(next_att_uid, _att_uid_num(String(a.get("uid", ""))) + 1)
			for hp in (hold as Dictionary).get("parts", []):
				next_uid = maxi(next_uid, String(hp.get("uid", "")).trim_prefix("p_").to_int() + 1)
				for a in Attachments.mods_of(hp).values():
					next_att_uid = maxi(next_att_uid, _att_uid_num(String(a.get("uid", ""))) + 1)
	if data.has("attachments"):
		for a in data.get("attachments", []):
			if a is Dictionary and Attachments.exists(String(a.get("id", ""))):
				attachments.append(a)
				next_att_uid = maxi(next_att_uid, _att_uid_num(String(a.get("uid", ""))) + 1)
	else:
		_grant_starter_attachments()
	_fill_empty_required_slots()
	_sync_loadout()
	PartCodex.seed_from(inventory)  # C92: everything owned counts as discovered (old saves)
	scrap = int(data.get("scrap", 0))
	runs = int(data.get("runs", 0))
	extracts = int(data.get("extracts", 0))
	scrap_banked = int(data.get("scrap_banked", 0))
	last_report = String(data.get("last_report", ""))
	var lrb: Variant = data.get("last_run_brief", {})
	last_run_brief = lrb if lrb is Dictionary else {}
	GadgetStock.load_from(data.get("gadgets"))  # gadgets: old saves get the starter belt
	var pb: Variant = data.get("packed_bag", [])  # C84: old saves pack nothing
	packed_bag = (pb as Array).map(func(u: Variant) -> String: return String(u)) if pb is Array else []
	Progression.from_dict(data.get("progression", {}))  # progression: old saves load as level 1
	deploy_map = String(data.get("deploy_map", ""))
	var ar: Variant = data.get("active_run", {})
	active_run = ar if ar is Dictionary else {}
	recall_slots = []
	var rs: Variant = data.get("recall_slots", [])
	if rs is Array:
		for rslot in rs:
			if PartDB.SLOTS.has(String(rslot)) and not recall_slots.has(String(rslot)):
				recall_slots.append(String(rslot))
	var lw: Variant = data.get("lost_wrecks", [])  # C57: old saves have none
	lost_wrecks = (lw as Array).filter(func(w: Variant) -> bool: return w is Dictionary) if lw is Array else []
	NemesisRoster.from_dict(data.get("nemesis"))  # nemesis: old saves load an empty roster
	FieldTips.load_from(data.get("tips_seen", []))  # C25: old saves show every tip once

