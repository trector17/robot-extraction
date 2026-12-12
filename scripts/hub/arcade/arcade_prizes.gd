extends Node3D
## The prize counter: a counter, a clerk, and a back-wall shelf where every
## prize in ArcadeLogic.PRIZES stands as a 3D item with a ticket-price tag.
## Walk up (E) and the camera looks at the shelf; click an item to redeem.
## The clerk walks over, takes it off the shelf, says something and the
## item flies to you. Built in arcade-local world coordinates (the module
## sits at the origin); the shelf faces -X.

const ArcadeLogic := preload("res://scripts/hub/arcade/arcade_logic.gd")

const COUNTER := Vector3(42.6, 0, 2.2)
const SHELF_X := 45.35
const ITEM_X := 45.08
const ITEM_SCALE := 1.5
const CLERK_HOME := Vector3(44.45, 0, 4.5)
const LAYOUT := {
	"duck": Vector3(0, 1.0, 0.5), "keychain": Vector3(0, 1.0, 2.2), "credits": Vector3(0, 1.0, 3.9),
	"plush": Vector3(0, 1.8, 0.5), "lamp": Vector3(0, 1.8, 2.2), "fame": Vector3(0, 1.8, 3.9),
	"trophy": Vector3(0, 2.6, 2.2),
}

var hub: Hub
var clickables: Dictionary = {}     # prize id -> HubClickable
var items: Dictionary = {}          # prize id -> Node3D (model on the shelf)
var clerk: Node3D
var clerk_parts: Dictionary = {}
var tickets_sign: Label3D
var last_result: Dictionary = {}
var _t: float = 0.0
var _clerk_busy: float = 0.0
var _clerk_tween: Tween
var _hand_copy: Node3D   # prize model in flight; freed if a new redeem interrupts
var _spinners: Array[Node3D] = []


func build(p_hub: Hub) -> HubInteractable:
	hub = p_hub
	# Counter.
	var root := Node3D.new()
	root.position = COUNTER
	add_child(root)
	Hub.solid_box(root, Vector3(0.9, 1.05, 5.6), Vector3(0, 0.525, 0), Color(0.12, 0.1, 0.18))
	RobotBuilder.add_box(root, Vector3(1.0, 0.06, 5.7), Vector3(0, 1.08, 0), Color(0.3, 0.28, 0.36))
	RobotBuilder.add_box(root, Vector3(0.04, 0.06, 5.6), Vector3(-0.47, 0.9, 0), HubUI.ACCENT, true)
	var glass := MeshInstance3D.new()
	var gb := BoxMesh.new()
	gb.size = Vector3(0.7, 0.45, 2.0)
	glass.mesh = gb
	glass.position = Vector3(0, 1.35, -1.4)
	var gm := StandardMaterial3D.new()
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.albedo_color = Color(0.6, 0.85, 1.0, 0.12)
	glass.material_override = gm
	root.add_child(glass)
	for i in 4:
		var s := RobotBuilder.add_sphere(root, 0.07, Vector3(0, 1.28, -2.1 + i * 0.47), Color.from_hsv(i * 0.22 + 0.05, 0.7, 1.0), true)
		s.set_meta("base_y", 1.28)
		_spinners.append(s)
	RobotBuilder.add_box(root, Vector3(0.4, 0.5, 0.4), Vector3(0, 1.36, 1.6), Color(0.2, 0.2, 0.25))
	RobotBuilder.add_box(root, Vector3(0.3, 0.12, 0.02), Vector3(-0.21, 1.45, 1.6), Color(1, 0.3, 0.3), true)
	var s1 := hub.add_sign("PRIZES", Vector3(-0.2, 3.6, 0), HubUI.ACCENT, 90, root)
	s1.rotation.y = -PI / 2
	var s2 := hub.add_sign("tickets for treasure", Vector3(-0.2, 3.05, 0), Color(1, 0.9, 0.7), 32, root)
	s2.rotation.y = -PI / 2
	var it := HubInteractable.make("Prize counter (swap tickets)", Callable(), 1.8)
	it.position = Vector3(-1.1, 1.0, 0)
	root.add_child(it)
	_build_shelf()
	clerk = Node3D.new()
	clerk.name = "Clerk"
	clerk.position = CLERK_HOME
	clerk.rotation.y = PI / 2
	add_child(clerk)
	clerk_parts = PilotModel.build(clerk, PilotModel.random_look(300))
	refresh()
	return it


