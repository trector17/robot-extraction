class_name HomeRepairDock
extends Node3D
## REPAIR DOCK (hangar station): a padded cradle under a hoist beam with
## two robot arms (a welder and a probe) and a diagnostics screen. It slowly
## restores the condition of parts you are NOT using: since the last tick
## (HomeBase.state()["repair_t"], unix seconds) every unequipped part gains
## per_hour x hours of condition, never above the dock's cap (both from
## data/home/home_base.json). Parts already above the cap are left alone.
## The tick runs when the hub loads and whenever you use the dock.
##
## In-world: the most worn stored parts lie on the cradle with condition
## bars. Walk up and press E: the camera eases in, the dock runs a cycle
## (arms work over the parts, "+N%" floats up) and announces "Restored N
## parts". The RUN CYCLE button on the console does the same while focused.

const SHOW := 4                 # parts shown on the cradle

var slot: HomeStationSlot
var hub: Hub
var arms: Array = []
var shelf: Node3D
var screen_label: Label3D
var plaque: HubClickable
var run_button: HubClickable
var focused: bool = false
var work_t: float = 0.0         # > 0 while the arms are on a repair cycle
var last_restored: int = 0
var _t: float = 0.0


static func build(p_slot: HomeStationSlot, _level: int) -> void:
	var d := HomeRepairDock.new()
	d.name = "RepairDock"
	d.slot = p_slot
	d.hub = p_slot.hub
	p_slot.content.add_child(d)
	d._build()


# ------------------------------------------------------------------ logic
static func per_hour() -> float:
	return HomeBase.station_value("repair_dock", "per_hour", 0.0)


static func cap() -> float:
	return HomeBase.station_value("repair_dock", "cap", 0.0)


static func now_unix() -> int:
	return int(Time.get_unix_time_from_system())


## Unequipped part instances below the cap (most worn first).
static func worn_parts() -> Array:
	var c := cap()
	var out: Array = []
	for inst in GameState.inventory:
		var d: Dictionary = inst
		if GameState.is_equipped(String(d.get("uid", ""))):
			continue
		if float(d.get("condition", 1.0)) < c - 0.0001:
			out.append(d)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("condition", 1.0)) < float(b.get("condition", 1.0)))
	return out


## What a tick at unix time `now` would add (condition fraction per part).
static func pending_amount(now: int = -1) -> float:
	if not HomeBase.is_built("repair_dock"):
		return 0.0
	var t0 := int(HomeBase.state().get("repair_t", 0))
	if t0 <= 0:
		return 0.0
	if now < 0:
		now = now_unix()
	return maxf(0.0, float(now - t0) / 3600.0) * per_hour()


## Restores unequipped parts for the time since the last tick, capped.
## Returns {restored: parts improved, amount: fraction added per part}.
static func apply_repairs(now: int = -1) -> Dictionary:
	var out := {"restored": 0, "amount": 0.0}
	if not HomeBase.is_built("repair_dock"):
		return out
	if now < 0:
		now = now_unix()
	var st := HomeBase.state()
	var t0 := int(st.get("repair_t", 0))
	st["repair_t"] = now
	if t0 <= 0 or now <= t0:
		_remember_stored(st)
		HubState.save_game()
		return out
	var amount := float(now - t0) / 3600.0 * per_hour()
	var c := cap()
	var n := 0
	# Only parts that were already stored at the last tick get the full time
	# (a part unequipped a minute ago doesn't collect hours of repair).
	var had_set := st.has("repair_set") and st["repair_set"] is Array
	var stored_before: Array = st["repair_set"] if had_set else []
	for inst in GameState.inventory:
		var d: Dictionary = inst
		if GameState.is_equipped(String(d.get("uid", ""))):
			continue
		if had_set and not stored_before.has(String(d.get("uid", ""))):
			continue
		var cond := float(d.get("condition", 1.0))
		if cond >= c:
			continue
		var nc := minf(c, cond + amount)
		if nc > cond + 0.00001:
			d["condition"] = nc
			n += 1
	out["restored"] = n
	out["amount"] = amount
	_remember_stored(st)
	if n > 0:
		GameState.save_game()
	HubState.save_game()
	return out


