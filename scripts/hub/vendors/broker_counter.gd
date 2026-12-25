extends "res://scripts/hub/vendors/counter_base.gd"
## Gearhead's Salvage, in the world. Today's stock sits on the shelves behind
## the keeper as little part models with hanging price tags. Click one to
## put it on the counter (the keeper quotes it), then ring the BUY bell (or
## Enter) to pay: the part hops into the YOUR STASH crate and the parcel
## drone takes it home. Your spares are laid out on the SELL mat; click one,
## the keeper turns it over and makes an offer, and the cash register (or
## Enter) accepts. Junk and equipped parts wear a red tag saying why not.
## Gearhead's is the hub's one full-price buyer (design D2): the mat lays
## out every part COPY on its own (you pick which one goes, priced by
## VendorLogic.instance_price), plus your valuables (whole stack), finished
## collection sets (with the collector's bonus) and single collectibles.
## The garage Salvage Bay only fences remotely for a cut.

const PartModels := preload("res://scripts/hub/vendors/part_models.gd")
const ItemModels := preload("res://scripts/inventory/item_models.gd")
const A := preload("res://scripts/hub/vendors/vendor_art.gd")

const COUNTER_X := 32.3
const TOP_Y := 1.11
const SHELF_X := 34.45
const SHELF_Y: Array[float] = [1.2, 1.85]
const STOCK_Z: Array[float] = [-1.7, -0.95, -0.2]
const MAT_X: Array[float] = [32.02, 32.5]
const MAT_Z: Array[float] = [-1.62, -1.08, -0.54]
const MAT_Z_BACK: Array[float] = [-1.4, -0.86, -0.32]   # staggered so back-row tags show
const PER_PAGE := 6
const TRAY := Vector3(32.2, TOP_Y + 0.02, 0.3)
const HANDS := Vector3(32.85, 1.42, 0.55)
const BELL := Vector3(31.98, TOP_Y, 0.9)
const REGISTER := Vector3(32.5, TOP_Y, 1.22)
const CRATE := Vector3(32.15, TOP_Y, 1.68)

var date: String = ""   # "" = today (tests may pin a date)
var stock: Array = []        # VendorLogic.daily_stock entries
var stock_nodes: Array = []  # [{id, model, tag, click, home}]
var sell_nodes: Array = []   # [{key, kind, id, uid, model, tag, click, home, why}]
var sell_page: int = 0
var picked_buy: int = -1     # stock index sitting on the counter
var picked_sell: String = "" # mat entry key in the keeper's hands (part uid, "item:<id>" or "set:<id>")
var _sell_model: Node3D
var _spin: float = 0.0
var bell_click: HubClickable
var register_click: HubClickable
var prev_click: HubClickable
var next_click: HubClickable
var page_label: Label3D
var register_label: Label3D
var crate_label: Label3D
var _bell_dome: MeshInstance3D
var _drawer: MeshInstance3D
var _crate_root: Node3D
var _mat_root: Node3D
var _stock_root: Node3D
var _buyback_root: Node3D
var buyback_nodes: Array = []  # [{index, model, tag, click}]
const BUYBACK_Z: Array[float] = [0.62, 0.88, 1.14, 1.4, 1.66]
# C81 bulk sell: the BULK key strip over the mat sign.
var pick_mode: bool = false   # mat clicks tick copies into the bundle
var bundle: Array = []        # part uids ticked for one sale
var tier_cap_i: int = -1      # last TIER key press (index into BulkPick.tier_caps)
var bulk_armed: bool = false  # a warning was shown; the next register press sells
var sell_armed: bool = false  # C124: single-sale warning shown; the next register press sells
var bulk_keys: Dictionary = {}   # "pick"/"extras"/"tier"/"clear" -> {plate, label, click}


func build() -> void:
	bubble_h = 2.0
	_build_shelves()
	_build_counter_props()
	_mat_root = Node3D.new()
	add_child(_mat_root)
	_stock_root = Node3D.new()
	add_child(_stock_root)
	restock()
	refresh_mat()
	refresh_buyback()
	HubState.fame_rank_up.connect(_on_fame_rank_up)


# ---------------------------------------------------------------- building
func _build_shelves() -> void:
	var wood := A.wood(Color(0.55, 0.4, 0.27), 0.35, 1.6)
	var steel := A.metal(Color(0.45, 0.45, 0.48), 0.35)
	# Upright shelf unit behind the keeper: pegboard back, plank shelves on
	# steel brackets, a lamp strip under each shelf.
	A.bbox(self, Vector3(0.04, 1.75, 2.4), Vector3(SHELF_X + 0.3, 1.45, -0.95), A.pegboard(), 0.01)
	for z: float in [-2.12, 0.22]:
		A.bbox(self, Vector3(0.62, 1.75, 0.06), Vector3(SHELF_X, 1.45, z), A.wood(Color(0.4, 0.28, 0.18), 0.35, 1.6), 0.015)
	for lvl in SHELF_Y.size():
		var y := SHELF_Y[lvl]
		A.bbox(self, Vector3(0.6, 0.045, 2.3), Vector3(SHELF_X, y - 0.025, -0.95), wood, 0.012)
		A.mi(self, A.box_mesh(Vector3(0.012, 0.035, 2.3)), Vector3(SHELF_X - 0.305, y - 0.03, -0.95), A.metal(Color(0.75, 0.6, 0.3), 0.3))
		A.mi(self, A.box_mesh(Vector3(0.02, 0.012, 2.2)), Vector3(SHELF_X - 0.2, y - 0.055, -0.95), A.glow(Color(1.0, 0.85, 0.6), 1.6))
		for z: float in [-1.8, -0.95, -0.1]:
			A.rod(self, Vector3(SHELF_X + 0.28, y - 0.25, z), Vector3(SHELF_X - 0.2, y - 0.05, z), 0.01, steel)
	A.bbox(self, Vector3(0.62, 0.05, 2.4), Vector3(SHELF_X, 2.33, -0.95), A.wood(Color(0.4, 0.28, 0.18), 0.35, 1.6), 0.015)
	A.bbox(self, Vector3(0.04, 0.2, 1.6), Vector3(SHELF_X - 0.33, 2.47, -0.95), A.plain(Color(0.055, 0.055, 0.065), 0.95), 0.01)
	label(self, "TODAY'S SALVAGE", Vector3(SHELF_X - 0.36, 2.47, -0.95), HubUI.ACCENT, 40, 0.0032)
	# Clutter shelf on the right, behind the keeper: tins, a gearbox, a coil.
	A.bbox(self, Vector3(0.6, 0.05, 1.6), Vector3(SHELF_X, 1.55, 1.25), wood, 0.012)
	for z: float in [0.6, 1.9]:
		A.rod(self, Vector3(SHELF_X + 0.28, 1.3, z), Vector3(SHELF_X - 0.2, 1.52, z), 0.01, steel)
	# C40: the right-hand shelf holds what you sold today, ready to buy back.
	A.bbox(self, Vector3(0.04, 0.16, 1.3), Vector3(SHELF_X - 0.33, 1.93, 1.2), A.painted(Color(0.1, 0.1, 0.12), 0.4), 0.01)
	label(self, "SOLD TODAY: BUY BACK", Vector3(SHELF_X - 0.36, 1.93, 1.2), HubUI.CYAN, 30, 0.0026)
	_buyback_root = Node3D.new()
	add_child(_buyback_root)
	A.mi(self, A.torus_mesh(0.05, 0.08), Vector3(SHELF_X, 1.6, 1.85), A.metal(Color(0.8, 0.45, 0.25), 0.35)).rotation.x = PI / 2
	A.crate(self, Vector3(SHELF_X + 0.05, 0, 1.6), Vector3(0.45, 0.4, 0.45), Color(0.8, 0.62, 0.42), "BOLTS", 0.0)
	# Warm work lamp over the shelves (shadowless).
	var lamp := Hub.light(self, Vector3(33.6, 2.6, -0.8), Color(1.0, 0.82, 0.6), 1.4, 3.2)
	lamp.shadow_enabled = false


