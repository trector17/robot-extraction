class_name HomeRecycler
extends Node3D
## RECYCLER (hangar station): a feed conveyor, a yellow hopper with two
## toothed crusher rollers and a press ram, and an output bin. It breaks
## spare parts down for Scrap: the normal breakdown value (Loot's
## instance_scrap_value, what the brokers pay) x (1 + scrap_bonus). Junk
## (tier 0) parts are worthless to the brokers, so the recycler gives them
## half a tier-1 part's scrap value before the bonus. Equipped parts are
## never touched.
##
## In-world: your spare parts (junk first, then lowest tier) sit on the feed
## tray with their payout. Walk up, press E, click a part: it rides the belt,
## drops into the hopper, the ram slams and the rollers chew it, and the
## Scrap pops out with a float text. Non-junk parts ask for a second click.

const TRAY := 5                 # parts shown on the belt
const CONFIRM_SECONDS := 4.0

var slot: HomeStationSlot
var hub: Hub
var tray: Node3D
var rollers: Array[Node3D] = []
var ram: Node3D
var bin_pile: Node3D
var belt_slats: Array[Node3D] = []
var plaque: HubClickable
var items: Array = []           # {uid, node, click}
var focused: bool = false
var crush_t: float = 0.0
var busy: bool = false
var armed_uid: String = ""
var armed_t: float = 0.0
var debug_fast: bool = false    # tests: skip the belt ride
var bulk_keys: Dictionary = {}  # C81: "junk"/"extras" -> {plate, label, click}
var bulk_armed: String = ""     # rule armed by a first key press ("" = none)
var _t: float = 0.0


static func build(p_slot: HomeStationSlot, _level: int) -> void:
	var r := HomeRecycler.new()
	r.name = "Recycler"
	r.slot = p_slot
	r.hub = p_slot.hub
	p_slot.content.add_child(r)
	r._build()


# ------------------------------------------------------------------ logic
static func scrap_bonus() -> float:
	return HomeBase.station_value("recycler", "scrap_bonus", 0.0)


## Breakdown value before the bonus (the Workshop's one break-down price;
## junk gets half a tier-1 part's scrap value, where the Workshop pays 0).
static func base_value(inst: Dictionary) -> int:
	var id := String(inst.get("id", ""))
	if PartDB.is_junk(id) or Loot.part_tier(id) == 0:
		var t1 := float(Loot.tier_info(1).get("scrap", 0))
		return maxi(1, int(round(t1 * 0.5 * clampf(float(inst.get("condition", 1.0)), 0.25, 1.0))))
	return Loot.instance_scrap_value(inst)


static func scrap_for(inst: Dictionary) -> int:
	return int(round(float(base_value(inst)) * (1.0 + scrap_bonus())))


## Unequipped parts you could recycle: junk first, then lowest tier, then
## most worn.
static func candidates() -> Array:
	var out: Array = []
	for inst in GameState.inventory:
		var d: Dictionary = inst
		# Locked copies (C40) stay off the belt so they can't crowd out the rest.
		if not GameState.is_equipped(String(d.get("uid", ""))) and not GameState.is_locked(String(d.get("uid", ""))) and stored_in_bay(String(d.get("uid", ""))) < 0:
			out.append(d)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ta := Loot.part_tier(String(a["id"]))
		var tb := Loot.part_tier(String(b["id"]))
		if ta != tb:
			return ta < tb
		return float(a.get("condition", 1.0)) < float(b.get("condition", 1.0)))
	return out


## "" if part `uid` can go in the hopper, else why not.
static func refuse_reason(uid: String) -> String:
	if not HomeBase.is_built("recycler"):
		return "Build the recycler first."
	var inst := GameState.get_instance(uid)
	if inst.is_empty():
		return "You don't own that part."
	if GameState.is_equipped(uid):
		return "%s is fitted to your robot. The recycler never takes equipped parts." % PartDB.part_name(String(inst["id"]))
	if GameState.is_locked(uid):
		return GameState.LOCKED_WHY
	var bay := stored_in_bay(uid)
	if bay >= 0:
		return "%s is part of the build in storage bay %d. Clear that bay first." % [PartDB.part_name(String(inst["id"])), bay + 1]
	return ""


