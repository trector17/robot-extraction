class_name VipLounge
extends Node3D
## C95 (H39): the VIP rope by the Lucky Bolt. A roped-off lounge on the
## casino forecourt (end of the Neon Strip) against the casino's east wall, south of the door: red carpet,
## a stitched leather couch, a marble table with the host's comp tray.
## Below the VIP rank (data/hub/fame_ranks.json hub.vip.rank, Contender) a
## bouncer stands in the gap and the rope is hooked across it; from that
## rank the rope is unhooked and draped back, the bouncer steps aside, and
## the brass stand reads WELCOME, <callsign>. Perk: the lounge host comps
## hub.vip.comp_chips[rank] Chips once a day.

const POS := Vector3(-18.25 - 54.0, 0, -0.2)    # world centre: the casino forecourt, against its east wall (casino Hub.MODULE_SHIFT)
const HALF := Vector2(1.6, 2.7)           # half width (x) / depth (z)
const GATE_HALF := 0.7                    # half width of the roped gap (east side)
const POST_H := 0.95                      # rope height
const VELVET := Color(0.55, 0.02, 0.1)
const GOLD := Color(0.95, 0.75, 0.3)

var hub: Hub
var is_open := false
var bouncer: Node3D
var bouncer_parts: Dictionary = {}
var gate_shape: CollisionShape3D
var rope_closed: MeshInstance3D
var rope_open: MeshInstance3D
var stand_text: Label3D
var sign_text: Label3D
var gate_it: HubInteractable
var comp_it: HubInteractable
var lamp: OmniLight3D
var _t := 0.0
var _greet_cd := 0.0
var _bouncer_home := Vector3.ZERO


# ------------------------------------------------------------------ data
static func vip() -> Dictionary:
	return FameCrowd.cfg().get("vip", {})


## Fame rank that opens the rope.
static func vip_rank() -> int:
	return int(vip().get("rank", 2))


static func open_for(r: int = -1) -> bool:
	return (FameRank.rank() if r < 0 else r) >= vip_rank()


## Chips the lounge host comps a pilot of rank r once a day (0 below VIP).
static func comp_chips(r: int = -1) -> int:
	if r < 0:
		r = FameRank.rank()
	if not open_for(r):
		return 0
	var tbl: Dictionary = vip().get("comp_chips", {})
	var n := 0
	for k in tbl:
		if r >= int(k):
			n = maxi(n, int(tbl[k]))
	return n


static func comp_taken(date: String = "") -> bool:
	if date == "":
		date = Time.get_date_string_from_system()
	return String(HubState.flags.get("vip_comp_day", "")) == date


## Collects today's comp. Returns the Chips paid (0 if closed or taken).
static func take_comp(date: String = "") -> int:
	if date == "":
		date = Time.get_date_string_from_system()
	var n := comp_chips()
	if n <= 0 or comp_taken(date):
		return 0
	HubState.flags["vip_comp_day"] = date
	HubState.change("chips", n, "VIP lounge comp")
	HubState.bump_stat("vip_comps")
	return n


static func closed_text() -> String:
	return "VIP lounge: Fame rank %s and up (you are %s)" % [FameRank.rank_name(vip_rank()), FameRank.rank_name()]


# ----------------------------------------------------------------- build
func build(p_hub: Hub) -> void:
	hub = p_hub
	name = "VipLounge"
	position = POS
	_build_floor()
	_build_wall()
	_build_couch()
	_build_table()
	_build_fence()
	_build_stand()
	_build_bouncer()
	lamp = Hub.light(self, Vector3(0.2, 2.6, 0), Color(1.0, 0.78, 0.45), 1.4, 6)
	lamp.shadow_enabled = false
	gate_it = HubInteractable.make("VIP bouncer: say hello", _on_gate, 1.9)
	gate_it.name = "GateUse"
	gate_it.position = Vector3(HALF.x + 0.7, 0, 0)
	gate_it.locked_reason = func() -> String: return "" if is_open else closed_text()
	add_child(gate_it)
	comp_it = HubInteractable.make("VIP host: today's comp", _on_comp, 1.4)
	comp_it.name = "CompUse"
	comp_it.position = Vector3(0.1, 0, 0)
	comp_it.locked_reason = _comp_lock
	add_child(comp_it)
	refresh()
	if not HubState.wallet_changed.is_connected(refresh):
		HubState.wallet_changed.connect(refresh)


