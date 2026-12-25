class_name BayCounter
extends Node3D
## The public crate counter. Local front (customer side) is -Z. A clerk
## stands behind a steel-topped counter; the shelf behind her holds your
## locked vault crates (LootVault.vault), each tagged with the cracking fee
## from data/home/pilot_bay.json. Walk up, E: the camera settles on the
## counter. Click a crate: the clerk carries it to the crack pad, cuts it
## open (BayData.open_crate_for_fee: your own fitting tool for a small bench
## fee, else her tool for the full fee; every tier 1-5),
## the lid pops and the contents spring out as small glowing pieces with
## floating labels. Everything is banked the moment you click, so Esc at
## any time is safe.

const SHELF_Z := 1.85
const WALL_Z := 2.4    # counter-local depth of the bay's north wall face
const PAD := Vector3(0, 1.08, 0.12)
const T_CARRY := 0.7
const T_REVEAL := 1.6
const OVERFLOW_Y := 2.32   # shelf-local height of the top shelf deck
const HINT := "Click a crate to have it cracked (fee on its tag; OWN = your tool, cheaper)     Esc: leave"

var module: Node3D
var hub: Hub
var interact: HubInteractable
var clerk: Node3D
var clerk_parts: Dictionary = {}
var shelf_root: Node3D
var crate_clicks: Array[HubClickable] = []
var crate_nodes: Array[Node3D] = []
## Overflow row (C36): crates that came home to a full vault sit on the
## top shelf, tagged red, until the pilot claims them into a free slot.
var overflow_root: Node3D
var overflow_nodes: Array[Node] = []
var fee_board: Label3D
var vault_label: Label3D
var state: String = "idle"     # idle / carry / crack / reveal
var speed: float = 1.0
var last_result: Dictionary = {}
var _active: Dictionary = {}    # crate model being worked on {root, lid, glow}
var _from: Vector3
var _t: float = 0.0
var _idle_t: float = 0.0
var _drops_root: Node3D
var _pieces: Array = []          # [{node, from, to}]


func setup(p_module: Node3D, p_hub: Hub) -> void:
	module = p_module
	hub = p_hub
	name = "CrateCounter"
	_build()
	refresh_shelf()
	interact = HubInteractable.make("Crate counter: have locked crates cracked for a fee", start, 2.0)
	interact.position = Vector3(0, 0, -1.6)
	add_child(interact)
	LootVault.changed.connect(_on_vault_changed)


func _on_vault_changed() -> void:
	if state == "idle":
		refresh_shelf()


