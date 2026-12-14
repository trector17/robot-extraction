class_name HomeFiringRange
extends Node3D
## C71 FIRING RANGE BOOTH (hangar station): a three-walled test booth with a
## link chair facing a big report screen. Sit in (E) and you link into the
## test lane (FiringRangeWorld, scene "range") with your CURRENT build:
## target dummies on posts and rail sleds (Mk II adds hover drones), a live
## scoreboard with DPS, per-arm damage, heat and shots. No wear, no loot,
## no cost per session.
##
## In-world: the screen shows the last session's report (peak/avg DPS,
## per-arm damage and hit rate, heat peak, overheats) and the side plate
## the best DPS so far. A paper-target rack, ear defenders and a casing bin
## dress the walls; a little hologram dummy turns beside the screen.
## Coming back from the lane you stand at the booth's mouth.
##
## Session data: HubState.flags.range = {last, best_dps, sessions, return}
## (written by FiringRangeWorld.save_report).

const W := 2.9            # booth width (x)
const D := 2.9            # booth depth (z), open at +Z
const H := 2.6
const SCREEN := Vector2(2.1, 1.05)
const SCREEN_POS := Vector3(0, 1.7, -D * 0.5 + 0.12)
const PIXEL := 0.0022

var slot: HomeStationSlot
var hub: Hub
var level: int = 1
var screen_label: Label3D
var best_label: Label3D
var holo: Node3D
var halo_mat: StandardMaterial3D
var interact: HubInteractable
var plaque: HubClickable
var linking: bool = false
var _t: float = 0.0


static func build(p_slot: HomeStationSlot, p_level: int) -> void:
	var b := HomeFiringRange.new()
	b.name = "FiringRange"
	b.slot = p_slot
	b.hub = p_slot.hub
	b.level = p_level
	p_slot.content.add_child(b)
	b._build()


# ------------------------------------------------------------------ logic
static func range_state() -> Dictionary:
	var r: Variant = HubState.flags.get("range", {})
	return r if r is Dictionary else {}


## "" if your current build can go down the lane, else why not.
static func block_reason() -> String:
	var lo: Dictionary = GameState.loadout
	if String(lo.get("chassis", "")) == "" or String(lo.get("core", "")) == "":
		return "Fit a chassis and a core first"
	if String(lo.get("weapon_l", "")) == "" and String(lo.get("weapon_r", "")) == "":
		return "Fit at least one weapon to test"
	return ""


## The booth screen text: the last report, or how to start.
static func screen_text() -> String:
	var r := range_state()
	var last: Variant = r.get("last", {})
	if not (last is Dictionary) or (last as Dictionary).is_empty():
		return "FIRING RANGE  ·  READY\nSit in and link to test your current build.\nTargets never shoot back.\nNo wear, no loot, no fee."
	return "LAST SESSION  ·  %d s  ·  %d targets down\n%s" % [int((last as Dictionary).get("time", 0)), int((last as Dictionary).get("kills", 0)),
		RangeStats.board_text(last)]


static func best_text() -> String:
	var r := range_state()
	if int(r.get("sessions", 0)) <= 0:
		return "BEST  --  DPS"
	return "BEST  %.1f DPS\n%d SESSION%s" % [float(r.get("best_dps", 0.0)), int(r.get("sessions", 0)), "" if int(r.get("sessions", 0)) == 1 else "S"]


func refresh() -> void:
	var t := screen_text()
	screen_label.text = t
	screen_label.font_size = SignKit.fit_size(t, SCREEN.x * 0.9, SCREEN.y * 0.88, 40, PIXEL)
	best_label.text = best_text()