## Crowd walkers steer around the lounge.
func add_obstacles(crowd: PlazaCrowd) -> void:
	crowd.add_obstacle(POS + Vector3(-0.2, 0, -1.35), 1.9)
	crowd.add_obstacle(POS + Vector3(-0.2, 0, 1.35), 1.9)


func _build_floor() -> void:
	CasinoArt.bbox(self, Vector3(HALF.x * 2, 0.06, HALF.y * 2), Vector3(0, 0.03, 0), CasinoArt.carpet(Color(0.34, 0.02, 0.07)), 0.01)
	# brass edge trim and a darker runner from the gate to the table
	for z in [-HALF.y, HALF.y]:
		CasinoArt.bbox(self, Vector3(HALF.x * 2, 0.07, 0.06), Vector3(0, 0.035, z), CasinoArt.brass(0.7), 0.01)
	CasinoArt.bbox(self, Vector3(0.06, 0.07, HALF.y * 2), Vector3(HALF.x, 0.035, 0), CasinoArt.brass(0.7), 0.01)
	CasinoArt.bbox(self, Vector3(1.9, 0.012, 1.0), Vector3(0.75, 0.066, 0), CasinoArt.carpet(Color(0.6, 0.45, 0.12)), 0.002)


func _build_wall() -> void:
	# Damask panel on the casino's wall, a lit VIP board with a neon frame.
	# Just in front of the casino facade (x -19.95) and its neon stripe.
	var wx := -HALF.x
	CasinoArt.bbox(self, Vector3(0.08, 3.2, HALF.y * 2), Vector3(wx, 1.6, 0), CasinoArt.wall_panel(Color(0.22, 0.05, 0.12)), 0.01)
	CasinoArt.bbox(self, Vector3(0.1, 0.1, HALF.y * 2), Vector3(wx + 0.05, 3.2, 0), CasinoArt.brass(0.8), 0.01)
	CasinoArt.bbox(self, Vector3(0.1, 0.08, HALF.y * 2), Vector3(wx + 0.05, 0.95, 0), CasinoArt.wood(Color(0.3, 0.12, 0.06)), 0.01)
	var board_c := Vector3(wx + 0.08, 2.55, 0)
	CasinoArt.bbox(self, Vector3(0.06, 0.8, 2.2), board_c, CasinoArt.wood(Color(0.08, 0.03, 0.05)), 0.015)
	for e in [[Vector3(0.04, 0.05, 2.3), Vector3(0, 0.43, 0)], [Vector3(0.04, 0.05, 2.3), Vector3(0, -0.43, 0)],
			[Vector3(0.04, 0.9, 0.05), Vector3(0, 0, 1.13)], [Vector3(0.04, 0.9, 0.05), Vector3(0, 0, -1.13)]]:
		CasinoArt.bbox(self, e[0], board_c + Vector3(0.02, 0, 0) + e[1], CasinoArt.glow(GOLD, 3.0), 0.01)
	var xf := Transform3D(Basis(Vector3.UP, PI / 2), board_c)
	sign_text = SignKit.on_board(self, xf, Vector2(2.0, 0.7), 0.06, "VIP", {"font_size": 110, "color": Color(1.0, 0.85, 0.45), "name": "VipSign"})
	var sub := Transform3D(Basis(Vector3.UP, PI / 2), Vector3(wx + 0.07, 1.95, 0))
	CasinoArt.bbox(self, Vector3(0.04, 0.26, 1.7), sub.origin, CasinoArt.wood(Color(0.1, 0.04, 0.06)), 0.008)
	SignKit.on_board(self, sub, Vector2(1.7, 0.26), 0.04, "LUCKY BOLT  -  FAME LOUNGE", {"font_size": 40, "color": Color(1.0, 0.55, 0.8), "name": "VipSub"})
	for z in [-1.9, 1.9]:   # wall sconces
		CasinoArt.add(self, CasinoArt.cyl_mesh(0.05, 0.09, 0.22, 14), CasinoArt.brass(), Vector3(wx + 0.12, 2.3, z), Vector3(0, 0, PI / 2))
		CasinoArt.add(self, CasinoArt.sphere_mesh(0.08), CasinoArt.glow(Color(1.0, 0.8, 0.5), 2.5), Vector3(wx + 0.24, 2.36, z))