func _build() -> void:
	var dark := BayKit.steel(Color(0.15, 0.16, 0.18), 0.45)
	var orange := BayKit.painted(BayKit.PAINT_ORANGE, 0.45)
	var trim := BayKit.steel(Color(0.5, 0.52, 0.56), 0.3)
	# Counter: painted body with inset panels, brushed steel top, kick strip.
	BayKit.solid(self, Vector3(5.0, 1.0, 0.8), Vector3(0, 0.5, 0), orange, 0.03)
	for i in 4:
		var x := -1.875 + i * 1.25
		BayKit.bb(self, Vector3(1.1, 0.62, 0.03), Vector3(x, 0.58, -0.41), BayKit.painted(BayKit.PAINT_ORANGE.darkened(0.25), 0.5), Vector3.ZERO, 0.01)
		var pts: Array = []
		for cx in [-0.5, 0.5]:
			for cy in [0.31, 0.85]:
				pts.append(Vector3(x + cx, cy, -0.43))
		BayKit.rivets(self, pts, 0.014, BayKit.chrome(), Vector3.FORWARD)
	BayKit.bx(self, Vector3(5.0, 0.14, 0.02), Vector3(0, 0.08, -0.41), BayKit.hazard())
	BayKit.bb(self, Vector3(5.2, 0.06, 0.95), Vector3(0, 1.03, -0.02), BayKit.brushed(), Vector3.ZERO, 0.015)
	BayKit.bx(self, Vector3(5.2, 0.015, 0.02), Vector3(0, 1.0, -0.5), BayKit.glow(HubUI.ACCENT, 1.6))
	# Crack pad: rubber mat with a cyan outline and a bench vice.
	BayKit.bb(self, Vector3(0.9, 0.02, 0.6), Vector3(0, 1.07, 0.1), BayKit.rubber(Color(0.08, 0.09, 0.1)), Vector3.ZERO, 0.005)
	for e in [[Vector3(0.9, 0.005, 0.015), Vector3(0, 1.082, -0.2)], [Vector3(0.9, 0.005, 0.015), Vector3(0, 1.082, 0.4)], [Vector3(0.015, 0.005, 0.6), Vector3(-0.45, 1.082, 0.1)], [Vector3(0.015, 0.005, 0.6), Vector3(0.45, 1.082, 0.1)]]:
		BayKit.bx(self, e[0], e[1], BayKit.glow(HubUI.CYAN, 1.5))
	BayKit.bb(self, Vector3(0.2, 0.14, 0.18), Vector3(0.75, 1.13, 0.2), BayKit.painted(BayKit.BAY_BLUE), Vector3.ZERO, 0.02)
	BayKit.mi(self, BayKit.cyl(0.015, 0.015, 0.3), Vector3(0.75, 1.15, -0.0), BayKit.chrome(), Vector3(PI / 2, 0, 0))
	# Payment terminal and a ticket spike.
	BayKit.bb(self, Vector3(0.3, 0.06, 0.24), Vector3(-1.6, 1.09, -0.15), dark, Vector3.ZERO, 0.015)
	BayKit.bb(self, Vector3(0.28, 0.2, 0.03), Vector3(-1.6, 1.22, -0.06), dark, Vector3(-0.3, 0, 0), 0.01)
	var term := BayKit.label(self, Vector3(-1.6, 1.225, -0.078), "CR\nREADY", HubUI.GOOD, 24, 0.0025, PI)
	term.rotation.x = 0.3
	BayKit.bx(self, Vector3(0.24, 0.15, 0.004), Vector3(-1.6, 1.223, -0.074), BayKit.glow(Color(0.02, 0.1, 0.05), 1.0), Vector3(-0.3, 0, 0))
	BayKit.mi(self, BayKit.cyl(0.004, 0.004, 0.2), Vector3(-2.1, 1.16, -0.1), BayKit.chrome())
	for i2 in 4:
		BayKit.bx(self, Vector3(0.08, 0.002, 0.05), Vector3(-2.1, 1.08 + i2 * 0.012, -0.1), BayKit.painted(Color(0.92, 0.9, 0.82)), Vector3(0, i2 * 0.4, 0))
	# Bell.
	BayKit.mi(self, BayKit.sphere(0.05), Vector3(1.6, 1.09, -0.25), BayKit.chrome()).scale = Vector3(1, 0.6, 1)
	BayKit.mi(self, BayKit.cyl(0.06, 0.06, 0.01), Vector3(1.6, 1.065, -0.25), dark)
	# Shelf behind the clerk.
	shelf_root = Node3D.new()
	shelf_root.position = Vector3(0, 0, SHELF_Z)
	add_child(shelf_root)
	for sx in [-2.25, -0.75, 0.75, 2.25]:
		BayKit.bx(shelf_root, Vector3(0.06, 2.4, 0.06), Vector3(sx, 1.2, -0.25), trim)
		BayKit.bx(shelf_root, Vector3(0.06, 2.4, 0.06), Vector3(sx, 1.2, 0.25), trim)
	for y in [0.35, 1.0, 1.65, 2.3]:
		BayKit.bb(shelf_root, Vector3(4.6, 0.04, 0.6), Vector3(0, y, 0), BayKit.diamond_plate(), Vector3.ZERO, 0.008)
		BayKit.bx(shelf_root, Vector3(4.6, 0.06, 0.02), Vector3(0, y - 0.03, -0.3), BayKit.hazard())
	BayKit.blocker(self, Vector3(4.8, 2.4, 0.7), Vector3(0, 1.2, SHELF_Z))
	vault_label = BayKit.label(shelf_root, Vector3(0, 2.72, -0.25), "YOUR VAULT CRATES", Color(1.0, 0.85, 0.5), 32, 0.005, PI)
	_build_overflow_shelf()
	# Fee board on the wall (right) and a tool rack (left).
	var fb := Node3D.new()
	# Both hang flat on the north wall (counter-local z 2.4 is the wall face).
	fb.position = Vector3(-3.6, 0, WALL_Z - 0.05)   # clear of the shelf end and the wall I-beam
	add_child(fb)
	BayKit.bb(fb, Vector3(1.8, 1.5, 0.08), Vector3(0, 2.1, 0), BayKit.steel(Color(0.08, 0.08, 0.09), 0.35), Vector3.ZERO, 0.02)
	BayKit.bx(fb, Vector3(1.84, 0.04, 0.09), Vector3(0, 2.85, 0), BayKit.glow(HubUI.ACCENT, 2.0))
	fee_board = BayKit.fit_label(fb, Vector3(0, 2.08, -0.05), fee_text(), Color(0.95, 0.95, 0.9), 1.62, 1.3, 30, 0.0036, PI)
	for bx in [-0.7, 0.7]:
		BayKit.bx(fb, Vector3(0.08, 0.05, 0.06), Vector3(bx, 2.88, 0.02), trim)   # wall cleats
	var rack := Node3D.new()
	rack.position = Vector3(3.2, 0, WALL_Z - 0.08)
	add_child(rack)
	BayKit.bb(rack, Vector3(1.2, 1.4, 0.06), Vector3(0, 1.8, 0), BayKit.painted(Color(0.12, 0.14, 0.18)), Vector3.ZERO, 0.02)
	for by in [1.2, 2.4]:
		BayKit.bx(rack, Vector3(1.3, 0.05, 0.05), Vector3(0, by, 0.01), trim)   # wall rails
	var dots: Array = []
	for yy in 7:
		for xx in 6:
			dots.append(Vector3(-0.5 + xx * 0.2, 1.2 + yy * 0.2, -0.035))
	BayKit.rivets(rack, dots, 0.012, BayKit.rubber(), Vector3.FORWARD)
	BayKit.rod(rack, Vector3(-0.4, 1.4, -0.06), Vector3(-0.4, 2.3, -0.06), 0.02, BayKit.painted(Color(0.8, 0.15, 0.1)))   # pry bar
	BayKit.bb(rack, Vector3(0.2, 0.32, 0.1), Vector3(0.05, 1.9, -0.08), BayKit.painted(Color(0.95, 0.7, 0.1)), Vector3.ZERO, 0.02)   # arc cutter
	BayKit.mi(rack, BayKit.cyl(0.02, 0.02, 0.3), Vector3(0.05, 1.65, -0.08), BayKit.chrome())
	BayKit.bb(rack, Vector3(0.12, 0.4, 0.06), Vector3(0.4, 1.85, -0.08), BayKit.painted(Color(0.45, 0.25, 0.85)), Vector3.ZERO, 0.02)   # cipher spike
	BayKit.bx(rack, Vector3(0.04, 0.1, 0.02), Vector3(0.4, 1.95, -0.115), BayKit.glow(Color(0.72, 0.36, 1.0), 3.0))
	# Overhead sign.
	BayKit.rod(self, Vector3(-1.6, 4.8, 0.6), Vector3(-1.6, 4.0, 0.6), 0.015, trim)
	BayKit.rod(self, Vector3(1.6, 4.8, 0.6), Vector3(1.6, 4.0, 0.6), 0.015, trim)
	BayKit.bb(self, Vector3(3.8, 0.7, 0.12), Vector3(0, 3.75, 0.6), BayKit.steel(Color(0.07, 0.07, 0.08), 0.3), Vector3.ZERO, 0.03)
	BayKit.label(self, Vector3(0, 3.77, 0.53), "CRATE COUNTER", HubUI.ACCENT, 96, 0.0055, PI, 10)
	BayKit.bx(self, Vector3(3.6, 0.025, 0.02), Vector3(0, 3.45, 0.53), BayKit.glow(HubUI.CYAN, 2.5))
	# The clerk.
	clerk = Node3D.new()
	clerk.name = "Clerk"
	# At the end of the counter, clear of the shelf, so she never hides a
	# crate slot (playtest SELL-4).
	clerk.position = Vector3(2.55, 0, 0.95)
	clerk.rotation.y = 0.0   # PilotModel faces -Z: the customer
	add_child(clerk)
	var look := PilotModel.random_look(4242)
	look["outfit"] = 3
	look["headset"] = 1
	look["jacket"] = Color(0.85, 0.42, 0.12)
	look["accessory"] = 4
	look["figure"] = "hatch"   # their own model; the coveralled pilot is the fallback
	clerk_parts = PilotModel.build(clerk, look)
	var spot := SpotLight3D.new()
	spot.position = Vector3(0, 4.2, -1.8)
	spot.rotation = Vector3(-0.95, PI, 0)
	spot.spot_angle = 40
	spot.spot_range = 9
	spot.light_energy = 3.0
	spot.light_color = Color(1.0, 0.9, 0.75)
	add_child(spot)
	_drops_root = Node3D.new()
	add_child(_drops_root)


