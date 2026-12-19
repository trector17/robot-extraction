extends Node
## Cosmetic customisation that belongs to the pilot (autoload "Customize"):
## the robot's paint job and saved loadouts. Saved to
## user://scrapline_custom.json, separate from raid progress. RobotPaint
## reads robot_paint for every player robot.
##
## Loadout entry: {name, equipped: {slot: uid}, ids: {slot: part id},
## paint: paint dict, perks: {perk id: rank}}. C86: each bay remembers the
## Neural Link perk set it was stored with and re-links it when fitted. Applying one re-fits the same part instances when you
## still own them, else your best copy of the same part, and reports what's
## missing.

signal paint_changed
signal loadouts_changed

const LOADOUT_SLOTS := 6   # 6 = max Robot Storage bays in the home hangar
const NAME_MAX := 48       # loadout name cap (auto names like "Brawler Hull · Scrap Rifle + Buzz Saw" run past 32)

const SAVE_PATH := "user://scrapline_custom.json"
const PaintScript := preload("res://scripts/custom/robot_paint.gd")

var save_path: String = SAVE_PATH
var robot_paint: Dictionary = {}
var loadouts: Array = []   # LOADOUT_SLOTS entries; {} = empty


func _ready() -> void:
	load_custom()


func set_paint(p: Dictionary, persist: bool = true) -> void:
	robot_paint = p.duplicate(true)
	if persist:
		save_custom()
	paint_changed.emit()


func reset() -> void:
	robot_paint = PaintScript.default_paint()
	save_custom()
	paint_changed.emit()


func to_dict() -> Dictionary:
	return {"version": 2, "robot_paint": robot_paint, "loadouts": loadouts}


# ---------------------------------------------------------------- loadouts
func _ensure_loadouts() -> void:
	while loadouts.size() < LOADOUT_SLOTS:
		loadouts.append({})


func get_loadout(i: int) -> Dictionary:
	_ensure_loadouts()
	return loadouts[i] if i >= 0 and i < loadouts.size() and loadouts[i] is Dictionary else {}


## Short default name from the build: "<Chassis> · <weapon>/<weapon>".
static func auto_name(ids: Dictionary) -> String:
	var parts: Array[String] = []
	var ch := PartDB.part_name(String(ids.get("chassis", "")))
	var ws: Array[String] = []
	for s in ["weapon_l", "weapon_r"]:
		var id := String(ids.get(s, ""))
		if id != "":
			ws.append(PartDB.part_name(id))
	parts.append(ch)
	if ws.size() > 0:
		parts.append(" + ".join(ws))
	return " · ".join(parts)


## Saves the current build (and paint) into slot i. Returns the entry.
func save_loadout(i: int, loadout_name: String = "") -> Dictionary:
	_ensure_loadouts()
	if i < 0 or i >= LOADOUT_SLOTS:
		return {}
	var ids := {}
	var eq := {}
	var jury: Array = []   # uids fitted jury-rigged: re-fitted that way by apply_loadout
	for s in PartDB.SLOTS:
		eq[s] = String(GameState.equipped.get(s, ""))
		ids[s] = String(GameState.loadout.get(s, ""))
		if eq[s] != "" and GameState.is_jury_rigged(String(eq[s])):
			jury.append(eq[s])
	var entry := {"name": loadout_name if loadout_name.strip_edges() != "" else auto_name(ids), "equipped": eq, "ids": ids,
		"paint": robot_paint.duplicate(true), "jury": jury, "perks": Progression.perk_snapshot()}
	# A part belongs to one stored robot: storing the build here moves its
	# parts out of any other bay. A bay left with none of its parts was the
	# same robot, so storing here moved it and that bay empties. Templates own
	# no parts: they neither take them from a bay nor lose them to one.
	var moved_from: Array = []
	for j in LOADOUT_SLOTS:
		var other := get_loadout(j)
		if j == i or other.is_empty() or GameState.is_template(i) or GameState.is_template(j):
			continue
		var oeq: Dictionary = other.get("equipped", {})
		var had := 0
		var took := 0
		for s in oeq.keys():
			var u := String(oeq[s])
			if u == "":
				continue
			had += 1
			if eq.values().has(u):
				oeq[s] = ""
				took += 1
		if took > 0:
			moved_from.append(j)
			if took == had:
				loadouts[j] = {}
	entry["moved_from"] = moved_from
	loadouts[i] = entry
	save_custom()
	loadouts_changed.emit()
	return entry