func _build_couch() -> void:
	var leather := CasinoArt.leather_stitched(Color(0.42, 0.04, 0.08))
	var x := -HALF.x + 0.42
	CasinoArt.bbox(self, Vector3(0.72, 0.3, 3.4), Vector3(x, 0.24, 0), CasinoArt.wood(Color(0.2, 0.08, 0.04)), 0.03)   # base
	for k in 3:   # three seat cushions
		CasinoArt.bbox(self, Vector3(0.7, 0.16, 1.08), Vector3(x + 0.02, 0.47, -1.13 + k * 1.13), leather, 0.06)
		CasinoArt.bbox(self, Vector3(0.2, 0.58, 1.08), Vector3(x - 0.27, 0.83, -1.13 + k * 1.13), leather, 0.07)   # back
	for z in [-1.78, 1.78]:
		CasinoArt.bbox(self, Vector3(0.74, 0.42, 0.18), Vector3(x, 0.6, z), leather, 0.07)   # arms
	for z in [-1.6, 1.6]:
		for dx in [-0.28, 0.28]:
			CasinoArt.add(self, CasinoArt.cyl_mesh(0.03, 0.02, 0.1, 10), CasinoArt.brass(), Vector3(x + dx, 0.11, z))   # feet
	# gold piping along the back
	CasinoArt.add(self, CasinoArt.cyl_mesh(0.015, 0.015, 3.4, 8), CasinoArt.brass(0.9), Vector3(x - 0.27, 1.12, 0), Vector3(PI / 2, 0, 0))