func _build_counter_props() -> void:
	# Rubber sell mat with a printed grid, sign board and page arrows.
	A.bbox(self, Vector3(0.84, 0.014, 1.62), Vector3(32.26, TOP_Y + 0.007, -1.08), A.sell_mat(), 0.004)
	var sign_y := TOP_Y + 0.33
	A.bbox(self, Vector3(0.035, 0.27, 1.52), Vector3(32.72, sign_y, -1.08), A.painted(Color(0.08, 0.08, 0.09), 0.4), 0.008)
	for z: float in [-1.7, -0.46]:
		A.rod(self, Vector3(32.73, TOP_Y, z), Vector3(32.73, sign_y - 0.13, z), 0.008, A.metal(Color(0.5, 0.5, 0.52), 0.35))
	label(self, "SELL YOUR SPARES", Vector3(32.70, sign_y + 0.06, -1.08), HubUI.GOOD, 30)
	page_label = label(self, "", Vector3(32.70, sign_y - 0.06, -1.08), HubUI.DIM, 22)
	var pv := A.bbox(self, Vector3(0.05, 0.12, 0.12), Vector3(32.70, sign_y, -1.72), A.plain(HubUI.GOOD.darkened(0.3), 0.4), 0.015)
	prev_click = HubClickable.make(self, Vector3(0.15, 0.22, 0.2), pv.position, "Previous page  [Left]", func(_b: int, _p: Vector3) -> void: page(-1))
	prev_click.highlight = pv
	label(self, "<", pv.position + Vector3(-0.03, 0, 0), Color(0.9, 1, 0.9), 40)
	var nx := A.bbox(self, Vector3(0.05, 0.12, 0.12), Vector3(32.70, sign_y, -0.44), A.plain(HubUI.GOOD.darkened(0.3), 0.4), 0.015)
	next_click = HubClickable.make(self, Vector3(0.15, 0.22, 0.2), nx.position, "Next page  [Right]", func(_b: int, _p: Vector3) -> void: page(1))
	next_click.highlight = nx
	label(self, ">", nx.position + Vector3(-0.03, 0, 0), Color(0.9, 1, 0.9), 40)
	_build_bulk_keys(sign_y)

	# Brushed-steel inspection tray with a raised rim.
	A.bbox(self, Vector3(0.5, 0.012, 0.5), Vector3(TRAY.x, TOP_Y + 0.006, TRAY.z), A.metal(Color(0.6, 0.6, 0.62), 0.3), 0.004)
	for s: float in [-1.0, 1.0]:
		A.bbox(self, Vector3(0.5, 0.025, 0.012), Vector3(TRAY.x, TOP_Y + 0.02, TRAY.z + s * 0.245), A.metal(Color(0.7, 0.7, 0.72), 0.25), 0.004)
		A.bbox(self, Vector3(0.012, 0.025, 0.5), Vector3(TRAY.x + s * 0.245, TOP_Y + 0.02, TRAY.z), A.metal(Color(0.7, 0.7, 0.72), 0.25), 0.004)

	# BUY bell: brass dome on a lacquered base, chrome plunger.
	A.cyl(self, 0.095, 0.025, BELL + Vector3(0, 0.0125, 0), A.wood(Color(0.25, 0.12, 0.08), 0.9), Vector3.ZERO, 24)
	A.mi(self, A.torus_mesh(0.088, 0.097), BELL + Vector3(0, 0.025, 0), A.brass())
	_bell_dome = A.sphere(self, 0.07, BELL + Vector3(0, 0.04, 0), A.brass())
	_bell_dome.scale = Vector3(1, 0.75, 1)
	A.cyl(self, 0.006, 0.03, BELL + Vector3(0, 0.1, 0), A.chrome(), Vector3.ZERO, 8)
	A.sphere(self, 0.016, BELL + Vector3(0, 0.12, 0), A.chrome())
	# Its card stands in front of the bell, not across it.
	var card := Vector3(0.012, 0.05, 0.13)
	var card_at := BELL + Vector3(-0.128, card.y / 2, 0)
	A.bbox(self, card, card_at, A.painted(Color(0.09, 0.07, 0.06), 0.7), 0.004)
	SignKit.on_board(self, Transform3D(Basis(Vector3.UP, -PI / 2), card_at), Vector2(card.z, card.y), card.x, "BUY", {"font_size": 40, "pixel": 0.0012, "color": HubUI.ACCENT, "outline": 4})
	bell_click = HubClickable.make(self, Vector3(0.2, 0.2, 0.2), BELL + Vector3(0, 0.06, 0), "Ring to BUY the part on the counter  [Enter]", func(_b: int, _p: Vector3) -> void: confirm_buy())
	bell_click.highlight = _bell_dome

	# Cash register: lacquered body, chrome key rows, angled readout, receipt
	# roll and a pop-out drawer.
	var body_m := A.painted(Color(0.42, 0.16, 0.1), 0.35)
	var reg := A.bbox(self, Vector3(0.34, 0.16, 0.32), REGISTER + Vector3(0, 0.1, 0), body_m, 0.02)
	var slope := A.bbox(self, Vector3(0.18, 0.05, 0.3), REGISTER + Vector3(-0.06, 0.19, 0), body_m, 0.012)
	slope.rotation.z = 0.35
	A.bbox(self, Vector3(0.12, 0.14, 0.28), REGISTER + Vector3(0.1, 0.25, 0), body_m, 0.015)
	var screen := A.bbox(self, Vector3(0.02, 0.07, 0.22), REGISTER + Vector3(0.035, 0.29, 0), A.plain(Color(0.02, 0.06, 0.03), 0.15), 0.004)
	screen.rotation.z = -0.25
	register_label = label(self, "", REGISTER + Vector3(0.02, 0.29, 0), HubUI.GOOD, 22)
	register_label.rotation.z = -0.25
	var keys: Array[Vector3] = []
	for i in 3:
		for j in 4:
			keys.append(REGISTER + Vector3(-0.12 + i * 0.035, 0.205 + i * 0.012, -0.09 + j * 0.06))
	var km := MultiMesh.new()
	km.transform_format = MultiMesh.TRANSFORM_3D
	km.mesh = A.cyl_mesh(0.012, 0.014, 0.016, 10)
	km.instance_count = keys.size()
	for i in keys.size():
		km.set_instance_transform(i, Transform3D(Basis(Vector3(0, 0, 1), 0.35), keys[i]))
	var kmi := MultiMeshInstance3D.new()
	kmi.multimesh = km
	kmi.material_override = A.plain(Color(0.92, 0.9, 0.85), 0.25)
	add_child(kmi)
	A.cyl(self, 0.03, 0.08, REGISTER + Vector3(0.12, 0.34, 0.08), A.plain(Color(0.95, 0.94, 0.9), 0.8), Vector3(PI / 2, 0, 0), 12)
	A.mi(self, A.box_mesh(Vector3(0.002, 0.08, 0.07)), REGISTER + Vector3(0.09, 0.36, 0.08), A.plain(Color(0.95, 0.94, 0.9), 0.8)).rotation.z = -0.4
	_drawer = A.bbox(self, Vector3(0.32, 0.05, 0.3), REGISTER + Vector3(0, 0.03, 0), A.painted(Color(0.3, 0.12, 0.08), 0.4), 0.01)
	A.mi(_drawer, A.box_mesh(Vector3(0.015, 0.012, 0.08)), Vector3(-0.165, 0, 0), A.chrome())
	label(self, "SELL", REGISTER + Vector3(-0.175, 0.11, 0), HubUI.GOOD, 26)
	register_click = HubClickable.make(self, Vector3(0.38, 0.38, 0.34), REGISTER + Vector3(0, 0.17, 0), "Cash register: accept the offer  [Enter]", func(_b: int, _p: Vector3) -> void: confirm_sell())
	register_click.highlight = reg

	# YOUR STASH crate: slatted planks, corner battens, stencil.
	_crate_root = Node3D.new()
	_crate_root.position = CRATE
	add_child(_crate_root)
	var cm := A.crate_mat(Color(0.85, 0.66, 0.45))
	var cd := A.crate_mat(Color(0.62, 0.46, 0.3))
	A.mi(_crate_root, A.box_mesh(Vector3(0.4, 0.02, 0.4)), Vector3(0, 0.01, 0), cd)
	for s: float in [-1.0, 1.0]:
		A.mi(_crate_root, A.box_mesh(Vector3(0.02, 0.24, 0.4)), Vector3(s * 0.19, 0.12, 0), cm)
		A.mi(_crate_root, A.box_mesh(Vector3(0.4, 0.24, 0.02)), Vector3(0, 0.12, s * 0.19), cm)
		for t2: float in [-1.0, 1.0]:
			A.mi(_crate_root, A.box_mesh(Vector3(0.03, 0.25, 0.03)), Vector3(s * 0.195, 0.125, t2 * 0.195), cd)
	var st := label(_crate_root, "YOUR STASH", Vector3(-0.205, 0.16, 0), Color(0.15, 0.1, 0.06, 0.9), 30)
	st.outline_size = 0
	A.fit(st, Vector2(0.33, 0.08))
	crate_label = label(_crate_root, "", Vector3(-0.205, 0.07, 0), Color(0.15, 0.1, 0.06, 0.9), 22)
	crate_label.outline_size = 0
	_refresh_crate()


