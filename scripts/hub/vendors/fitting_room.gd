extends "res://scripts/hub/vendors/counter_base.gd"
## Threadbare Tailor fitting room (C93), in the world instead of a menu.
## Press E at the counter and the camera settles on the fitting platform at
## the back of the shop: a turntable with a life-size copy of YOUR pilot
## standing in front of a three-panel mirror, curtains drawn back. Bobbin
## walks over to the platform.
##  - Three hanging plaques above the try-on rack pick the kind (HEADSETS,
##    VISORS, JACKETS). Keys: W/S or Up/Down, or 1-3.
##  - The rack shows one little bust per option, each one your pilot wearing
##    that option (so every headset and colour looks different), with a card
##    saying Wearing / Owned / price / rank. Click a bust (or A/D, Left/Right)
##    and the big pilot on the turntable tries it on.
##  - The brass bell on the lectern beside the mirror wears it, or buys and
##    wears it (Enter). Rank-locked options keep a padlock and a red card.
## Rules (prices, unlocks, Fame rank locks) stay in VendorCosmetics.

const A := preload("res://scripts/hub/vendors/vendor_art.gd")
const Pieces := preload("res://scripts/hub/visual/pilot_pieces.gd")

const PLAT := Vector3(36.3, 0.0, -0.85)      # turntable centre (floor)
const PLAT_H := 0.16
const MIRROR_X := 37.45
const RACK_X := 35.95                          # front tier of the try-on rack
const RACK_Z0 := 0.55
const RACK_DZ := 0.5
const TIER := [{"x": 0.0, "y": 0.8}, {"x": 0.45, "y": 1.5}]
const BUST_SCALE := 0.46
const LECTERN := Vector3(35.35, 0.0, -2.05)
const PLAQUE_Y := 2.2
const KEEPER_SPOT := Vector3(35.85, 0.0, -2.4)   # behind the lectern
const KIND_LABELS := {"headset": "HEADSETS", "visor": "VISORS", "jacket": "JACKETS"}
const PINK := Color(1.0, 0.45, 0.85)

var kind: String = "headset"
var sel: int = 0                   # option the big pilot is trying on
var mannequin: Node3D              # rebuilt on every try-on
var turntable: Node3D
var slots: Array = []              # [{index, root, click, card}]
var plaques: Dictionary = {}       # kind -> {click, mat}
var card: Label3D                  # lectern card (name / status / price)
var bell_click: HubClickable
var _bell: Node3D
var _bell_mat: StandardMaterial3D
var _rack_root: Node3D
var _spin: float = 0.0
var _keeper_moved: bool = false


func build() -> void:
	bubble_h = 2.1
	_build_platform()
	_build_mirror()
	_build_curtains()
	_build_rack_frame()
	_build_plaques()
	_build_lectern()
	var l := Hub.light(self, Vector3(35.4, 3.2, -0.4), Color(1.0, 0.88, 0.92), 1.6, 5.0)
	l.shadow_enabled = false
	sel = worn(kind)
	_fill_rack()
	_dress()
	if not HubState.profile_changed.is_connected(_on_profile_changed):
		HubState.profile_changed.connect(_on_profile_changed)


# ------------------------------------------------------------------ rules
static func worn(k: String) -> int:
	return int(HubState.profile.get(k, 0))


## Your saved look with one cosmetic swapped in (what the mirror shows).
static func preview_look(k: String, index: int) -> Dictionary:
	var look := PilotModel.look_from_profile(HubState.profile)
	match k:
		"headset":
			look["headset"] = index
		"visor":
			look["visor"] = HubState.VISOR_COLORS[clampi(index, 0, HubState.VISOR_COLORS.size() - 1)]
		"jacket":
			look["jacket"] = HubState.JACKET_COLORS[clampi(index, 0, HubState.JACKET_COLORS.size() - 1)]
	return look


## Your saved profile with one cosmetic swapped in, for the assembled pilot.
static func preview_profile(k: String, index: int) -> Dictionary:
	var p := HubState.profile.duplicate()
	if k in ["headset", "jacket", "visor"]:
		p[k] = index
	return p