## Index of the saved loadout (Robot Storage bay) that uses part `uid`, or -1.
static func stored_in_bay(uid: String) -> int:
	for i in Customize.LOADOUT_SLOTS:
		var eq: Dictionary = Customize.get_loadout(i).get("equipped", {})
		for slot in eq:
			if String(eq[slot]) == uid:
				return i
	return -1


## Breaks part `uid` down. Returns {ok, msg, scrap}.
static func recycle(uid: String) -> Dictionary:
	var why := refuse_reason(uid)
	if why != "":
		return {"ok": false, "msg": why, "scrap": 0}
	var inst := GameState.get_instance(uid)
	var nm := PartDB.part_name(String(inst["id"]))
	var v := scrap_for(inst)
	var sv := Salvage.yield_for(inst)  # C80: family parts also drop typed salvage
	GameState.remove_part(uid)
	LootVault.change("scrap", v, "recycler")
	Salvage.grant(sv)
	HubState.bump_stat("parts_recycled")
	var msg := "Recycled %s into %d Scrap" % [nm, v]
	if not sv.is_empty():
		msg += " and %s" % Salvage.yield_text(sv).replace("+", "")
	return {"ok": true, "msg": msg, "scrap": v, "salvage": sv}


## C81: the copies a bulk key feeds. "junk": every spare tier-0 part;
## "extras": every copy but your best of each part. Never equipped, locked
## or stored-build parts (BulkPick rules).
static func bulk_uids(rule: String) -> Array[String]:
	var ok := func(uid: String) -> bool: return refuse_reason(uid) == ""
	if rule == "junk":
		return BulkPick.at_or_below(0, ok)
	return BulkPick.extras(ok)


## Recycles a bundle in one go. Returns {ok, n, scrap, msg}.
static func recycle_many(uids: Array) -> Dictionary:
	var n := 0
	var total := 0
	var sv := {}
	for uid in uids:
		var r := recycle(String(uid))
		if bool(r["ok"]):
			n += 1
			total += int(r["scrap"])
			Salvage.add_into(sv, r.get("salvage", {}))
	var msg := "Recycled %d parts into %d Scrap" % [n, total] if n > 0 else "Nothing to recycle."
	if not sv.is_empty():
		msg += " and %s" % Salvage.yield_text(sv).replace("+", "")
	return {"ok": n > 0, "n": n, "scrap": total, "salvage": sv, "msg": msg}


