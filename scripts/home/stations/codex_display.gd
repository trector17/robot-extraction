class_name HomePartsCodex
extends Node3D
## C92 parts codex: a holo projector pillar beside the Intel Table. Its
## panel lists every part in the catalog by type (tabs), a page of tiles at
## a time. Discovered parts show their real 3D model (rarity look included)
## tinted by tier; undiscovered ones show a dark silhouette and "???".
## Click a tile for the detail side: a turning model, tier / slot / family,
## stats, how many you've found and where it drops (PartCodex.sources).
## Undiscovered details keep the name and stats hidden but show the tier
## and where to hunt for it. Data: scripts/progression/part_codex.gd.

const W := 1.7               # panel width (m)
const H := 1.22              # panel height (m)
const PANEL_Y := 1.72        # panel centre above the floor
const COLS := 5
const ROWS := 3
const TILE := Vector2(0.18, 0.27)
const GRID_X0 := -0.83       # left edge of the tile grid (panel space)
const GRID_Y0 := 0.415       # top edge of the tile grid
const DETAIL_X := 0.5        # centre of the detail column
const TAB_W := 0.158
const CYAN := Color(0.35, 0.85, 1.0)
const TAB_LABELS := {"chassis": "CHASSIS", "head": "HEADS", "legs": "LEGS", "weapon": "WEAPONS", "core": "CORES", "chip": "AI CHIPS"}

var hub: Hub
var panel: Node3D
var grid_root: Node3D
var tabs_root: Node3D
var detail_root: Node3D
var header_label: Label3D
var page_label: Label3D
var interact: HubInteractable
var hero: Node3D             # the turning model in the detail column
var selector: Node3D         # bright outline around the selected tile
var tab: String = "chassis"
var page: int = 0
var selected: String = ""
var tiles: Array = []        # [{id, click: HubClickable, root: Node3D}]
var tab_clicks: Dictionary = {}   # part type -> HubClickable
var prev_click: HubClickable
var next_click: HubClickable
var _seen_dirty := false
var _sil_mat: StandardMaterial3D
var _t := 0.0


func _ready() -> void:
	name = "PartsCodex"
	HomeKit.collider(self, Vector3(0.7, 1.1, 0.6), Vector3(0, 0.55, 0))
	_build_pillar()
	panel = Node3D.new()
	panel.name = "Panel"
	panel.position = Vector3(0, PANEL_Y, 0)
	add_child(panel)
	_sil_mat = StandardMaterial3D.new()
	_sil_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_sil_mat.albedo_color = Color(0.015, 0.03, 0.05, 0.92)
	_sil_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_build_frame()
	tabs_root = Node3D.new()
	panel.add_child(tabs_root)
	grid_root = Node3D.new()
	grid_root.name = "Grid"
	panel.add_child(grid_root)
	detail_root = Node3D.new()
	detail_root.name = "Detail"
	panel.add_child(detail_root)
	_build_pager()
	_build_selector()
	interact = HubInteractable.make("Browse the parts codex", start, 1.4)
	interact.position = Vector3(0, 1.0, 0.85)
	add_child(interact)
	refresh()