## C81: a strip of four chunky keys bolted above the SELL sign: PICK SEVERAL
## (mat clicks tick copies), EXTRAS (every copy but your best of each part),
## UP TO <tier> (every spare at or below a tier; press again for the next
## tier) and CLEAR. The register then shows the bundle total.
func _build_bulk_keys(sign_y: float) -> void:
	var by := sign_y + 0.245
	var steel := A.metal(Color(0.5, 0.5, 0.52), 0.35)
	A.bbox(self, Vector3(0.04, 0.2, 1.56), Vector3(32.74, by, -1.08), A.painted(Color(0.11, 0.1, 0.09), 0.5), 0.01)
	for z: float in [-1.7, -0.46]:
		A.rod(self, Vector3(32.75, sign_y + 0.13, z), Vector3(32.75, by - 0.1, z), 0.008, steel)
	# Hazard edge along the top and a little stencil on the left end.
	A.bbox(self, Vector3(0.042, 0.018, 1.56), Vector3(32.738, by + 0.1, -1.08), A.plain(Color(0.95, 0.72, 0.15), 0.5), 0.003)
	var keys := [
		["pick", "PICK\nSEVERAL", Color(0.85, 0.6, 0.15), "Pick several: clicks on the mat tick copies into one sale"],
		["extras", "SELL\nEXTRAS", Color(0.25, 0.5, 0.3), "Tick every extra copy: keeps your best copy of each part, and anything fitted, locked or in a stored build"],
		["tier", "", Color(0.25, 0.4, 0.6), ""],
		["clear", "CLEAR", Color(0.5, 0.18, 0.14), "Untick everything"],
	]
	for i in keys.size():
		var k: Array = keys[i]
		var z := -1.08 + (i - 1.5) * 0.375
		var plate := A.bbox(self, Vector3(0.035, 0.14, 0.34), Vector3(32.71, by - 0.005, z), A.painted(k[2], 0.45), 0.012)
		# Chrome screw heads in the plate corners.
		for sz: float in [-0.145, 0.145]:
			A.cyl(self, 0.008, 0.006, Vector3(32.69, by + 0.045, z + sz), A.chrome(), Vector3(0, 0, PI / 2), 8)
		var l := label(self, String(k[1]), Vector3(32.688, by - 0.005, z), Color(1, 0.97, 0.9), 19)
		var key := String(k[0])
		var c := HubClickable.make(self, Vector3(0.1, 0.18, 0.36), Vector3(32.7, by, z), String(k[3]), func(_b: int, _p: Vector3) -> void: bulk_key(key))
		c.highlight = plate
		bulk_keys[key] = {"plate": plate, "label": l, "click": c, "color": k[2]}
	_refresh_bulk_keys()


## Labels and lamps on the BULK keys follow the current mode.
func _refresh_bulk_keys() -> void:
	if bulk_keys.is_empty():
		return
	var caps := BulkPick.tier_caps()
	var nxt := caps[(tier_cap_i + 1) % caps.size()]
	var t: Dictionary = bulk_keys["tier"]
	(t["label"] as Label3D).text = "UP TO\n%s" % PartDB.TIER_NAMES[nxt].to_upper()
	(t["click"] as HubClickable).tooltip = "Tick every spare copy at or below %s tier (press again for the next tier)" % PartDB.TIER_NAMES[nxt]
	var p: Dictionary = bulk_keys["pick"]
	(p["plate"] as MeshInstance3D).material_override = A.glow(Color(1.0, 0.72, 0.2), 1.4) if pick_mode else null
	(p["label"] as Label3D).text = "PICKING\n%d" % bundle.size() if pick_mode else "PICK\nSEVERAL"
	(bulk_keys["clear"]["click"] as HubClickable).enabled = not bundle.is_empty()


## Presses a BULK key ("pick", "extras", "tier", "clear").
func bulk_key(key: String) -> void:
	_return_sell()
	_return_buy()
	bulk_armed = false
	match key:
		"pick":
			pick_mode = not pick_mode
			if not pick_mode:
				bundle.clear()
				say("Back to one at a time, then.", 2.5)
			else:
				say("Pick away, %s. Click the copies you want gone, then hit the register." % callsign(), 4.0)
		"extras":
			pick_mode = true
			bundle = BulkPick.extras(VendorLogic.bulk_ok)
			_quote_bundle("Every extra copy, your best of each stays home")
		"tier":
			pick_mode = true
			var caps := BulkPick.tier_caps()
			tier_cap_i = (tier_cap_i + 1) % caps.size()
			bundle = BulkPick.at_or_below(caps[tier_cap_i], VendorLogic.bulk_ok)
			_quote_bundle("Everything %s and below" % PartDB.TIER_NAMES[caps[tier_cap_i]])
		"clear":
			bundle.clear()
			say("Cleared. Nothing picked.", 2.0)
	refresh_mat()
	_refresh_register()
	hub.set_hint(_hint())


func bundle_total() -> int:
	return BulkPick.total(bundle, VendorLogic.instance_price)


func _quote_bundle(what: String) -> void:
	if bundle.is_empty():
		say("%s? Nothing like that on your mat, %s." % [what, callsign()], 3.0)
		return
	keeper_act("inspect", 1.5)
	say("%s: %d parts, %d Credits all in. Hit the register to seal it." % [what, bundle.size(), bundle_total()], 5.0)


## Ticks or unticks one copy in the bundle (pick mode).
func toggle_pick(uid: String) -> void:
	bulk_armed = false
	if bundle.has(uid):
		bundle.erase(uid)
	else:
		bundle.append(uid)
	refresh_mat()
	_refresh_register()
	if not bundle.is_empty():
		say("%d picked, %d Credits." % [bundle.size(), bundle_total()], 2.5)
	hub.set_hint(_hint())


func _refresh_register() -> void:
	if register_label == null:
		return
	if picked_sell != "":
		return
	register_label.text = ("+%d" % bundle_total()) if not bundle.is_empty() else ""
	_refresh_bulk_keys()