## Does the assembled pilot have a model for this option? (Only headset
## Visor and jacket colours so far; the rest are kept for later.)
static func fitted(k: String, index: int) -> bool:
	if not Pieces.available():
		return true
	return k == "jacket" or (k == "headset" and Pieces.supports("headset", index))


## "Halo", "Amber visor", "Bone jacket" (what Bobbin calls it).
static func item_name(k: String, i: int) -> String:
	var nm := VendorCosmetics.option_name(k, i)
	return nm if k == "headset" else "%s %s" % [nm, k]


## "Wearing", "Owned", "450 Cr" or "Ace rank" for option i of the current kind.
func status_text(i: int) -> String:
	if not fitted(kind, i):
		return "SOON"
	if i == worn(kind):
		return "WEARING"
	if VendorCosmetics.is_unlocked(kind, i):
		return "OWNED"
	return VendorCosmetics.cost_text(kind, i).to_upper()


func status_color(i: int) -> Color:
	if not fitted(kind, i):
		return Color(0.6, 0.6, 0.66)
	if i == worn(kind):
		return HubUI.GOOD
	if VendorCosmetics.is_unlocked(kind, i):
		return Color(0.85, 0.85, 0.9)
	if VendorCosmetics.rank_lock(kind, i) != "":
		return HubUI.BAD
	return Color(1.0, 0.82, 0.3)


## Bobbin's bubble draws over the curtain folds next to the lectern.
func say(text: String, seconds: float = 3.5) -> void:
	super.say(text, seconds)
	if keeper.is_empty():
		return
	var l := (keeper["root"] as Node3D).get_node_or_null("SpeechBubble") as Label3D
	if l:
		l.no_depth_test = true
		l.render_priority = 10


# --------------------------------------------------------------- building
func _build_platform() -> void:
	# Fixed plinth: dark lacquer drum with a brass rim and a step.
	var lac := A.plain(Color(0.16, 0.08, 0.12), 0.25)
	lac.clearcoat_enabled = true
	A.cyl(self, 0.7, 0.08, PLAT + Vector3(0, 0.04, 0), lac, Vector3.ZERO, 36)
	A.mi(self, A.torus_mesh(0.68, 0.72), PLAT + Vector3(0, 0.08, 0), A.brass())
	# Turntable: carpeted disc that sways so you see the fit from the side.
	turntable = Node3D.new()
	turntable.name = "Turntable"
	turntable.position = PLAT + Vector3(0, 0.08, 0)
	add_child(turntable)
	var carpet := A.plain(Color(0.55, 0.12, 0.3), 0.98)
	SurfaceMats.detail_family(carpet, "cloth")
	A.cyl(turntable, 0.6, PLAT_H - 0.08, Vector3(0, (PLAT_H - 0.08) / 2, 0), carpet, Vector3.ZERO, 36)
	for k in 12:   # brass studs round the edge
		var a := float(k) / 12.0 * TAU
		A.sphere(turntable, 0.018, Vector3(cos(a) * 0.56, PLAT_H - 0.07, sin(a) * 0.56), A.brass())
	mannequin = Node3D.new()
	mannequin.name = "FittingPilot"
	mannequin.position = Vector3(0, PLAT_H - 0.08, 0)
	turntable.add_child(mannequin)
	# Footprint marks on a little floor card in front: "STAND HERE".
	A.bbox(self, Vector3(0.22, 0.01, 0.5), PLAT + Vector3(-0.85, 0.005, 0), A.plain(Color(0.92, 0.88, 0.8), 0.9), 0.002)