func _build_table() -> void:
	var c := Vector3(-0.25, 0.06, 0)
	CasinoArt.add(self, CasinoArt.lathe(PackedVector2Array([Vector2(0, 0), Vector2(0.26, 0), Vector2(0.26, 0.03), Vector2(0.08, 0.08), Vector2(0.05, 0.2), Vector2(0.04, 0.55), Vector2(0.07, 0.6), Vector2(0, 0.61)]), 20, "vip_pedestal"), CasinoArt.brass(0.85), c)
	CasinoArt.add(self, CasinoArt.cyl_mesh(0.46, 0.44, 0.05, 32), CasinoArt.marble(Color(0.12, 0.12, 0.14)), c + Vector3(0, 0.63, 0))
	CasinoArt.add(self, CasinoArt.torus_mesh(0.43, 0.47, 32, 6), CasinoArt.brass(), c + Vector3(0, 0.63, 0))
	# the host's comp tray: brass dish, chip stacks in the five rank colours
	var top := c + Vector3(0, 0.66, 0)
	CasinoArt.add(self, CasinoArt.lathe(PackedVector2Array([Vector2(0, 0), Vector2(0.15, 0), Vector2(0.2, 0.025), Vector2(0.21, 0.03), Vector2(0, 0.01)]), 24, "vip_tray"), CasinoArt.brass(), top)
	for i in FameRank.count():
		var a := float(i) / FameRank.count() * TAU
		var h := 3 + i * 2
		for k in h:
			CasinoArt.add(self, CasinoArt.cyl_mesh(0.03, 0.03, 0.008, 14), CasinoArt.plastic(FameRank.color(i), 0.35), top + Vector3(cos(a) * 0.1, 0.02 + k * 0.009, sin(a) * 0.1), Vector3(0, a, 0))
	# ice bucket with a bottle, two glasses
	var b := c + Vector3(0.18, 0.66, -0.26)
	CasinoArt.add(self, CasinoArt.cyl_mesh(0.085, 0.07, 0.16, 18), CasinoArt.chrome(), b + Vector3(0, 0.08, 0))
	CasinoArt.add(self, CasinoArt.lathe(PackedVector2Array([Vector2(0, 0), Vector2(0.04, 0), Vector2(0.04, 0.17), Vector2(0.015, 0.23), Vector2(0.013, 0.29), Vector2(0, 0.29)]), 14, "vip_bottle"), CasinoArt.glass(Color(0.15, 0.5, 0.25, 0.7)), b + Vector3(0, 0.04, 0), Vector3(0.25, 0, 0))
	CasinoArt.add(self, CasinoArt.cyl_mesh(0.016, 0.016, 0.03, 10), CasinoArt.glow(GOLD, 1.5), b + Vector3(0.045, 0.32, 0))   # foil
	for g in [Vector3(0.2, 0.66, 0.2), Vector3(0.05, 0.66, 0.3)]:
		CasinoArt.add(self, CasinoArt.lathe(PackedVector2Array([Vector2(0, 0), Vector2(0.03, 0), Vector2(0.005, 0.01), Vector2(0.005, 0.08), Vector2(0.035, 0.12), Vector2(0.03, 0.17), Vector2(0, 0.1)]), 14, "vip_flute"), CasinoArt.glass(), c + g)
	# potted neon palm in the north corner
	var p := Vector3(-HALF.x + 0.35, 0.06, -HALF.y + 0.35)
	CasinoArt.add(self, CasinoArt.cyl_mesh(0.22, 0.16, 0.45, 18), CasinoArt.marble(Color(0.9, 0.88, 0.84)), p + Vector3(0, 0.22, 0))
	CasinoArt.add(self, CasinoArt.cyl_mesh(0.04, 0.05, 1.4, 8), CasinoArt.wood(Color(0.35, 0.22, 0.1), false), p + Vector3(0, 1.1, 0))
	for k in 6:
		var a := float(k) / 6.0 * TAU
		CasinoArt.bbox(self, Vector3(0.7, 0.025, 0.14), p + Vector3(cos(a) * 0.32, 1.78, sin(a) * 0.32), CasinoArt.glow(Color(0.25, 1.0, 0.55), 1.6), 0.01, Vector3(0, -a, -0.4))


## Brass stanchions with velvet ropes on three sides; the east side has a
## gap the bouncer guards. Collision: StaticBodies along each rope.
func _build_fence() -> void:
	var x := HALF.x
	var z0 := -HALF.y
	var z1 := HALF.y
	var wall := -HALF.x - 0.25   # posts start just off the panel
	var east_n := [Vector3(x, 0, z0), Vector3(x, 0, -1.7), Vector3(x, 0, -GATE_HALF)]
	var east_s := [Vector3(x, 0, GATE_HALF), Vector3(x, 0, 1.7), Vector3(x, 0, z1)]
	var north := [Vector3(wall + 0.35, 0, z0), Vector3(-0.5, 0, z0), Vector3(0.55, 0, z0), Vector3(x, 0, z0)]
	var south := [Vector3(wall + 0.35, 0, z1), Vector3(-0.5, 0, z1), Vector3(0.55, 0, z1), Vector3(x, 0, z1)]
	var posts: Dictionary = {}
	for run in [east_n, east_s, north, south]:
		for p in run:
			posts[p] = true
		for i in run.size() - 1:
			_rope(run[i], run[i + 1], 0.1)
		_wall_body(run[0], run[run.size() - 1])
	for p in posts:
		_post(p)
	var g0 := Vector3(x, 0, -GATE_HALF)
	var g1 := Vector3(x, 0, GATE_HALF)
	rope_closed = _rope(g0, g1, 0.12)
	rope_closed.name = "GateRope"
	# open: the rope is unhooked and clipped back on the next post, draping low
	rope_open = _rope(g0 + Vector3(0.07, 0, 0), Vector3(x + 0.07, 0, -1.7), 0.38)
	rope_open.name = "GateRopeOpen"
	var gb := _wall_body(g0, g1)
	gb.name = "GateBody"
	gate_shape = gb.get_child(0) as CollisionShape3D