## Overflow row on the (otherwise unused) top shelf: red tags and lamps.
## Hidden while nothing waits.
func _build_overflow_shelf() -> void:
	overflow_root = Node3D.new()
	overflow_root.name = "OverflowShelf"
	overflow_root.position = Vector3(0, OVERFLOW_Y, 0)
	shelf_root.add_child(overflow_root)
	# Small red warning lamp at each end of the row.
	for x in [-2.2, 2.2]:
		BayKit.bb(overflow_root, Vector3(0.1, 0.1, 0.06), Vector3(x, 0.08, -0.29), BayKit.steel(Color(0.2, 0.2, 0.22), 0.4), Vector3.ZERO, 0.01)
		BayKit.bx(overflow_root, Vector3(0.07, 0.07, 0.02), Vector3(x, 0.08, -0.325), BayKit.glow(Color(1.0, 0.3, 0.2), 2.5))


static func fee_text() -> String:
	var lines: Array[String] = ["CRACKING FEES", "our tool / your tool", ""]
	for t in range(1, Loot.crate_tier_max() + 1):
		var fee := BayData.crate_fee(t)
		var nm := String(Loot.crate_info(t).get("name", "Tier %d" % t))
		if fee >= 0:
			lines.append("T%d %s   %d / %d Cr" % [t, nm, fee, BayData.own_tool_fee(t)])
		else:
			lines.append("T%d %s   home bench" % [t, nm])
	lines.append("")
	lines.append("bring a tool, pay less")
	return "\n".join(lines)