func _build_shelf() -> void:
	var shelf := Node3D.new()
	shelf.position = Vector3(SHELF_X, 0, 2.2)
	add_child(shelf)
	RobotBuilder.add_box(shelf, Vector3(0.5, 3.9, 6.0), Vector3(0.05, 1.95, 0), Color(0.07, 0.06, 0.1))
	for lvl in 3:
		var y := 1.0 + lvl * 0.8
		RobotBuilder.add_box(shelf, Vector3(0.55, 0.05, 6.0), Vector3(-0.05, y, 0), Color(0.25, 0.22, 0.3))
		RobotBuilder.add_box(shelf, Vector3(0.03, 0.03, 6.0), Vector3(-0.33, y + 0.02, 0), [Color(1.0, 0.2, 0.75), Color(0.2, 0.9, 1.0), Color(0.6, 0.3, 1.0)][lvl] as Color, true)
	tickets_sign = HubFX.text(self, Vector3(SHELF_X - 0.27, 3.62, 2.2), "", HubUI.ACCENT, 64, 0.0045)
	tickets_sign.rotation.y = -PI / 2
	var top := HubFX.text(self, Vector3(SHELF_X - 0.3, 3.0, 3.25), "<  TOP PRIZE", Color(1, 0.85, 0.3), 36, 0.004)
	top.rotation.y = -PI / 2
	for p in ArcadeLogic.PRIZES:
		var pid := String(p["id"])
		var off: Vector3 = LAYOUT.get(pid, Vector3(0, 1.0, 0))
		var base := Vector3(ITEM_X, off.y + 0.025, off.z)
		var model := make_prize_model(pid)
		model.position = base
		model.scale = Vector3.ONE * ITEM_SCALE
		model.name = "Prize_" + pid
		add_child(model)
		items[pid] = model
		# Price tag hanging from the shelf lip.
		var tag := Node3D.new()
		tag.position = Vector3(SHELF_X - 0.335, off.y - 0.085, off.z)
		add_child(tag)
		RobotBuilder.add_box(tag, Vector3(0.01, 0.13, 0.62), Vector3.ZERO, Color(0.95, 0.93, 0.85))
		var price := HubFX.text(tag, Vector3(-0.007, 0.02, 0), "%d TICKETS" % int(p["cost"]), Color(0.75, 0.1, 0.1), 40, 0.0019)
		price.rotation.y = -PI / 2
		price.outline_size = 0
		var nm := HubFX.text(tag, Vector3(-0.007, -0.038, 0), String(p["name"]), Color(0.15, 0.15, 0.2), 26, 0.0016)
		nm.rotation.y = -PI / 2
		nm.outline_size = 0
		var c := HubClickable.make(self, Vector3(0.5, 0.8, 0.95), base + Vector3(0, 0.36, 0), "%s  -  %d tickets  (click to redeem)" % [String(p["name"]), int(p["cost"])], func(_b: int, _p: Vector3) -> void: redeem(pid))
		c.payload = pid
		var hl := model.get_meta("main") as MeshInstance3D
		if hl:
			c.highlight = hl
		clickables[pid] = c