# ---------------------------------------------------------------- props
func _build_pillar() -> void:
	var dark := HomeKit.paint(Color(0.12, 0.13, 0.16), 0.35)
	# Octagonal foot, tapered column with glowing seams, projector head.
	HomeKit.cyl(self, 0.36, 0.07, Vector3(0, 0.035, 0), HomeKit.metal("dark"), Vector3.ZERO, 8)
	HomeKit.cyl(self, 0.3, 0.05, Vector3(0, 0.095, 0), HomeKit.metal("steel"), Vector3.ZERO, 8)
	HomeKit.cone(self, 0.16, 0.1, 0.9, Vector3(0, 0.57, 0), dark, Vector3.ZERO, 8)
	for i in 4:
		var a := (float(i) + 0.5) / 4.0 * TAU
		HomeKit.box(self, Vector3(0.02, 0.8, 0.01), Vector3(cos(a) * 0.13, 0.55, sin(a) * 0.13), HomeKit.glow(CYAN, 1.2), Vector3(0, -a + PI / 2, 0.07))
	HomeKit.rivets(self, [Vector3(-0.2, 0.125, 0.2), Vector3(0.2, 0.125, 0.2), Vector3(-0.2, 0.125, -0.2), Vector3(0.2, 0.125, -0.2)], 0.012, HomeKit.metal("gun"), Vector3.UP)
	# Projector bar across the top: a gunmetal beam with a lens strip.
	HomeKit.box(self, Vector3(0.24, 0.12, 0.24), Vector3(0, 1.06, 0), HomeKit.metal("gun"), Vector3.ZERO, 0.02)
	HomeKit.box(self, Vector3(W * 0.7, 0.05, 0.12), Vector3(0, 1.08, 0.02), HomeKit.metal("steel"), Vector3.ZERO, 0.012)
	HomeKit.box(self, Vector3(W * 0.66, 0.012, 0.05), Vector3(0, 1.108, 0.03), HomeKit.glass(Color(0.4, 0.9, 1.0, 0.6)))
	HomeKit.box(self, Vector3(W * 0.64, 0.006, 0.02), Vector3(0, 1.116, 0.03), HomeKit.glow(CYAN, 2.5))
	for x in [-W * 0.35, W * 0.35]:
		HomeKit.cyl(self, 0.04, 0.07, Vector3(x, 1.08, 0.02), HomeKit.metal("dark"), Vector3(0, 0, PI / 2), 10)
	# Faint beam fanning up from the lens to the panel.
	var beam := HomeKit.box(self, Vector3(W * 0.95, PANEL_Y - H / 2 - 1.1, 0.004), Vector3(0, (PANEL_Y - H / 2 + 1.1) / 2, 0.03), HomeKit.holo(CYAN, 0.05))
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var nameplate := HomeKit.box(self, Vector3(0.2, 0.06, 0.01), Vector3(0, 0.55, 0.15), HomeKit.metal("brass"), Vector3(-0.1, 0, 0))
	nameplate.name = "Nameplate"
	HomeKit.label(self, Vector3(0, 0.55, 0.157), "PARTS CODEX", Color(0.18, 0.12, 0.05), 20, 0.0009, Vector3(-0.1, 0, 0))


func _build_frame() -> void:
	# Opaque screen glass (a see-through one sorts badly against the tiles
	# and lets bright signs behind bleed through the grid).
	var gm := StandardMaterial3D.new()
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.albedo_color = Color(0.03, 0.11, 0.18)
	var glass := HomeKit.box(panel, Vector3(W, H, 0.006), Vector3.ZERO, gm)
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var frame := HomeKit.holo(CYAN, 0.85)
	for y in [H / 2, -H / 2]:
		HomeKit.box(panel, Vector3(W + 0.02, 0.01, 0.01), Vector3(0, y, 0.004), frame)
	for x in [W / 2, -W / 2]:
		HomeKit.box(panel, Vector3(0.01, H, 0.01), Vector3(x, 0, 0.004), frame)
	for cx in [-1, 1]:  # corner ticks
		for cy in [-1, 1]:
			HomeKit.box(panel, Vector3(0.06, 0.018, 0.012), Vector3(cx * (W / 2 - 0.02), cy * (H / 2 - 0.01), 0.006), HomeKit.holo(CYAN, 1.0))
	# Divider between the grid and the detail column.
	HomeKit.box(panel, Vector3(0.006, H - 0.2, 0.008), Vector3(0.115, -0.07, 0.005), HomeKit.holo(CYAN, 0.45))
	HomeKit.box(panel, Vector3(W - 0.06, 0.004, 0.008), Vector3(0, H / 2 - 0.1, 0.005), HomeKit.holo(CYAN, 0.5))
	header_label = _text(panel, Vector3(-W / 2 + 0.04, H / 2 - 0.05, 0.01), "", Color(0.65, 0.95, 1.0), 34, 0.0011)
	header_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT


func _build_pager() -> void:
	var y := -H / 2 + 0.06
	var mid := GRID_X0 + COLS * TILE.x / 2
	page_label = _text(panel, Vector3(mid, y, 0.01), "", Color(0.75, 0.95, 1.0), 24, 0.001)
	var arrow := HomeKit.holo(CYAN, 0.9)
	var l := HomeKit.cone(panel, 0.028, 0.0, 0.05, Vector3(mid - 0.2, y, 0.01), arrow, Vector3(0, 0, PI / 2), 3)
	var r := HomeKit.cone(panel, 0.028, 0.0, 0.05, Vector3(mid + 0.2, y, 0.01), arrow, Vector3(0, 0, -PI / 2), 3)
	prev_click = HubClickable.make(panel, Vector3(0.1, 0.08, 0.04), Vector3(mid - 0.2, y, 0.01), "Previous page", func(_b: int, _p: Vector3) -> void: turn_page(-1))
	prev_click.highlight = l
	next_click = HubClickable.make(panel, Vector3(0.1, 0.08, 0.04), Vector3(mid + 0.2, y, 0.01), "Next page", func(_b: int, _p: Vector3) -> void: turn_page(1))
	next_click.highlight = r


func _build_selector() -> void:
	selector = Node3D.new()
	selector.name = "Selector"
	panel.add_child(selector)
	var hi := HomeKit.holo(Color(0.75, 1.0, 1.0), 1.0)
	for y in [TILE.y / 2 - 0.004, -TILE.y / 2 + 0.004]:
		HomeKit.box(selector, Vector3(TILE.x, 0.006, 0.012), Vector3(0, y, 0.016), hi)
	for x in [TILE.x / 2 - 0.004, -TILE.x / 2 + 0.004]:
		HomeKit.box(selector, Vector3(0.006, TILE.y, 0.012), Vector3(x, 0, 0.016), hi)


func _place_selector() -> void:
	selector.visible = false
	for tl in tiles:
		if String(tl["id"]) == selected:
			selector.position = (tl["root"] as Node3D).position
			selector.visible = true


func _text(parent: Node3D, pos: Vector3, text: String, col: Color, size: int, pixel: float) -> Label3D:
	var l := HomeKit.label(parent, pos, text, col, size, pixel)
	l.outline_size = 4
	return l


# ---------------------------------------------------------------- state
func page_count() -> int:
	return maxi(1, ceili(float(PartCodex.catalog(tab).size()) / float(COLS * ROWS)))


func page_ids() -> Array[String]:
	var ids := PartCodex.catalog(tab)
	var out: Array[String] = []
	for i in range(page * COLS * ROWS, mini(ids.size(), (page + 1) * COLS * ROWS)):
		out.append(ids[i])
	return out


func set_tab(t: String) -> void:
	tab = t
	page = 0
	selected = ""
	refresh()


func turn_page(d: int) -> void:
	page = posmod(page + d, page_count())
	refresh()


func select(id: String) -> void:
	selected = id
	if PartCodex.is_new(id):
		PartCodex.mark_seen(id)
		_seen_dirty = true
		for tl in tiles:
			if String(tl["id"]) == id:
				var b := (tl["root"] as Node).get_node_or_null("NewBadge")
				if b:
					b.queue_free()
	_place_selector()
	_build_detail()


## Rebuilds the whole panel (tabs, grid, detail).
func refresh() -> void:
	page = clampi(page, 0, page_count() - 1)
	var ids := page_ids()
	if selected == "" or not ids.has(selected):
		selected = ids[0] if not ids.is_empty() else ""
	var all := PartCodex.progress()
	header_label.text = "PARTS CODEX   ·   %d / %d DISCOVERED" % [all.x, all.y]
	_build_tabs()
	_build_grid()
	_place_selector()
	_build_detail()
	page_label.text = "PAGE %d / %d" % [page + 1, page_count()]


