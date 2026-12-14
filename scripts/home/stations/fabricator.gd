class_name HomeFabricator
extends Node3D
## Home SUPPLY FABRICATOR (scripts/home/stations/fabricator.gd): prints ONE
## free supply a day. The choices are cheap existing gadgets (a repair kit
## = Patch Nanites, or a utility gadget charge), granted with
## GameState.add_gadget, so they land in your gadget stash.
##
## In-world: a printer cabinet with a glass print chamber, a moving print
## head on a gantry, filament spools and a pickup tray. Press E, click a
## print on the side screen's buttons: the head sweeps, the item grows on
## the bed, the bed tips and it drops into the tray; click it to collect.
## State: HomeBase.state()["fab_day"] = day of the last print ("YYYY-MM-DD"),
## ["fab_count"] = prints made that day (Mk II prints two a day, C43),
## ["fab_tray"] = gadget id waiting in the tray (survives leaving).

signal collected(id: String)

const PRINTS: Array[Dictionary] = [
	{"id": "patch_nanites", "label": "REPAIR KIT"},
	{"id": "murk_canister", "label": "SMOKE"},
	{"id": "cryo_flask", "label": "COOLANT"},
	{"id": "lure_beacon", "label": "LURE"},
]
const BED := Vector3(-0.2, 1.12, 0.05)    # print bed top centre
const TRAY := Vector3(-0.2, 0.62, 0.3)    # where the finished item rests
const PRINT_TIME := 3.5

## Tests: scale the print animation (0 = instant).
static var time_scale: float = 1.0

var slot: HomeStationSlot
var hub: Hub
var head: Node3D
var gantry: Node3D
var bed_node: Node3D
var printing: bool = false
var item_node: Node3D
var item_click: HubClickable
var screen_label: Label3D
var button_clicks: Array[HubClickable] = []
var interact: HubInteractable
var status_mat: StandardMaterial3D
var _print_t: float = 0.0
var _print_id: String = ""
var _t: float = 0.0
var _clock: float = 0.0


static func build(p_slot: HomeStationSlot, _level: int) -> void:
	var f := HomeFabricator.new()
	f.name = "Fabricator"
	f.slot = p_slot
	f.hub = p_slot.hub
	p_slot.content.add_child(f)


# ------------------------------------------------------------------ rules
static func tray() -> String:
	return String(HomeBase.state().get("fab_tray", ""))


## Prints a day at the current mark (levels[].prints, Mk II = 2).
static func prints_per_day() -> int:
	return maxi(1, int(HomeBase.station_value("fabricator", "prints", 1)))


## Prints already made on `day` (a save from before fab_count counts as 1).
static func prints_today(day: String) -> int:
	var st := HomeBase.state()
	if String(st.get("fab_day", "")) != day:
		return 0
	return maxi(1, int(st.get("fab_count", 1)))


## "" if a print can start today, else why not.
static func print_block_reason(day: String = "") -> String:
	if day == "":
		day = HomeKit.today()
	if tray() != "":
		return "Collect the %s from the tray first." % GadgetDB.gadget_name(tray())
	if String(HomeBase.state().get("fab_day", "")) == day and prints_today(day) >= prints_per_day():
		return "Already printed today. Next print tomorrow." if prints_per_day() <= 1 else "Printed %d today. Next print tomorrow." % prints_per_day()
	return ""


static func valid_print(id: String) -> bool:
	for p in PRINTS:
		if String(p["id"]) == id:
			return true
	return false


## Starts today's print (the item goes to the tray). Returns "" or why not.
static func start_print(id: String, day: String = "") -> String:
	if not HomeBase.is_built("fabricator"):
		return "Build the fabricator first."
	if not valid_print(id):
		return "The fabricator can't print that."
	var why := print_block_reason(day)
	if why != "":
		return why
	var st := HomeBase.state()
	var d := day if day != "" else HomeKit.today()
	st["fab_count"] = (prints_today(d) if String(st.get("fab_day", "")) == d else 0) + 1
	st["fab_day"] = d
	st["fab_tray"] = id
	HomeBase.save()
	return ""