## A prize model built from primitives (facing -X). Meta "main" = the mesh
## that glows on hover.
static func make_prize_model(pid: String) -> Node3D:
	var n := Node3D.new()
	var main: MeshInstance3D
	match pid:
		"duck":
			main = RobotBuilder.add_sphere(n, 0.11, Vector3(0, 0.1, 0), Color(1, 0.85, 0.15))
			RobotBuilder.add_sphere(n, 0.07, Vector3(-0.05, 0.24, 0), Color(1, 0.88, 0.2))
			RobotBuilder.add_box(n, Vector3(0.07, 0.025, 0.06), Vector3(-0.12, 0.23, 0), Color(1, 0.45, 0.1))
			for sz in [-0.03, 0.03]:
				RobotBuilder.add_sphere(n, 0.012, Vector3(-0.1, 0.27, sz), Color(0.05, 0.05, 0.05))
			RobotBuilder.add_cylinder(n, 0.02, 0.03, Vector3(0.0, 0.2, 0.0), Vector3(0, 0, 0), Color(0.6, 0.6, 0.65))
		"keychain":
			var ring := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = 0.035
			tm.outer_radius = 0.05
			ring.mesh = tm
			ring.rotation.z = PI / 2
			ring.position = Vector3(0, 0.36, 0)
			ring.material_override = RobotBuilder.make_mat(Color(0.8, 0.8, 0.85))
			n.add_child(ring)
			main = RobotBuilder.add_cylinder(n, 0.1, 0.03, Vector3(0, 0.2, 0), Vector3(0, 0, PI / 2), Color(0.2, 0.9, 1.0))
			main.material_override = RobotBuilder.make_mat(Color(0.2, 0.9, 1.0), true, 1.2)
			for k in 8:
				var a := k * TAU / 8.0
				var tooth := RobotBuilder.add_box(n, Vector3(0.03, 0.04, 0.04), Vector3(0, 0.2 + sin(a) * 0.11, cos(a) * 0.11), Color(0.2, 0.9, 1.0), true)
				tooth.rotation.x = -a
			RobotBuilder.add_cylinder(n, 0.035, 0.035, Vector3(-0.002, 0.2, 0), Vector3(0, 0, PI / 2), Color(0.05, 0.1, 0.12))
		"credits":
			for k in 6:
				var coin := RobotBuilder.add_cylinder(n, 0.07, 0.022, Vector3(0.0, 0.012 + k * 0.024, (k % 2) * 0.006), Vector3.ZERO, Color(1, 0.8, 0.25))
				coin.material_override = RobotBuilder.make_mat(Color(1, 0.8, 0.25), true, 0.4)
				if k == 5:
					main = coin
			var bag := RobotBuilder.add_sphere(n, 0.1, Vector3(0.05, 0.1, 0.17), Color(0.45, 0.32, 0.18))
			bag.scale = Vector3(1, 1.1, 1)
			HubFX.text(n, Vector3(-0.08, 0.1, 0.17), "10 Cr", Color(1, 0.85, 0.3), 30, 0.0016).rotation.y = -PI / 2
		"fame":
			main = RobotBuilder.add_box(n, Vector3(0.03, 0.42, 0.32), Vector3(0.05, 0.24, 0), Color(0.12, 0.05, 0.2))
			RobotBuilder.add_box(n, Vector3(0.035, 0.44, 0.34), Vector3(0.06, 0.24, 0), Color(0.9, 0.7, 0.2))
			RobotBuilder.add_box(n, Vector3(0.005, 0.36, 0.26), Vector3(0.03, 0.24, 0), Color(0.15, 0.05, 0.3), true)
			var star := HubFX.text(n, Vector3(0.025, 0.3, 0), "FAME", Color(1, 0.85, 0.3), 44, 0.0016)
			star.rotation.y = -PI / 2
			var sig := HubFX.text(n, Vector3(0.025, 0.16, 0), "signed", Color(1, 1, 1), 22, 0.0016)
			sig.rotation.y = -PI / 2
		"plush":
			var body := Color(0.3, 0.6, 1.0)
			main = RobotBuilder.add_box(n, Vector3(0.16, 0.18, 0.2), Vector3(0, 0.15, 0), body)
			RobotBuilder.add_box(n, Vector3(0.13, 0.12, 0.14), Vector3(0, 0.31, 0), body.lightened(0.2))
			RobotBuilder.add_box(n, Vector3(0.02, 0.04, 0.1), Vector3(-0.07, 0.32, 0), Color(1, 0.9, 0.3), true)
			for sz in [-0.13, 0.13]:
				RobotBuilder.add_box(n, Vector3(0.07, 0.14, 0.06), Vector3(0, 0.15, sz), body.darkened(0.2))
				RobotBuilder.add_box(n, Vector3(0.08, 0.07, 0.07), Vector3(0, 0.03, sz * 0.5), body.darkened(0.35))
			RobotBuilder.add_box(n, Vector3(0.015, 0.1, 0.015), Vector3(0, 0.42, 0.04), Color(0.8, 0.8, 0.8))
		"lamp":
			RobotBuilder.add_cylinder(n, 0.08, 0.05, Vector3(0, 0.025, 0), Vector3.ZERO, Color(0.6, 0.6, 0.65))
			var gl := RobotBuilder.add_cylinder(n, 0.06, 0.3, Vector3(0, 0.2, 0), Vector3.ZERO, Color(1, 0.4, 0.1))
			var lm := StandardMaterial3D.new()
			lm.albedo_color = Color(1, 0.5, 0.15, 0.55)
			lm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			lm.emission_enabled = true
			lm.emission = Color(1, 0.35, 0.05)
			lm.emission_energy_multiplier = 1.4
			gl.material_override = lm
			main = gl
			for k in 3:
				RobotBuilder.add_sphere(n, 0.025 + k * 0.006, Vector3(0, 0.1 + k * 0.08, 0.01 * (k - 1)), Color(1, 0.8, 0.2), true)
			RobotBuilder.add_cylinder(n, 0.065, 0.04, Vector3(0, 0.37, 0), Vector3.ZERO, Color(0.6, 0.6, 0.65))
		"trophy":
			var gold := Color(1, 0.78, 0.2)
			RobotBuilder.add_box(n, Vector3(0.22, 0.08, 0.22), Vector3(0, 0.04, 0), Color(0.2, 0.12, 0.08))
			RobotBuilder.add_cylinder(n, 0.025, 0.14, Vector3(0, 0.15, 0), Vector3.ZERO, gold)
			main = RobotBuilder.add_cone(n, 0.04, 0.13, 0.18, Vector3(0, 0.31, 0), Vector3.ZERO, gold, true)
			(main.material_override as StandardMaterial3D).emission_energy_multiplier = 0.6
			for sz in [-0.14, 0.14]:
				var h := MeshInstance3D.new()
				var tm2 := TorusMesh.new()
				tm2.inner_radius = 0.03
				tm2.outer_radius = 0.045
				h.mesh = tm2
				h.rotation.x = PI / 2
				h.position = Vector3(0, 0.32, sz)
				h.material_override = RobotBuilder.make_mat(gold)
				n.add_child(h)
			# A wrench on top.
			var w := RobotBuilder.add_box(n, Vector3(0.03, 0.2, 0.035), Vector3(0, 0.5, 0), gold, true)
			w.rotation.x = 0.4
			RobotBuilder.add_box(n, Vector3(0.03, 0.05, 0.09), Vector3(0, 0.6, -0.04), gold, true)
		_:
			main = RobotBuilder.add_sphere(n, 0.1, Vector3(0, 0.1, 0), Color(0.8, 0.8, 0.8), true)
	n.set_meta("main", main)
	return n


