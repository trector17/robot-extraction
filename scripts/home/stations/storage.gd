class_name HomeStorage
extends Node3D
## ROBOT STORAGE (hangar station): a gallery of glass-front pods along the
## hangar's north wall, one per saved loadout (Customize loadout slots).
## Each built bay is a lit pod with a turntable, a fake spotlight beam, back
## light strips and a nameplate; the robot inside is built from the saved
## loadout with its saved paint job. Empty bays read "EMPTY - STORE CURRENT
## BUILD"; bays you haven't unlocked yet are closed shutters. The UPGRADE
## plaque stands at the east end of the row.
##
## In-world: walk up to any pod and press E. The camera faces that pod;
## Left/Right (or clicking another pod) dollies along the row. Clicking a
## pod opens it (the glass slides up) and lights its buttons:
## STORE CURRENT (save your current robot into it), MAKE ACTIVE (fit that
## saved build; parts you no longer own or whose tier is above your
## assembly are skipped and listed), OPEN STASH (fit the active robot)
## and CLEAR.
## C86: each bay also remembers the Neural Link perk set it was stored with
## (shown on the pod's perk chip); MAKE ACTIVE re-links it.
##
## Logic (static, tested): bay_count(), store(i), activate(i), clear(i).

const ROW := 6                 # pod positions along the wall
const SPACING := 2.7
const POD_W := 2.36
const POD_H := 3.9

var slot: HomeStationSlot
var hub: Hub
var level: int = 1
var pods: Array = []           # per bay: {root, glass, turn, robot, name_label, status_label, click, buttons}
var plaque: HubClickable
var selected: int = -1         # open pod (-1 none)
var view_index: int = 0        # pod in view (ROW = the upgrade plaque)
var focused: bool = false
var _t: float = 0.0


static func build(p_slot: HomeStationSlot, lv: int) -> void:
	var s := HomeStorage.new()
	s.name = "Storage"
	s.slot = p_slot
	s.hub = p_slot.hub
	s.level = lv
	p_slot.content.add_child(s)
	s._build()


# ------------------------------------------------------------------ logic
## Bays you can use: the station's "bays" value, limited by how many saved
## loadout slots Customize keeps.
static func bay_count() -> int:
	return mini(int(HomeBase.station_value("storage", "bays", 0)), Customize.LOADOUT_SLOTS)


static func is_empty_bay(i: int) -> bool:
	return Customize.get_loadout(i).is_empty()


## Stores the current robot (and paint) into bay i. Returns a message.
static func store(i: int) -> Dictionary:
	if i < 0 or i >= bay_count():
		return {"ok": false, "msg": "That bay isn't built yet."}
	var prev := Customize.get_loadout(i)
	var keep := ""
	if not prev.is_empty() and String(prev.get("name", "")) != Customize.auto_name(prev.get("ids", {})):
		keep = String(prev.get("name", ""))
	var e := Customize.save_loadout(i, keep)
	HubState.bump_stat("storage_stored")
	var msg := "Stored %s in bay %d" % [String(e.get("name", "your robot")), i + 1]
	var moved: Array = e.get("moved_from", [])
	if not moved.is_empty():
		var bays: Array[String] = []
		for j in moved:
			bays.append(str(int(j) + 1))
		msg += ". Its parts moved here from bay %s" % ", ".join(bays)
	return {"ok": true, "msg": msg}


## Slots of bay i's saved build that have no part of their own (it was
## sold, scrapped or moved to another robot).
static func missing_parts(i: int) -> int:
	var e := Customize.get_loadout(i)
	var ids: Dictionary = e.get("ids", {})
	var eq: Dictionary = e.get("equipped", {})
	var n := 0
	for s in ids:
		if String(ids[s]) != "" and GameState.get_instance(String(eq.get(s, ""))).is_empty():
			n += 1
	return n