## Takes the tray item into your gadget stash. Returns its id or "".
static func collect() -> String:
	var id := tray()
	if id == "":
		return ""
	GameState.add_gadget(id, 1)
	GameState.save_game()
	HomeBase.state()["fab_tray"] = ""
	HomeBase.save()
	return id


# ------------------------------------------------------------------ build
func _ready() -> void:
	HomeKit.collider(self, Vector3(1.6, 1.9, 0.9), Vector3(0, 0.95, 0))
	_build_cabinet()
	_build_chamber()
	_build_panel()
	HomeKit.plaque(self, slot, Vector3(-0.5, 0.32, 0.44))
	interact = HubInteractable.make("Use the supply fabricator", start, 2.0)
	interact.position = Vector3(0, 1.0, 1.0)
	add_child(interact)
	HomeBase.events.changed.connect(refresh)
	refresh()


func _exit_tree() -> void:
	if HomeBase.events.changed.is_connected(refresh):
		HomeBase.events.changed.disconnect(refresh)


func _build_cabinet() -> void:
	var body := HomeKit.enamel(Color(0.84, 0.85, 0.83))
	var trim := HomeKit.paint(Color(0.15, 0.16, 0.18), 0.4)
	var accent := HomeKit.paint(HubUI.ACCENT, 0.35)
	# Base cabinet (spools behind a grille), upper housing, roof cap.
	HomeKit.box(self, Vector3(1.6, 0.55, 0.85), Vector3(0, 0.3, 0), body)
	HomeKit.box(self, Vector3(1.62, 0.06, 0.87), Vector3(0, 0.03, 0), trim)
	# Upper housing built around the print chamber opening (x -0.65..0.25, y 0.86..1.78).
	HomeKit.box(self, Vector3(0.55, 1.3, 0.85), Vector3(0.525, 1.25, 0), body)
	HomeKit.box(self, Vector3(0.15, 1.3, 0.85), Vector3(-0.725, 1.25, 0), body)
	HomeKit.box(self, Vector3(0.92, 0.12, 0.85), Vector3(BED.x, 1.84, 0), body)
	HomeKit.box(self, Vector3(0.92, 0.3, 0.45), Vector3(BED.x, 0.74, -0.2), body)
	HomeKit.box(self, Vector3(0.92, 0.04, 0.85), Vector3(BED.x, 0.88, 0), HomeKit.metal("dark"))
	HomeKit.box(self, Vector3(1.66, 0.08, 0.9), Vector3(0, 1.94, 0), trim)
	HomeKit.box(self, Vector3(1.66, 0.025, 0.02), Vector3(0, 1.88, 0.44), accent)
	# Tray recess with a lip.
	HomeKit.box(self, Vector3(0.7, 0.07, 0.05), Vector3(TRAY.x, 0.63, 0.45), trim)
	HomeKit.box(self, Vector3(0.66, 0.03, 0.28), Vector3(TRAY.x, TRAY.y - 0.02, 0.32), HomeKit.metal("steel"))
	HomeKit.label(self, Vector3(TRAY.x, 0.63, 0.477), "PICKUP", Color(0.85, 0.85, 0.8), 18, 0.0011)
	# Lower grille with two filament spools behind it.
	for i in 7:
		HomeKit.box(self, Vector3(0.012, 0.36, 0.012), Vector3(0.25 + i * 0.07, 0.32, 0.53), HomeKit.metal("dark"))
	HomeKit.box(self, Vector3(0.5, 0.02, 0.12), Vector3(0.46, 0.13, 0.48), HomeKit.metal("dark"))
	HomeKit.box(self, Vector3(0.5, 0.02, 0.12), Vector3(0.46, 0.51, 0.48), HomeKit.metal("dark"))
	for i in 2:
		var sx := 0.36 + i * 0.26
		HomeKit.cyl(self, 0.11, 0.06, Vector3(sx, 0.32, 0.47), HomeKit.paint([Color(0.95, 0.45, 0.1), Color(0.2, 0.7, 0.9)][i], 0.4), Vector3(PI / 2, 0, 0))
		HomeKit.torus(self, 0.1, 0.125, Vector3(sx, 0.32, 0.5), HomeKit.metal("dark"), Vector3(PI / 2, 0, 0))
		HomeKit.cyl(self, 0.03, 0.1, Vector3(sx, 0.32, 0.47), HomeKit.chrome(), Vector3(PI / 2, 0, 0))
	# Side vents, feet, a status strip and a hazard label.
	for i in 6:
		HomeKit.box(self, Vector3(0.012, 0.03, 0.5), Vector3(0.805, 1.0 + i * 0.07, 0), trim)
	for x in [-0.72, 0.72]:
		for z in [-0.36, 0.36]:
			HomeKit.cyl(self, 0.04, 0.03, Vector3(x, 0.0, z), HomeKit.rubber())
	status_mat = HomeKit.own_glow(Color(0.3, 1.0, 0.5), 2.0)
	HomeKit.box(self, Vector3(1.4, 0.02, 0.01), Vector3(0, 1.9, 0.452), status_mat)
	HomeKit.label(self, Vector3(-0.55, 1.83, 0.455), "SUPPLY FAB", Color(0.15, 0.15, 0.17), 30, 0.0018)
	HomeKit.rivets(self, [Vector3(-0.78, 0.62, 0.43), Vector3(0.78, 0.62, 0.43), Vector3(-0.78, 1.84, 0.43), Vector3(0.78, 1.84, 0.43)], 0.01)