func refresh() -> void:
	if tickets_sign:
		tickets_sign.text = "YOUR TICKETS: %d" % ArcadeLogic.tickets()
	for pid in clickables:
		var c: HubClickable = clickables[pid]
		var cost := int(ArcadeLogic.prize(String(pid))["cost"])
		c.highlight_color = HubUI.GOOD if ArcadeLogic.tickets() >= cost else HubUI.BAD


func view() -> Transform3D:
	return Hub.view(Vector3(41.9, 2.3, 2.3), Vector3(45.2, 2.15, 2.3))


## Click on a shelf item. Returns the ArcadeLogic.redeem result.
func redeem(pid: String) -> Dictionary:
	var p := ArcadeLogic.prize(pid)
	var r := ArcadeLogic.redeem(pid)
	last_result = r
	if not bool(r["ok"]):
		var need := int(p.get("cost", 0))
		say("That one's %d tickets, friend. You have %d." % [need, ArcadeLogic.tickets()], 2.5)
		if hub:
			hub.announce("Need %d more tickets" % maxi(0, need - ArcadeLogic.tickets()), 2.0, HubUI.BAD)
		refresh()
		return r
	refresh()
	_hand_over(pid, String(p["name"]))
	if hub:
		hub.announce("Redeemed: %s" % String(p["name"]), 2.5, HubUI.GOOD)
		hub.toast(String(r["msg"]))
	return r


