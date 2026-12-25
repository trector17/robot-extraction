class_name LootContainer
extends Node3D
## A searchable loot container in the world (bag, box, locker, safe, ...).
## Look and timings come from data/loot.json "containers". The player holds
## [E] for search_time; loot is rolled lazily when the search completes,
## from an RNG seeded with `seed`, so the same seed gives the same loot.
## Anything the player could not take stays in `contents` and can be taken
## by searching again (instant).
##
##   var c := LootContainer.create("locker", "rustfield", "outer", 1234)
##   add_child(c)

signal searched(container: LootContainer)

const GROUP := "loot_containers"
const NO_COLLISION_KINDS: Array[String] = ["bag", "duffel"]
## Raid lag: beyond this many metres a container stops drawing (fading out
## over the last SLEEP_FADE metres, so nothing pops near the player) and its
## blink script sleeps (FarSleep). Searching and the minimap never need it.
const SLEEP_M := 150.0
const SLEEP_FADE := 14.0

var kind: String = "box"
var display_name: String = "Container"
var map_id: String = ""
var zone: String = ""
var loot_seed: int = 0
var search_time: float = 1.0
var noise: float = 0.05
var table_id: String = ""
## Locked rooms roll with cap = room tier (-1 = the zone cap).
var cap_override: int = -1
## True while the container sits behind a sealed LockedRoom door.
var sealed: bool = false
## Locked-room loot balance (LockedRoom.roll_room): the room's tier (0 = not
## in a room) and whether this is the room's strongroom chest.
var room_tier: int = 0
var room_chest: bool = false
## Metres added to the robot's reach: a chest behind a doorway it leans into.
var extra_reach: float = 0.0
var size: Vector3 = Vector3.ONE
var color: Color = Color(0.5, 0.5, 0.5)
## True once searched. (Named is_searched because `searched` is the signal.)
var is_searched: bool = false
## Drops still inside after a search (same format as Loot.roll).
var contents: Array = []

var _rolled: bool = false
var _prefilled: bool = false
var _visual: Node3D
var _scan_pip: MeshInstance3D    # Salvage Scanner mark (no text), see scan_reveal()
var _blinkers: Array[MeshInstance3D] = []
var _blink_t: float = 0.0
var _lid: Node3D = null          # hinged lid/door/drawer; opens once searched
var _lid_open := Vector3.ZERO    # rotation when open
var _lid_slide := Vector3.ZERO   # offset when open (drawers)
var _lid_rest := Vector3.ZERO
var _opened := false


## Builds a container of `kind` (key of loot.json "containers").
## loot_seed 0 picks a random seed.
static func create(p_kind: String, p_map_id: String = "", p_zone: String = "", p_seed: int = 0) -> LootContainer:
	var c := LootContainer.new()
	c.kind = p_kind
	c.map_id = p_map_id
	c.zone = p_zone
	c.loot_seed = p_seed if p_seed != 0 else (randi() | 1)
	var info := Loot.container_info(p_kind)
	c.display_name = String(info.get("name", p_kind.capitalize()))
	c.search_time = float(info.get("search_time", 1.5))
	c.noise = float(info.get("noise", 0.05))
	c.table_id = String(info.get("table", "c_box"))
	var s: Array = info.get("size", [0.7, 0.5, 0.7])
	c.size = Vector3(float(s[0]), float(s[1]), float(s[2]))
	var col: Array = info.get("color", [0.5, 0.5, 0.5])
	c.color = Color(float(col[0]), float(col[1]), float(col[2]))
	c.name = "Loot_" + p_kind
	return c


## Fills the container with fixed drops instead of rolling a table
## (wreck loot bags). Call before or after add_child.
func prefill(drops: Array) -> void:
	contents = drops.duplicate(true)
	_rolled = true
	_prefilled = true
	if is_inside_tree():
		_refresh_state()


func has_loot() -> bool:
	return not _rolled or not contents.is_empty()


## Seconds the player must hold [E]: full time on the first search, instant
## when taking leftovers.
func current_search_time() -> float:
	return 0.0 if is_searched else search_time


## Rolls (once) and returns the contents. Called on search completion.
func roll_contents() -> Array:
	if not _rolled:
		_rolled = true
		var rng := RandomNumberGenerator.new()
		rng.seed = loot_seed
		if room_tier > 0:
			contents = LockedRoom.roll_room(table_id, rng, map_id, zone, room_tier, room_chest)
		else:
			contents = Loot.roll(table_id, rng, map_id, zone, cap_override)
		# Attachments (data/attachments.json): rolled after the table so
		# table results don't change.
		contents.append_array(Attachments.roll_bonus(kind, zone, rng))
	return contents


## Completes a search: rolls loot, marks searched, emits `searched`.
## Returns the drops; the caller hands back what it could not take with
## keep_leftovers().
func complete_search() -> Array:
	if sealed:  # behind a LockedRoom's shutters: nobody gets in without the key
		return []
	var drops := roll_contents().duplicate(true)
	contents.clear()
	var first := not is_searched
	is_searched = true
	_refresh_state()
	if first:
		if not has_meta(RareFanfare.DONE_META):  # C104: wreck bags / dig caches already had theirs
			RareFanfare.celebrate(drops, self)
		searched.emit(self)
	return drops


func keep_leftovers(drops: Array) -> void:
	contents = drops.duplicate(true)
	_refresh_state()
	RaidCleanup.request(self)  # Tyler 12/18: an emptied container leaves the raid