# ------------------------------------------------------------------ build
func _build() -> void:
	HangarKit.box(self, Vector3(3.3, 0.06, 2.9), Vector3(0, 0.03, 0), "grate", Vector3.ZERO, 0.02)
	HangarKit.flat(self, Vector3(3.3, 0.012, 0.18), Vector3(0, 0.066, -1.36), "hazard")
	# --- Hopper body (east side).
	var hx := 0.85
	var body := Node3D.new()
	body.name = "Crusher"
	body.position = Vector3(hx, 0, 0.1)
	add_child(body)
	HangarKit.box(body, Vector3(1.3, 1.15, 1.3), Vector3(0, 0.6, 0), "yellow")
	HangarKit.box(body, Vector3(1.34, 0.22, 1.34), Vector3(0, 0.2, 0), "hazard")
	HangarKit.box(body, Vector3(1.4, 0.08, 1.4), Vector3(0, 1.19, 0), "gunmetal")
	for sx in [-0.66, 0.66]:
		for sz in [-0.66, 0.66]:
			HangarKit.box(body, Vector3(0.1, 1.2, 0.1), Vector3(sx, 0.6, sz), "gunmetal")
	HangarKit.rivets(body, [Vector3(-0.55, 1.05, -0.66), Vector3(0.55, 1.05, -0.66), Vector3(-0.55, 0.38, -0.66), Vector3(0.55, 0.38, -0.66)], Vector3.FORWARD, 0.022)
	HangarKit.label(body, Vector3(0, 0.75, -0.67), "RECYCLER", Color(0.08, 0.08, 0.09), 64, 0.004).rotation.y = PI
	# Funnel: a 4-sided cone, open at the top.
	var inner := StandardMaterial3D.new()
	inner.albedo_color = Color(0.42, 0.42, 0.44)
	inner.metallic = 0.6
	inner.roughness = 0.4
	inner.cull_mode = BaseMaterial3D.CULL_DISABLED
	SurfaceMats.detail(inner, 1.5, true, 0.4)
	var funnel := HangarKit.cyl(body, 0.34, 0.62, Vector3(0, 1.54, 0), inner, Vector3(0, PI / 4, 0), 4, 0.82)
	(funnel.mesh as CylinderMesh).cap_top = false
	HangarKit.box(body, Vector3(1.2, 0.06, 0.06), Vector3(0, 1.86, -0.58), "hazard")
	HangarKit.box(body, Vector3(1.2, 0.06, 0.06), Vector3(0, 1.86, 0.58), "hazard")
	HangarKit.box(body, Vector3(0.06, 0.06, 1.2), Vector3(-0.58, 1.86, 0), "hazard")
	HangarKit.box(body, Vector3(0.06, 0.06, 1.2), Vector3(0.58, 1.86, 0), "hazard")
	# Toothed rollers in the throat (visible from above).
	for k in 2:
		var r := Node3D.new()
		r.position = Vector3(-0.13 + k * 0.26, 1.3, 0)
		body.add_child(r)
		HangarKit.cyl(r, 0.12, 0.5, Vector3.ZERO, "steel", Vector3(PI / 2, 0, 0), 12)
		var pts: Array = []
		for j in 8:
			var a := TAU * j / 8.0
			for zz in [-0.15, 0.0, 0.15]:
				pts.append(Vector3(cos(a) * 0.13, sin(a) * 0.13, zz))
		var mm := HangarKit.rivets(r, pts, Vector3.UP, 0.045, "chrome")
		mm.name = "Teeth"
		rollers.append(r)
	# Hot glow in the throat so the rollers read from above.
	HangarKit.flat(body, Vector3(0.6, 0.02, 0.5), Vector3(0, 1.245, 0), HangarKit.glow(Color(1.0, 0.45, 0.12), 2.2))
	for sx in [-0.36, 0.36]:
		HangarKit.flat(body, Vector3(0.03, 0.03, 0.5), Vector3(sx, 1.32, 0), "glow_amber")
	# Press ram on two guide rods.
	for sz in [-0.5, 0.5]:
		HangarKit.cyl(body, 0.035, 1.3, Vector3(0.5, 2.5, sz), "chrome", Vector3.ZERO, 8)
		HangarKit.cyl(body, 0.035, 1.3, Vector3(-0.5, 2.5, sz), "chrome", Vector3.ZERO, 8)
	HangarKit.box(body, Vector3(1.2, 0.16, 1.2), Vector3(0, 3.2, 0), "yellow")
	HangarKit.cyl(body, 0.12, 0.4, Vector3(0, 3.45, 0), "gunmetal", Vector3.ZERO, 12)
	ram = Node3D.new()
	ram.name = "Ram"
	ram.position = Vector3(0, 2.6, 0)
	body.add_child(ram)
	HangarKit.box(ram, Vector3(0.9, 0.24, 0.9), Vector3.ZERO, "gunmetal")
	HangarKit.flat(ram, Vector3(0.92, 0.04, 0.92), Vector3(0, -0.13, 0), "hazard")
	HangarKit.cyl(ram, 0.06, 0.55, Vector3(0, 0.38, 0), "chrome", Vector3.ZERO, 10)
	var lamp := HangarKit.cyl(body, 0.07, 0.12, Vector3(0.55, 3.34, -0.55), "glow_amber", Vector3.ZERO, 10)
	lamp.name = "Lamp"
	# --- Output chute and bin (south side).
	HangarKit.box(body, Vector3(0.5, 0.08, 0.6), Vector3(0, 0.55, 0.85), "steel", Vector3(-0.5, 0, 0))
	var bin := Node3D.new()
	bin.position = Vector3(hx, 0, 1.15)
	add_child(bin)
	HangarKit.box(bin, Vector3(0.9, 0.06, 0.55), Vector3(0, 0.08, 0), "dark")
	for s in [-1.0, 1.0]:
		HangarKit.box(bin, Vector3(0.9, 0.42, 0.05), Vector3(0, 0.27, s * 0.26), HangarKit.painted(Color(0.2, 0.42, 0.26)))
		HangarKit.box(bin, Vector3(0.05, 0.42, 0.55), Vector3(s * 0.43, 0.27, 0), HangarKit.painted(Color(0.2, 0.42, 0.26)))
	HangarKit.label(bin, Vector3(0, 0.32, -0.29), "SCRAP OUT", Color(0.85, 0.95, 0.85), 30, 0.003).rotation.y = PI
	bin_pile = Node3D.new()
	bin_pile.position.y = 0.12
	bin.add_child(bin_pile)
	for k in 6:
		_add_chunk()
	# --- Feed conveyor (west -> hopper).
	var conv := Node3D.new()
	conv.name = "Conveyor"
	conv.position = Vector3(-0.75, 0, -0.1)
	add_child(conv)
	for sx in [-0.8, 0.8]:
		for sz in [-0.3, 0.3]:
			HangarKit.box(conv, Vector3(0.07, 0.86, 0.07), Vector3(sx, 0.43, sz), "gunmetal")
	for sz in [-0.3, 0.3]:
		HangarKit.box(conv, Vector3(1.9, 0.12, 0.06), Vector3(0.1, 0.9, sz), "yellow")
	HangarKit.box(conv, Vector3(1.86, 0.04, 0.52), Vector3(0.1, 0.92, 0), "rubber", Vector3.ZERO, 0.01)
	for k in 12:
		var sl := HangarKit.flat(conv, Vector3(0.03, 0.01, 0.5), Vector3(-0.8 + k * 0.16, 0.945, 0), "dark")
		belt_slats.append(sl)
	for sx in [-0.85, 1.05]:
		HangarKit.cyl(conv, 0.06, 0.56, Vector3(sx, 0.9, 0), "chrome", Vector3(PI / 2, 0, 0), 12)
	# Inclined lip into the hopper.
	HangarKit.box(conv, Vector3(0.4, 0.04, 0.5), Vector3(1.2, 1.12, 0), "steel", Vector3(0, 0, -0.55))
	tray = Node3D.new()
	tray.name = "Tray"
	tray.position = Vector3(0, 0.96, 0)
	conv.add_child(tray)
	# Sign on a frame behind the belt, facing the operator (north).
	for sx in [-1.55, 0.05]:
		HangarKit.box(self, Vector3(0.06, 1.0, 0.06), Vector3(sx, 1.3, 0.42), "gunmetal")
	HangarKit.plate(self, Vector2(1.5, 0.3), Vector3(-0.75, 1.72, 0.42), "FEED  -  CLICK A PART", HangarKit.AMBER, 40, PI)
	_build_bulk_keys()
	plaque = HangarKit.upgrade_plaque(slot, self, Vector3(-1.9, 0, 0.85), PI - 0.35, func(nd: Dictionary) -> String: return "+%d%% scrap" % roundi(float(nd.get("scrap_bonus", 0)) * 100))
	var it := HubInteractable.make("Use the Recycler", start, 2.3)
	it.position = Vector3(-0.6, 0, -1.6)
	add_child(it)
	refresh()


