class_name WreckRecovery
extends RefCounted
## C57 persistent wreck recovery: go back in for your lost robot.
##
## When a run ends in a severed link (death, the raid clock, quitting, or a
## crash settled on the next boot, D7), the bot's wreck stays where it fell,
## in that map, for the next `expires_after_runs` runs. Deploying into that
## map again spawns the wreck with a recovery beacon, marks it on the map
## (M and the corner scanner) and on the mech bay map card, and lets you
## strip what's left like any other wreck. What you take still has to be
## extracted to be banked.
##
## What is in the wreck (data/mechanics/wreck_recovery.json):
##   - equipped parts the zone's death rule took (Red Yard), each kept with
##     equipped_keep_chance, at condition * condition_mult. Recall-tagged
##     parts came home, so they are never in it, and a nemesis kill keeps the
##     part it stole.
##   - some of the lost haul (haul_keep_chance per part, scrap_keep of the
##     Scrap). A crash never saved the haul, so a crash wreck has none.
##   - never junk parts. Junkyard bot runs leave no wreck at all.
## Each run that ends without the wreck being cleared, scavengers take
## scavenged_per_run parts and scrap_decay of its Scrap; after
## expires_after_runs runs it is gone. One wreck per map: a new one there
## replaces the old.
##
## Records live in GameState.lost_wrecks (saved with the pilot):
##   {map, zone, zone_name, pos: [x, y, z], yaw, left_run, loadout: {slot: id},
##    parts: [{slot, id, instance}], scrap}

const CFG_PATH := "res://data/mechanics/wreck_recovery.json"
## The live recovered-wreck node joins this group (and "wrecks").
const GROUP := "lost_wrecks"
const COL := Color(0.3, 0.95, 1.0)   # player cyan: "this one is yours"
const DEFAULTS := {
	"enabled": true, "expires_after_runs": 2, "equipped_keep_chance": 0.75,
	"haul_keep_chance": 0.5, "scrap_keep": 0.5, "condition_mult": 0.85,
	"max_parts": 8, "scavenged_per_run": 1, "scrap_decay": 0.5, "beacon_offset": 2.6,
	"rival_strip": true,
}

static var _cfg: Dictionary = {}


# ----------------------------------------------------------------- tuning
static func cfg() -> Dictionary:
	if _cfg.is_empty():
		_cfg = DEFAULTS.duplicate()
		if FileAccess.file_exists(CFG_PATH):
			var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(CFG_PATH))
			if d is Dictionary:
				for k in d:
					if not String(k).begins_with("_"):
						_cfg[k] = d[k]
	return _cfg


static func num(key: String) -> float:
	return float(cfg().get(key, DEFAULTS.get(key, 0)))


# ---------------------------------------------------------------- records
static func wrecks() -> Array:
	return GameState.lost_wrecks


## The wreck waiting in map_id, or {}.
static func for_map(map_id: String) -> Dictionary:
	for w in GameState.lost_wrecks:
		if String(w.get("map", "")) == map_id:
			return w
	return {}


## Runs left before the wreck is gone (counts down as runs end).
static func runs_left(w: Dictionary) -> int:
	return maxi(0, int(num("expires_after_runs")) - (GameState.runs - int(w.get("left_run", GameState.runs))))


static func pos_of(w: Dictionary) -> Vector3:
	var p: Array = w.get("pos", [0, 0, 0])
	return Vector3(float(p[0]), float(p[1]) if p.size() > 2 else 0.0, float(p[p.size() - 1]))


## "3 parts, 40 Scrap" (or "nothing left").
static func contents_text(w: Dictionary) -> String:
	var n := (w.get("parts", []) as Array).size()
	var s := int(w.get("scrap", 0))
	var bits: Array[String] = []
	if n > 0:
		bits.append("%d part%s" % [n, "" if n == 1 else "s"])
	if s > 0:
		bits.append("%d Scrap" % s)
	return ", ".join(bits) if not bits.is_empty() else "nothing left"


## One line for the mech bay map card and LAST RUN.
static func status_line(w: Dictionary) -> String:
	var left := runs_left(w)
	return "Your wreck (%s): %s · %d run%s left" % [String(w.get("zone_name", "Outer Yard")), contents_text(w), left, "" if left == 1 else "s"]