## Slot positions on the shelf (shelf-local), left to right, top to bottom.
static func slot_pos(i: int) -> Vector3:
	var row := i / 4
	var col := i % 4
	var ys := [1.04, 1.69, 0.39]
	return Vector3(-1.65 + col * 1.1, float(ys[mini(row, 2)]), 0.0)


## Puts the vault's crates on the shelf with fee tags and clickables.
func refresh_shelf() -> void:
	for c in crate_clicks:
		c.queue_free()
	for n in crate_nodes:
		n.queue_free()
	crate_clicks.clear()
	crate_nodes.clear()
	for i in mini(LootVault.vault.size(), 12):
		var tier := int(LootVault.vault[i].get("tier", 1))
		var holder := Node3D.new()
		holder.position = slot_pos(i)
		shelf_root.add_child(holder)
		var cm := BayKit.crate_model(holder, tier, 1.0)
		holder.set_meta("model", cm)
		var fee := BayData.counter_fee(tier)
		var mine := BayData.own_tool(tier)
		var tag := ("%d Cr" % fee + (" OWN" if mine != "" else "")) if fee >= 0 else "HOME BENCH"
		# Price tag clipped to the shelf lip.
		BayKit.bx(holder, Vector3(0.5, 0.1, 0.008), Vector3(0, -0.075, -0.318), BayKit.painted(Color(0.92, 0.9, 0.82) if fee >= 0 else Color(0.85, 0.25, 0.2), 0.6))
		BayKit.label(holder, Vector3(0, -0.075, -0.324), "T%d  %s" % [tier, tag], Color(0.08, 0.08, 0.1), 22, 0.0028, PI, 0)
		crate_nodes.append(holder)
		var tip := "%s (tier %d): too tough for the counter" % [Loot.crate_name(tier), tier]
		if fee >= 0 and mine != "":
			tip = "%s (tier %d): crack it with your %s for %d Cr (uses 1 charge, %d left)" % [Loot.crate_name(tier), tier, Loot.item_name(mine), fee, LootVault.tool_charges(mine)]
		elif fee >= 0:
			tip = "%s (tier %d): crack it with her tool for %d Cr" % [Loot.crate_name(tier), tier, fee]
		var c := HubClickable.make(shelf_root, Vector3(0.75, 0.55, 0.55), slot_pos(i) + Vector3(0, 0.22, 0), tip, _on_crate_click.bind(i))
		c.payload = i
		crate_clicks.append(c)
	vault_label.text = "YOUR VAULT CRATES  %d / %d" % [LootVault.vault.size(), LootVault.vault_slots] if not LootVault.vault.is_empty() else "NO CRATES IN YOUR VAULT\nhaul some back from a run"
	_refresh_overflow()