## The clerk fetches a copy of the item and the item flies to the player.
func _hand_over(pid: String, prize_name: String) -> void:
	var shelf_item: Node3D = items.get(pid)
	var dst_z := shelf_item.position.z if shelf_item else CLERK_HOME.z
	if _clerk_tween and _clerk_tween.is_valid():
		_clerk_tween.kill()
	if _hand_copy and is_instance_valid(_hand_copy):
		_hand_copy.queue_free()
	_clerk_busy = 2.6
	var copy := make_prize_model(pid)
	_hand_copy = copy
	copy.scale = Vector3.ONE * ITEM_SCALE
	copy.position = shelf_item.position if shelf_item else clerk.position + Vector3(0, 1.4, 0)
	copy.visible = false
	add_child(copy)
	say(_line(prize_name), 3.0)
	_clerk_tween = create_tween()
	_clerk_tween.tween_property(clerk, "rotation:y", 0.0 if dst_z < clerk.position.z else PI, 0.15)
	_clerk_tween.tween_property(clerk, "position", Vector3(CLERK_HOME.x, 0, clampf(dst_z, -0.4, 4.6)), 0.45).set_trans(Tween.TRANS_SINE)
	_clerk_tween.tween_property(clerk, "rotation:y", -PI / 2, 0.15)
	_clerk_tween.tween_callback(func() -> void:
		copy.visible = true
		(clerk_parts["arm_r"] as Node3D).rotation.x = 2.3)
	_clerk_tween.tween_property(copy, "position", Vector3(CLERK_HOME.x - 0.15, 1.35, clampf(dst_z, -0.4, 4.6)), 0.35)
	_clerk_tween.tween_property(clerk, "rotation:y", PI / 2, 0.25)
	_clerk_tween.tween_callback(func() -> void: (clerk_parts["arm_r"] as Node3D).rotation.x = 1.4)
	_clerk_tween.parallel().tween_property(copy, "position", Vector3(CLERK_HOME.x - 0.6, 1.3, clampf(dst_z, -0.4, 4.6)), 0.25)
	_clerk_tween.tween_method(func(u: float) -> void:
		if hub == null or not is_instance_valid(copy):
			return
		var tgt: Vector3 = hub.focus_cam.global_position + Vector3(0, -0.25, 0) if hub.is_focused() else hub.pilot.global_position + Vector3(0, 1.2, 0)
		var from := Vector3(CLERK_HOME.x - 0.6, 1.3, clampf(dst_z, -0.4, 4.6))
		copy.position = from.lerp(tgt, ease(u, 2.0)) + Vector3(0, sin(u * PI) * 0.35, 0)
		copy.rotation.y = u * TAU
		copy.scale = Vector3.ONE * ITEM_SCALE * (1.0 - u * 0.5), 0.0, 1.0, 0.65)
	_clerk_tween.tween_callback(copy.queue_free)
	_clerk_tween.tween_property(clerk, "position", CLERK_HOME, 0.5).set_trans(Tween.TRANS_SINE)


## Clerk speech bubble, sized for the close shelf camera.
func say(text: String, seconds: float = 3.0) -> void:
	var l := HubFX.say(clerk, text, seconds, 2.0)
	if l:
		l.pixel_size = 0.0026
		l.width = 600


func _line(prize_name: String) -> String:
	var lines: Array[String] = ["Great pick! One %s.", "Here you go: %s!", "Enjoy your %s!", "%s, coming right up!"]
	return lines[int(_t * 7.0) % lines.size()] % prize_name


func step(dt: float) -> void:
	_t += dt
	_clerk_busy = maxf(0.0, _clerk_busy - dt)
	if _clerk_busy <= 0.0 and clerk_parts.has("head"):
		(clerk_parts["head"] as Node3D).rotation.y = sin(_t * 0.6) * 0.6
		(clerk_parts["arm_r"] as Node3D).rotation.x = maxf(0.0, sin(_t * 0.9)) * 0.9
	for s in _spinners:
		s.position.y = float(s.get_meta("base_y")) + sin(_t * 1.6 + s.position.z) * 0.02
	for pid in items:
		var it: Node3D = items[pid]
		var c: HubClickable = clickables.get(pid)
		var spin := 1.4 if c and c.hovered else 0.25
		it.rotation.y += dt * spin * (1.0 if c and c.hovered else sin(_t * 0.5 + it.position.z) * 0.6)