## C81: two big hazard-striped push keys on a crossbar above the FEED sign.
## First press quotes the load (parts and Scrap) on the key; a second press
## within CONFIRM_SECONDS sends the whole load down the belt.
func _build_bulk_keys() -> void:
	for sx in [-1.55, 0.05]:
		HangarKit.box(self, Vector3(0.06, 0.42, 0.06), Vector3(sx, 2.0, 0.42), "gunmetal")
	HangarKit.box(self, Vector3(1.7, 0.06, 0.08), Vector3(-0.75, 2.2, 0.42), "gunmetal")
	var keys := [["junk", "FEED ALL JUNK", -1.15, "Recycle every spare junk-tier part in one go"],
		["extras", "FEED EXTRAS", -0.35, "Recycle every extra copy: keeps your best copy of each part, and anything fitted, locked or in a stored build"]]
	for k in keys:
		var root := Node3D.new()
		root.position = Vector3(float(k[2]), 1.99, 0.4)
		add_child(root)
		var plate := HangarKit.box(root, Vector3(0.72, 0.3, 0.05), Vector3.ZERO, "yellow")
		HangarKit.flat(root, Vector3(0.72, 0.04, 0.052), Vector3(0, -0.13, 0), "hazard")
		HangarKit.rivets(root, [Vector3(-0.32, 0.11, -0.027), Vector3(0.32, 0.11, -0.027), Vector3(-0.32, -0.11, -0.027), Vector3(0.32, -0.11, -0.027)], Vector3.FORWARD, 0.016, "chrome")
		var l := HangarKit.label(root, Vector3(0, 0.02, -0.03), String(k[1]), Color(0.08, 0.08, 0.09), 34, 0.0026)
		l.rotation.y = PI
		var rule := String(k[0])
		var c := HubClickable.make(root, Vector3(0.74, 0.32, 0.14), Vector3.ZERO, String(k[3]), func(_b: int, _p: Vector3) -> void: bulk_feed(rule))
		c.highlight = plate
		bulk_keys[rule] = {"plate": plate, "label": l, "click": c, "text": String(k[1])}