## Parts in bay i's saved build that your assembly can't fit right now.
static func tier_blocked(i: int) -> Array[String]:
	var out: Array[String] = []
	var ids: Dictionary = Customize.get_loadout(i).get("ids", {})
	for s in ids:
		var id := String(ids[s])
		if id == "":
			continue
		var tier := int(PartDB.get_part(id).get("tier", 0))
		if HomeBase.tier_block_reason(tier) != "" and String(GameState.loadout.get(String(s), "")) != id:
			out.append("%s (needs %s)" % [PartDB.part_name(id), HomeBase.tier_lock_badge(tier)])
	return out


## Makes bay i's saved build your active robot. Skips parts you no longer
## own or whose tier is above HomeBase.max_part_tier(). Returns
## {ok, msg, skipped: [names]}.
static func activate(i: int) -> Dictionary:
	if i < 0 or i >= bay_count() or is_empty_bay(i):
		return {"ok": false, "msg": "That bay is empty.", "skipped": []}
	var blocked := tier_blocked(i)
	var r := Customize.apply_loadout(i)
	if not bool(r.get("ok", false)):
		return {"ok": false, "msg": "Couldn't fit that build.", "skipped": []}
	var skipped: Array = []
	skipped.append_array(r.get("missing", []))
	skipped.append_array(r.get("emptied", []))
	var e := Customize.get_loadout(i)
	var msg := "%s is now your active robot" % String(e.get("name", "Bay %d" % (i + 1)))
	var pr: Dictionary = r.get("perks", {})
	if bool(pr.get("changed", false)) or not bool(pr.get("ok", true)):
		msg += ". " + String(pr.get("msg", ""))  # C86: the bay's perk set
	if not skipped.is_empty():
		msg += ". Not owned: %s" % ", ".join(skipped)
	if not blocked.is_empty():
		msg += ". Tier too high for your assembly: %s" % ", ".join(blocked)
		skipped.append_array(blocked)
	HubState.bump_stat("storage_activated")
	return {"ok": true, "msg": msg, "skipped": skipped}


static func clear(i: int) -> Dictionary:
	if i < 0 or i >= bay_count() or is_empty_bay(i):
		return {"ok": false, "msg": "That bay is already empty."}
	var nm := String(Customize.get_loadout(i).get("name", ""))
	Customize.clear_loadout(i)
	return {"ok": true, "msg": "Cleared bay %d (%s)" % [i + 1, nm]}


# ------------------------------------------------------------------ build
func pod_x(i: int) -> float:
	return -float(ROW - 1) / 2.0 * SPACING - 0.6 + i * SPACING


func _build() -> void:
	var n := bay_count()
	var raw := int(HomeBase.station_value("storage", "bays", 0))
	# Long plinth + back wall the pods sit in.
	HangarKit.box(self, Vector3(ROW * SPACING + 0.4, 0.14, 2.5), Vector3(pod_x(0) + (ROW - 1) * SPACING / 2.0, 0.07, -0.05), "dark")
	HangarKit.flat(self, Vector3(ROW * SPACING + 0.3, 0.02, 0.05), Vector3(pod_x(0) + (ROW - 1) * SPACING / 2.0, 0.13, 1.2), "glow_cyan")
	for i in ROW:
		var state := "built" if i < n else ("noslot" if i < raw else "locked")
		pods.append(_build_pod(i, state))
	plaque = HangarKit.upgrade_plaque(slot, self, Vector3(pod_x(ROW - 1) + 2.05, 0, 0.6), 0.0, func(nd: Dictionary) -> String: return "%d robot bays" % int(nd.get("bays", 0)))
	var sign := HangarKit.plate(self, Vector2(4.6, 0.5), Vector3(pod_x(0) + (ROW - 1) * SPACING / 2.0, POD_H + 0.62, -0.95), "ROBOT STORAGE", HangarKit.CYAN, 64)
	sign.name = "Sign"
	refresh_all()