## Builds a wreck record for a severed link. lost_insts: [{slot, instance}]
## equipped parts the death rule took (minus any a nemesis stole). haul:
## parts as LootInteract.haul_for_finish gives them. Returns {} when the
## wreck would be empty (nothing worth going back for).
static func build_record(map_id: String, zone: String, zone_name: String, pos: Vector3, yaw: float,
		loadout: Dictionary, lost_insts: Array, haul: Array, scrap: int, rng: RandomNumberGenerator = null) -> Dictionary:
	if not bool(cfg().get("enabled", true)):
		return {}
	var r := rng
	if r == null:
		r = RandomNumberGenerator.new()
		r.randomize()
	var parts: Array = []
	var cmult := num("condition_mult")
	for e in lost_insts:
		var inst: Dictionary = (e.get("instance", {}) as Dictionary).duplicate(true)
		var id := String(inst.get("id", ""))
		if id == "" or bool(PartDB.get_part(id).get("junk", false)):
			continue
		if r.randf() >= num("equipped_keep_chance"):
			continue
		inst["condition"] = clampf(float(inst.get("condition", 1.0)) * cmult, 0.05, 1.0)
		parts.append({"slot": String(e.get("slot", "pocket")), "id": id, "instance": inst})
	for h in haul:
		var inst: Dictionary
		if h is Dictionary:
			inst = (h as Dictionary).duplicate(true)
		else:
			inst = GameState.make_instance(String(h), r.randf_range(GameState.SALVAGE_CONDITION.x, GameState.SALVAGE_CONDITION.y))
		var hid := String(inst.get("id", ""))
		if hid == "" or not PartDB.parts.has(hid) or bool(PartDB.get_part(hid).get("junk", false)):
			continue
		if r.randf() >= num("haul_keep_chance"):
			continue
		parts.append({"slot": "pocket", "id": hid, "instance": inst})
	var maxp := int(num("max_parts"))
	if parts.size() > maxp:
		parts = parts.slice(0, maxp)
	var kept_scrap := int(floor(scrap * num("scrap_keep")))
	if parts.is_empty() and kept_scrap <= 0:
		return {}
	var lo := {}
	for sl in PartDB.SLOTS:
		var id := String(loadout.get(sl, ""))
		if id != "":
			lo[sl] = id
	return {"map": map_id, "zone": zone, "zone_name": zone_name, "pos": [pos.x, maxf(0.0, pos.y), pos.z], "yaw": yaw,
		"left_run": GameState.runs, "loadout": lo, "parts": parts, "scrap": kept_scrap}


## The equipped instances a severed link takes, as [{slot, instance}], read
## from the stash before GameState.finish_run removes them. skip_uid: a part
## a nemesis stole (it is in their hands, not in the wreck).
static func lost_instances(lost: Array, fallback: Dictionary = {}, skip_uid: String = "") -> Array:
	var out: Array = []
	for e in lost:
		var slot := String(e.get("slot", ""))
		var id := String(e.get("id", ""))
		var inst := GameState.get_instance(String(GameState.equipped.get(slot, "")))
		if inst.is_empty() or String(inst.get("id", "")) != id:
			var fb: Variant = fallback.get(slot)
			inst = fb if fb is Dictionary and String((fb as Dictionary).get("id", "")) == id else GameState.make_instance(id, 0.6)
		if skip_uid != "" and String(inst.get("uid", "")) == skip_uid:
			continue
		out.append({"slot": slot, "instance": inst.duplicate(true)})
	return out