func _refresh_bulk_keys() -> void:
	for rule in bulk_keys:
		var k: Dictionary = bulk_keys[rule]
		var l := k["label"] as Label3D
		if String(rule) == bulk_armed:
			var u := bulk_uids(String(rule))
			l.text = "%d PARTS  +%d\nPRESS AGAIN" % [u.size(), BulkPick.total(u, scrap_for)]
			l.modulate = Color(0.55, 0.05, 0.02)
		else:
			l.text = String(k["text"])
			l.modulate = Color(0.08, 0.08, 0.09)


## Presses a bulk key. First press quotes, second press within
## CONFIRM_SECONDS recycles everything the rule picks.
func bulk_feed(rule: String) -> Dictionary:
	if busy:
		return {"ok": false, "msg": "The crusher is busy."}
	if not HomeBase.is_built("recycler"):
		return {"ok": false, "msg": "Build the recycler first."}
	var u := bulk_uids(rule)
	if u.is_empty():
		var none := "No junk on the shelf." if rule == "junk" else "No extra copies: you only own one of each spare."
		if hub:
			hub.announce(none, 2.5, HubUI.DIM)
		return {"ok": false, "msg": none}
	var v := BulkPick.total(u, scrap_for)
	if bulk_armed != rule:
		bulk_armed = rule
		armed_uid = ""
		armed_t = CONFIRM_SECONDS
		_refresh_bulk_keys()
		var w := BulkPick.warnings(u)
		var msg := "%d parts for %d Scrap: press again to feed them all" % [u.size(), v]
		if not w.is_empty():
			msg += ". Careful: " + BulkPick.warning_line(w)
		if hub:
			hub.announce(msg, CONFIRM_SECONDS, HubUI.ACCENT if w.is_empty() else HubUI.BAD)
		return {"ok": false, "msg": "armed", "armed": true, "n": u.size(), "scrap": v}
	bulk_armed = ""
	var r := recycle_many(u)
	_refresh_bulk_keys()
	if bool(r["ok"]):
		busy = true
		_crushed(r)
	return r