func _build_pod(i: int, state: String) -> Dictionary:
	var root := Node3D.new()
	root.name = "Pod%d" % i
	root.position = Vector3(pod_x(i), 0.14, 0)
	add_child(root)
	var d := {"root": root, "state": state, "index": i}
	var hw := POD_W / 2.0
	# Frame: back panel, side pillars, canopy.
	HangarKit.box(root, Vector3(POD_W, POD_H, 0.12), Vector3(0, POD_H / 2.0, -1.0), "panel")
	for sx in [-1.0, 1.0]:
		HangarKit.box(root, Vector3(0.16, POD_H, 0.22), Vector3(sx * hw, POD_H / 2.0, 0.95), "paint")
		HangarKit.box(root, Vector3(0.16, POD_H, 0.22), Vector3(sx * hw, POD_H / 2.0, -0.9), "paint")
		HangarKit.box(root, Vector3(0.1, 0.12, 1.7), Vector3(sx * hw, 0.4, 0.02), "gunmetal")
		HangarKit.box(root, Vector3(0.1, 0.12, 1.7), Vector3(sx * hw, POD_H - 0.4, 0.02), "gunmetal")
		HangarKit.flat(root, Vector3(0.03, POD_H - 0.6, 0.03), Vector3(sx * (hw - 0.1), POD_H / 2.0, 1.06), "chrome")
	HangarKit.box(root, Vector3(POD_W + 0.2, 0.3, 2.3), Vector3(0, POD_H + 0.1, 0), "gunmetal")
	HangarKit.flat(root, Vector3(POD_W, 0.04, 0.04), Vector3(0, POD_H - 0.07, 1.12), "glow_cyan" if state == "built" else "dark")
	HangarKit.rivets(root, [Vector3(-hw + 0.2, POD_H + 0.1, 1.16), Vector3(hw - 0.2, POD_H + 0.1, 1.16), Vector3(-0.4, POD_H + 0.1, 1.16), Vector3(0.4, POD_H + 0.1, 1.16)], Vector3.BACK, 0.02)
	var name_label := HangarKit.label(root, Vector3(0, POD_H + 0.1, 1.17), "BAY %02d" % (i + 1), HangarKit.CYAN, 40, 0.004)
	d["name_label"] = name_label
	if state != "built":
		# Closed shutter.
		for k in 14:
			HangarKit.box(root, Vector3(POD_W - 0.2, 0.25, 0.06), Vector3(0, 0.25 + k * 0.255, 0.9), "gunmetal" if k % 2 == 0 else "paint", Vector3(0.12, 0, 0), 0.01)
		HangarKit.flat(root, Vector3(POD_W - 0.2, 0.18, 0.02), Vector3(0, 0.55, 0.96), "hazard")
		var txt := "BAY LOCKED\nupgrade storage" if state == "locked" else "NO SAVE SLOT"
		HangarKit.label(root, Vector3(0, 2.0, 0.99), txt, Color(0.75, 0.78, 0.85), 40, 0.004)
		return d
	# Back light strips and floor turntable.
	for sx in [-1.0, 1.0]:
		HangarKit.flat(root, Vector3(0.05, POD_H - 0.9, 0.02), Vector3(sx * 0.75, POD_H / 2.0, -0.93), "glow_cyan")
	HangarKit.flat(root, Vector3(1.1, 0.05, 0.02), Vector3(0, POD_H - 0.6, -0.93), "glow_white")
	HangarKit.cyl(root, 0.98, 0.08, Vector3(0, 0.04, 0), "gunmetal", Vector3.ZERO, 28)
	HangarKit.torus(root, 0.92, 1.0, Vector3(0, 0.08, 0), "glow_cyan")
	var turn := Node3D.new()
	turn.name = "Turntable"
	turn.position.y = 0.09
	root.add_child(turn)
	HangarKit.cyl(turn, 0.88, 0.04, Vector3(0, 0.02, 0), "steel", Vector3.ZERO, 28)
	d["turn"] = turn
	# Lamp + fake spotlight beam (emissive, no light).
	HangarKit.cyl(root, 0.24, 0.06, Vector3(0, POD_H - 0.08, 0.1), "glow_white", Vector3.ZERO, 20)
	HangarKit.torus(root, 0.24, 0.3, Vector3(0, POD_H - 0.08, 0.1), "chrome")
	d["beam"] = HangarKit.beam(root, Vector3(0, POD_H - 0.1, 0.1), POD_H - 0.15, 0.95)
	# Glass front that slides up.
	var glass := Node3D.new()
	glass.name = "Glass"
	root.add_child(glass)
	HangarKit.flat(glass, Vector3(POD_W - 0.18, POD_H - 0.5, 0.03), Vector3(0, POD_H / 2.0 - 0.05, 1.02), "glass")
	HangarKit.flat(glass, Vector3(POD_W - 0.18, 0.06, 0.05), Vector3(0, 0.22, 1.02), "chrome")
	HangarKit.flat(glass, Vector3(POD_W - 0.18, 0.06, 0.05), Vector3(0, POD_H - 0.32, 1.02), "chrome")
	HangarKit.flat(glass, Vector3(0.3, 0.05, 0.06), Vector3(0, 0.3, 1.06), "steel")
	d["glass"] = glass
	var status := HangarKit.label(root, Vector3(0, POD_H - 0.24, 1.13), "", Color.WHITE, 30, 0.0032)
	d["status_label"] = status
	var empty_label := HangarKit.label(root, Vector3(0, 1.9, 1.06), "EMPTY\nSTORE CURRENT BUILD", HangarKit.CYAN, 40, 0.004)
	d["empty_label"] = empty_label
	# C86: perk chip under the glass: the bay's saved Neural Link set. A
	# steel-rimmed slate with a lamp that takes the keystone's branch colour.
	var chip := Node3D.new()
	chip.name = "PerkChip"
	chip.position = Vector3(0, 0.5, 1.1)
	root.add_child(chip)
	HangarKit.box(chip, Vector3(1.96, 0.4, 0.04), Vector3(0, 0, -0.012), "steel")
	HangarKit.box(chip, Vector3(1.9, 0.34, 0.04), Vector3.ZERO, "dark")
	var lamp := HangarKit.box(chip, Vector3(0.12, 0.12, 0.03), Vector3(-0.82, 0, 0.025), HangarKit.glow(HangarKit.CYAN, 1.6))
	HangarKit.torus(chip, 0.07, 0.088, Vector3(-0.82, 0, 0.03), "chrome", Vector3(PI / 2.0, 0, 0))
	HangarKit.rivets(chip, [Vector3(-0.94, 0.16, 0.012), Vector3(0.94, 0.16, 0.012), Vector3(-0.94, -0.16, 0.012), Vector3(0.94, -0.16, 0.012)], Vector3.BACK, 0.012)
	var chip_label := HangarKit.label(chip, Vector3(0.08, 0, 0.03), "", Color(0.85, 0.9, 1.0), 40, 0.0027)
	d["perk_chip"] = chip
	d["perk_lamp"] = lamp
	d["perk_label"] = chip_label
	var click := HubClickable.make(root, Vector3(POD_W - 0.2, POD_H - 0.4, 0.3), Vector3(0, POD_H / 2.0, 1.0), "Open bay %d" % (i + 1), func(_b: int, _p: Vector3) -> void: select(i))
	d["click"] = click
	# Buttons (shown while the pod is open).
	var bar := Node3D.new()
	bar.name = "Buttons"
	bar.position = Vector3(0, 0.0, 1.45)
	bar.visible = false
	root.add_child(bar)
	HangarKit.box(bar, Vector3(POD_W - 0.1, 0.5, 0.28), Vector3(0, 0.25, 0), "dark")
	HangarKit.flat(bar, Vector3(POD_W - 0.12, 0.02, 0.02), Vector3(0, 0.12, 0.145), "glow_cyan")
	var buttons := {}
	var defs := [
		["store", "STORE CURRENT", HangarKit.CYAN],
		["activate", "MAKE ACTIVE", HangarKit.GREEN],
		["stash", "OPEN STASH", HangarKit.AMBER],
		["clear", "CLEAR", HangarKit.RED],
	]
	for j in defs.size():
		var b: Array = defs[j]
		var key := String(b[0])
		var col: Color = b[2]
		var bx := (float(j) - 1.5) * 0.55
		var btn := HangarKit.box(bar, Vector3(0.52, 0.24, 0.06), Vector3(bx, 0.62, 0.06), HangarKit.glow(col.darkened(0.55), 1.0), Vector3(-0.35, 0, 0), 0.02)
		var l := HangarKit.label(bar, Vector3(bx, 0.625, 0.1), String(b[1]), col.lightened(0.45), 32, 0.0019)
		l.rotation.x = -0.35
		var c := HubClickable.make(bar, Vector3(0.54, 0.3, 0.2), Vector3(bx, 0.62, 0.08), String(b[1]), func(_bb: int, _p: Vector3) -> void: _do(key, i))
		c.highlight = btn
		c.highlight_color = col
		buttons[key] = {"click": c, "mesh": btn, "label": l}
	d["buttons"] = buttons
	d["bar"] = bar
	# Walk-up prompt in front of the pod.
	var it := HubInteractable.make("Robot storage: bay %d" % (i + 1), func() -> void: start(i), 1.7)
	it.position = Vector3(0, 0, 2.2)
	root.add_child(it)
	d["interact"] = it
	return d