## Sells the whole bundle. A bundle holding a stored-build part, a
## Legendary-or-better copy or your last good copy of a part asks first:
## the keeper names it and the next register press sells.
func confirm_bulk() -> bool:
	if picked_buy >= 0:
		# A shelf part is on the counter: the register shows its price, not
		# the bundle's, so it must not sell the bundle.
		return false
	bundle = bundle.filter(func(u: Variant) -> bool: return VendorLogic.sell_block_reason_uid(String(u)) == "")
	if bundle.is_empty():
		_refresh_register()
		say("Nothing picked, %s." % callsign(), 2.5)
		return false
	var total := bundle_total()
	var w := BulkPick.warnings(bundle)
	if not w.is_empty() and not bulk_armed:
		bulk_armed = true
		keeper_act("inspect", 1.5)
		register_label.text = "SURE?"
		say("Hold on, %s: %s. Hit the register again if you mean it." % [callsign(), BulkPick.warning_line(w)], 6.0)
		return false
	var flying: Array = []
	for sn in sell_nodes:
		if bundle.has(String(sn.get("uid", ""))) and sn["model"] and is_instance_valid(sn["model"]):
			flying.append(sn["model"])
			sn["model"] = null
	var r := VendorLogic.sell_many(bundle)
	var n := (r["sold"] as Array).size()
	bundle.clear()
	bulk_armed = false
	for m: Node3D in flying:
		m.reparent(self)
		var tw := m.create_tween()
		tw.tween_interval(randf() * 0.3)
		tw.tween_property(m, "position", Vector3(33.2, 0.4, 0.2), 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_callback(m.queue_free)
	_pop_drawer()
	HubFX.float_text(self, REGISTER + Vector3(0, 0.45, 0), "+%d CR" % int(r["credits"]), HubUI.GOOD, 64)
	keeper_act("nod", 0.8)
	say("%d parts, %d Credits. Pleasure doing bulk, %s." % [n, int(r["credits"]), callsign()], 4.0)
	refresh_mat()
	_refresh_register()
	for k in stock_nodes.size():
		_refresh_stock_tag(k)
	_refresh_crate()
	refresh_buyback()
	hub.set_hint(_hint())
	return n > 0


# ------------------------------------------------------------------ stock
## Lays today's stock out on the shelves. Sold-out slots stay empty.
func restock() -> void:
	for c in _stock_root.get_children():
		c.queue_free()
	stock_nodes.clear()
	picked_buy = -1
	stock = VendorLogic.daily_stock(date)
	for k in stock.size():
		var e: Dictionary = stock[k]
		var id := String(e["id"])
		var home := Vector3(SHELF_X - 0.05, SHELF_Y[k / 3], STOCK_Z[k % 3])
		var n := {"id": id, "home": home, "model": null}
		var tag_box := A.tag(_stock_root, Vector3(SHELF_X - 0.31, SHELF_Y[k / 3] - 0.04, home.z), Vector2(0.2, 0.12), Color(0.97, 0.93, 0.8), 0.05)
		tag_box.rotation.x = [0.06, -0.05, 0.03][k % 3]
		n["tag_box"] = tag_box
		n["tag"] = label(tag_box, "", Vector3(-0.006, -0.11, 0), Color(0.1, 0.08, 0.05), 22)
		(n["tag"] as Label3D).outline_size = 0
		n["coin"] = Currency.sprite3d(n["tag"], "credits", Vector3.ZERO, 0.0011)  # C26: the price's currency
		var c := HubClickable.make(_stock_root, Vector3(0.5, 0.5, 0.62), home + Vector3(0, 0.2, 0), "", _on_stock_click.bind(k))
		n["click"] = c
		stock_nodes.append(n)
		if VendorLogic.stock_left(id, date) > 0:
			_spawn_stock_model(k, false)
		_refresh_stock_tag(k)


## A new Fame rank can unlock shelf stock: redo the price tags in place.
func _on_fame_rank_up(_rank: int) -> void:
	refresh_prices()


## C101: a flash sale started or ended (HubEvents): redo the price tags.
func refresh_prices() -> void:
	for k in stock_nodes.size():
		_refresh_stock_tag(k)


func _spawn_stock_model(k: int, drop: bool) -> void:
	var n: Dictionary = stock_nodes[k]
	var m := PartModels.build(_stock_root, String(n["id"]), 0.48)
	m.position = n["home"]
	m.rotation.y = 0.5
	n["model"] = m
	(n["click"] as HubClickable).highlight = _first_mesh(m)
	if drop:
		var target: Vector3 = n["home"]
		m.position = target + Vector3(0, 0.4, 0)
		m.create_tween().tween_property(m, "position", target, 0.3).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)


func _first_mesh(n: Node) -> MeshInstance3D:
	for c in n.get_children():
		if c is MeshInstance3D:
			return c
		var deeper := _first_mesh(c)
		if deeper:
			return deeper
	return null


## The bundled 3D label font has U+2022. The larger U+25CF used in
## tooltips needs an OS fallback that may be missing on Windows.
static func shelf_pips(tier: int) -> String:
	return "•".repeat(A11y.pip_count(tier))


func _refresh_stock_tag(k: int) -> void:
	var n: Dictionary = stock_nodes[k]
	var id := String(n["id"])
	var left := VendorLogic.stock_left(id, date)
	var price := VendorLogic.shelf_price(id)
	var off := HubEvents.gearhead_off(id)
	var tag := n["tag"] as Label3D
	var c := n["click"] as HubClickable
	var coin := n["coin"] as Sprite3D
	coin.visible = false
	tag.outline_size = 0
	_tint_tag_card(n, null)
	if left <= 0:
		tag.text = "SOLD\nOUT"
		tag.modulate = Color(0.7, 0.1, 0.1)
		c.enabled = false
		c.tooltip = ""
		return
	var tier := int(PartDB.get_part(id).get("tier", 0))
	var rank_why := FameRank.gearhead_block(tier)
	if rank_why != "":
		# Fame-locked top stock (D6): on the shelf, but the tag names the rank.
		var need := FameRank.rank_for_tier(tier)
		tag.text = "%s\nRANK\n%s" % [FameRank.rank_name(need).to_upper(), shelf_pips(tier)]  # C55 pips
		tag.modulate = FameRank.color(need).darkened(0.7)
		c.enabled = true
		c.tooltip = "%s\n%s\n%d Credits   RESERVED FOR %s RANK\nYou are %s. Earn Fame in the Ring and on contracts,\nor build a home Robot Assembly that fits tier %d." % [
			PartDB.part_name(id).to_upper() + "   " + A11y.tier_tag(tier), PartDB.describe(id), price, FameRank.rank_name(need).to_upper(), FameRank.progress_text(), tier]
		return
	# Tier lock (D4): the shelf tag says which assembly mark it needs.
	var t := int(PartDB.get_part(id).get("tier", 0))
	var lock := HomeBase.tier_lock_label(t)
	# The coin icon stands in for "CR" right after the price (C26).
	tag.text = "%d\n%s x%d" % [price, shelf_pips(t), left] + ("\nNEEDS %s" % HomeBase.tier_lock_badge(t) if lock != "" else "")
	# TIERS-10: a locked part's tag turns red with white text, so "NEEDS Mk II"
	# reads from the shop door instead of dark red on cream.
	tag.modulate = Color(1.0, 0.97, 0.92) if lock != "" else Color(0.1, 0.08, 0.05)
	tag.outline_size = 6 if lock != "" else 0
	_tint_tag_card(n, Color(0.62, 0.08, 0.06) if lock != "" else null)
	if off > 0.0:  # C101 flash sale: red sale line under the price
		tag.text += "\nSALE -%d%%" % int(round(off * 100.0))
		if lock == "":
			tag.modulate = Color(0.75, 0.12, 0.05)
	coin.visible = true
	Currency.pin_to_label(coin, tag, str(price))
	c.enabled = true
	c.tooltip = "%s\n%s\n%d Credits   %d in stock   (you own %d)\n%s%sClick to put it on the counter\n%s" % [
		PartDB.part_name(id).to_upper() + "   " + A11y.tier_tag(t), PartDB.describe(id), price, left, GameState.owned(id),
		("FLASH SALE: %d%% off (was %d), %s left\n" % [int(round(off * 100.0)), VendorLogic.buy_price(id), HubEvents.mmss(HubEvents.secs_left(HubEvents.live("gearhead_sale")))]) if off > 0.0 else "",
		("LOCKED: %s. You can't fit it yet.\n" % lock) if lock != "" else "", Currency.tip("credits")]