static func _remember_stored(st: Dictionary) -> void:
	var uids: Array = []
	for inst in GameState.inventory:
		var u := String((inst as Dictionary).get("uid", ""))
		if not GameState.is_equipped(u):
			uids.append(u)
	st["repair_set"] = uids


# ------------------------------------------------------------------ build
func _build() -> void:
	# Deck plate with hazard edge.
	HangarKit.box(self, Vector3(4.4, 0.06, 3.8), Vector3(0, 0.03, 0), "grate", Vector3.ZERO, 0.02)
	HangarKit.flat(self, Vector3(4.4, 0.012, 0.2), Vector3(0, 0.066, -1.8), "hazard")
	# Cradle: two padded rails on a frame.
	var cr := Node3D.new()
	cr.name = "Cradle"
	add_child(cr)
	HangarKit.box(cr, Vector3(2.9, 0.5, 1.1), Vector3(0, 0.3, 0), "paint")
	HangarKit.box(cr, Vector3(3.0, 0.08, 1.2), Vector3(0, 0.58, 0), "gunmetal")
	for sx in [-1.25, -0.42, 0.42, 1.25]:
		HangarKit.box(cr, Vector3(0.12, 0.42, 1.0), Vector3(sx, 0.3, 0), "dark")
	for sz in [-0.35, 0.35]:
		HangarKit.box(cr, Vector3(2.8, 0.1, 0.18), Vector3(0, 0.67, sz), HangarKit.painted(Color(0.1, 0.32, 0.36)), Vector3.ZERO, 0.04)
	HangarKit.flat(cr, Vector3(2.8, 0.02, 0.04), Vector3(0, 0.32, -0.56), "glow_green")
	HangarKit.rivets(cr, [Vector3(-1.4, 0.58, -0.6), Vector3(1.4, 0.58, -0.6), Vector3(-1.4, 0.58, 0.6), Vector3(1.4, 0.58, 0.6)], Vector3.BACK, 0.02)
	shelf = Node3D.new()
	shelf.name = "Parts"
	shelf.position.y = 0.72
	cr.add_child(shelf)
	# Hoist gantry over the cradle.
	for sx in [-1.9, 1.9]:
		HangarKit.box(self, Vector3(0.22, 2.9, 0.22), Vector3(sx, 1.45, 1.35), "yellow")
		HangarKit.box(self, Vector3(0.24, 0.5, 0.24), Vector3(sx, 0.3, 1.35), "hazard")
		HangarKit.strut(self, Vector3(sx, 2.3, 1.35), Vector3(sx, 2.9, 0.6), 0.1, "yellow")
	HangarKit.box(self, Vector3(4.1, 0.28, 0.26), Vector3(0, 2.95, 1.35), "yellow")
	HangarKit.box(self, Vector3(4.0, 0.16, 0.18), Vector3(0, 2.95, 0.0), "gunmetal")
	for sx in [-1.9, 1.9]:
		HangarKit.box(self, Vector3(0.2, 0.2, 1.5), Vector3(sx, 2.95, 0.65), "yellow")
	HangarKit.flat(self, Vector3(3.6, 0.04, 0.06), Vector3(0, 2.84, 0.0), "glow_white")
	var hoist := Node3D.new()
	hoist.position = Vector3(0.6, 2.8, 0.0)
	add_child(hoist)
	HangarKit.box(hoist, Vector3(0.4, 0.26, 0.3), Vector3.ZERO, "yellow")
	HangarKit.cyl(hoist, 0.01, 0.9, Vector3(0, -0.58, 0), "steel", Vector3.ZERO, 6)
	HangarKit.torus(hoist, 0.03, 0.07, Vector3(0, -1.06, 0), "chrome", Vector3(PI / 2, 0, 0))
	# Arms reaching over the cradle from the back.
	var a1 := HangarKit.robot_arm(self, Vector3(-0.9, 0.06, 1.2), 0.9, 0.75, "torch", "yellow", Color(0.5, 1.0, 0.6))
	var a2 := HangarKit.robot_arm(self, Vector3(0.9, 0.06, 1.2), 0.9, 0.75, "probe", HangarKit.painted(Color(0.2, 0.55, 0.5)), Color(0.5, 1.0, 0.6))
	for k in 2:
		var a: Dictionary = [a1, a2][k]
		a["phase"] = float(k) * 2.1
		a["base_yaw"] = PI   # local +Z toward the cradle (north)
		arms.append(a)
	# Diagnostics console on the east side.
	var con := Node3D.new()
	con.name = "Console"
	con.position = Vector3(2.0, 0, -0.4)
	con.rotation.y = 2.4
	add_child(con)
	HangarKit.box(con, Vector3(0.7, 1.0, 0.4), Vector3(0, 0.5, 0), "paint")
	HangarKit.flat(con, Vector3(0.72, 0.05, 0.02), Vector3(0, 0.3, 0.21), "hazard")
	var top := Node3D.new()
	top.position = Vector3(0, 1.25, 0.05)
	top.rotation.x = -0.35
	con.add_child(top)
	HangarKit.box(top, Vector3(0.95, 0.62, 0.08), Vector3.ZERO, "gunmetal")
	HangarKit.flat(top, Vector3(0.85, 0.5, 0.01), Vector3(0, 0.02, 0.045), HangarKit.glow(Color(0.06, 0.22, 0.14), 0.8))
	screen_label = HangarKit.label(top, Vector3(0, 0.05, 0.056), "", Color(0.55, 1.0, 0.65), 24, 0.0019)
	screen_label.line_spacing = -3
	var btn := HangarKit.cyl(con, 0.09, 0.06, Vector3(0, 0.9, 0.22), HangarKit.glow(HangarKit.GREEN, 2.0), Vector3(PI / 2, 0, 0), 16)
	HangarKit.label(con, Vector3(0, 0.74, 0.215), "RUN CYCLE", HangarKit.GREEN, 24, 0.0025)
	run_button = HubClickable.make(con, Vector3(0.6, 0.35, 0.2), Vector3(0, 0.85, 0.22), "RUN CYCLE: restore stored parts", func(_b: int, _p: Vector3) -> void: use())
	run_button.highlight = btn
	run_button.highlight_color = HangarKit.GREEN
	HangarKit.plate(self, Vector2(2.4, 0.42), Vector3(0, 3.3, 1.19), "REPAIR DOCK", HangarKit.GREEN, 56, PI)
	plaque = HangarKit.upgrade_plaque(slot, self, Vector3(-2.0, 0, -1.2), -0.6, func(nd: Dictionary) -> String: return "+%d%%/h, cap %d%%" % [roundi(float(nd.get("per_hour", 0)) * 100), roundi(float(nd.get("cap", 0)) * 100)])
	var it := HubInteractable.make("Use the Repair Dock", start, 2.4)
	it.position = Vector3(0.6, 0, -1.9)
	add_child(it)
	# The dock ticks when the hub loads.
	apply_repairs()
	refresh()