## Rebuilds every pod's robot and labels from the saved loadouts.
func refresh_all() -> void:
	for i in pods.size():
		refresh_pod(i)


func refresh_pod(i: int) -> void:
	var d: Dictionary = pods[i]
	if String(d["state"]) != "built":
		return
	var turn: Node3D = d["turn"]
	for c in turn.get_children():
		if c.name == "Robot":
			c.free()
	var e := Customize.get_loadout(i)
	var empty := e.is_empty()
	(d["empty_label"] as Label3D).visible = empty
	(d["beam"] as MeshInstance3D).visible = not empty
	var status: Label3D = d["status_label"]
	var name_label: Label3D = d["name_label"]
	var buttons: Dictionary = d["buttons"]
	(buttons["activate"]["click"] as HubClickable).enabled = not empty
	(buttons["clear"]["click"] as HubClickable).enabled = not empty
	(buttons["activate"]["mesh"] as Node3D).visible = not empty
	(buttons["clear"]["mesh"] as Node3D).visible = not empty
	(buttons["activate"]["label"] as Node3D).visible = not empty
	(buttons["clear"]["label"] as Node3D).visible = not empty
	(d["click"] as HubClickable).tooltip = "Open bay %d (empty)" % (i + 1) if empty else "Open bay %d: %s" % [i + 1, String(e.get("name", ""))]
	_refresh_perk_chip(d, e)
	if empty:
		name_label.text = "BAY %02d" % (i + 1)
		status.text = ""
		return
	var ids: Dictionary = e.get("ids", {})
	var robot := Node3D.new()
	robot.name = "Robot"
	robot.rotation.y = PI   # face out of the pod
	turn.add_child(robot)
	var info := RobotBuilder.build(robot, ids, "player")
	var paint: Variant = e.get("paint", null)
	if paint is Dictionary and not (paint as Dictionary).is_empty():
		RobotPaint.paint_tree(robot, RobotPaint.sanitize(paint), ids)
	var bs: Vector3 = info.get("body_size", Vector3(1.5, 2.0, 1.5))
	robot.scale = Vector3.ONE * minf(1.0, minf(2.9 / maxf(bs.y, 0.1), 1.7 / maxf(maxf(bs.x, bs.z), 0.1)))
	name_label.text = "BAY %02d  %s" % [i + 1, String(e.get("name", "")).to_upper()]
	name_label.font_size = 40 if name_label.text.length() < 26 else 30
	var active := _is_active(e)
	var blocked := tier_blocked(i)
	var stats := GameState.compute_stats(ids)
	var missing := 0 if active else missing_parts(i)
	status.text = ("ACTIVE BUILD" if active else "rating %d" % int(stats.get("rating", 0))) + ("\n%d part(s) above your assembly tier" % blocked.size() if not blocked.is_empty() else "") + ("\n%d part(s) missing" % missing if missing > 0 else "")
	status.modulate = HangarKit.GREEN if active else (HangarKit.AMBER if not blocked.is_empty() else Color(0.85, 0.9, 1.0))