## E at the chair: fade and link into the lane.
func link_in() -> void:
	if linking:
		return
	var why := block_reason()
	if why != "":
		if hub:
			hub.announce(why, 2.5, HubUI.BAD)
		return
	linking = true
	if hub:
		hub.announce("Linking to the firing range...", 1.2, HubUI.CYAN)
		if hub.fade_rect:
			hub.fade_rect.visible = true
			hub.fade_rect.modulate.a = 0.0
			hub.fade_rect.create_tween().tween_property(hub.fade_rect, "modulate:a", 1.0, 0.6)
	if is_inside_tree():
		get_tree().create_timer(0.7).timeout.connect(func() -> void: GameState.request_scene("range"))
	else:
		GameState.request_scene("range")


## Back from the lane: stand at the booth mouth and read the report.
func _welcome_back() -> void:
	var r := range_state()
	if not bool(r.get("return", false)):
		return
	r.erase("return")
	if hub and hub.pilot:
		hub.pilot.global_position = to_global(Vector3(0, 0.1, D * 0.5 + 0.9))
		hub.pilot.velocity = Vector3.ZERO
		var last: Dictionary = r.get("last", {})
		hub.announce("Range session: peak %.1f DPS, %d damage" % [float(last.get("peak_dps", 0.0)), int(last.get("total", 0.0))], 3.5, HubUI.CYAN)


func _process(delta: float) -> void:
	_t += delta
	if holo:
		holo.rotation.y = _t * 0.8
	if halo_mat:
		halo_mat.emission_energy_multiplier = 1.6 + 0.6 * sin(_t * 2.4)