func _post(p: Vector3) -> void:
	var prof := PackedVector2Array([Vector2(0, 0), Vector2(0.16, 0), Vector2(0.16, 0.025), Vector2(0.09, 0.05), Vector2(0.032, 0.1), Vector2(0.028, POST_H - 0.04), Vector2(0.045, POST_H - 0.02), Vector2(0.045, POST_H + 0.02), Vector2(0.03, POST_H + 0.04), Vector2(0, POST_H + 0.04)])
	CasinoArt.add(self, CasinoArt.lathe(prof, 20, "vip_post"), CasinoArt.brass(), p + Vector3(0, 0.06, 0))
	CasinoArt.add(self, CasinoArt.sphere_mesh(0.055, 14), CasinoArt.glow(GOLD, 1.4), p + Vector3(0, POST_H + 0.14, 0))


## Sagging velvet rope between two post tops (sweep along a catenary-ish arc).
func _rope(a: Vector3, b: Vector3, sag: float) -> MeshInstance3D:
	var pts := PackedVector3Array()
	var y := POST_H + 0.06 - 0.03
	for i in 9:
		var t := float(i) / 8.0
		var p := a.lerp(b, t)
		p.y = y - sag * 4.0 * t * (1.0 - t)
		pts.append(p)
	var mi := CasinoArt.add(self, CasinoArt.sweep(pts, 0.065, 0.065, false, 10, 6.0), CasinoArt.felt(VELVET))
	for e in [a, b]:   # brass end hooks
		CasinoArt.add(self, CasinoArt.cyl_mesh(0.04, 0.04, 0.06, 12), CasinoArt.brass(), Vector3(e.x, y, e.z) + (b - a).normalized() * (0.05 if e == a else -0.05), Vector3(0, 0, PI / 2))
	return mi


func _wall_body(a: Vector3, b: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.position = (a + b) * 0.5 + Vector3(0, 0.6, 0)
	var d := b - a
	body.rotation.y = atan2(d.x, d.z)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.18, 1.2, d.length())
	cs.shape = bs
	body.add_child(cs)
	add_child(body)
	return body


## Brass sign stand outside the gap: "VIP - CONTENDER+" or "WELCOME, X".
func _build_stand() -> void:
	var p := Vector3(HALF.x + 0.55, 0, -1.35)
	CasinoArt.add(self, CasinoArt.cyl_mesh(0.16, 0.18, 0.04, 20), CasinoArt.brass(), p + Vector3(0, 0.02, 0))
	CasinoArt.add(self, CasinoArt.cyl_mesh(0.022, 0.022, 1.15, 10), CasinoArt.brass(), p + Vector3(0, 0.6, 0))
	var c := p + Vector3(0, 1.38, 0)
	CasinoArt.bbox(self, Vector3(0.05, 0.5, 0.66), c, CasinoArt.brass(0.8), 0.01)
	CasinoArt.bbox(self, Vector3(0.05, 0.44, 0.6), c + Vector3(0.012, 0, 0), CasinoArt.wood(Color(0.07, 0.03, 0.05)), 0.008)
	stand_text = SignKit.on_board(self, Transform3D(Basis(Vector3.UP, PI / 2), c + Vector3(0.015, 0, 0)), Vector2(0.58, 0.42), 0.05, "VIP", {"font_size": 64, "pixel": 0.004, "name": "StandText"})


func _build_bouncer() -> void:
	bouncer = Node3D.new()
	bouncer.name = "Bouncer"
	add_child(bouncer)
	var look := {"body": 2, "skin": HubState.SKIN_TONES[3 % HubState.SKIN_TONES.size()], "jacket": Color(0.05, 0.05, 0.06),
		"pants": Color(0.04, 0.04, 0.05), "headset": 1, "visor": Color(0.9, 0.15, 0.2)}
	bouncer_parts = PilotModel.build(bouncer, look)
	# gold lapel pin: rank colours
	var torso := bouncer_parts.get("torso") as Node3D
	if torso:
		CasinoArt.add(torso, CasinoArt.sphere_mesh(0.03, 10), CasinoArt.glow(GOLD, 2.0), Vector3(0.12, 0.25, -0.2))