## C86: the pod's perk chip: hidden for an empty bay, "NO PERK SET" for a
## build stored before any perk was bought, else the set's summary with the
## lamp in the keystone's branch colour (cyan without one, green when it
## matches your current link).
func _refresh_perk_chip(d: Dictionary, e: Dictionary) -> void:
	if not d.has("perk_chip"):
		return
	var chip: Node3D = d["perk_chip"]
	chip.visible = not e.is_empty()
	if e.is_empty():
		return
	var lbl: Label3D = d["perk_label"]
	var lamp: MeshInstance3D = d["perk_lamp"]
	var pk: Variant = e.get("perks", null)
	var col := HangarKit.CYAN
	if not (pk is Dictionary) or (pk as Dictionary).is_empty():
		lbl.text = "NO PERK SET\nkeeps your link"
		col = Color(0.45, 0.48, 0.55)
	else:
		var set_d: Dictionary = pk
		var n := 0
		for id in set_d:
			n += int(set_d[id])
		var ks := Progression.keystones_linked(set_d)
		lbl.text = "PERKS  %d PTS%s\n%s" % [n, "  ·  LINKED" if Progression.same_perk_set(set_d, Progression.perks) else "",
			("KEYSTONE " + String(Progression.perk_def(ks[0]).get("name", ks[0])).to_upper()) if not ks.is_empty() else "no keystone"]
		if not ks.is_empty():
			col = PerkTreeView._branch_color(String(Progression.perk_def(ks[0]).get("branch", "")))
	lbl.modulate = col.lightened(0.35)
	lamp.material_override = HangarKit.glow(col, 1.6)