func _add_chunk() -> void:
	if bin_pile.get_child_count() > 22:
		bin_pile.get_child(0).free()
	var s := randf_range(0.06, 0.13)
	var c := HangarKit.box(bin_pile, Vector3(s, s * 0.6, s * 1.3), Vector3(randf_range(-0.32, 0.32), randf_range(0.0, 0.08), randf_range(-0.16, 0.16)),
		["steel", "gunmetal", "chrome", "dark"][randi() % 4], Vector3(randf() * TAU, randf() * TAU, 0), 0.01)
	c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Puts the next spare parts on the belt.
func refresh() -> void:
	for it in items:
		if is_instance_valid(it["node"]):
			var n: Node = it["node"]
			n.get_parent().remove_child(n)
			n.queue_free()
	items.clear()
	var c := candidates()
	for k in mini(TRAY, c.size()):
		var inst: Dictionary = c[k]
		var uid := String(inst["uid"])
		var holder := Node3D.new()
		holder.name = "Item_" + uid
		holder.position = Vector3(0.72 - k * 0.34, 0.0, 0)   # first (junk) nearest the hopper
		tray.add_child(holder)
		var pv := RobotBuilder.build_part_preview(holder, String(inst["id"]), 0.32)
		pv.position.y = 0.16
		pv.rotation.y = 0.6
		var v := scrap_for(inst)
		var junk := Loot.part_tier(String(inst["id"])) == 0
		var tag := HangarKit.label(holder, Vector3(0, 0.42, 0), "+%d" % v, HangarKit.AMBER if junk else Loot.tier_color(Loot.part_tier(String(inst["id"]))), 30, 0.0028)
		tag.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		var tip := "Recycle %s [%s, %d%%] for %d Scrap" % [PartDB.part_name(String(inst["id"])), Loot.tier_name(Loot.part_tier(String(inst["id"]))), roundi(float(inst.get("condition", 1.0)) * 100), v]
		var click := HubClickable.make(holder, Vector3(0.34, 0.4, 0.5), Vector3(0, 0.18, 0), tip, func(_b: int, _p: Vector3) -> void: feed(uid))
		click.payload = uid
		items.append({"uid": uid, "node": holder, "click": click, "tag": tag})
	if c.is_empty():
		var l := HangarKit.label(tray, Vector3(0, 0.25, 0), "no spare parts", Color(0.7, 0.72, 0.78), 28, 0.003)
		items.append({"uid": "", "node": l, "click": null})


func item_for(uid: String) -> Dictionary:
	for it in items:
		if String(it["uid"]) == uid:
			return it
	return {}


# ------------------------------------------------------------------ focus
func start() -> void:
	if hub == null or hub.is_focused():
		return
	focused = true
	refresh()
	hub.focus_view(self, focus_xform(), "Click a part on the feed belt  recycle it for Scrap (+%d%%)   Esc  back" % roundi(scrap_bonus() * 100), _on_exit, 1.0)


func focus_xform() -> Transform3D:
	return Hub.view(to_global(Vector3(-1.0, 2.85, -2.45)), to_global(Vector3(0.0, 1.1, 0.25)))


func _on_exit() -> void:
	focused = false
	armed_uid = ""
	bulk_armed = ""
	_refresh_bulk_keys()