## Overflow crates on the top shelf; click one to have it moved to a free slot.
func _refresh_overflow() -> void:
	for n in overflow_nodes:
		n.queue_free()
	overflow_nodes.clear()
	var n_over := LootVault.overflow.size()
	overflow_root.visible = n_over > 0
	vault_label.position.y = 2.98 if n_over > 0 else 2.72   # clear of the top-shelf row
	if n_over == 0:
		return
	var free := LootVault.vault_slots - LootVault.vault.size()
	vault_label.text += "\nOVERFLOW %d on the top shelf: %s" % [n_over, "click one to claim it" if free > 0 else "vault full, free a slot"]
	for i in mini(n_over, 4):
		var tier := int(LootVault.overflow[i].get("tier", 1))
		var holder := Node3D.new()
		holder.position = Vector3(slot_pos(i).x, 0.02, 0.0)
		overflow_root.add_child(holder)
		BayKit.crate_model(holder, tier, 0.8)
		# Red tag hung on the crate front (the shelf lip hides anything lower from the counter).
		BayKit.bx(holder, Vector3(0.56, 0.1, 0.008), Vector3(0, 0.07, -0.205), BayKit.painted(Color(0.85, 0.22, 0.18), 0.6))
		BayKit.label(holder, Vector3(0, 0.07, -0.211), "OVERFLOW  %s" % ("CLAIM" if free > 0 else "WAIT"), Color(1, 0.97, 0.92), 22, 0.0028, PI, 0)
		overflow_nodes.append(holder)
		var tip := "%s (tier %d) waiting in overflow: %s" % [Loot.crate_name(tier), tier,
			"click to move it into your vault" if free > 0 else "your vault is full (%d/%d). Crack one or buy a slot first" % [LootVault.vault.size(), LootVault.vault_slots]]
		var c := HubClickable.make(overflow_root, Vector3(0.6, 0.45, 0.5), holder.position + Vector3(0, 0.18, 0), tip, _on_overflow_click.bind(i))
		c.payload = i
		overflow_nodes.append(c)
	if n_over > 4:
		var more := BayKit.label(overflow_root, Vector3(2.05, 0.2, -0.3), "+%d" % (n_over - 4), Color(1.0, 0.55, 0.45), 30, 0.004, PI, 6)
		overflow_nodes.append(more)


func _on_overflow_click(_b: int, _p: Vector3, index: int) -> void:
	claim_overflow(index)