func _build_mirror() -> void:
	# Three gilt-framed panels, the side ones angled in like a tailor's glass.
	var gilt := A.brass()
	var glass := A.plain(Color(0.78, 0.84, 0.9), 0.04, 1.0)
	for p in 3:
		var root := Node3D.new()
		var off := float(p - 1)
		root.position = Vector3(MIRROR_X + absf(off) * -0.3, 0, PLAT.z + off * 0.98)
		root.rotation.y = -off * 0.55
		add_child(root)
		A.bbox(root, Vector3(0.06, 2.2, 0.86), Vector3(0, 1.25, 0), gilt, 0.015)
		A.mi(root, A.box_mesh(Vector3(0.02, 2.04, 0.74)), Vector3(-0.035, 1.25, 0), glass)
		A.sphere(root, 0.05, Vector3(0, 2.4, 0), gilt)
		for fz: float in [-0.36, 0.36]:
			A.cyl(root, 0.025, 0.15, Vector3(0, 0.075, fz), A.wood(Color(0.25, 0.12, 0.08), 0.6), Vector3.ZERO, 8)
	# A soft probe so the glass picks up the pink room.
	var probe := ReflectionProbe.new()
	probe.position = PLAT + Vector3(0, 1.2, 0)
	probe.size = Vector3(3.5, 2.6, 3.5)
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	add_child(probe)


func _build_curtains() -> void:
	# Velvet curtains on a brass rail, drawn back to either side.
	var rail_y := 2.62
	var rx := PLAT.x - 0.62
	A.cyl(self, 0.02, 2.1, Vector3(rx, rail_y, PLAT.z), A.brass(), Vector3(PI / 2, 0, 0), 10)
	for s: float in [-1.0, 1.0]:
		A.sphere(self, 0.04, Vector3(rx, rail_y, PLAT.z + s * 1.05), A.brass())
	var velvet := A.plain(Color(0.42, 0.05, 0.22), 0.85)
	SurfaceMats.detail_family(velvet, "cloth")
	for s: float in [-1.0, 1.0]:
		for f in 4:   # gathered folds
			var z := PLAT.z + s * (0.98 - f * 0.07)
			var fold := A.cyl(self, 0.06, 2.5, Vector3(rx + (f % 2) * 0.04, rail_y - 1.26, z), velvet, Vector3.ZERO, 10)
			fold.scale = Vector3(1.0, 1.0, 0.7)
		# Gold tie-back.
		A.mi(self, A.torus_mesh(0.12, 0.15), Vector3(rx, 1.1, PLAT.z + s * 0.9), A.brass(), Vector3(0, 0, PI / 2))


func _build_rack_frame() -> void:
	# Two stepped shelves (walnut over a pink lacquer base) for the busts.
	var walnut := A.wood(Color(0.35, 0.2, 0.12), 0.6, 1.3)
	var base := A.plain(Color(0.85, 0.55, 0.7), 0.5)
	var len := RACK_DZ * 4 + 0.1
	var zc := RACK_Z0 + RACK_DZ * 1.5
	for t in TIER.size():
		var tier: Dictionary = TIER[t]
		var x := RACK_X + float(tier["x"])
		var y := float(tier["y"])
		A.bbox(self, Vector3(0.4, 0.05, len), Vector3(x, y - 0.025, zc), walnut, 0.01)
		A.bbox(self, Vector3(0.36, y - 0.05, len - 0.06), Vector3(x + 0.01, (y - 0.05) / 2, zc), base, 0.01)
		A.mi(self, A.box_mesh(Vector3(0.012, 0.012, len)), Vector3(x - 0.205, y - 0.03, zc), A.glow(PINK, 1.2))
	_rack_root = Node3D.new()
	_rack_root.name = "TryOnRack"
	add_child(_rack_root)


func _build_plaques() -> void:
	var i := 0
	for k in VendorCosmetics.KINDS:
		var kk: String = k
		var z := RACK_Z0 + 0.12 + i * 0.6
		var root := Node3D.new()
		root.position = Vector3(RACK_X + 0.15, PLAQUE_Y, z)
		add_child(root)
		for cz: float in [-0.2, 0.2]:   # chains to the ceiling beam
			A.rod(root, Vector3(0, 0.12, cz), Vector3(0, 0.9, cz * 0.5), 0.004, A.brass())
		var frame := A.plain(Color(0.3, 0.16, 0.1), 0.5)
		var board := A.bbox(root, Vector3(0.04, 0.24, 0.54), Vector3.ZERO, frame, 0.01)
		A.mi(root, A.box_mesh(Vector3(0.012, 0.19, 0.48)), Vector3(-0.022, 0, 0), A.plain(Color(0.95, 0.9, 0.82), 0.8))
		SignKit.on_board(root, Transform3D(Basis(Vector3.UP, -PI / 2), Vector3(-0.03, 0, 0)), Vector2(0.48, 0.19), 0.0,
			KIND_LABELS[kk], {"font_size": 48, "pixel": 0.002, "color": Color(0.35, 0.08, 0.22), "outline": 0, "name": "Plaque_" + kk})
		var c := HubClickable.make(root, Vector3(0.1, 0.3, 0.56), Vector3.ZERO, "Show %s  [%d]" % [String(KIND_LABELS[kk]).to_lower(), i + 1],
			func(_b: int, _p: Vector3) -> void: set_kind(kk))
		c.highlight = board
		plaques[kk] = {"click": c, "mat": frame, "root": root}
		i += 1