## Click on a part: junk goes straight in; anything better asks for a
## second click within CONFIRM_SECONDS. Returns the result once it's fed.
func feed(uid: String) -> Dictionary:
	if busy:
		return {"ok": false, "msg": "The crusher is busy."}
	var why := refuse_reason(uid)
	if why != "":
		if hub:
			hub.announce(why, 2.5, HubUI.BAD)
		return {"ok": false, "msg": why}
	var inst := GameState.get_instance(uid)
	var junk := Loot.part_tier(String(inst["id"])) == 0
	if not junk and armed_uid != uid:
		armed_uid = uid
		armed_t = CONFIRM_SECONDS
		var it := item_for(uid)
		if not it.is_empty() and hub:
			HubFX.say(it["node"], "Click again to recycle", 2.5, 0.6, HangarKit.AMBER)
		if hub:
			hub.announce("%s is %s tier: click it again to recycle for %d Scrap" % [PartDB.part_name(String(inst["id"])), Loot.tier_name(Loot.part_tier(String(inst["id"]))), scrap_for(inst)], 3.0, HubUI.ACCENT)
		return {"ok": false, "msg": "armed", "armed": true}
	armed_uid = ""
	var it2 := item_for(uid)
	var r := recycle(uid)
	if not bool(r["ok"]):
		return r
	busy = true
	if debug_fast or it2.is_empty() or not is_inside_tree():
		_crushed(r)
		return r
	# Ride the belt to the lip, tip in, then crush.
	var node: Node3D = it2["node"]
	(it2["click"] as HubClickable).enabled = false
	var gpos := node.global_position
	node.reparent(self)
	node.global_position = gpos
	var lip := Vector3(0.45, 1.25, 0.0)
	var drop := Vector3(0.85, 1.35, 0.1)
	var tw := create_tween()
	tw.tween_property(node, "position", Vector3(lip.x, node.position.y, node.position.z), 0.25 + 0.25 * (lip.x - node.position.x))
	tw.tween_property(node, "position", lip, 0.15)
	tw.tween_property(node, "position", drop + Vector3(0, 0.3, 0), 0.2)
	tw.tween_property(node, "position", drop, 0.15)
	tw.parallel().tween_property(node, "scale", Vector3.ONE * 0.3, 0.15)
	tw.tween_callback(func() -> void:
		node.queue_free()
		_crushed(r))
	return r


func _crushed(r: Dictionary) -> void:
	crush_t = 1.1
	if is_inside_tree():
		var tw := create_tween()
		tw.tween_property(ram, "position:y", 1.95, 0.12).set_ease(Tween.EASE_IN)
		tw.tween_property(ram, "position:y", 2.6, 0.7).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		HubBaseKit.sparks(self, Vector3(0.85, 1.8, 0.1), Color(1.0, 0.75, 0.3), 30)
		HubFX.float_text(self, Vector3(0.85, 2.2, -0.2), "+%d Scrap" % int(r["scrap"]), HangarKit.AMBER, 72, 0.6, 1.8)
		for k in mini(4, 1 + int(r["scrap"]) / 8):
			_add_chunk()
	if hub:
		hub.announce(String(r["msg"]), 2.5, HubUI.GOOD)
	busy = false
	refresh()


# -------------------------------------------------------------- animation
func _process(delta: float) -> void:
	_t += delta
	crush_t = maxf(0.0, crush_t - delta)
	var speed := 9.0 if crush_t > 0.0 else 0.8
	for k in rollers.size():
		rollers[k].rotation.z += delta * speed * (1.0 if k == 0 else -1.0)
	var belt := 0.35 if (focused or crush_t > 0.0) else 0.12
	for sl in belt_slats:
		sl.position.x += delta * belt
		if sl.position.x > 1.0:
			sl.position.x -= 1.92
	if armed_t > 0.0:
		armed_t -= delta
		if armed_t <= 0.0:
			armed_uid = ""
			if bulk_armed != "":
				bulk_armed = ""
				_refresh_bulk_keys()
	for it in items:
		var tag: Variant = it.get("tag")
		if tag is Label3D and is_instance_valid(tag):
			(tag as Label3D).modulate.a = 1.0 if armed_uid == "" or String(it["uid"]) == armed_uid else 0.5