## Moves an overflow crate onto the vault shelf (if a slot is free).
func claim_overflow(index: int) -> Dictionary:
	if state != "idle":
		return {"ok": false, "msg": "The clerk is busy."}
	var r := LootVault.claim_overflow(index)
	if bool(r.get("ok", false)):
		HubFX.say(clerk, "Down into your vault slot it goes.", 2.5, 2.0)
	else:
		HubFX.say(clerk, String(r.get("msg", "")), 3.5, 2.0, HubUI.BAD)
	refresh_shelf()
	return r


# ---------------------------------------------------------------- focus
func start() -> void:
	if hub.is_focused():
		return
	refresh_shelf()
	hub.focus_view(self, focus_xform(), HINT, _on_exit, 0.8)
	var line := "Locked crate? Pick one off the rack." if not LootVault.vault.is_empty() else "Nothing on your rack, pilot. Bring me crates."
	if not LootVault.overflow.is_empty():
		line = "Your vault's full. %d crate(s) wait up top in overflow." % LootVault.overflow.size()
	HubFX.say(clerk, line, 3.0, 2.0)


func focus_xform() -> Transform3D:
	return Hub.view(to_global(Vector3(-0.3, 2.3, -3.5)), to_global(Vector3(-0.2, 1.45, 1.2)))


func _on_exit() -> void:
	_finish_reveal()


func _on_crate_click(_b: int, _p: Vector3, index: int) -> void:
	crack(index)


## Cracks vault crate `index` (fee + open), then plays the reveal.
func crack(index: int) -> Dictionary:
	if state != "idle":
		return {"ok": false, "msg": "The clerk is busy."}
	var holder: Node3D = crate_nodes[index] if index < crate_nodes.size() else null
	state = "carry"   # keeps LootVault.changed from rebuilding the shelf mid-crack
	var r := BayData.open_crate_for_fee(index)
	last_result = r
	if not bool(r.get("ok", false)):
		state = "idle"
		HubFX.say(clerk, String(r.get("msg", "")), 3.5, 2.0, HubUI.BAD)
		return r
	HubFX.say(clerk, ("Your tool, my bench. %d Credits." if bool(r.get("own", false)) else "%d Credits. Stand back.") % int(r.get("fee", 0)), 2.0, 2.0)
	hub.toast(String(r.get("msg", "")), 5.0)
	# Take the crate model off the shelf and carry it to the pad.
	if holder:
		crate_nodes.erase(holder)
		var gp := holder.global_position
		shelf_root.remove_child(holder)
		add_child(holder)
		holder.global_position = gp
		_active = holder.get_meta("model")
		_active["holder"] = holder
		for c in holder.get_children():
			if c is Label3D:
				c.queue_free()
		_from = holder.position
	if index < crate_clicks.size():
		crate_clicks[index].enabled = false
	_active["drops"] = r.get("drops", [])
	_active["credits"] = int(r.get("credits", 0))
	state = "carry"
	_t = 0.0
	return r