# ------------------------------------------------------------------ build
func _build() -> void:
	var panel := HangarKit.painted(Color(0.2, 0.22, 0.25))
	var acoustic := HangarKit.painted(Color(0.11, 0.12, 0.14))
	# Deck: grating on a dark plinth, hazard stripe across the mouth.
	HangarKit.box(self, Vector3(W, 0.1, D), Vector3(0, 0.05, 0), "dark", Vector3.ZERO, 0.02)
	HangarKit.flat(self, Vector3(W - 0.2, 0.012, D - 0.3), Vector3(0, 0.106, -0.1), "grate")
	HangarKit.flat(self, Vector3(W, 0.014, 0.22), Vector3(0, 0.108, D * 0.5 - 0.12), "hazard")
	# Walls: steel frame posts, painted outer skin, dark acoustic tiles inside.
	HangarKit.box(self, Vector3(W, H, 0.12), Vector3(0, H * 0.5, -D * 0.5 + 0.06), panel)
	for sx in [-1.0, 1.0]:
		HangarKit.box(self, Vector3(0.12, H, D), Vector3(sx * (W * 0.5 - 0.06), H * 0.5, 0), panel)
		for k in 3:
			for j in 2:
				HangarKit.box(self, Vector3(0.04, 0.72, 0.8), Vector3(sx * (W * 0.5 - 0.14), 0.75 + j * 0.8, -0.95 + k * 0.85), acoustic, Vector3.ZERO, 0.03)
		for z in [-D * 0.5 + 0.05, D * 0.5 - 0.05]:
			HangarKit.box(self, Vector3(0.16, H + 0.05, 0.16), Vector3(sx * (W * 0.5 - 0.02), H * 0.5, z), "yellow" if z > 0 else "gunmetal")
		HangarKit.flat(self, Vector3(0.03, 0.04, D - 0.4), Vector3(sx * (W * 0.5 - 0.17), H - 0.12, 0), "glow_white")
	HangarKit.box(self, Vector3(W + 0.1, 0.12, D + 0.1), Vector3(0, H + 0.06, 0), "gunmetal")
	HangarKit.rivets(self, [Vector3(-1.2, H + 0.13, -1.2), Vector3(1.2, H + 0.13, -1.2), Vector3(-1.2, H + 0.13, 1.2), Vector3(1.2, H + 0.13, 1.2)], Vector3.UP, 0.03)
	HomeKit.collider(self, Vector3(W, H, 0.14), Vector3(0, H * 0.5, -D * 0.5 + 0.07))
	for sx in [-1.0, 1.0]:
		HomeKit.collider(self, Vector3(0.14, H, D), Vector3(sx * (W * 0.5 - 0.07), H * 0.5, 0))
	# Header sign over the mouth and a LIVE lamp.
	var header := Transform3D(Basis(), Vector3(0, H + 0.38, D * 0.5 - 0.02))
	HangarKit.box(self, Vector3(W, 0.56, 0.1), header.origin, "dark")
	HangarKit.flat(self, Vector3(W, 0.03, 0.03), header.origin + Vector3(0, -0.29, 0.05), "glow_amber")
	SignKit.on_board(self, header, Vector2(W, 0.56), 0.1, "FIRING RANGE" + ("  MK II" if level >= 2 else ""), {"color": HangarKit.AMBER, "font_size": 72})
	HangarKit.cyl(self, 0.09, 0.14, Vector3(W * 0.5 - 0.25, H + 0.74, D * 0.5 - 0.05), "gunmetal", Vector3.ZERO, 14)
	HangarKit.sphere(self, 0.08, Vector3(W * 0.5 - 0.25, H + 0.84, D * 0.5 - 0.05), "glow_red")
	# Report screen on the back wall.
	HangarKit.box(self, Vector3(SCREEN.x + 0.16, SCREEN.y + 0.16, 0.08), SCREEN_POS + Vector3(0, 0, -0.02), "gunmetal")
	HangarKit.flat(self, Vector3(SCREEN.x, SCREEN.y, 0.02), SCREEN_POS + Vector3(0, 0, 0.03), HangarKit.glow(Color(0.02, 0.09, 0.07), 0.7))
	HangarKit.flat(self, Vector3(SCREEN.x, 0.02, 0.01), SCREEN_POS + Vector3(0, SCREEN.y * 0.5 - 0.02, 0.045), "glow_green")
	screen_label = Label3D.new()
	screen_label.name = "Screen"
	screen_label.pixel_size = PIXEL
	screen_label.outline_size = 4
	screen_label.modulate = Color(0.7, 1.0, 0.85)
	screen_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	screen_label.double_sided = false
	screen_label.position = SCREEN_POS + Vector3(-SCREEN.x * 0.46, 0, 0.05)   # LEFT alignment: the origin is the text's left edge
	add_child(screen_label)
	Hub.light(self, Vector3(0, H - 0.4, 0.3), Color(0.85, 0.95, 1.0), 0.9, 3.5)
	# Best-DPS plate on the left wall, readable from the chair.
	var bp := Node3D.new()
	bp.position = Vector3(-W * 0.5 + 0.17, 1.55, 0.6)
	bp.rotation.y = PI / 2
	add_child(bp)
	HangarKit.box(bp, Vector3(0.7, 0.34, 0.04), Vector3.ZERO, "steel")
	HangarKit.flat(bp, Vector3(0.64, 0.28, 0.01), Vector3(0, 0, 0.022), HangarKit.glow(Color(0.12, 0.08, 0.02), 0.6))
	best_label = HangarKit.label(bp, Vector3(0, 0, 0.03), "", HangarKit.AMBER, 30, 0.0024)
	# Hologram dummy on a pedestal by the screen.
	HangarKit.cyl(self, 0.16, 0.9, Vector3(1.05, 0.55, -1.05), "gunmetal", Vector3.ZERO, 16)
	HangarKit.cyl(self, 0.18, 0.03, Vector3(1.05, 1.01, -1.05), "glow_cyan", Vector3.ZERO, 20)
	holo = Node3D.new()
	holo.position = Vector3(1.05, 1.05, -1.05)
	add_child(holo)
	var hm := HomeKit.holo(Color(0.35, 0.9, 1.0), 0.45)
	HangarKit.box(holo, Vector3(0.22, 0.2, 0.16), Vector3(0, 0.3, 0), hm)
	HangarKit.box(holo, Vector3(0.1, 0.08, 0.08), Vector3(0, 0.45, 0), hm)
	for sx in [-0.15, 0.15]:
		HangarKit.box(holo, Vector3(0.06, 0.2, 0.06), Vector3(sx, 0.28, 0), hm)
		HangarKit.box(holo, Vector3(0.07, 0.2, 0.07), Vector3(sx * 0.5, 0.1, 0), hm)
	HangarKit.torus(holo, 0.05, 0.065, Vector3(0, 0.3, -0.085), HomeKit.holo(Color(1.0, 0.3, 0.2), 0.7), Vector3(PI / 2, 0, 0))
	# Link chair facing the screen, headset halo on a boom.
	_chair(Vector3(0, 0.1, 0.15))
	# Paper-target rack on the right wall.
	var rack := Node3D.new()
	rack.position = Vector3(W * 0.5 - 0.2, 0, 0.35)
	rack.rotation.y = -PI / 2
	add_child(rack)
	HangarKit.box(rack, Vector3(1.4, 0.04, 0.06), Vector3(0, 2.05, 0), "chrome")
	for k in 3:
		var sheet := Node3D.new()
		sheet.position = Vector3(-0.45 + k * 0.45, 1.6, 0.02 + k * 0.01)
		sheet.rotation.z = (k - 1) * 0.06
		rack.add_child(sheet)
		HangarKit.flat(sheet, Vector3(0.38, 0.8, 0.005), Vector3.ZERO, HangarKit.painted(Color(0.9, 0.87, 0.78)))
		HangarKit.flat(sheet, Vector3(0.22, 0.3, 0.006), Vector3(0, 0.12, 0.002), HangarKit.painted(Color(0.12, 0.12, 0.14)))
		for r in [[0.1, Color(0.85, 0.15, 0.1)], [0.06, Color(0.9, 0.87, 0.78)], [0.025, Color(0.85, 0.15, 0.1)]]:
			HangarKit.cyl(sheet, float(r[0]), 0.004, Vector3(0, 0.12, 0.006 + float(r[0]) * 0.01), HangarKit.painted(r[1]), Vector3(PI / 2, 0, 0), 20)
		# a few "hits" punched through
		for h in 3:
			HangarKit.cyl(sheet, 0.012, 0.004, Vector3(-0.06 + h * 0.05 + k * 0.01, 0.06 + h * 0.07, 0.012), "dark", Vector3(PI / 2, 0, 0), 8)
		HangarKit.box(sheet, Vector3(0.06, 0.04, 0.03), Vector3(0, 0.42, 0), "steel")
	# Ear defenders on hooks and a casing bin.
	for k in 2:
		var p := Vector3(W * 0.5 - 0.22, 1.05, -0.95 + k * 0.32)
		HangarKit.box(self, Vector3(0.06, 0.04, 0.04), p + Vector3(0, 0.12, 0), "chrome")
		HangarKit.torus(self, 0.09, 0.11, p + Vector3(-0.04, 0.02, 0), HangarKit.painted(Color(0.9, 0.55, 0.08)), Vector3(0, 0, PI / 2))
		for sz in [-0.1, 0.1]:
			HangarKit.cyl(self, 0.06, 0.05, p + Vector3(-0.06, -0.06, sz), "rubber", Vector3(PI / 2, 0, 0), 14)
	var bin := Vector3(-W * 0.5 + 0.4, 0.1, -0.95)
	HangarKit.cyl(self, 0.24, 0.55, bin + Vector3(0, 0.28, 0), "yellow", Vector3.ZERO, 18)
	HangarKit.torus(self, 0.23, 0.26, bin + Vector3(0, 0.55, 0), "gunmetal")
	var rng := RandomNumberGenerator.new()
	rng.seed = 71
	var brass := HomeKit.metal("brass")
	for i in 14:
		var a := rng.randf() * TAU
		var r := rng.randf() * 0.17
		HangarKit.cyl(self, 0.018, 0.09, bin + Vector3(cos(a) * r, 0.56 + rng.randf() * 0.04, sin(a) * r), brass, Vector3(rng.randf() * PI, 0, rng.randf() * PI), 8)
	HangarKit.label(self, bin + Vector3(0, 0.3, 0.25), "BRASS", Color(0.15, 0.12, 0.05), 40, 0.004)
	# Link cable from the roof tray to the chair.
	HangarKit.cable(self, Vector3(-1.25, H - 0.05, 0.7), Vector3(-0.2, 1.35, 0.6), 0.25, 0.03)
	if level >= 2:
		_drone_prop(Vector3(-0.95, H - 0.35, 1.0))
	plaque = HangarKit.upgrade_plaque(slot, self, Vector3(W * 0.5 + 0.35, 0, D * 0.5 + 0.1), -0.5,
		func(nd: Dictionary) -> String: return "+ " + ", ".join(nd.get("targets", [])))
	interact = HubInteractable.make("Link in: Firing Range (test your build, no wear)", link_in, 2.0)
	interact.position = Vector3(0, 1.0, 0.6)
	interact.locked_reason = block_reason
	add_child(interact)
	refresh()
	_welcome_back.call_deferred()