## Paints a shelf tag's card (`col` null = back to plain cream).
func _tint_tag_card(n: Dictionary, col: Variant) -> void:
	var card := (n.get("tag_box") as Node3D).get_node_or_null("Card") as MeshInstance3D if n.get("tag_box") is Node3D else null
	if card == null:
		return
	if not card.has_meta("base_y"):
		card.set_meta("base_y", card.position.y)
	var base_y := float(card.get_meta("base_y"))
	if col == null:
		card.material_override = null
		card.scale = Vector3.ONE
		card.position.y = base_y
		return
	# Taller and a little wider, reaching down to hold the third (NEEDS) line.
	card.scale = Vector3(1.0, 1.9, 1.35)
	card.position.y = base_y - 0.018
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.8
	m.set_meta("no_auto_surface", true)
	card.material_override = m


func _on_stock_click(_b: int, _p: Vector3, k: int) -> void:
	pick_stock(k)


## Takes stock item k off the shelf onto the counter tray (or puts it back).
func pick_stock(k: int) -> void:
	if k < 0 or k >= stock_nodes.size():
		return
	var n: Dictionary = stock_nodes[k]
	if n["model"] == null:
		return
	if picked_buy == k:
		_return_buy()
		say("Changed your mind? It'll be here. Probably.", 2.5)
		return
	_return_buy()
	_return_sell()
	if not bundle.is_empty():
		# Buying drops any armed bundle, so the register can't sell it.
		bundle.clear()
		bulk_armed = false
		refresh_mat()
		_refresh_bulk_keys()
	picked_buy = k
	var m := n["model"] as Node3D
	hop(m, TRAY, 0.5, 0.35)
	m.create_tween().tween_property(m, "rotation:y", 0.9, 0.5)
	keeper_act("reach", 0.8)
	var id := String(n["id"])
	var price := VendorLogic.shelf_price(id)
	register_label.text = "-%d" % price
	var lock := lock_warning(id)
	register_label.modulate = Color(1.6, 0.35, 0.3) if lock != "" else Color.WHITE
	var rank_why := FameRank.gearhead_block(int(PartDB.get_part(id).get("tier", 0)))
	if rank_why != "":
		var need := FameRank.rank_for_tier(int(PartDB.get_part(id).get("tier", 0)))
		say("Easy, %s. The %s is for %ss and up. Make a name for yourself first." % [callsign(), PartDB.part_name(id), FameRank.rank_name(need)], 5.0)
	elif lock != "":
		# Warn before the sale: the pilot's assembly can't fit this yet.
		register_label.text = "LOCKED"
		say(lock, 6.0)
	elif HubState.can_afford("credits", price) and HubEvents.gearhead_off(id) > 0.0:
		say("Flash sale, %s! %s for %d Credits, %d%% off while the clock runs." % [callsign(), PartDB.part_name(id), price, int(round(HubEvents.gearhead_off(id) * 100.0))], 5.0)
	elif HubState.can_afford("credits", price):
		var lines := ["%s. %d Credits, and that's me being generous.", "Good eye. %s, %d Credits flat.", "%s? %d Credits. No haggling, I've got a stall to run."]
		say(String(lines[k % lines.size()]) % [PartDB.part_name(id), price], 5.0)
	else:
		say("That %s is %d Credits, %s. You've got %d. Do the maths." % [PartDB.part_name(id), price, callsign(), HubState.credits], 5.0)
	hub.set_hint(_hint())


## Gearhead's warning when a part on the counter is above the pilot's
## assembly tier, or "" if it fits.
func lock_warning(id: String) -> String:
	var t := int(PartDB.get_part(id).get("tier", 0))
	if not HomeBase.is_tier_locked(t):
		return ""
	var tail := "Ring the bell if you still want it, %d Credits." % VendorLogic.shelf_price(id)
	if HomeBase.can_jury_rig(t):
		tail = "You could jury-rig it, but the affixes won't work. " + tail
	return "Heads up, %s: that %s needs Assembly %s (pilot Lv%d). Your rig can't fit it yet. %s" % [
		callsign(), PartDB.part_name(id), HomeBase.tier_lock_badge(t), int(HomeBase.tier_lock(t).get("level", 0)), tail]


func _return_buy() -> void:
	if picked_buy < 0:
		return
	var n: Dictionary = stock_nodes[picked_buy]
	picked_buy = -1
	register_label.text = ""
	var m := n["model"] as Node3D
	if m and is_instance_valid(m):
		hop(m, n["home"], 0.4, 0.3)
		m.create_tween().tween_property(m, "rotation:y", 0.5, 0.4)


## Pays for the part on the counter. Returns true if bought.
func confirm_buy() -> bool:
	if picked_buy < 0:
		say("Pick something off the shelf first, %s." % callsign(), 2.5)
		return false
	var k := picked_buy
	var n: Dictionary = stock_nodes[k]
	var id := String(n["id"])
	var why := VendorLogic.buy_block_reason(id, date)
	var paid := VendorLogic.shelf_price(id)
	_ring_bell()
	if why != "" or not VendorLogic.buy_part(id, date):
		if why.begins_with("Needs Fame rank"):
			say("%s, %s. Rules are rules." % [why, callsign()], 3.0)
		else:
			say("Not enough Credits, %s. Come back after a run." % callsign() if why != "Sold out" else "Sold out, sorry.", 3.0)
		return false
	picked_buy = -1
	register_label.text = ""
	HubFX.float_text(self, TRAY + Vector3(0, 0.35, 0), "-%d CR" % paid, HubUI.ACCENT, 64)
	var m := n["model"] as Node3D
	n["model"] = null
	(n["click"] as HubClickable).highlight = null
	var tw := hop(m, CRATE + Vector3(0, 0.12, 0), 0.55, 0.4)
	m.create_tween().tween_property(m, "scale", Vector3.ONE * 0.6, 0.55)
	tw.tween_callback(func() -> void:
		if is_instance_valid(m):
			m.queue_free()
		_bump_crate())
	if VendorLogic.stock_left(id, date) > 0:
		# Look the slot up again when the timer fires: a restock() in between
		# replaces stock_nodes, and the stale dictionary would double-spawn.
		var t := create_tween()
		t.tween_interval(0.6)
		t.tween_callback(func() -> void:
			if k < stock_nodes.size() and stock_nodes[k] == n and n["model"] == null:
				_spawn_stock_model(k, true))
	_refresh_stock_tag(k)
	_refresh_crate()
	refresh_mat()
	keeper_act("nod", 0.8)
	say("Pleasure doing business, %s. The drone will run it to your base." % callsign(), 4.0)
	if v.has_method("drone_deliver"):
		v.drone_deliver()
	hub.set_hint(_hint())
	return true


func _ring_bell() -> void:
	if _bell_dome == null:
		return
	var tw := _bell_dome.create_tween()
	tw.tween_property(_bell_dome, "scale", Vector3(1.15, 0.6, 1.15), 0.06)
	tw.tween_property(_bell_dome, "scale", Vector3(1, 0.75, 1), 0.2).set_trans(Tween.TRANS_ELASTIC)
	HubFX.float_text(self, BELL + Vector3(0, 0.2, 0), "DING", Color(1, 0.9, 0.5), 40, 0.15, 0.7)


func _bump_crate() -> void:
	if _crate_root == null:
		return
	var tw := _crate_root.create_tween()
	tw.tween_property(_crate_root, "scale", Vector3(1.1, 0.9, 1.1), 0.08)
	tw.tween_property(_crate_root, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_ELASTIC)


func _refresh_crate() -> void:
	if crate_label:
		crate_label.text = "%d parts" % GameState.inventory.size()