func _build_lectern() -> void:
	var walnut := A.wood(Color(0.3, 0.16, 0.1), 0.6, 1.2)
	A.cyl(self, 0.16, 0.04, LECTERN + Vector3(0, 0.02, 0), A.brass(), Vector3.ZERO, 20)
	A.cyl(self, 0.03, 1.0, LECTERN + Vector3(0, 0.52, 0), A.brass(), Vector3.ZERO, 12)
	# Sloped top facing the camera, with the card on it.
	var top := Node3D.new()
	top.position = LECTERN + Vector3(0, 1.06, 0)
	top.rotation.z = 0.5   # tilt toward -X (the street)
	add_child(top)
	A.bbox(top, Vector3(0.36, 0.04, 0.46), Vector3.ZERO, walnut, 0.01)
	A.mi(top, A.box_mesh(Vector3(0.3, 0.006, 0.4)), Vector3(0, 0.024, 0), A.plain(Color(0.97, 0.94, 0.88), 0.85))
	# Card text lies on the slope (board +Z = slope normal, tipped to face -X).
	var face := Basis(Vector3.UP, -PI / 2) * Basis(Vector3.RIGHT, -PI / 2)
	card = SignKit.on_board(top, Transform3D(face, Vector3(0, 0.025, 0)), Vector2(0.4, 0.3), 0.0, "-",
		{"font_size": 40, "pixel": 0.0016, "color": Color(0.25, 0.08, 0.16), "outline": 0, "name": "FitCard"})
	# Brass shop bell on an arm beside the card.
	_bell = Node3D.new()
	_bell.position = LECTERN + Vector3(0.02, 1.1, 0.34)
	add_child(_bell)
	A.bbox(self, Vector3(0.14, 0.03, 0.14), LECTERN + Vector3(0.02, 1.08, 0.34), walnut, 0.006)
	A.rod(self, LECTERN + Vector3(0.02, 0.98, 0.12), LECTERN + Vector3(0.02, 1.07, 0.34), 0.012, A.brass())
	_bell_mat = A.brass().duplicate() as StandardMaterial3D
	var dome := A.sphere(_bell, 0.06, Vector3(0, 0.02, 0), _bell_mat)
	dome.scale = Vector3(1, 0.7, 1)
	A.sphere(_bell, 0.015, Vector3(0, 0.07, 0), A.chrome())
	bell_click = HubClickable.make(self, Vector3(0.2, 0.2, 0.2), _bell.position + Vector3(0, 0.03, 0), "", func(_b: int, _p: Vector3) -> void: confirm())
	bell_click.highlight = dome