## Lays the most worn stored parts on the cradle and updates the screen.
func refresh() -> void:
	for c in shelf.get_children():
		c.free()
	var worn := worn_parts()
	for k in mini(SHOW, worn.size()):
		var inst: Dictionary = worn[k]
		var holder := Node3D.new()
		holder.position = Vector3(-1.05 + k * 0.7, 0.0, 0.0)
		shelf.add_child(holder)
		var pv := RobotBuilder.build_part_preview(holder, String(inst.get("id", "")), 0.6)
		pv.position.y = 0.2
		pv.rotation.y = 0.5
		var cond := float(inst.get("condition", 1.0))
		HangarKit.flat(holder, Vector3(0.5, 0.05, 0.02), Vector3(0, 0.62, -0.05), "dark")
		var fill := HangarKit.flat(holder, Vector3(0.48 * clampf(cond, 0.02, 1.0), 0.035, 0.025), Vector3(-0.24 + 0.24 * clampf(cond, 0.02, 1.0), 0.62, -0.05), HangarKit.glow(Color(1.0, 0.3, 0.2).lerp(HangarKit.GREEN, cond), 1.6))
		fill.name = "Fill"
		var capx := -0.24 + 0.48 * cap()
		HangarKit.flat(holder, Vector3(0.01, 0.08, 0.03), Vector3(capx, 0.62, -0.05), "glow_white")
		var l := HangarKit.label(holder, Vector3(0, 0.74, -0.05), "%s\n%d%%" % [PartDB.part_name(String(inst.get("id", ""))), roundi(cond * 100)], Color(0.9, 0.95, 1.0), 28, 0.0026)
		l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	var stored := 0
	for inst in GameState.inventory:
		if not GameState.is_equipped(String((inst as Dictionary).get("uid", ""))):
			stored += 1
	var t0 := int(HomeBase.state().get("repair_t", 0))
	var ago := maxi(0, now_unix() - t0) if t0 > 0 else 0
	screen_label.text = "REPAIR DOCK  STATUS\nstored parts   %d\nbelow cap      %d\nrate  +%d%%/h   cap %d%%\nlast cycle  %s\n%s" % [
		stored, worn.size(), roundi(per_hour() * 100), roundi(cap() * 100), _ago_text(ago),
		"Restored %d parts" % last_restored if last_restored > 0 else "unequipped parts only"]