func _build_chamber() -> void:
	var dark := HomeKit.paint(Color(0.08, 0.09, 0.1), 0.5)
	# Chamber interior and glass door.
	HomeKit.box(self, Vector3(0.9, 0.9, 0.04), Vector3(BED.x, 1.32, -0.36), dark)
	HomeKit.box(self, Vector3(0.9, 0.02, 0.7), Vector3(BED.x, 1.78, 0.0), dark)
	var door := MeshInstance3D.new()
	var dm := BoxMesh.new()
	dm.size = Vector3(0.92, 0.92, 0.012)
	door.mesh = dm
	door.position = Vector3(BED.x, 1.32, 0.43)
	door.material_override = HomeKit.glass(Color(0.75, 0.9, 1.0, 0.12))
	door.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(door)
	for e in [[Vector3(0.96, 0.04, 0.03), Vector3(0, 0.47, 0)], [Vector3(0.96, 0.04, 0.03), Vector3(0, -0.47, 0)],
			[Vector3(0.04, 0.96, 0.03), Vector3(-0.47, 0, 0)], [Vector3(0.04, 0.96, 0.03), Vector3(0.47, 0, 0)]]:
		HomeKit.box(self, e[0], Vector3(BED.x, 1.32, 0.44) + (e[1] as Vector3), HomeKit.paint(Color(0.15, 0.16, 0.18), 0.4))
	HomeKit.box(self, Vector3(0.03, 0.25, 0.04), Vector3(BED.x + 0.42, 1.32, 0.48), HomeKit.chrome())
	# Chamber light strip (emissive).
	HomeKit.box(self, Vector3(0.8, 0.012, 0.02), Vector3(BED.x, 1.76, 0.3), HomeKit.glow(Color(1.0, 0.95, 0.85), 2.5))
	# Print bed on a tilting hinge.
	bed_node = Node3D.new()
	bed_node.position = BED + Vector3(0, -0.02, 0.25)
	add_child(bed_node)
	HomeKit.box(bed_node, Vector3(0.6, 0.025, 0.5), Vector3(0, 0, -0.25), HomeKit.metal("steel"))
	for i in 6:
		HomeKit.box(bed_node, Vector3(0.58, 0.002, 0.004), Vector3(0, 0.014, -0.48 + i * 0.09), HomeKit.metal("dark"))
	# Gantry: side rails, a cross beam that moves in Z, a head that moves in X.
	for x in [-0.4, 0.4]:
		HomeKit.cyl(self, 0.012, 0.65, Vector3(BED.x + x, 1.62, 0.0), HomeKit.chrome(), Vector3(PI / 2, 0, 0))
	gantry = Node3D.new()
	gantry.position = Vector3(BED.x, 1.62, 0.05)
	add_child(gantry)
	HomeKit.box(gantry, Vector3(0.84, 0.035, 0.05), Vector3.ZERO, HomeKit.metal("dark"))
	head = Node3D.new()
	gantry.add_child(head)
	HomeKit.box(head, Vector3(0.09, 0.1, 0.08), Vector3(0, -0.03, 0), HomeKit.paint(HubUI.ACCENT, 0.3))
	HomeKit.cone(head, 0.018, 0.004, 0.06, Vector3(0, -0.11, 0), HomeKit.metal("brass"))
	HomeKit.sphere(head, 0.008, Vector3(0, -0.145, 0), HomeKit.glow(Color(1.0, 0.5, 0.2), 4.0))
	HomeKit.strut(head, Vector3(0, 0.02, 0), Vector3(0.3, 0.12, -0.3), 0.012, HomeKit.rubber())