## One bust per option of the current kind on the stepped rack.
func _fill_rack() -> void:
	for c in _rack_root.get_children():
		_rack_root.remove_child(c)
		c.queue_free()
	slots.clear()
	var n := VendorCosmetics.option_count(kind)
	for i in n:
		var idx: int = i
		var tier: Dictionary = TIER[i / 4]
		var pos := Vector3(RACK_X + float(tier["x"]), float(tier["y"]), RACK_Z0 + (i % 4) * RACK_DZ)
		var root := Node3D.new()
		root.name = "Slot%d" % i
		root.position = pos
		_rack_root.add_child(root)
		var stand := A.cyl(root, 0.11, 0.03, Vector3(0, 0.015, 0), A.brass(), Vector3.ZERO, 18)
		A.cyl(root, 0.1, 0.012, Vector3(0, 0.036, 0), A.plain(Color(0.3, 0.05, 0.15), 0.95), Vector3.ZERO, 18)
		var bust := Node3D.new()
		bust.scale = Vector3.ONE * BUST_SCALE
		bust.rotation.y = PI / 2 - 0.25   # faces the street, turned toward the camera
		bust.position = Vector3(0, 0.04 - 0.86 * BUST_SCALE, 0)
		root.add_child(bust)
		# Jacket busts are the assembled pilot (jacket piece in each colour,
		# lowest practical detail level); the other rows keep the old figure
		# until their pieces exist.
		var assembled: Node3D = null
		if kind == "jacket":
			assembled = Pieces.make_bust(preview_profile(kind, idx), 1)
		if assembled != null:
			assembled.rotation.y = PI   # the assembled pilot faces +Z, the old figure -Z
			bust.add_child(assembled)
		else:
			var parts := PilotModel.build(bust, preview_look(kind, idx))
			for leg in ["leg_l", "leg_r"]:
				(parts[leg] as Node3D).free()
		var unlocked := VendorCosmetics.is_unlocked(kind, idx)
		if not unlocked and VendorCosmetics.rank_lock(kind, idx) != "":
			_padlock(root, Vector3(-0.08, 0.1, 0.12))
		# Price card on a string off the shelf edge.
		var col := status_color(idx)
		A.tag(root, Vector3(-0.2, -0.0, 0.0), Vector2(0.34, 0.15), col.lerp(Color.WHITE, 0.6), 0.03)
		var lbl := label(root, "%s\n%s" % [VendorCosmetics.option_name(kind, idx).to_upper(), status_text(idx)], Vector3(-0.21, -0.105, 0.0), col.darkened(0.6), 26, 0.0018)
		lbl.outline_size = 0
		lbl.name = "Card"
		A.fit(lbl, Vector2(0.31, 0.13))
		var click := HubClickable.make(root, Vector3(0.35, 0.48, 0.42), Vector3(0, 0.22, 0), _tooltip(idx), func(_b: int, _p: Vector3) -> void: try_on(idx))
		click.highlight = stand
		slots.append({"index": idx, "root": root, "click": click, "card": lbl})
	_refresh_plaques()


func _padlock(parent: Node3D, pos: Vector3) -> void:
	A.bbox(parent, Vector3(0.03, 0.06, 0.06), pos, A.brass(), 0.008)
	A.mi(parent, A.torus_mesh(0.018, 0.026), pos + Vector3(0, 0.045, 0), A.chrome(), Vector3(0, PI / 2, 0))


func _tooltip(i: int) -> String:
	var nm := VendorCosmetics.option_name(kind, i)
	if not fitted(kind, i):
		return "%s: no model for the new pilot yet" % nm
	var lock := VendorCosmetics.rank_lock(kind, i)
	if i == worn(kind):
		return "%s: you're wearing it" % nm
	if VendorCosmetics.is_unlocked(kind, i):
		return "Try on %s (owned)" % nm
	if lock != "":
		return "Try on %s (needs %s)" % [nm, lock]
	return "Try on %s: %s" % [nm, VendorCosmetics.cost_text(kind, i)]


func _refresh_plaques() -> void:
	for k in plaques:
		var m: StandardMaterial3D = plaques[k]["mat"]
		m.emission_enabled = k == kind
		m.emission = PINK
		m.emission_energy_multiplier = 1.4
		(plaques[k]["root"] as Node3D).position.x = RACK_X + 0.15 - (0.06 if k == kind else 0.0)


## Rebuilds the big pilot on the turntable wearing the selected option.
func _dress() -> void:
	for c in mannequin.get_children():
		mannequin.remove_child(c)
		c.queue_free()
	# The assembled pilot wears jacket colours and the Visor headset; an
	# option with no model yet shows your saved look.
	var assembled := Pieces.make_figure(preview_profile(kind, sel) if fitted(kind, sel) else HubState.profile)
	if assembled != null:
		assembled.rotation.y = -PI / 2   # the assembled pilot faces +Z; face the street
		mannequin.add_child(assembled)
		_refresh_card()
		return
	var fig := Node3D.new()
	fig.rotation.y = PI / 2   # face the street
	mannequin.add_child(fig)
	PilotModel.build(fig, preview_look(kind, sel))
	_refresh_card()