# ------------------------------------------------------------------- sell
## Everything Gearhead's would buy from you, in mat order: valuables (whole
## stack), finished collection sets, sellable part copies, single
## collectibles, then fitted / junk copies (red tags).
## Each entry: {key, kind: "part"|"item"|"set", id, uid, n}.
static func mat_entries() -> Array:
	var vals: Array = []
	var colls: Array = []
	for id in LootVault.items:
		var sid := String(id)
		var n := LootVault.item_count(sid)
		if n <= 0 or Loot.item_sell_value(sid) <= 0:
			continue
		match String(Loot.item_info(sid).get("type", "")):
			"valuable":
				vals.append({"key": "item:" + sid, "kind": "item", "id": sid, "uid": "", "n": n})
			"collectible":
				colls.append({"key": "item:" + sid, "kind": "item", "id": sid, "uid": "", "n": 1})
	vals.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return Loot.item_sell_value(String(a["id"])) * int(a["n"]) > Loot.item_sell_value(String(b["id"])) * int(b["n"]))
	colls.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return Loot.item_sell_value(String(a["id"])) > Loot.item_sell_value(String(b["id"])))
	var sets: Array = []
	var all_sets: Dictionary = Loot.section("collection_sets")
	for set_id in all_sets:
		if bool(LootVault.set_progress(String(set_id))["complete"]):
			var first := String((all_sets[set_id].get("items", [""]) as Array)[0])
			sets.append({"key": "set:" + String(set_id), "kind": "set", "id": first, "uid": "", "set": String(set_id), "n": 1})
	var parts_ok: Array = []
	var parts_no: Array = []
	for c in VendorLogic.stash_copies():
		var e := {"key": String(c["uid"]), "kind": "part", "id": String(c["id"]), "uid": String(c["uid"]), "n": 1}
		(parts_ok if VendorLogic.sell_block_reason_uid(String(c["uid"])) == "" else parts_no).append(e)
	return vals + sets + parts_ok + colls + parts_no


## C124: the mat split into pages. Everything Gearhead's buys comes first,
## PER_PAGE to a page; fitted / locked / junk copies (red tags) never share
## a page with sellable stock, they start their own page(s) at the back.
## Returns [{entries: [...], held: bool}].
static func mat_pages() -> Array:
	var ok: Array = []
	var held: Array = []
	for e in mat_entries():
		(held if entry_block(e) != "" else ok).append(e)
	var pages: Array = []
	for h in 2:
		var list: Array = held if h == 1 else ok
		for i in range(0, list.size(), PER_PAGE):
			pages.append({"entries": list.slice(i, i + PER_PAGE), "held": h == 1})
	if pages.is_empty():
		pages.append({"entries": [], "held": false})
	return pages


## C124: the small marks under a part copy's price on its mat tag:
## "A2" = two affixes, "40%" = condition (worn copies only), "BAY 2" = it's
## bolted into the build saved in Robot Storage bay 2.
static func part_marks(inst: Dictionary) -> String:
	var out: Array[String] = []
	var afx := (inst.get("affixes", []) as Array).size()
	if afx > 0:
		out.append("A%d" % afx)
	var cond := clampf(float(inst.get("condition", 1.0)), 0.0, 1.0)
	if cond < 0.995:
		out.append("%d%%" % int(round(cond * 100.0)))
	var bay := HomeRecycler.stored_in_bay(String(inst.get("uid", "")))
	if bay >= 0:
		out.append("BAY %d" % (bay + 1))
	return " ".join(out)


## C124: why the keeper should double-check a single sale, or "".
## Shared with the Salvage Bay fence: see VendorLogic.sale_warning.
static func sale_warning(e: Dictionary) -> String:
	return VendorLogic.sale_warning(e)


## C124 (SELL-13): the keeper's offer for one part copy names what sets its
## price: stars, refine, affixes and wear.
static func part_offer_line(inst: Dictionary, price: int) -> String:
	var id := String(inst.get("id", ""))
	var bits: Array[String] = []
	var stars := int(inst.get("stars", 0))
	if stars > 0:
		bits.append("%d-star copy, that's x%d" % [stars, stars + 1])
	var refine := int(inst.get("refine", 0))
	if refine > 0:
		bits.append("+%d refine, so it counts as %s" % [refine, PartDB.TIER_NAMES[Loot.effective_tier(inst)]])
	var afx := (inst.get("affixes", []) as Array).size()
	if afx > 0:
		var bonus := int(round(float(VendorLogic.data().get("affix_bonus", 0.15)) * 100.0 * afx))
		bits.append("%d affix%s on it, +%d%%" % [afx, "" if afx == 1 else "es", bonus])
	var cond := clampf(float(inst.get("condition", 1.0)), 0.0, 1.0)
	if cond < 0.995:
		bits.append("worn to %d%%, so I knock some off" % int(round(cond * 100.0)))
	elif bits.is_empty():
		return "%s, pristine and plain. %d Credits, straight off the board." % [PartDB.part_name(id), price]
	else:
		bits.append("not a scratch on it")
	return "%s: %s. %d Credits." % [PartDB.part_name(id), ", ".join(bits), price]


## Credits the keeper pays for a mat entry, and "" or why not.
static func entry_price(e: Dictionary) -> int:
	match String(e.get("kind", "")):
		"part":
			return VendorLogic.instance_price(GameState.get_instance(String(e["uid"])))
		"item":
			return LootVault.item_sale_price(String(e["id"]), int(e.get("n", 1)))
		"set":
			return LootVault.set_sale_price(String(e["set"]))
	return 0


static func entry_block(e: Dictionary) -> String:
	if String(e.get("kind", "")) == "part":
		return VendorLogic.sell_block_reason_uid(String(e["uid"]))
	return ""


static func entry_name(e: Dictionary) -> String:
	match String(e.get("kind", "")):
		"part":
			return PartDB.part_name(String(e["id"]))
		"set":
			return "the full %s" % String(Loot.section("collection_sets").get(String(e["set"]), {}).get("name", "set"))
	var n := int(e.get("n", 1))
	return ("%d x %s" % [n, Loot.item_name(String(e["id"]))]) if n > 1 else Loot.item_name(String(e["id"]))


## Lays your sellables out on the SELL mat (one entry per part copy).
func refresh_mat() -> void:
	for c in _mat_root.get_children():
		c.queue_free()
	sell_nodes.clear()
	var pages := mat_pages()
	sell_page = clampi(sell_page, 0, pages.size() - 1)
	var pg: Dictionary = pages[sell_page]
	var entries: Array = pg["entries"]
	page_label.text = "page %d / %d" % [sell_page + 1, pages.size()] if entries.size() > 0 else "(nothing to sell)"
	if bool(pg["held"]):
		page_label.text += "   KEPT: FITTED, LOCKED, JUNK"  # C124: red tags get their own page
	if not bundle.is_empty():
		page_label.text += "   %d picked" % bundle.size()
	prev_click.enabled = sell_page > 0
	next_click.enabled = sell_page < pages.size() - 1
	for i in entries.size():
		var e: Dictionary = entries[i]
		var kind := String(e["kind"])
		var id := String(e["id"])
		var home := Vector3(MAT_X[i / 3], TOP_Y + 0.012, (MAT_Z if i / 3 == 0 else MAT_Z_BACK)[i % 3])
		var m: Node3D
		if kind == "part":
			m = PartModels.build(_mat_root, id, 0.26)
		else:
			m = ItemModels.build(_mat_root, "item", id, 0.2)
		m.position = home + Vector3(0, 0.0 if kind == "part" else 0.07, 0)
		m.rotation.y = 0.5
		var why := entry_block(e)
		var price := entry_price(e)
		var tag_col := Color(0.1, 0.25, 0.1)
		var card_col := Color(0.96, 0.93, 0.82)
		if kind == "set":
			card_col = Color(1.0, 0.86, 0.45)
		elif kind == "item":
			card_col = Color(0.86, 0.93, 0.98)
		var tag_txt := "%d CR" % price
		var price_line := 0
		var inst: Dictionary = GameState.get_instance(String(e["uid"])) if kind == "part" else {}
		if kind == "set":
			tag_txt = "SET\n%d CR" % price
			price_line = 1
		elif kind == "item" and int(e["n"]) > 1:
			tag_txt += "  x%d" % int(e["n"])
		elif kind == "part":
			var marks := "*".repeat(int(inst.get("stars", 0))) + ("+%d" % int(inst["refine"]) if int(inst.get("refine", 0)) > 0 else "")
			if marks != "":
				tag_txt += " " + marks
			var marks2 := part_marks(inst)  # C124: affixes, wear, stored-build bay
			if marks2 != "":
				tag_txt += "\n" + marks2
		var warn := sale_warning(e) if why == "" else ""
		if why != "":
			tag_txt = PartModels.block_tag(why)
			card_col = Color(0.75, 0.12, 0.1)
			tag_col = Color(1, 0.95, 0.9)
		elif kind == "part" and bundle.has(String(e["uid"])):
			# C81: ticked for the bulk sale: amber card, raised on a glowing puck.
			tag_txt = "PICKED\n" + tag_txt
			price_line += 1
			card_col = Color(1.0, 0.72, 0.2)
			m.position.y += 0.03
			A.cyl(_mat_root, 0.1, 0.008, home + Vector3(0.02, 0.006, 0), A.glow(Color(1.0, 0.66, 0.18), 0.35), Vector3.ZERO, 20)
		elif warn != "":
			# C124: a stored-build part or the piece that breaks a set wears a
			# pale-blue "think twice" card.
			card_col = Color(0.72, 0.86, 1.0)
		var lines := tag_txt.count("\n") + 1
		var card_d := maxf(0.1, 0.046 * lines + 0.012)
		var card := A.bbox(_mat_root, Vector3(card_d, 0.006, 0.24), home + Vector3(-0.17, 0.004, 0), A.plain(card_col, 0.8), 0.002)
		card.rotation.y = 0.1
		if kind == "part" and why == "":
			_tag_studs(card, inst, card_d)
		var tag := label(_mat_root, tag_txt, home + Vector3(-0.17, 0.009, 0), tag_col, 26, 0.0019)
		tag.outline_size = 0
		tag.rotation = Vector3(-PI / 2, -PI / 2 + 0.1, 0)
		if why == "":  # C26: coin before the sale price
			Currency.pin_to_label(Currency.sprite3d(tag, "credits", Vector3.ZERO, 0.0011), tag, "", price_line)
		tag.rotation_order = EULER_ORDER_YXZ
		var tip := _entry_tip(e, price, why)
		var c := HubClickable.make(_mat_root, Vector3(0.4, 0.32, 0.46), home + Vector3(0, 0.12, 0), tip, _on_sell_click.bind(String(e["key"])))
		c.highlight = _first_mesh(m)
		if why != "":
			c.highlight_color = HubUI.BAD
		var node := e.duplicate()
		node.merge({"model": m, "tag": tag, "click": c, "home": m.position, "why": why})
		sell_nodes.append(node)