func _chair(p: Vector3) -> void:
	var c := Node3D.new()
	c.name = "LinkChair"
	c.position = p
	# seat faces the screen (-Z); backrest and headset boom behind it (+Z)
	add_child(c)
	var seat := HomeKit.leather(Color(0.12, 0.13, 0.15))
	HangarKit.cyl(c, 0.28, 0.05, Vector3(0, 0.03, 0), "gunmetal", Vector3.ZERO, 18)
	HangarKit.cyl(c, 0.06, 0.4, Vector3(0, 0.25, 0), "chrome", Vector3.ZERO, 12)
	HangarKit.box(c, Vector3(0.6, 0.14, 0.58), Vector3(0, 0.5, 0), seat, Vector3.ZERO, 0.05)
	HangarKit.box(c, Vector3(0.58, 0.8, 0.14), Vector3(0, 0.95, 0.3), seat, Vector3(-0.15, 0, 0), 0.05)
	for sx in [-0.34, 0.34]:
		HangarKit.box(c, Vector3(0.08, 0.06, 0.48), Vector3(sx, 0.72, 0.02), "gunmetal")
		HangarKit.box(c, Vector3(0.06, 0.18, 0.06), Vector3(sx, 0.62, 0.2), "gunmetal")
	# headset boom + halo
	# (raised, idle: it drops onto the pilot's head when they link)
	HangarKit.strut(c, Vector3(0.36, 0.72, 0.3), Vector3(0.36, 2.0, 0.24), 0.05, "gunmetal")
	HangarKit.strut(c, Vector3(0.36, 2.0, 0.24), Vector3(0.2, 1.95, 0.14), 0.04, "gunmetal")
	halo_mat = HomeKit.own_glow(Color(0.3, 0.9, 1.0), 1.8)
	HangarKit.torus(c, 0.15, 0.18, Vector3(0, 1.92, 0.14), halo_mat)
	HangarKit.torus(c, 0.18, 0.2, Vector3(0, 1.92, 0.14), "gunmetal")


func _drone_prop(p: Vector3) -> void:
	var d := Node3D.new()
	d.position = p
	add_child(d)
	HangarKit.box(d, Vector3(0.3, 0.1, 0.3), Vector3.ZERO, HangarKit.painted(Color(0.85, 0.2, 0.12)))
	for i in 4:
		var a := PI / 4 + i * PI / 2
		var v := Vector3(cos(a), 0, sin(a)) * 0.25
		HangarKit.strut(d, Vector3.ZERO, v, 0.03, "gunmetal")
		HangarKit.cyl(d, 0.1, 0.01, v + Vector3(0, 0.04, 0), "chrome", Vector3.ZERO, 12)
	HangarKit.cyl(d, 0.008, 0.3, Vector3(0, 0.2, 0), "steel", Vector3.ZERO, 6)