func _refresh_card() -> void:
	if card == null:
		return
	var nm := VendorCosmetics.option_name(kind, sel).to_upper()
	var line := ""
	var act := ""
	var lock := VendorCosmetics.rank_lock(kind, sel)
	if not fitted(kind, sel):
		line = "No model for your new pilot yet"
		act = "Bobbin can't tailor it yet"
		_bell_mat.albedo_color = Color(0.45, 0.45, 0.5)
	elif sel == worn(kind):
		line = "You're wearing it"
		act = ""
		_bell_mat.albedo_color = Color(0.55, 0.55, 0.5)
	elif VendorCosmetics.is_unlocked(kind, sel):
		line = "Owned"
		act = "Ring to WEAR"
		_bell_mat.albedo_color = Color(0.5, 0.9, 0.5)
	elif lock != "":
		line = "Needs %s" % lock
		act = "Bobbin won't sell yet"
		_bell_mat.albedo_color = Color(0.8, 0.3, 0.25)
	else:
		line = VendorCosmetics.cost_text(kind, sel)
		act = "Ring to BUY + WEAR"
		_bell_mat.albedo_color = Color(1.0, 0.8, 0.35)
	var txt := "%s %s\n%s" % [nm, KIND_LABELS[kind].trim_suffix("S"), line]
	if act != "":
		txt += "\n" + act
	card.text = txt
	var board: Vector2 = card.get_meta("sign_board")
	card.font_size = SignKit.fit_size(txt, board.x * SignKit.MARGIN, board.y * SignKit.MARGIN, 40, card.pixel_size)
	if bell_click:
		bell_click.tooltip = (act if act != "" else line) + "  [Enter]"


# ------------------------------------------------------------------- flow
func set_kind(k: String) -> void:
	if not VendorCosmetics.KINDS.has(k):
		return
	kind = k
	sel = worn(kind)
	_fill_rack()
	_dress()
	if is_mine():
		hub.set_hint(_hint())


## Puts option i on the big pilot (no payment).
func try_on(i: int) -> void:
	if i < 0 or i >= VendorCosmetics.option_count(kind):
		return
	sel = i
	_spin = 0.0
	_dress()
	keeper_act("nod", 0.6)
	var nm := item_name(kind, i)
	if not fitted(kind, i):
		say("The %s? Not cut for your new fit yet, %s. Soon." % [nm, callsign()], 3.0)
	elif i == worn(kind):
		say("That's what you've got on, %s." % callsign(), 2.0)
	elif VendorCosmetics.rank_lock(kind, i) != "":
		say("The %s? Gorgeous. For pilots of %s, darling." % [nm, VendorCosmetics.rank_lock(kind, i)], 3.0)
	else:
		say(String(["Ooh, the %s. Turn around.", "%s suits you. Mostly.", "Now THAT is a %s."][i % 3]) % nm, 2.5)


func step(d: int) -> void:
	var n := VendorCosmetics.option_count(kind)
	try_on(posmod(sel + d, n))


func step_kind(d: int) -> void:
	var i := VendorCosmetics.KINDS.find(kind)
	set_kind(VendorCosmetics.KINDS[posmod(i + d, VendorCosmetics.KINDS.size())])