func _build_tabs() -> void:
	for c in tabs_root.get_children():
		c.queue_free()
	tab_clicks.clear()
	var y := H / 2 - 0.145
	for i in PartDB.PART_TYPES.size():
		var t := String(PartDB.PART_TYPES[i])
		var x := GRID_X0 + TAB_W / 2 + i * (TAB_W + 0.004)
		var on := t == tab
		var pr := PartCodex.progress(t)
		var plate := HomeKit.box(tabs_root, Vector3(TAB_W, 0.07, 0.004), Vector3(x, y, 0.006), HomeKit.holo(CYAN if on else Color(0.2, 0.45, 0.6), 0.55 if on else 0.18))
		if on:
			HomeKit.box(tabs_root, Vector3(TAB_W, 0.006, 0.008), Vector3(x, y - 0.037, 0.008), HomeKit.holo(Color(0.7, 1.0, 1.0), 1.0))
		var lab := _text(tabs_root, Vector3(x, y, 0.012), "%s\n%d/%d" % [TAB_LABELS.get(t, t.to_upper()), pr.x, pr.y], Color(0.02, 0.08, 0.12) if on else Color(0.7, 0.92, 1.0), 20, 0.0009)
		lab.outline_size = 0 if on else 4
		var c := HubClickable.make(tabs_root, Vector3(TAB_W, 0.07, 0.04), Vector3(x, y, 0.01), "%s: %d of %d discovered" % [TAB_LABELS.get(t, t).capitalize(), pr.x, pr.y], func(_b: int, _p: Vector3) -> void: set_tab(t))
		c.highlight = plate
		tab_clicks[t] = c


func _build_grid() -> void:
	for c in grid_root.get_children():
		c.queue_free()
	tiles.clear()
	var ids := page_ids()
	for i in ids.size():
		var id := ids[i]
		var col := i % COLS
		var row := i / COLS
		var root := Node3D.new()
		root.name = "Tile_%s" % id
		root.position = Vector3(GRID_X0 + TILE.x * (col + 0.5), GRID_Y0 - TILE.y * (row + 0.5), 0.0)
		grid_root.add_child(root)
		_build_tile(root, id)
		var tip := "%s  [%s]" % [PartDB.part_name(id), PartDB.tier_name(id)] if PartCodex.is_discovered(id) else "Undiscovered %s %s" % [PartDB.tier_name(id), PartDB.SLOT_LABELS.get(String(PartDB.get_part(id).get("slot", "")), "part").to_lower()]
		var c := HubClickable.make(root, Vector3(TILE.x - 0.01, TILE.y - 0.01, 0.06), Vector3(0, 0, 0.02), tip, func(_b: int, _p: Vector3) -> void: select(id))
		c.payload = id
		c.highlight = root.get_node_or_null("Back") as MeshInstance3D
		tiles.append({"id": id, "click": c, "root": root})