## C124: little hardware on a part copy's tag card: one glowing bead per
## affix along the edge and a rust smear when the copy is worn below 60%.
func _tag_studs(card: Node3D, inst: Dictionary, card_d: float) -> void:
	var afx := (inst.get("affixes", []) as Array).size()
	for k in mini(afx, 4):
		A.sphere(card, 0.009, Vector3(card_d * 0.5 - 0.012, 0.006, -0.1 + k * 0.022), A.glow(Color(0.35, 0.85, 1.0), 1.2))
	var cond := clampf(float(inst.get("condition", 1.0)), 0.0, 1.0)
	if cond < 0.6:
		var smear := A.mi(card, A.box_mesh(Vector3(card_d * 0.6, 0.002, 0.05)), Vector3(-card_d * 0.15, 0.004, 0.09), A.plain(Color(0.5, 0.27, 0.12), 0.95))
		smear.rotation.y = 0.5


func _entry_tip(e: Dictionary, price: int, why: String) -> String:
	var id := String(e["id"])
	match String(e["kind"]):
		"part":
			var inst := GameState.get_instance(String(e["uid"]))
			var tip := "%s\n%s\n%s\n" % [PartDB.part_name(id).to_upper(), Loot.describe_instance(inst), PartDB.describe(id)]
			if why != "":
				return tip + "Can't sell: " + why + ("  (swap it out at the link rig first)" if why == "Equipped" else "")
			var bay := HomeRecycler.stored_in_bay(String(e["uid"]))
			if bay >= 0:
				tip += "In the build saved in Robot Storage bay %d\n" % (bay + 1)
			return tip + "Click to offer this copy for %d Credits" % price
		"set":
			var prog := LootVault.set_progress(String(e["set"]))
			return "%s\nComplete set: %d pieces + %d collector's bonus\nClick to offer the set for %d Credits" % [entry_name(e).to_upper(), int(prog["total"]), int(prog["bonus"]), price]
	var tip2 := "%s\n%s\n" % [Loot.item_name(id).to_upper(), String(Loot.item_info(id).get("desc", ""))]
	if sale_warning(e) != "":
		tip2 += "Selling it breaks your complete set (sell the SET tag for the bonus)\n"
	return tip2 + "Click to offer %s for %d Credits" % ["the stack" if int(e["n"]) > 1 else "it", price]


## The mat entry for a key (uid / "item:<id>" / "set:<id>"), or for a part
## id: its first sellable copy (else its first copy).
func sell_node(key: String) -> Dictionary:
	var by_id: Dictionary = {}
	for n in sell_nodes:
		if String(n["key"]) == key:
			return n
		if String(n.get("kind", "")) == "part" and String(n["id"]) == key and (by_id.is_empty() or (String(by_id["why"]) != "" and String(n["why"]) == "")):
			by_id = n
	return by_id


## Flips the mat to the page holding `key` (same matching as sell_node)
## and returns its entry, or {} if nothing on any page matches.
func page_to(key: String) -> Dictionary:
	for p in mat_pages().size():
		sell_page = p
		refresh_mat()
		var n := sell_node(key)
		if not n.is_empty():
			return n
	return {}


func page(step: int) -> void:
	_return_sell()
	sell_page += step
	refresh_mat()


func _on_sell_click(_b: int, _p: Vector3, key: String) -> void:
	offer_sell(key)


## Hands a spare to the keeper, who inspects it and makes an offer.
func offer_sell(key: String) -> void:
	var n := sell_node(key)
	if n.is_empty():
		return
	key = String(n["key"])
	var why := entry_block(n)
	if why != "":
		match why:
			"Equipped": say("That's bolted to your bot, %s. Swap it out at your rig first." % callsign(), 3.5)
			"Not owned": say("You don't have one of those.", 2.5)
			_: say("Junk? I have standards. Bin it yourself.", 3.0)
		return
	if pick_mode:
		if String(n["kind"]) == "part":
			_return_buy()
			toggle_pick(String(n["uid"]))
		else:
			say("Valuables and sets go one at a time. Switch PICK off for those.", 3.0)
		return
	if picked_sell == key:
		_return_sell()
		say("Keeping it? Fair enough.", 2.0)
		return
	_return_buy()
	_return_sell()
	picked_sell = key
	sell_armed = false
	var m := n["model"] as Node3D
	_sell_model = m
	_spin = 0.0
	hop(m, HANDS, 0.5, 0.3)
	keeper_act("inspect", 2.0)
	var price := entry_price(n)
	register_label.text = "+%d" % price
	var nm := entry_name(n)
	match String(n["kind"]):
		"set":
			say("Now THAT is a collection. %s, every piece. %d Credits, bonus included." % [nm.substr(4).capitalize(), price], 5.0)
		"item":
			say(String(["%s? Fence-grade, sure. %d Credits.", "Let me weigh %s... %d Credits, no haggling."][hash(key) % 2]) % [nm, price], 5.0)
		_:
			say(part_offer_line(GameState.get_instance(String(n["uid"])), price), 5.0)
	var warn := sale_warning(n)
	if warn != "":
		# C124: warn up front; the register then wants two presses.
		register_label.text = "SURE?"
		say("Hold on, %s: %s. %d Credits if you still want to, hit the register twice." % [callsign(), warn, price], 7.0)
	hub.set_hint(_hint())


func _return_sell() -> void:
	if picked_sell == "":
		return
	var n := sell_node(picked_sell)
	picked_sell = ""
	sell_armed = false
	_sell_model = null
	register_label.text = ""
	if not n.is_empty() and is_instance_valid(n["model"]):
		var m := n["model"] as Node3D
		hop(m, n["home"], 0.4, 0.25)
		m.create_tween().tween_property(m, "rotation", Vector3(0, 0.5, 0), 0.4)