static func _is_active(e: Dictionary) -> bool:
	var ids: Dictionary = e.get("ids", {})
	for s in PartDB.SLOTS:
		if String(ids.get(s, "")) != String(GameState.loadout.get(s, "")):
			return false
	return true


# ------------------------------------------------------------------ focus
func start(i: int) -> void:
	if hub == null or hub.is_focused():
		return
	focused = true
	view_index = clampi(i, 0, bay_count() - 1)
	HangarKit.refresh_plaque(plaque, "storage", func(nd: Dictionary) -> String: return "%d robot bays" % int(nd.get("bays", 0)))
	refresh_all()
	hub.focus_view(self, view_xform(view_index), "Click a pod  open it   Left / Right  move along the row   Esc  back", _on_exit, 1.0)


func view_xform(i: int) -> Transform3D:
	var x := pod_x(i) if i < ROW else pod_x(ROW - 1) + 2.05
	if i >= ROW:
		return Hub.view(to_global(Vector3(x - 0.6, 2.0, 3.4)), to_global(Vector3(x, 1.25, 0.6)))
	return Hub.view(to_global(Vector3(x, 2.3, 6.9)), to_global(Vector3(x, 2.0, 0.0)))


## Dollies to pod i (or the plaque when i == bay_count()).
func move_to(i: int) -> void:
	var n := bay_count()
	i = clampi(i, 0, n)
	if i == view_index or hub == null:
		return
	if selected >= 0 and selected != i:
		_set_open(selected, false)
		selected = -1
	view_index = i
	hub.move_focus(view_xform(ROW if i >= n else i), 0.6)