func _process(delta: float) -> void:
	_idle_t += delta
	if not clerk_parts.is_empty():
		(clerk_parts["head"] as Node3D).rotation.y = sin(_idle_t * 0.5) * 0.25 if state == "idle" else 0.0
	if state == "idle":
		return
	_t += delta * speed
	var holder: Node3D = _active.get("holder")
	match state:
		"carry":
			var k := smoothstep(0.0, 1.0, minf(1.0, _t / T_CARRY))
			clerk.rotation.y = sin(k * PI) * 2.6
			if holder:
				holder.position = _from.lerp(PAD, k) + Vector3(0, sin(k * PI) * 0.35, 0)
			if _t >= T_CARRY:
				state = "crack"
				_t = 0.0
				SoundKit.cue_at("crate_crack", self, -6.0, 25.0, 0.3)
				HubBaseKit.sparks(self, PAD + Vector3(0, 0.25, -0.25))
		"crack":
			if holder:
				holder.position = PAD + Vector3(sin(_t * 70.0) * 0.012, 0, cos(_t * 55.0) * 0.01)
			(clerk_parts["arm_r"] as Node3D).rotation.x = 0.9 + sin(_t * 30.0) * 0.15
			(clerk_parts["arm_l"] as Node3D).rotation.x = 0.7
			if _t >= _crack_time():
				state = "reveal"
				_t = 0.0
				SoundKit.cue_at("crate_open", self, -4.0, 25.0, 0.3)
				_pop_drops()
		"reveal":
			var lid: Node3D = _active.get("lid")
			if lid:
				lid.rotation.x = lerpf(lid.rotation.x, 1.9, minf(1.0, delta * 10.0))
			(clerk_parts["arm_r"] as Node3D).rotation.x = lerpf((clerk_parts["arm_r"] as Node3D).rotation.x, 0.0, minf(1.0, delta * 6.0))
			(clerk_parts["arm_l"] as Node3D).rotation.x = lerpf((clerk_parts["arm_l"] as Node3D).rotation.x, 0.0, minf(1.0, delta * 6.0))
			var k2 := minf(1.0, _t / 0.8)
			for p in _pieces:
				var n: Node3D = p["node"]
				if is_instance_valid(n):
					var a: Vector3 = p["from"]
					var b: Vector3 = p["to"]
					n.position = a.lerp(b, k2) + Vector3(0, sin(k2 * PI) * 0.5, 0)
					n.rotation.y += delta * 3.0
			if _t >= T_REVEAL + 2.0:
				_finish_reveal()


func _crack_time() -> float:
	return clampf(1.0 + 0.15 * float((_active.get("drops", []) as Array).size()), 1.0, 2.2)


func _pop_drops() -> void:
	var drops: Array = _active.get("drops", [])
	var n := maxi(1, drops.size())
	_pieces.clear()
	for i in drops.size():
		var d: Dictionary = drops[i]
		var col := Loot.drop_color(d)
		var piece := Node3D.new()
		piece.position = PAD + Vector3(0, 0.2, 0)
		_drops_root.add_child(piece)
		BayKit.bb(piece, Vector3(0.11, 0.11, 0.11), Vector3(0, 0.06, 0), BayKit.glow(col, 2.2), Vector3.ZERO, 0.02)
		var to := PAD + Vector3(-1.0 + 2.0 * (float(i) + 0.5) / n, 0.0, -0.3)
		_pieces.append({"node": piece, "from": piece.position, "to": to})
		HubFX.float_text(self, PAD + Vector3(0, 0.55 + i * 0.11, -0.35), short_drop(d), col, 20, 0.12, 4.0)
	var cr := int(_active.get("credits", 0))
	if cr > 0:
		HubFX.float_text(self, PAD + Vector3(0, 0.62 + drops.size() * 0.11, -0.35), "+%d Cr" % cr, Color(1, 0.85, 0.3), 30, 0.12, 3.5)
	HubBaseKit.sparks(self, PAD + Vector3(0, 0.3, 0), Loot.crate_color(1).lightened(0.4))
	RareFanfare.celebrate(drops, self, PAD, 3.2)  # C104


## A drop's name without the affix details, for the float text.
static func short_drop(d: Dictionary) -> String:
	var s := Loot.describe_drop(d)
	var cut := s.find(" (")
	if cut > 0:
		s = s.substr(0, cut)
	return s


## Clears the counter after a reveal (or Esc mid-way: the loot is banked).
func _finish_reveal() -> void:
	var holder: Node3D = _active.get("holder")
	if holder and is_instance_valid(holder):
		holder.queue_free()
	_active = {}
	for p in _pieces:
		if is_instance_valid(p["node"]):
			(p["node"] as Node).queue_free()
	_pieces.clear()
	clerk.rotation.y = 0.0
	if not clerk_parts.is_empty():
		(clerk_parts["arm_r"] as Node3D).rotation.x = 0.0
		(clerk_parts["arm_l"] as Node3D).rotation.x = 0.0
	state = "idle"
	refresh_shelf()