## Drops the saved part uids (keeps part ids) after a save reset, since uids
## restart and could point at a different copy. Fitting then picks the best copy.
func forget_part_uids() -> void:
	_ensure_loadouts()
	for e in loadouts:
		if e is Dictionary and not e.is_empty():
			e["equipped"] = {}
	save_custom()
	loadouts_changed.emit()


## A reset save starts a new pilot clean: factory paint and no saved loadouts
## (playtest 1, BUILDER-12: they used to survive and point at parts the new
## pilot doesn't own).
func new_game() -> void:
	robot_paint = PaintScript.default_paint()
	loadouts = []
	_ensure_loadouts()
	save_custom()
	paint_changed.emit()
	loadouts_changed.emit()


func clear_loadout(i: int) -> void:
	_ensure_loadouts()
	if i >= 0 and i < LOADOUT_SLOTS:
		loadouts[i] = {}
		save_custom()
		loadouts_changed.emit()


func rename_loadout(i: int, loadout_name: String) -> void:
	var e := get_loadout(i)
	if e.is_empty() or loadout_name.strip_edges() == "":
		return
	e["name"] = loadout_name.strip_edges().left(NAME_MAX)
	save_custom()
	loadouts_changed.emit()


## Fits saved loadout i. Returns {"ok": bool, "missing": [part names],
## "substituted": [part names], "emptied": [part names]}. A slot whose saved
## part is gone keeps its current part; "emptied" lists missing optional parts
## whose slot had to be cleared because the current part moved to another slot.
## "blocked" entries are {part, reason, jury_ok}; jury_ok means it could be
## fitted jury-rigged, which `jury_blocked` = true does (a second click).
## "perks" is Progression.apply_perk_set's result ({} when the entry has no
## saved perk set or with_perks is false).
func apply_loadout(i: int, with_paint: bool = true, jury_blocked: bool = false, with_perks: bool = true) -> Dictionary:
	var e := get_loadout(i)
	var out := {"ok": false, "missing": [], "substituted": [], "emptied": [], "blocked": [], "jury": [], "unheld": [], "perks": {}}
	if e.is_empty():
		return out
	var eq: Dictionary = e.get("equipped", {})
	var ids: Dictionary = e.get("ids", {})
	out["taken"] = []   # parts kept on the robot that had to leave another bay
	# Free every slot's claim first so swaps between slots resolve cleanly.
	var plan := {}
	for s in PartDB.SLOTS:
		var want_uid := String(eq.get(s, ""))
		var want_id := String(ids.get(s, ""))
		var inst := GameState.get_instance(want_uid)
		if inst.is_empty() and want_id != "":
			# C37: the saved copy sits in a stashed chassis's hold: take it out.
			var held := Holds.find_held(want_uid)
			if not held.is_empty() and String((held["part"] as Dictionary).get("id", "")) == want_id:
				(out["unheld"] as Array).append(_unheld_text(held))
				inst = GameState.get_instance(Holds.take_out_part(want_uid))
				want_uid = String(inst.get("uid", ""))
		var wb := GameState.stored_bay(want_uid)
		var elsewhere := wb >= 0 and wb != i and wb != GameState.active_bay() and not GameState.is_equipped(want_uid)
		if want_id == "":
			plan[s] = ""
		elif not inst.is_empty() and String(inst.get("id", "")) == want_id and not elsewhere:
			plan[s] = want_uid
		else:
			plan[s] = "?" + want_id
	var used := {}
	for s in plan:
		var u := String(plan[s])
		if u != "" and not u.begins_with("?"):
			used[u] = true
	for s in PartDB.SLOTS:
		var u := String(plan[s])
		if u.begins_with("?"):
			var id := u.substr(1)
			var best := ""
			var best_score := -1.0
			for inst in GameState.instances_of(id):
				var iu := String(inst["uid"])
				if used.has(iu):
					continue
				var ib := GameState.stored_bay(iu)
				if ib >= 0 and ib != i:
					continue   # on another stored robot
				var score := float(inst.get("condition", 1.0)) + int(inst.get("stars", 0)) + int(inst.get("refine", 0))
				if score > best_score:
					best_score = score
					best = iu
			var from_hold := false
			if best == "":
				# C37: no loose copy, but one may sit in a chassis hold.
				var held := Holds.find_held_id(id)
				if not held.is_empty():
					(out["unheld"] as Array).append(_unheld_text(held))
					best = Holds.take_out_part(String((held["part"] as Dictionary).get("uid", "")))
					from_hold = best != ""
			if best != "":
				plan[s] = best
				used[best] = true
				if not from_hold:
					(out["substituted"] as Array).append(PartDB.part_name(id))
			else:
				var cur := String(GameState.equipped.get(s, ""))
				if cur != "" and not used.has(cur):
					plan[s] = null   # keep what's fitted
					used[cur] = true
					(out["missing"] as Array).append(PartDB.part_name(id))
					var cb := GameState.stored_bay(cur)
					if cb >= 0 and cb != i:
						# It stays on this robot, so it can't also stand in bay cb.
						release_part(cur)
						(out["taken"] as Array).append("%s (from bay %d)" % [PartDB.part_name(String(GameState.get_instance(cur).get("id", ""))), cb + 1])
				elif PartDB.OPTIONAL_SLOTS.has(s):
					plan[s] = ""
					(out["emptied"] as Array).append(PartDB.part_name(id))
				else:
					plan[s] = null
					(out["missing"] as Array).append(PartDB.part_name(id))
	GameState.fit_bay = i
	for s in PartDB.SLOTS:
		var v: Variant = plan[s]
		if v == null:
			continue   # keep what's fitted
		var uid := String(v)
		if uid == "" and not PartDB.OPTIONAL_SLOTS.has(s):
			continue
		# A part saved while jury-rigged fits jury-rigged again. Other
		# over-tier parts are still refused (reported as blocked).
		var bt := int(PartDB.get_part(String(GameState.get_instance(uid).get("id", ""))).get("tier", 0))
		var err := GameState.equip(s, uid, (e.get("jury", []) as Array).has(uid) or (jury_blocked and HomeBase.can_jury_rig(bt)))
		if err == "" and GameState.is_jury_rigged(uid):
			(out["jury"] as Array).append(PartDB.part_name(String(GameState.get_instance(uid).get("id", ""))))
		if err != "":
			# e.g. above the pilot's assembly tier: the slot keeps what's fitted.
			var bid := String(GameState.get_instance(uid).get("id", ""))
			(out["blocked"] as Array).append({"part": PartDB.part_name(bid), "reason": err,
				"jury_ok": uid != "" and HomeBase.can_jury_rig(bt) and err == HomeBase.tier_block_reason(bt)})
	GameState.fit_bay = -1
	GameState.save_game()
	if with_paint and e.get("paint", null) is Dictionary and not (e["paint"] as Dictionary).is_empty():
		set_paint(e["paint"])
	# An empty set (stored before any perk was bought) leaves the link alone.
	if with_perks and e.get("perks", null) is Dictionary and not (e["perks"] as Dictionary).is_empty():
		out["perks"] = Progression.apply_perk_set(e["perks"])
	out["ok"] = true
	return out