## Opens pod i: the glass slides up and its buttons light.
func select(i: int) -> void:
	if i < 0 or i >= bay_count():
		return
	if focused and hub and view_index != i:
		view_index = i
		hub.move_focus(view_xform(i), 0.6)
	if selected == i:
		return
	if selected >= 0:
		_set_open(selected, false)
	selected = i
	_set_open(i, true)
	if hub:
		hub.set_hint("Open Stash to fit your active robot   Left / Right  move   Esc  back")


func _set_open(i: int, open: bool) -> void:
	var d: Dictionary = pods[i]
	if not d.has("glass"):
		return
	var glass: Node3D = d["glass"]
	var tw := glass.create_tween()
	tw.tween_property(glass, "position:y", POD_H - 0.75 if open else 0.0, 0.55).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	(d["bar"] as Node3D).visible = open
	(d["click"] as HubClickable).enabled = not open
	(d["empty_label"] as Label3D).position.y = 1.9 if not open else 2.6


func is_open(i: int) -> bool:
	return selected == i


func _do(action: String, i: int) -> void:
	var r: Dictionary
	match action:
		"stash":
			open_stash(i)
			return
		"store":
			r = store(i)
		"activate":
			r = activate(i)
		"clear":
			r = clear(i)
	refresh_pod(i)
	if action == "activate":
		for k in pods.size():
			refresh_pod(k)
		_refresh_base_display()
	if hub == null:
		return
	var ok := bool(r.get("ok", false))
	var skipped: Array = r.get("skipped", [])
	hub.announce(String(r.get("msg", "")), 3.5 if skipped.is_empty() else 5.0, (HubUI.GOOD if skipped.is_empty() else HubUI.ACCENT) if ok else HubUI.BAD)
	if ok:
		var d: Dictionary = pods[i]
		HubFX.float_text(d["root"], Vector3(0, 3.2, 1.1), {"store": "STORED", "activate": "ACTIVE", "clear": "CLEARED"}[action], HangarKit.CYAN, 64)
		if action == "store":
			HubBaseKit.sparks(d["root"], Vector3(0, 0.2, 0.2), HangarKit.CYAN, 20)


## Open the shared stash over the bay. Save changes to the active robot
## through the inventory. Store Current updates the snapshot explicitly.
func open_stash(i: int) -> void:
	if hub == null or hub.focus_owner != self or hub.is_panel_open() or i < 0 or i >= bay_count():
		return
	var old_loadout := GameState.loadout.duplicate()
	var screen := InventoryScreen.new().setup_home_hangar(i)
	screen.closed.connect(hub.close_panel)
	screen.closed.connect(func() -> void:
		if GameState.loadout != old_loadout:
			refresh_all()
		_refresh_base_display())
	hub.open_panel(screen)


func _refresh_base_display() -> void:
	var room := hub.get_node_or_null("BaseRoom") if hub else null
	var disp: Variant = room.get("display") if room else null
	if disp is Node and (disp as Node).has_method("rebuild"):
		(disp as Node).call("rebuild")


func _on_exit() -> void:
	focused = false
	if selected >= 0:
		_set_open(selected, false)
	selected = -1


func _unhandled_input(event: InputEvent) -> void:
	if hub == null or hub.focus_owner != self or hub.is_panel_open():
		return
	if event.is_action_pressed("inventory") and view_index < bay_count():
		get_viewport().set_input_as_handled()
		open_stash(view_index)
	elif event.is_action_pressed("ui_left") or (event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_A):
		get_viewport().set_input_as_handled()
		move_to(view_index - 1)
	elif event.is_action_pressed("ui_right") or (event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_D):
		get_viewport().set_input_as_handled()
		move_to(view_index + 1)


func _process(delta: float) -> void:
	_t += delta
	for d in pods:
		if (d as Dictionary).has("turn"):
			var turn: Node3D = d["turn"]
			turn.rotation.y += delta * (0.5 if selected == int(d["index"]) else 0.15)