static func _ago_text(s: int) -> String:
	if s < 60:
		return "just now"
	if s < 3600:
		return "%d min ago" % (s / 60)
	return "%.1f h ago" % (s / 3600.0)


# ------------------------------------------------------------------ focus
func start() -> void:
	if hub == null or hub.is_focused():
		return
	focused = true
	refresh()
	hub.focus_view(self, focus_xform(), "Click RUN CYCLE  restore stored parts   Esc  back", _on_exit, 1.0)
	use()


func focus_xform() -> Transform3D:
	return Hub.view(to_global(Vector3(1.9, 2.3, -3.2)), to_global(Vector3(0.2, 0.9, 0.2)))


func _on_exit() -> void:
	focused = false


## Runs a repair tick now (shows the result in-world). Returns parts restored.
func use() -> int:
	var before: Dictionary = {}
	for inst in worn_parts():
		before[String(inst["uid"])] = float(inst.get("condition", 1.0))
	var shown: Array = []
	for k in mini(SHOW, worn_parts().size()):
		shown.append(String(worn_parts()[k]["uid"]))
	var r := apply_repairs()
	last_restored = int(r["restored"])
	work_t = 2.4
	# "+N%" over each part that was on the cradle.
	for k in shown.size():
		var inst := GameState.get_instance(String(shown[k]))
		var gain := float(inst.get("condition", 1.0)) - float(before.get(String(shown[k]), 1.0))
		if gain > 0.0005:
			HubFX.float_text(shelf, Vector3(-1.05 + k * 0.7, 1.0, 0), "+%d%%" % maxi(1, roundi(gain * 100)), HangarKit.GREEN, 56)
	refresh()
	if hub:
		if last_restored > 0:
			hub.announce("Restored %d parts" % last_restored, 2.5, HubUI.GOOD)
		elif worn_parts().is_empty():
			hub.announce("All stored parts are at the dock's %d%% cap" % roundi(cap() * 100), 2.5, HubUI.CYAN)
		else:
			hub.announce("Repair cycle running: +%d%% per hour on stored parts" % roundi(per_hour() * 100), 2.5, HubUI.CYAN)
	return last_restored


# -------------------------------------------------------------- animation
func _process(delta: float) -> void:
	_t += delta
	work_t = maxf(0.0, work_t - delta)
	var busy := work_t > 0.0
	for a in arms:
		var s := _t * (2.2 if busy else 0.6) + float(a["phase"])
		(a["yaw"] as Node3D).rotation.y = float(a["base_yaw"]) + sin(s * 0.6) * (0.55 if busy else 0.25)
		(a["shoulder"] as Node3D).rotation.x = 0.7 + sin(s) * 0.12
		(a["elbow"] as Node3D).rotation.x = 1.1 + sin(s * 1.2) * 0.2
		(a["wrist"] as Node3D).rotation.x = 0.6 + sin(s * 1.7) * 0.2
		var g: StandardMaterial3D = a["glow"]
		g.emission_energy_multiplier = (2.5 + randf() * 3.0) if busy else 0.6 + 0.4 * sin(_t * 2.0)
	if busy and fmod(_t, 0.35) < delta:
		var a: Dictionary = arms[randi() % arms.size()]
		HubBaseKit.sparks(self, to_local((a["tip"] as Node3D).global_position), HangarKit.GREEN, 10)