## After GameState.finish_run (runs already counted): ages every other
## wreck (scavengers, expiry), then stores `fresh` (replacing any wreck in
## its map). Returns the text for the LAST RUN board (" ..." or "").
static func after_run(fresh: Dictionary, rng: RandomNumberGenerator = null) -> String:
	var r := rng
	if r == null:
		r = RandomNumberGenerator.new()
		r.randomize()
	var lines: Array[String] = []
	var keep: Array = []
	for w in GameState.lost_wrecks:
		if not (w is Dictionary):
			continue
		var mname := String(MapDB.get_map(String(w.get("map", ""))).get("name", w.get("map", "")))
		if not fresh.is_empty() and String(w.get("map", "")) == String(fresh["map"]):
			if not (w.get("parts", []) as Array).is_empty():
				lines.append("Your older wreck in %s was lost under the new one." % mname)
			continue
		if runs_left(w) <= 0:
			if not (w.get("parts", []) as Array).is_empty() or int(w.get("scrap", 0)) > 0:
				lines.append("Your wreck in %s was stripped clean by scavengers." % mname)
			continue
		var parts: Array = w.get("parts", [])
		for i in int(num("scavenged_per_run")):
			if parts.is_empty():
				break
			parts.remove_at(r.randi() % parts.size())
		w["scrap"] = int(floor(int(w.get("scrap", 0)) * num("scrap_decay")))
		if parts.is_empty() and int(w["scrap"]) <= 0:
			lines.append("Scavengers finished off your wreck in %s." % mname)
			continue
		keep.append(w)
	if not fresh.is_empty():
		fresh["left_run"] = GameState.runs  # counted from the run that left it
		var fname := String(MapDB.get_map(String(fresh["map"])).get("name", fresh["map"]))
		lines.append("WRECK LEFT in %s (%s): %s. Go back in within %d run%s to recover it." % [
			fname, String(fresh.get("zone_name", "")), contents_text(fresh), runs_left(fresh), "" if runs_left(fresh) == 1 else "s"])
		keep.append(fresh)
	GameState.lost_wrecks = keep
	return (" " + " ".join(lines)) if not lines.is_empty() else ""


## C57: Red Yard scavenger pilots (rivals with the "scavenger" personality) will
## strip your lost bot mid-run when they find it. Other rivals leave it alone.
## Whatever they take is gone from the record when the run ends.
static func rival_may_strip(personality: String) -> bool:
	return bool(cfg().get("rival_strip", true)) and personality == "scavenger"


## A rival took `parts` parts and/or `scrap` Scrap off wreck `w`. Does
## nothing unless w is your lost bot. Remembered on the node so the beacon,
## the run log and the LAST RUN board can say who got it.
static func note_rival_take(w: Robot, parts: int, scrap: int, who: String) -> void:
	if w == null or not w.is_in_group(GROUP):
		return
	w.set_meta("rival_parts", int(w.get_meta("rival_parts", 0)) + parts)
	w.set_meta("rival_scrap", int(w.get_meta("rival_scrap", 0)) + scrap)
	if not w.has_meta("rival_name"):
		w.set_meta("rival_name", who)
		w.get_tree().call_group("yard", "log_msg", "%s is stripping your lost bot!" % who)


## "Rustbucket stripped 2 parts and 10 Scrap off your wreck." or "".
## Read it before sync_live (which may delete the record).
static func rival_line(tree: SceneTree, map_id: String) -> String:
	if tree == null:
		return ""
	for n in tree.get_nodes_in_group(GROUP):
		if String(n.get_meta("wreck_map", "")) != map_id:
			continue
		var p := int(n.get_meta("rival_parts", 0))
		var s := int(n.get_meta("rival_scrap", 0))
		if p <= 0 and s <= 0:
			return ""
		var bits: Array[String] = []
		if p > 0:
			bits.append("%d part%s" % [p, "" if p == 1 else "s"])
		if s > 0:
			bits.append("%d Scrap" % s)
		var mname := String(MapDB.get_map(map_id).get("name", map_id))
		return "%s stripped %s off your wreck in %s." % [String(n.get_meta("rival_name", "A rival pilot")), " and ".join(bits), mname]
	return ""


## The live wreck's remaining contents go back into its record (what the
## pilot stripped is in the cargo now: banked on extract, lost on a sever).
## A cleared wreck is removed. Returns true if the wreck was cleared.
static func sync_live(tree: SceneTree, map_id: String) -> bool:
	if tree == null:
		return false
	for n in tree.get_nodes_in_group(GROUP):
		var rb := n as Robot
		if rb == null or String(rb.get_meta("wreck_map", "")) != map_id:
			continue
		var w := for_map(map_id)
		if w.is_empty():
			return false
		w["parts"] = rb.salvage.duplicate(true)
		w["scrap"] = rb.salvage_scrap
		if rb.salvage.is_empty() and rb.salvage_scrap <= 0:
			GameState.lost_wrecks.erase(w)
			return true
	return false