static func _unheld_text(held: Dictionary) -> String:
	return "%s (from %s's hold)" % [PartDB.part_name(String((held["part"] as Dictionary).get("id", ""))),
		PartDB.part_name(String((held["container"] as Dictionary).get("id", "")))]


## Takes part `uid` off every stored robot (its slot reads as missing).
## Returns the first bay it was on, or -1.
func release_part(uid: String) -> int:
	var first := -1
	if uid == "":
		return first
	_ensure_loadouts()
	for j in LOADOUT_SLOTS:
		var e: Variant = loadouts[j]
		if not (e is Dictionary) or (e as Dictionary).is_empty():
			continue
		var eq: Dictionary = (e as Dictionary).get("equipped", {})
		for s in eq.keys():
			if String(eq[s]) == uid:
				eq[s] = ""
				if first < 0:
					first = j
	if first >= 0:
		save_custom()
		loadouts_changed.emit()
	return first


## Repairs saves from before parts were tied to one stored robot (Tyler
## 12/17): a part claimed by two bays stays with the first; a part on the
## active robot that another bay also claims stays on the active robot
## (the bay the active robot came from keeps it). The bay that lost the part
## gets a free spare copy of the same part if you own one, otherwise that
## slot is left empty (MAKE ACTIVE then fits a spare or keeps what's
## fitted). Returns a list of what changed (also printed).
func dedupe_part_claims() -> Array[String]:
	_ensure_loadouts()
	var notes: Array[String] = []
	# Every saved loadout counts here: HubState (which bays are built) loads
	# after this.
	var home := GameState.active_bay(true)
	var keeper := {}   # uid -> bay that keeps it
	var lost: Array = []   # [bay, slot, part id]
	for i in LOADOUT_SLOTS:
		var e: Variant = loadouts[i]
		if not (e is Dictionary) or (e as Dictionary).is_empty():
			continue
		var eq: Dictionary = (e as Dictionary).get("equipped", {})
		for s in eq.keys():
			var u := String(eq[s])
			if u == "" or GameState.get_instance(u).is_empty():
				continue
			var dup := keeper.has(u) or (GameState.is_equipped(u) and home >= 0 and i != home)
			if dup:
				eq[s] = ""
				lost.append([i, String(s), String(GameState.get_instance(u).get("id", ""))])
			else:
				keeper[u] = i
	for l in lost:
		var bay := int(l[0])
		var slot := String(l[1])
		var id := String(l[2])
		var best := ""
		var best_score := -1.0
		for inst in GameState.instances_of(id):
			var iu := String(inst["uid"])
			if keeper.has(iu) or GameState.is_equipped(iu) or GameState.stored_bay(iu, true) >= 0:
				continue
			var score := float(inst.get("condition", 1.0)) + int(inst.get("stars", 0)) + int(inst.get("refine", 0))
			if score > best_score:
				best_score = score
				best = iu
		if best != "":
			((loadouts[bay] as Dictionary)["equipped"] as Dictionary)[slot] = best
			keeper[best] = bay
			notes.append("Bay %d: %s shared with another robot, swapped to a spare copy" % [bay + 1, PartDB.part_name(id)])
		else:
			notes.append("Bay %d: %s shared with another robot, slot now empty (no spare copy)" % [bay + 1, PartDB.part_name(id)])
	if not notes.is_empty():
		for n in notes:
			print("Customize: ", n)
		save_custom()
		loadouts_changed.emit()
	return notes


func save_custom() -> void:
	SafeSave.write_json(save_path, to_dict())


func load_custom() -> void:
	robot_paint = PaintScript.default_paint()
	loadouts = []
	_ensure_loadouts()
	var data: Variant = SafeSave.read_dict(save_path, "Paint and loadouts save")
	if typeof(data) != TYPE_DICTIONARY:
		return
	var rp: Variant = data.get("robot_paint", {})
	if typeof(rp) == TYPE_DICTIONARY:
		robot_paint.merge(rp, true)
	var lo: Variant = data.get("loadouts", [])
	loadouts = []
	if lo is Array:
		for e in lo:
			loadouts.append(e if e is Dictionary else {})
	loadouts.resize(mini(loadouts.size(), LOADOUT_SLOTS))
	_ensure_loadouts()
	# Old saves could have one part on two robots: give each part one owner.
	dedupe_part_claims()