## Gameplay mods (Salvage Scanner): rolls the contents now (same seed, same
## loot). A small pip in the best drop's rarity colour floats over it until it
## is searched, and the search prompt names the find (scan_line). No text over
## loot (Tyler, Dec 24).
func scan_reveal() -> void:
	set_meta("mod_scanned", true)
	if sealed:
		return
	roll_contents()
	_refresh_state()


## What the Salvage Scanner found, for the search prompt ("" = not scanned).
func scan_line() -> String:
	if is_searched or not _rolled or not has_meta("mod_scanned"):
		return ""
	var best := best_drop()
	if best.is_empty():
		return "empty"
	var line := Loot.describe_drop(best)
	if contents.size() > 1:
		line += " (+%d more)" % (contents.size() - 1)
	return line


## Best drop inside ({} when empty): highest tier wins.
func best_drop() -> Dictionary:
	var best: Dictionary = {}
	var best_t := -1
	for d in contents:
		var t := _drop_tier(d)
		if t > best_t:
			best_t = t
			best = d
	return best


static func _drop_tier(d: Dictionary) -> int:
	match String(d.get("kind", "")):
		"part":
			return Loot.effective_tier(d["instance"])
		"item":
			return int(Loot.item_info(String(d["id"])).get("tier", 1))
		"attachment":
			return Attachments.tier(String((d.get("instance", {}) as Dictionary).get("id", "")))
		"gadget":
			return GadgetDB.tier(String(d["id"]))
		"crate":
			return int(d.get("tier", 1)) + 1
	return 0


func prompt_name() -> String:
	return display_name


# ------------------------------------------------------------------ visuals
func _ready() -> void:
	add_to_group(GROUP)
	_build_visual()
	_refresh_state()


func _build_visual() -> void:
	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)
	var h := size.y
	# Detailed per-kind model (scripts/loot/container_models.gd).
	var built := ContainerModels.build(_visual, kind, size, color, loot_seed)
	for b in built["blinkers"]:
		_blinkers.append(b)
	_lid = built["lid"]
	_lid_open = built["lid_open"]
	_lid_slide = built.get("lid_slide", Vector3.ZERO)
	if _lid:
		_lid_rest = _lid.position
	# Raid lag: fold the ~20 static boxes of the model into a few meshes. The
	# hinged lid and the blinking lights keep their own nodes.
	var keep: Array = []
	keep.append_array(_blinkers)
	if _lid:
		keep.append(_lid)
	MeshBake.bake(_visual, keep)
	_cap_draw_range(_visual)
	set_process(not _blinkers.is_empty())  # only the blinkers need a per-frame script

	if kind not in NO_COLLISION_KINDS:
		var sb := StaticBody3D.new()
		sb.collision_layer = 1
		sb.collision_mask = 0
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		cs.shape = bs
		cs.position = Vector3(0, h * 0.5, 0)
		sb.add_child(cs)
		add_child(sb)


## Every mesh of the model stops drawing at SLEEP_M. The range is set on the
## mesh itself, so containers spawned mid-raid (a hauler spill) get it too;
## DrawDistance keeps its own, shorter range when the player's draw distance
## is lower, and honours the cap meta when it re-applies.
func _cap_draw_range(root: Node) -> void:
	for n in root.find_children("*", "GeometryInstance3D", true, false):
		var gi := n as GeometryInstance3D
		if gi.visibility_range_end > 0.0:
			continue   # a baked model sets its own ranges
		gi.set_meta(DrawDistance.CAP_META, SLEEP_M)
		gi.visibility_range_end = SLEEP_M
		gi.visibility_range_end_margin = SLEEP_FADE
		gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF


## FarSleep: a container beyond SLEEP_M does not run its blink script.
func set_asleep(on: bool) -> void:
	set_process(not on and not _blinkers.is_empty())


## Opens the lid once searched and shows or clears the scan pip.
func _refresh_state() -> void:
	if is_searched and _lid and not _opened:
		_opened = true
		# Anticipation: the lid jolts as the latch gives (a short pop the
		# opposite way), then swings open with a back-ease overshoot.
		var rest_rot := _lid.rotation
		var tw := _lid.create_tween()
		tw.tween_property(_lid, "rotation", rest_rot - (_lid_open - rest_rot) * 0.04, 0.07).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw.tween_property(_lid, "rotation", _lid_open, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(_lid, "position", _lid_rest + _lid_slide, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_refresh_scan_pip()


func _refresh_scan_pip() -> void:
	var best := best_drop() if scan_line() != "" else {}
	if best.is_empty():
		if _scan_pip:
			_scan_pip.queue_free()
			_scan_pip = null
		return
	if _scan_pip == null:
		var gem := SphereMesh.new()  # 4 sides, 1 ring: an eight-faced gem
		gem.radius = 0.07
		gem.height = 0.2
		gem.radial_segments = 4
		gem.rings = 1
		_scan_pip = MeshInstance3D.new()
		_scan_pip.name = "ScanPip"
		_scan_pip.mesh = gem
		_scan_pip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_scan_pip.position = Vector3(0, size.y + 0.35, 0)
		_scan_pip.set_meta("no_auto_surface", true)
		add_child(_scan_pip)
	_scan_pip.material_override = RobotBuilder.make_mat(Loot.drop_color(best), true, 2.0)


func _process(delta: float) -> void:
	if _blinkers.is_empty():
		return
	_blink_t += delta
	for i in _blinkers.size():
		var on := fmod(_blink_t * (1.3 + i * 0.37) + i * 0.5, 1.0) < 0.6
		var m := _blinkers[i].material_override as StandardMaterial3D
		m.emission_energy_multiplier = 3.0 if on else 0.2