func _build_panel() -> void:
	# Side screen with the print buttons.
	var px := 0.5
	HomeKit.box(self, Vector3(0.5, 0.8, 0.03), Vector3(px, 1.32, 0.435), HomeKit.paint(Color(0.12, 0.13, 0.15), 0.3))
	HomeKit.box(self, Vector3(0.44, 0.24, 0.005), Vector3(px, 1.56, 0.452), HomeKit.glow(Color(0.05, 0.12, 0.1), 1.0))
	screen_label = HomeKit.label(self, Vector3(px, 1.56, 0.457), "", Color(0.5, 1.0, 0.7), 20, 0.0011)
	screen_label.outline_size = 0
	for i in PRINTS.size():
		var p: Dictionary = PRINTS[i]
		var id := String(p["id"])
		var by := 1.36 - i * 0.12
		var info: Dictionary = GadgetDB.info(id)
		var ca: Array = info.get("color", [0.8, 0.8, 0.8])
		var col := Color(float(ca[0]), float(ca[1]), float(ca[2]))
		var btn := HomeKit.box(self, Vector3(0.4, 0.09, 0.025), Vector3(px, by, 0.455), HomeKit.paint(Color(0.2, 0.22, 0.25), 0.35))
		HomeKit.box(self, Vector3(0.03, 0.06, 0.004), Vector3(px - 0.17, by, 0.469), HomeKit.glow(col, 2.0))
		HomeKit.label(self, Vector3(px + 0.02, by, 0.47), "%s\n%s" % [String(p["label"]), GadgetDB.gadget_name(id)], Color(0.92, 0.92, 0.88), 16, 0.001)
		var c := HubClickable.make(self, Vector3(0.42, 0.1, 0.05), Vector3(px, by, 0.46), "Print %s (%s)" % [GadgetDB.gadget_name(id), String(p["label"]).to_lower()],
			func(_b: int, _p: Vector3) -> void: choose(id))
		c.highlight = btn
		c.payload = id
		button_clicks.append(c)