# ------------------------------------------------------- deployment hooks
## DeployWorld._ready: spawn the wreck waiting in this map (if any).
static func spawn(world: Node3D, map_id: String) -> Robot:
	var w := for_map(map_id)
	if w.is_empty() or ((w.get("parts", []) as Array).is_empty() and int(w.get("scrap", 0)) <= 0):
		return null
	var rb := Robot.new()
	rb.name = "LostWreck"
	rb.display_name = "Your lost bot"
	var lo: Dictionary = w.get("loadout", {})
	if lo.is_empty():
		lo = PartDB.starter_loadout.duplicate()
	rb.setup(lo, "player", false, {})
	world.add_child(rb)
	# Maps are generated fresh each run, so the height the wreck fell at may be
	# air or rock here: stand it on this run's ground at the same spot.
	var wp := pos_of(w)
	wp.y = WorldGen.surface_at(wp)
	rb.global_position = wp
	rb.rotation.y = float(w.get("yaw", 0.0))
	make_wreck(rb, w)
	if rb.visual_root:   # slumped on the slope it lies on, not on a level plane in the air
		var up := rb.global_basis.inverse() * WorldGen.slope_normal(WorldGen.live_info, wp)
		rb.visual_root.basis = Basis(Quaternion(Vector3.UP, up.normalized())) * rb.visual_root.basis
	var beacon := Beacon.new()
	beacon.name = "WreckBeacon"
	beacon.wreck = rb
	world.add_child(beacon)
	var off := num("beacon_offset")
	beacon.global_position = rb.global_position + Vector3(off, 0, off * 0.4)
	beacon.global_position.y = WorldGen.surface_at(beacon.global_position)
	beacon.build(w)
	return rb


## Run-log line at link-in when your wreck is in this map ("" if not).
static func arrival_line(map_id: String) -> String:
	var w := for_map(map_id)
	if w.is_empty():
		return ""
	return "Your lost bot is still out here (%s): %s. Marked on your map (M). %d run%s before scavengers finish it." % [
		String(w.get("zone_name", "")), contents_text(w), runs_left(w), "" if runs_left(w) == 1 else "s"]


## Turns a freshly built bot into the dead, strippable wreck of record w.
## Slots whose part isn't in the wreck (Recall-tagged, recovered at home,
## scavenged) are missing from the body; the chassis and legs stay.
static func make_wreck(rb: Robot, w: Dictionary) -> void:
	rb.dead = true
	rb.velocity = Vector3.ZERO
	for a in rb.hitboxes:
		a.collision_layer = 0
	rb.remove_from_group(Robot.GROUP)  # no heals, splash or gadget targeting
	rb.salvage = (w.get("parts", []) as Array).duplicate(true)
	rb.salvage_scrap = int(w.get("scrap", 0))
	var in_wreck: Array = rb.salvage.map(func(e: Dictionary) -> String: return String(e.get("slot", "")))
	for slot in rb.pivots:
		var pv: Node3D = rb.pivots[slot]
		if pv == null:
			continue
		if slot != "chassis" and slot != "legs" and not in_wreck.has(slot):
			pv.visible = false
		else:
			rb._tint_pivot(pv, 0.55)
	if rb.visual_root:
		rb.visual_root.rotation = Vector3(deg_to_rad(-9.0), 0, deg_to_rad(14.0))
	rb.set_meta("wreck_map", String(w.get("map", "")))
	rb.add_to_group("wrecks")
	rb.add_to_group(GROUP)