func _build_tile(root: Node3D, id: String) -> void:
	var known := PartCodex.is_discovered(id)
	var tier := Loot.part_tier(id)
	var tc := Loot.tier_color(tier)
	var back := HomeKit.box(root, Vector3(TILE.x - 0.012, TILE.y - 0.012, 0.004), Vector3(0, 0, 0.01),
		HomeKit.holo(tc.darkened(0.55) if known else Color(0.08, 0.14, 0.2), 0.6 if known else 0.45))
	back.name = "Back"
	# Rarity bar along the bottom edge; selected tiles get a bright outline.
	HomeKit.box(root, Vector3(TILE.x - 0.02, 0.008, 0.006), Vector3(0, -TILE.y / 2 + 0.012, 0.014), HomeKit.holo(tc if known else tc.darkened(0.55), 0.95))
	var holder := Node3D.new()
	holder.position = Vector3(0, 0.03, 0.07)
	holder.rotation = Vector3(0.25, -0.6, 0)
	root.add_child(holder)
	RobotBuilder.build_part_preview(holder, id, 0.12)
	if not known:
		_silhouette(holder)
	var nm := PartDB.part_name(id).to_upper() if known else "? ? ?"
	var lab := _text(root, Vector3(0, -TILE.y / 2 + 0.045, 0.012), nm, tc.lightened(0.45) if known else Color(0.55, 0.68, 0.78), 18, 0.0009)
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lab.width = (TILE.x - 0.02) / 0.0009
	lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if known and PartCodex.times_found(id) > 1:
		var n := _text(root, Vector3(TILE.x / 2 - 0.02, TILE.y / 2 - 0.022, 0.012), "x%d" % PartCodex.times_found(id), Color(0.85, 0.95, 1.0), 18, 0.0009)
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if PartCodex.is_new(id):
		var badge := Node3D.new()
		badge.name = "NewBadge"
		badge.position = Vector3(-TILE.x / 2 + 0.04, TILE.y / 2 - 0.024, 0.0)
		root.add_child(badge)
		HomeKit.box(badge, Vector3(0.06, 0.026, 0.006), Vector3(0, 0, 0.016), HomeKit.holo(Color(1.0, 0.8, 0.25), 0.9))
		_text(badge, Vector3(0, 0, 0.022), "NEW", Color(0.15, 0.08, 0.0), 18, 0.0008).outline_size = 0


## Turns a preview into a flat dark shape: you can see its outline (so
## you know roughly what to look for) but not its paint or rarity trim.
func _silhouette(n: Node) -> void:
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).material_override = _sil_mat
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for li in n.find_children("*", "Light3D", true, false):
		(li as Light3D).visible = false
	for gp in n.find_children("*", "GPUParticles3D", true, false):
		(gp as GPUParticles3D).emitting = false
		(gp as GPUParticles3D).visible = false
	for cp in n.find_children("*", "CPUParticles3D", true, false):
		(cp as CPUParticles3D).emitting = false
		(cp as CPUParticles3D).visible = false