## Item model for a print (a small canister / flask / beacon).
static func item_model(id: String) -> Node3D:
	var r := Node3D.new()
	var info: Dictionary = GadgetDB.info(id)
	var ca: Array = info.get("color", [0.8, 0.8, 0.8])
	var col := Color(float(ca[0]), float(ca[1]), float(ca[2]))
	match id:
		"patch_nanites":
			HomeKit.cyl(r, 0.045, 0.12, Vector3(0, 0.06, 0), HomeKit.paint(Color(0.92, 0.92, 0.9), 0.3))
			HomeKit.cyl(r, 0.047, 0.03, Vector3(0, 0.06, 0), HomeKit.glow(col, 1.5))
			HomeKit.box(r, Vector3(0.05, 0.015, 0.01), Vector3(0, 0.095, 0.045), HomeKit.paint(Color(0.8, 0.15, 0.1), 0.4))
			HomeKit.box(r, Vector3(0.015, 0.05, 0.01), Vector3(0, 0.095, 0.045), HomeKit.paint(Color(0.8, 0.15, 0.1), 0.4))
			HomeKit.cyl(r, 0.03, 0.02, Vector3(0, 0.13, 0), HomeKit.metal("steel"))
		"murk_canister":
			HomeKit.cyl(r, 0.04, 0.11, Vector3(0, 0.055, 0), HomeKit.paint(col.darkened(0.3), 0.5))
			for i in 3:
				HomeKit.torus(r, 0.04, 0.046, Vector3(0, 0.02 + i * 0.035, 0), HomeKit.metal("dark"))
			HomeKit.cyl(r, 0.012, 0.03, Vector3(0, 0.125, 0), HomeKit.metal("steel"))
			HomeKit.box(r, Vector3(0.012, 0.06, 0.008), Vector3(0.03, 0.12, 0), HomeKit.metal("steel"), Vector3(0, 0, -0.4))
		"cryo_flask":
			HomeKit.sphere(r, 0.05, Vector3(0, 0.05, 0), HomeKit.glass(Color(0.6, 0.85, 1.0, 0.5)))
			HomeKit.sphere(r, 0.035, Vector3(0, 0.045, 0), HomeKit.glow(col, 1.2))
			HomeKit.cyl(r, 0.016, 0.06, Vector3(0, 0.11, 0), HomeKit.glass(Color(0.6, 0.85, 1.0, 0.5)))
			HomeKit.cyl(r, 0.02, 0.02, Vector3(0, 0.145, 0), HomeKit.metal("steel"))
		_:
			HomeKit.cone(r, 0.05, 0.035, 0.06, Vector3(0, 0.03, 0), HomeKit.paint(Color(0.2, 0.2, 0.22), 0.4))
			HomeKit.sphere(r, 0.03, Vector3(0, 0.075, 0), HomeKit.glow(col, 2.0))
			HomeKit.cyl(r, 0.004, 0.1, Vector3(0.02, 0.12, 0), HomeKit.metal("steel"))
	return r


# ---------------------------------------------------------------- state
func refresh() -> void:
	if screen_label == null:
		return
	var t := tray()
	if printing:
		screen_label.text = "PRINTING\n%s" % GadgetDB.gadget_name(_print_id).to_upper()
	elif t != "":
		screen_label.text = "READY\nCOLLECT FROM TRAY"
	elif print_block_reason() != "":
		screen_label.text = "NEXT PRINT IN\n%s" % _until_midnight()
	else:
		var left := prints_per_day() - prints_today(HomeKit.today())
		screen_label.text = "%d FREE PRINT%s TODAY\nPICK BELOW" % [left, "" if left == 1 else "S"]
	var can := print_block_reason() == "" and not printing
	for c in button_clicks:
		c.enabled = can
	status_mat.emission = Color(0.3, 1.0, 0.5) if can or t != "" else Color(1.0, 0.55, 0.2)
	status_mat.albedo_color = status_mat.emission
	# Tray item (when not mid-print).
	if not printing:
		if t != "" and (item_node == null or not is_instance_valid(item_node) or String(item_node.get_meta("id", "")) != t):
			_place_tray_item(t)
		elif t == "" and item_node and is_instance_valid(item_node):
			item_node.queue_free()
			item_node = null


func _place_tray_item(id: String) -> void:
	if item_node and is_instance_valid(item_node):
		item_node.queue_free()
	item_node = item_model(id)
	item_node.set_meta("id", id)
	item_node.position = TRAY
	add_child(item_node)
	_add_item_click(id)


func _add_item_click(id: String) -> void:
	item_click = HubClickable.make(item_node, Vector3(0.16, 0.18, 0.16), Vector3(0, 0.07, 0), "Collect the %s" % GadgetDB.gadget_name(id),
		func(_b: int, _p: Vector3) -> void: take())


static func _until_midnight() -> String:
	var t := Time.get_time_dict_from_system()
	var left := 86400 - (int(t["hour"]) * 3600 + int(t["minute"]) * 60 + int(t["second"]))
	return "%02d:%02d:%02d" % [int(left / 3600.0), int((left % 3600) / 60.0), left % 60]


# ---------------------------------------------------------------- focus
func start() -> void:
	if hub == null or hub.is_focused():
		return
	refresh()
	hub.focus_view(self, Hub.view(to_global(Vector3(0.1, 1.55, 2.35)), to_global(Vector3(0.05, 1.08, 0.0))),
		"Click a print button   1-4 print   E / Space collect   Esc back", Callable(), 0.8)