## Accepts the keeper's offer for what's in their hands.
func confirm_sell() -> bool:
	if picked_sell == "" and not bundle.is_empty():
		return confirm_bulk()
	if picked_sell == "":
		say("Put something on the mat first, %s." % callsign(), 2.5)
		return false
	var n := sell_node(picked_sell)
	var warn := sale_warning(n) if not n.is_empty() else ""
	if warn != "" and not sell_armed:
		# C124: a stored-build part or a set-breaking collectible: the first
		# press only asks.
		sell_armed = true
		keeper_act("inspect", 1.2)
		register_label.text = "SURE?"
		say("Sure, %s? %s. Hit the register again if you mean it." % [callsign(), warn[0].to_upper() + warn.substr(1)], 6.0)
		return false
	sell_armed = false
	var price := 0
	if not n.is_empty():
		match String(n["kind"]):
			"part":
				price = VendorLogic.sell_uid(String(n["uid"]))
			"item":
				var r := LootVault.sell_item(String(n["id"]), int(n["n"]))
				price = int(r.get("credits", 0)) if bool(r["ok"]) else 0
			"set":
				var r2 := LootVault.sell_set(String(n["set"]))
				price = int(r2.get("credits", 0)) if bool(r2["ok"]) else 0
	if price <= 0:
		say("Can't take that one.", 2.5)
		_return_sell()
		return false
	picked_sell = ""
	register_label.text = ""
	var m := _sell_model
	_sell_model = null
	if m and is_instance_valid(m):
		var tw := m.create_tween()
		tw.tween_property(m, "position", Vector3(33.2, 0.4, 0.2), 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_callback(m.queue_free)
	_pop_drawer()
	HubFX.float_text(self, REGISTER + Vector3(0, 0.45, 0), "+%d CR" % price, HubUI.GOOD, 64)
	keeper_act("nod", 0.8)
	say(String(["Into the bin it goes. Pleasure, %s.", "Sold. Don't spend it all at the casino, %s.", "Done. Bring me more, %s."][int(HubState.stats.get("parts_sold", 0)) % 3]) % callsign(), 3.5)
	# Rebuild the mat a moment later so the sold model can fly away first.
	for sn in sell_nodes:
		if sn["model"] == m:
			sn["model"] = null
	refresh_mat_keep(m)
	for k in stock_nodes.size():
		_refresh_stock_tag(k)
	_refresh_crate()
	refresh_buyback()
	hub.set_hint(_hint())
	return true


# ---------------------------------------------------------------- buyback
## Lays today's sold parts on the right-hand shelf (C40). Click one to buy
## it back for what you got.
func refresh_buyback() -> void:
	if _buyback_root == null:
		return
	for c in _buyback_root.get_children():
		c.queue_free()
	buyback_nodes.clear()
	var items := VendorLogic.buyback_list()
	for i in items.size():
		var e: Dictionary = items[i]
		var inst: Dictionary = e["inst"]
		var id := String(inst.get("id", ""))
		var home := Vector3(SHELF_X - 0.05, 1.58, BUYBACK_Z[i % BUYBACK_Z.size()])
		var m := PartModels.build(_buyback_root, id, 0.2)
		m.position = home
		m.rotation.y = -PI / 2 + 0.4
		var why := VendorLogic.buyback_block(i)
		var tag := label(_buyback_root, "%d CR" % int(e["price"]), Vector3(SHELF_X - 0.31, 1.5, home.z), HubUI.GOOD if why == "" else HubUI.BAD, 24, 0.0019)
		Currency.pin_to_label(Currency.sprite3d(tag, "credits", Vector3.ZERO, 0.0011), tag, "")  # C26
		var tip := "%s\n%s\nYou sold it today. Click to buy it back for %d Credits" % [PartDB.part_name(id).to_upper(), Loot.describe_instance(inst), int(e["price"])]
		if why != "":
			tip += "\n" + why
		var c := HubClickable.make(_buyback_root, Vector3(0.3, 0.3, 0.24), home + Vector3(0, 0.1, 0), tip, _on_buyback_click.bind(i))
		c.highlight = _first_mesh(m)
		buyback_nodes.append({"index": i, "model": m, "tag": tag, "click": c})


func _on_buyback_click(_b: int, _p: Vector3, i: int) -> void:
	buy_back(i)


func buy_back(i: int) -> bool:
	var items := VendorLogic.buyback_list()
	if i < 0 or i >= items.size():
		return false
	var why := VendorLogic.buyback_block(i)
	var price := int(items[i]["price"])
	var nm := PartDB.part_name(String((items[i]["inst"] as Dictionary).get("id", "")))
	if why != "":
		say("%s back is %d Credits, %s. %s." % [nm, price, callsign(), why], 3.0)
		return false
	if VendorLogic.buy_back(i) == "":
		return false
	HubFX.float_text(self, Vector3(SHELF_X - 0.3, 1.9, 1.1), "-%d CR" % price, HubUI.ACCENT, 64)
	keeper_act("nod", 0.8)
	say("Changed your mind? %s's yours again, same price." % nm, 3.0)
	refresh_mat()
	refresh_buyback()
	_refresh_crate()
	return true


## refresh_mat, but leaves `flying` (the sold model) alone until it lands.
func refresh_mat_keep(flying: Node3D) -> void:
	if flying and is_instance_valid(flying) and flying.get_parent() == _mat_root:
		flying.reparent(self)
	refresh_mat()


func _pop_drawer() -> void:
	if _drawer == null:
		return
	var home := REGISTER + Vector3(0, 0.035, 0)
	var tw := _drawer.create_tween()
	tw.tween_property(_drawer, "position", home + Vector3(-0.18, 0, 0), 0.12)
	tw.tween_interval(0.5)
	tw.tween_property(_drawer, "position", home, 0.2)


# --------------------------------------------------------------- session
func open() -> void:
	_refresh_crate()
	refresh_buyback()
	for k in stock_nodes.size():
		_refresh_stock_tag(k)
	if stock != VendorLogic.daily_stock(date):
		restock()
	refresh_mat()
	focus(Hub.view(Vector3(30.45, 2.02, -0.05), Vector3(33.4, 1.3, -0.15)), _hint())
	say(String(["Welcome to Gearhead's, %s. Shelf's buying, mat's selling.", "Back again, %s? Fresh salvage on the shelf.", "%s! Got spares? I've got Credits."][randi() % 3]) % callsign(), 4.0)


func _hint() -> String:
	var h := "Click a shelf part to pick it up    "
	if picked_buy >= 0:
		h = "[Enter] / BELL: buy it    click it again to put it back    "
	elif pick_mode:
		return "PICKING: click copies on the mat to tick them    [Enter] / REGISTER: sell %d for %d Cr    PICK key: back to one at a time    [Esc] leave" % [bundle.size(), bundle_total()]
	elif picked_sell != "" and sale_warning(sell_node(picked_sell)) != "":
		h = "[Enter] / REGISTER twice: sell it anyway    click it again to keep it    "
	elif picked_sell != "":
		h = "[Enter] / REGISTER: accept the offer    click it again to keep it    "
	return h + "Click a spare, valuable or set on the mat to sell    [Left/Right] page    [Esc] leave"


func handle_key(k: int) -> bool:
	if is_confirm(k):
		if picked_buy >= 0:
			confirm_buy()
		elif picked_sell != "" or not bundle.is_empty():
			confirm_sell()
		return true
	if k == KEY_LEFT or k == KEY_A:
		page(-1)
		return true
	if k == KEY_RIGHT or k == KEY_D:
		page(1)
		return true
	return false


func on_leave() -> void:
	_return_buy()
	_return_sell()
	pick_mode = false
	bundle.clear()
	bulk_armed = false
	_refresh_register()


func _process(delta: float) -> void:
	if _sell_model and is_instance_valid(_sell_model) and picked_sell != "":
		# The keeper turns the part over in their hands.
		_spin += delta
		_sell_model.rotation = Vector3(sin(_spin * 1.7) * 0.9, _spin * 1.4, cos(_spin * 1.1) * 0.4)