# ----------------------------------------------------------------- state
## Re-reads the Fame rank and opens or closes the rope.
func refresh() -> void:
	is_open = open_for()
	if gate_shape:
		gate_shape.set_deferred("disabled", is_open)
	if rope_closed:
		rope_closed.visible = not is_open
	if rope_open:
		rope_open.visible = is_open
	_bouncer_home = Vector3(HALF.x + 0.55, 0, 0.95) if is_open else Vector3(HALF.x + 0.45, 0, 0.0)
	if bouncer:
		bouncer.position = _bouncer_home
		bouncer.rotation.y = -PI / 2 + (0.6 if is_open else 0.0)
	if stand_text:
		if is_open:
			stand_text.text = "WELCOME\n%s" % FameCrowd.callsign().to_upper()
			stand_text.modulate = FameRank.color().lerp(Color.WHITE, 0.3)
		else:
			stand_text.text = "VIP ONLY\n%s+" % FameRank.rank_name(vip_rank()).to_upper()
			stand_text.modulate = Color(1.0, 0.35, 0.35)
		stand_text.font_size = SignKit.fit_size(stand_text.text, 0.58 * SignKit.MARGIN, 0.42 * SignKit.MARGIN, 64, 0.004)
	if comp_it:
		comp_it.prompt = "VIP host: today's comp (+%d Chips)" % comp_chips()


func _comp_lock() -> String:
	if not is_open:
		return closed_text()
	if comp_taken():
		return "VIP comp collected today. The host has your table again tomorrow."
	return ""


func _on_gate() -> void:
	HubFX.say(bouncer, "Evening, %s. Your table's ready." % FameRank.rank_name().to_lower(), 2.6)


func _on_comp() -> void:
	var n := take_comp()
	if n > 0:
		HubFX.float_text(self, Vector3(-0.25, 1.1, 0), "+%d Chips" % n, Color(0.5, 0.85, 1.0), 48)
		if hub:
			hub.toast("The VIP host slides over today's comp: %d Chips. Spend them inside." % n)


func _process(delta: float) -> void:
	_t += delta
	_greet_cd = maxf(0.0, _greet_cd - delta)
	if bouncer == null or hub == null or hub.pilot == null:
		return
	var pp := hub.pilot.global_position
	var to := pp - bouncer.global_position
	to.y = 0.0
	var head := bouncer_parts.get("head") as Node3D
	if to.length() < 6.0:
		bouncer.rotation.y = lerp_angle(bouncer.rotation.y, atan2(-to.x, -to.z), clampf(3.0 * delta, 0.0, 1.0))
		if to.length() < 3.0 and _greet_cd <= 0.0:
			_greet_cd = 25.0
			if is_open:
				HubFX.say(bouncer, "VIP. Go right in, %s." % FameCrowd.callsign(), 2.4)
			else:
				HubFX.say(bouncer, "Members only. %s and up." % FameRank.rank_name(vip_rank()), 2.4, 2.15, Color(1.0, 0.75, 0.75))
	if head:
		head.rotation.y = sin(_t * 0.5) * 0.25
	# arms folded while guarding, relaxed when the rope is down
	for key in ["arm_l", "arm_r"]:
		var a := bouncer_parts.get(key) as Node3D
		if a:
			var left: bool = key == "arm_l"
			var w := clampf(4.0 * delta, 0.0, 1.0)
			a.rotation.x = lerpf(a.rotation.x, 0.05 if is_open else (0.55 if left else 0.45), w)
			var e := bouncer_parts["elbow_l" if left else "elbow_r"] as Node3D
			e.rotation.x = lerpf(e.rotation.x, PilotModel.ELBOW_REST if is_open else (1.5 if left else 1.3), w)
			e.rotation.z = lerpf(e.rotation.z, 0.0 if is_open else (1.15 if left else -1.15), w)