func _unhandled_input(event: InputEvent) -> void:
	if hub == null or hub.focus_owner != self or not (event is InputEventKey) or not event.pressed or event.is_echo():
		return
	var k := (event as InputEventKey).keycode
	if k >= KEY_1 and k <= KEY_4:
		get_viewport().set_input_as_handled()
		choose(String(PRINTS[k - KEY_1]["id"]))
	elif k == KEY_SPACE or k == KEY_E:
		get_viewport().set_input_as_handled()
		take()


## A screen button: starts the print animation for `id`.
func choose(id: String) -> String:
	if printing:
		return "Already printing."
	printing = true   # keeps refresh() from dropping the item straight into the tray
	_print_id = id
	var why := start_print(id)
	if why != "":
		printing = false
		if hub:
			hub.announce(why, 2.2, HubUI.BAD)
		return why
	printing = true
	_print_id = id
	_print_t = 0.0
	if item_node and is_instance_valid(item_node):
		item_node.queue_free()
	item_node = item_model(id)
	item_node.set_meta("id", id)
	item_node.position = BED + Vector3(0, 0.0, 0.0)
	item_node.scale = Vector3(1, 0.02, 1)
	add_child(item_node)
	refresh()
	if time_scale <= 0.0:
		_finish_print()
	return ""


func _finish_print() -> void:
	printing = false
	head.position = Vector3.ZERO
	gantry.position.z = 0.05
	if item_node and is_instance_valid(item_node):
		item_node.scale = Vector3.ONE
		_add_item_click(_print_id)
		# Bed tips, the item slides out and drops into the tray.
		var tw := create_tween()
		tw.tween_property(bed_node, "rotation:x", 0.5, 0.25 * time_scale)
		tw.parallel().tween_property(item_node, "position", BED + Vector3(0, 0.02, 0.32), 0.3 * time_scale)
		tw.tween_property(item_node, "position", TRAY, 0.3 * time_scale).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(bed_node, "rotation:x", 0.0, 0.4 * time_scale)
		if time_scale <= 0.0:
			item_node.position = TRAY
	if hub:
		hub.announce("Printed: %s. Click it in the tray." % GadgetDB.gadget_name(_print_id), 2.5, HubUI.GOOD)
	refresh()


## Collects the tray item into your gadget stash.
func take() -> String:
	if printing:
		return ""
	var id := collect()
	if id == "":
		return ""
	if item_node and is_instance_valid(item_node):
		var n := item_node
		item_node = null
		var tw := n.create_tween()
		tw.tween_property(n, "position", n.position + Vector3(0, 0.3, 0.4), 0.25 * time_scale)
		tw.tween_callback(n.queue_free)
	HubFX.float_text(self, TRAY + Vector3(0, 0.3, 0.1), "+1 %s" % GadgetDB.gadget_name(id), HubUI.GOOD, 30, 0.3, 1.6)
	if hub:
		hub.announce("%s added to your gadget stash." % GadgetDB.gadget_name(id), 2.5, HubUI.GOOD)
	collected.emit(id)
	refresh()
	return id


func _process(delta: float) -> void:
	_t += delta
	if printing:
		_print_t += delta / maxf(time_scale, 0.0001)
		var k := clampf(_print_t / PRINT_TIME, 0.0, 1.0)
		# Zig-zag head path, item grows layer by layer.
		head.position.x = sin(_print_t * 9.0) * 0.08
		gantry.position.z = 0.05 + cos(_print_t * 5.3) * 0.06
		if item_node and is_instance_valid(item_node):
			item_node.scale = Vector3(1, maxf(0.02, k), 1)
		if int(_print_t * 8.0) % 2 == 0 and fmod(_print_t, 0.25) < delta:
			HubBaseKit.sparks(self, BED + Vector3(head.position.x, 0.05 + k * 0.12, gantry.position.z), Color(1.0, 0.6, 0.25), 6)
		if k >= 1.0:
			_finish_print()
	_clock += delta
	if _clock > 1.0:
		_clock = 0.0
		if not printing and tray() == "" and print_block_reason() != "":
			screen_label.text = "NEXT PRINT IN\n%s" % _until_midnight()