## Rings the bell: wears the option on the turntable, buying it first if
## needed. Returns true if the pilot's look changed.
func confirm() -> bool:
	_ring()
	var nm := item_name(kind, sel)
	if not fitted(kind, sel):
		say("Bobbin hasn't cut the %s for your new fit yet. Nothing sold, %s." % [nm, callsign()], 3.0)
		return false
	if sel == worn(kind):
		say("You're already wearing it, %s." % callsign(), 2.0)
		return false
	var lock := VendorCosmetics.rank_lock(kind, sel)
	if not VendorCosmetics.is_unlocked(kind, sel):
		if lock != "":
			say("Bobbin saves that one for pilots of %s. You are %s." % [lock, FameRank.rank_name()], 3.5)
			return false
		var price := int(VendorCosmetics.cost(kind, sel).get("credits", 0))
		if not VendorCosmetics.buy(kind, sel):
			say("That's %s, %s. Come back flush." % [VendorCosmetics.cost_text(kind, sel), callsign()], 3.0)
			return false
		if price > 0:
			HubFX.float_text(self, _bell.position + Vector3(0, 0.3, 0), "-%d CR" % price, HubUI.ACCENT, 56)
	VendorCosmetics.apply(kind, sel)   # emits profile_changed -> rack refresh
	if hub and hub.pilot and hub.pilot.has_method("rebuild_model"):
		hub.pilot.rebuild_model()
	keeper_act("wave", 1.0)
	say(String(["Fabulous. The %s is yours, %s.", "Wear the %s with pride, %s.", "The %s! You look expensive, %s."][randi() % 3]) % [nm, callsign()], 3.0)
	return true


func _ring() -> void:
	if _bell == null:
		return
	var tw := _bell.create_tween()
	tw.tween_property(_bell, "rotation:x", 0.35, 0.05)
	tw.tween_property(_bell, "rotation:x", -0.3, 0.08)
	tw.tween_property(_bell, "rotation:x", 0.0, 0.25).set_trans(Tween.TRANS_ELASTIC)
	HubFX.float_text(self, _bell.position + Vector3(0, 0.2, 0), "ding!", Color(1, 0.9, 0.6), 36, 0.15, 0.7)


func _on_profile_changed() -> void:
	if not is_inside_tree():
		return
	if not active:
		sel = worn(kind)
	_fill_rack()
	_dress()


func _process(delta: float) -> void:
	# Gentle sway so you see the fit from the side, back to the front.
	_spin += delta
	if turntable:
		turntable.rotation.y = sin(_spin * 0.7) * 0.55


# --------------------------------------------------------------- session
const CAM_FROM := Vector3(32.8, 1.78, -0.65)
const CAM_AT := Vector3(36.3, 1.1, -0.5)


func open() -> void:
	sel = worn(kind)
	_fill_rack()
	_dress()
	_walk_keeper(true)
	focus(Hub.view(CAM_FROM, CAM_AT), _hint())
	say(String(GREETING_LINES[randi() % GREETING_LINES.size()]) % callsign(), 3.5)


const GREETING_LINES := ["Up on the platform, %s. Let's see what we're working with.", "%s! Step up, darling. Try anything on.", "Mirror's polished, %s. Pick something."]


func _hint() -> String:
	return "Click a bust to try it on  [A/D]    Plaques: kind  [W/S]    Bell: wear / buy  [Enter]    [Esc] leave"


func handle_key(k: int) -> bool:
	match k:
		KEY_A, KEY_LEFT:
			step(-1)
		KEY_D, KEY_RIGHT:
			step(1)
		KEY_W, KEY_UP:
			step_kind(-1)
		KEY_S, KEY_DOWN:
			step_kind(1)
		KEY_1, KEY_2, KEY_3:
			set_kind(VendorCosmetics.KINDS[k - KEY_1])
		_:
			if is_confirm(k):
				confirm()
			else:
				return false
	return true


## Bobbin walks over to the platform while you're fitting (and back after).
func _walk_keeper(to_room: bool) -> void:
	if keeper.is_empty():
		return
	var root := keeper["root"] as Node3D
	var home: Vector3 = keeper["home"]
	if to_room == _keeper_moved:
		return
	_keeper_moved = to_room
	var tw := root.create_tween().set_parallel()
	tw.tween_property(root, "position", KEEPER_SPOT if to_room else home, 0.6).set_trans(Tween.TRANS_SINE)
	tw.tween_property(root, "rotation:y", PI / 2 + (0.6 if to_room else 0.0), 0.6)


func on_leave() -> void:
	_walk_keeper(false)
	sel = worn(kind)
	_dress()