## Recovery beacon planted by the wreck: a steel mast on a rubber-footed
## base, a blinking cyan lamp and a SignKit plate with what's left. The
## lamp turns green and the plate reads RECOVERED once the wreck is empty.
class Beacon extends Node3D:
	var wreck: Robot
	var lamp: MeshInstance3D
	var light: OmniLight3D
	var plate: Label3D
	var _t: float = 0.0
	var _done: bool = false
	var _shown: String = ""
	var _left_run: int = 0
	var _start_parts: int = 0

	## Re-letters both faces of the plate, refitting the font.
	func _set_text(txt: String) -> void:
		for n in get_children():
			if n is Label3D:
				var l := n as Label3D
				l.text = txt
				l.font_size = SignKit.fit_size(txt, 1.3 * SignKit.MARGIN, 0.62 * SignKit.MARGIN, 64, l.pixel_size)

	func build(w: Dictionary) -> void:
		_left_run = int(w.get("left_run", GameState.runs))
		_start_parts = (w.get("parts", []) as Array).size()
		_shown = "%d/%d" % [(w.get("parts", []) as Array).size(), int(w.get("scrap", 0))]
		RobotBuilder.add_plate(self, Vector3(0.9, 0.12, 0.9), Vector3(0, 0.06, 0), Color(0.12, 0.12, 0.13), "none")
		var foot := RobotBuilder.add_box(self, Vector3(0.7, 0.08, 0.7), Vector3(0, 0.16, 0), Color(0.08, 0.08, 0.08))
		foot.material_override = RobotBuilder.make_mat(Color(0.08, 0.08, 0.08), false, 2.0, "rubber")
		RobotBuilder.add_rod(self, 0.05, 2.6, Vector3(0, 1.45, 0), Vector3.ZERO, Color(0.62, 0.64, 0.66))
		var brace := RobotBuilder.add_rod(self, 0.03, 1.1, Vector3(0.2, 0.55, 0), Vector3(0, 0, deg_to_rad(25)), Color(0.5, 0.45, 0.38))
		brace.material_override = RobotBuilder.make_mat(Color(0.45, 0.28, 0.16), false, 2.0, "rust")
		RobotBuilder.add_box(self, Vector3(0.26, 0.18, 0.26), Vector3(0, 2.78, 0), Color(0.2, 0.21, 0.22))
		lamp = RobotBuilder.add_glow(self, Vector3(0.18, 0.2, 0.18), Vector3(0, 2.97, 0), COL, 4.0)
		light = OmniLight3D.new()
		light.light_color = COL
		light.omni_range = 7.0
		light.light_energy = 1.4
		light.position = Vector3(0, 3.0, 0)
		add_child(light)
		# Sign plate on the mast, facing the wreck's side (+Z).
		var board := Transform3D(Basis.IDENTITY, Vector3(0, 1.85, 0.08))
		RobotBuilder.add_plate(self, Vector3(1.3, 0.62, 0.05), board.origin, Color(0.1, 0.16, 0.18), "none")
		RobotBuilder.add_glow(self, Vector3(1.3, 0.04, 0.06), board.origin + Vector3(0, 0.33, 0), COL, 2.0)
		plate = SignKit.on_board(self, board, Vector2(1.3, 0.62), 0.05, _plate_text(w),
			{"font_size": 64, "color": Color(0.8, 1.0, 1.0), "back": true, "name": "WreckSign"})

	func _plate_text(w: Dictionary) -> String:
		return "YOUR WRECK\n%s\n%d RUN%s LEFT" % [WreckRecovery.contents_text(w).to_upper(), WreckRecovery.runs_left(w), "" if WreckRecovery.runs_left(w) == 1 else "S"]

	func _process(delta: float) -> void:
		_t += delta
		if lamp == null:
			return
		var on := _done or fmod(_t, 1.2) < 0.6
		lamp.visible = on
		light.visible = on
		if _done or wreck == null or not is_instance_valid(wreck):
			return
		var key := "%d/%d" % [wreck.salvage.size(), wreck.salvage_scrap]
		if key != _shown and not (wreck.salvage.is_empty() and wreck.salvage_scrap <= 0):
			_shown = key
			_set_text(_plate_text({"parts": wreck.salvage, "scrap": wreck.salvage_scrap, "left_run": _left_run}))
		if wreck.salvage.is_empty() and wreck.salvage_scrap <= 0:
			_done = true
			if wreck.has_meta("rival_name") and int(wreck.get_meta("rival_parts", 0)) * 2 > _start_parts:  # a rival took most of it
				_set_text("STRIPPED BY\n%s" % String(wreck.get_meta("rival_name")).to_upper())
				(lamp.material_override as StandardMaterial3D).emission = Color(1.0, 0.35, 0.25)
				(lamp.material_override as StandardMaterial3D).albedo_color = Color(1.0, 0.35, 0.25)
				light.light_color = Color(1.0, 0.35, 0.25)
				return
			var g := Color(0.4, 1.0, 0.55)
			(lamp.material_override as StandardMaterial3D).emission = g
			(lamp.material_override as StandardMaterial3D).albedo_color = g
			light.light_color = g
			_set_text("RECOVERED\nEXTRACT TO BANK IT")
			get_tree().call_group("yard", "log_msg", "Wreck recovered. Extract to bank what you took back.")