func _build_detail() -> void:
	for c in detail_root.get_children():
		c.queue_free()
	hero = null
	if selected == "":
		return
	var id := selected
	var p := PartDB.get_part(id)
	var known := PartCodex.is_discovered(id)
	var tier := Loot.part_tier(id)
	var tc := Loot.tier_color(tier)
	var top := H / 2 - 0.2
	# Turntable: a projected disc with the part turning above it.
	var disc_y := top - 0.3
	HomeKit.torus(detail_root, 0.13, 0.145, Vector3(DETAIL_X, disc_y + 0.04, 0.1), HomeKit.holo(tc if known else CYAN, 0.7), Vector3(0.3, 0, 0))
	HomeKit.cyl(detail_root, 0.12, 0.004, Vector3(DETAIL_X, disc_y + 0.04, 0.1), HomeKit.holo(tc if known else CYAN, 0.15), Vector3(0.3, 0, 0), 32)
	hero = Node3D.new()
	hero.name = "Hero"
	hero.position = Vector3(DETAIL_X, top - 0.15, 0.12)
	detail_root.add_child(hero)
	RobotBuilder.build_part_preview(hero, id, 0.27)
	if not known:
		_silhouette(hero)
	var x0 := 0.15
	var wpx := (W / 2 - x0 - 0.03)
	var y := disc_y - 0.06
	var slot_name := String(PartDB.SLOT_LABELS.get(String(p.get("slot", "")), String(p.get("slot", "")).capitalize()))
	var name_txt := PartDB.part_name(id).to_upper() if known else "UNKNOWN PART"
	var nm := _left(Vector3(x0, y, 0.012), name_txt, tc.lightened(0.35) if known else Color(0.7, 0.85, 0.95), 34, 0.001, wpx)
	nm.name = "DetailName"
	y -= 0.05
	var sub := "%s %s" % [PartDB.tier_name(id).to_upper(), slot_name.to_upper()]
	if known and p.has("family"):
		sub += "  ·  %s FAMILY" % PartDB.family_name(String(p["family"])).to_upper()
	elif not known and p.has("family"):
		sub += "  ·  FAMILY ???"
	_left(Vector3(x0, y, 0.012), sub, tc.lightened(0.2), 20, 0.0009, wpx)
	y -= 0.04
	var found := PartCodex.times_found(id)
	var found_txt := ("FOUND %d TIME%s" % [found, "" if found == 1 else "S"]) if known else "NOT FOUND YET"
	var owned := GameState.instances_of(id).size() if known else 0
	if owned > 0:
		found_txt += "  ·  %d IN STASH" % owned
	_left(Vector3(x0, y, 0.012), found_txt, Color(0.6, 1.0, 0.7) if known else Color(1.0, 0.7, 0.45), 20, 0.0009, wpx)
	y -= 0.045
	var body: Array[String] = []
	if known:
		body.append_array(PartCodex.stat_lines(id))
		if p.has("desc"):
			body.append(String(p["desc"]))
		if p.has("family"):
			var fd := String((PartDB.families.get(String(p["family"]), {}) as Dictionary).get("desc", ""))
			if fd != "":
				body.append("Family set: " + fd)
	else:
		body.append("Stats unknown until you find one.")
	var stats := _left(Vector3(x0, y, 0.012), "\n".join(body), Color(0.85, 0.95, 1.0), 19, 0.0009, wpx)
	stats.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	stats.name = "DetailStats"
	# Where it drops: anchored at the bottom of the column.
	var srcs := PartCodex.sources(id)
	var lines: Array[String] = []
	for s in srcs:
		lines.append("· " + String(s["text"]))
	if lines.is_empty():
		lines.append("· No known source")
	HomeKit.box(detail_root, Vector3(W / 2 - x0 - 0.02, 0.004, 0.006), Vector3((x0 + W / 2 - 0.02) / 2, -H / 2 + 0.33, 0.008), HomeKit.holo(CYAN, 0.45))
	_left(Vector3(x0, -H / 2 + 0.31, 0.012), "WHERE IT DROPS", Color(1.0, 0.85, 0.45), 22, 0.0009, wpx).vertical_alignment = VERTICAL_ALIGNMENT_TOP
	var drops := _left(Vector3(x0, -H / 2 + 0.27, 0.012), "\n".join(lines), Color(0.95, 0.9, 0.75), 18, 0.00085, wpx)
	drops.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	drops.name = "DetailDrops"


## Left-aligned, word-wrapped label whose top-left sits at pos.
func _left(pos: Vector3, text: String, col: Color, size: int, pixel: float, width_m: float) -> Label3D:
	var l := _text(detail_root, pos, text, col, size, pixel)  # left alignment anchors the text at pos
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.width = width_m / pixel
	return l


## Detail text currently shown (tests).
func detail_text() -> String:
	var out: Array[String] = []
	for l in detail_root.find_children("*", "Label3D", true, false):
		if not (l as Node).is_queued_for_deletion():
			out.append((l as Label3D).text)
	return "\n".join(out)


# ---------------------------------------------------------------- focus
func start() -> void:
	if hub == null or hub.is_focused():
		return
	refresh()
	hub.focus_view(self, focus_transform(), "Click a part for details · tabs and arrows to browse   Esc  back", _on_exit, 0.8)


func focus_transform() -> Transform3D:
	return Hub.view(panel.to_global(Vector3(0, -0.02, 1.2)), panel.to_global(Vector3(0, -0.02, 0)))


func _on_exit() -> void:
	if _seen_dirty:
		_seen_dirty = false
		GameState.save_game()


func _process(delta: float) -> void:
	_t += delta
	if hero and is_instance_valid(hero):
		hero.rotation.y = _t * 0.8
		hero.position.y = H / 2 - 0.35 + 0.01 * sin(_t * 2.0)
