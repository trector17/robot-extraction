class_name HomeWorkbench
extends Node3D
## Home WORKBENCH (scripts/home/stations/workbench.gd): open your locked
## vault crates with your own cracking tools, no counter fee.
##
## In-world: your crates (LootVault.vault) sit on a steel rack at the left
## end of the bench. Press E to lean over the bench, click a crate and it
## slides into the vice (the jaws clamp). The pegboard behind holds a model
## of every cracking tool you have charges for (outlines for the others);
## click one and it works the crate open: shakes, sparks, the lid pops and
## the loot jumps out onto the bench mat with its name. The right end of
## the bench is the side-project corner (HubBaseBench, the pocket drone).
##
## Rules: LootVault.open_crate (same banking as the Salvage Bay), but with
## the tool YOU pick: open_with() hides the weaker fitting tools for the
## call so open_crate uses yours. Reveal timing reuses SalvageBay.reveal_time.

signal crate_opened(result: Dictionary)

const TOOL_ORDER: Array[String] = ["pry_bar", "arc_cutter", "cipher_spike", "codebreaker", "null_key"]
const RACK_SLOTS := 6
const TOP_Y := 0.95
const VICE_POS := Vector3(-0.72, TOP_Y, 0.12)
const CRATE_SIZE := Vector3(0.34, 0.22, 0.24)
const RACK_X := -1.78
const SHELF_Y: Array[float] = [0.12, 0.72, 1.32]
const PEG_Z := -0.36
const MAT_X := Vector2(-0.35, 0.55)   # where loot lands on the bench mat (x range)

## Tests: scale every animation time (0 = instant).
static var time_scale: float = 1.0

var slot: HomeStationSlot
var hub: Hub
var phase: String = "idle"          # idle | loaded | opening | done
var vice_index: int = -1            # vault index of the crate in the vice
var vice_crate: Node3D
var rack_root: Node3D
var peg_root: Node3D
var loot_root: Node3D
var jaw: Node3D
var crate_clicks: Array[HubClickable] = []
var tool_clicks: Dictionary = {}    # tool id -> HubClickable
var tool_nodes: Dictionary = {}     # tool id -> Node3D (model on the pegboard)
var count_label: Label3D
var status_label: Label3D
var interact: HubInteractable
var last_result: Dictionary = {}
var _tw: Tween
var _shake: float = 0.0
var _t: float = 0.0


static func build(p_slot: HomeStationSlot, _level: int) -> void:
	var w := HomeWorkbench.new()
	w.name = "Workbench"
	w.slot = p_slot
	w.hub = p_slot.hub
	p_slot.content.add_child(w)


# ------------------------------------------------------------------ rules
static func tool_opens(id: String) -> int:
	return int(Loot.tool_info(id).get("opens", 0))


## Tools you have charges for, weakest first (TOOL_ORDER, then any others).
static func owned_tools() -> Array[String]:
	var out: Array[String] = []
	for id in TOOL_ORDER:
		if LootVault.tool_charges(id) > 0:
			out.append(id)
	for id in LootVault.tools:
		if not out.has(String(id)) and LootVault.tool_charges(String(id)) > 0:
			out.append(String(id))
	return out


## "" if `tool` can open crate tier `tier` now, else why not.
static func tool_block_reason(tool: String, tier: int) -> String:
	if LootVault.tool_charges(tool) <= 0:
		return "You have no %s charges." % Loot.item_name(tool)
	if tool_opens(tool) < tier:
		return "A %s can't open a %s (needs %s)." % [Loot.item_name(tool), Loot.crate_name(tier), Loot.item_name(LootVault.tool_needed_for(tier))]
	return ""


## Opens vault crate `index` with the tool you picked (one charge). Same
## banking as LootVault.open_crate; weaker fitting tools are set aside for
## the call so it uses yours. Returns LootVault's {ok, msg, drops, ...}.
static func open_with(index: int, tool: String, rng: RandomNumberGenerator = null) -> Dictionary:
	if index < 0 or index >= LootVault.vault.size():
		return {"ok": false, "msg": "That crate isn't in your vault."}
	var tier := int(LootVault.vault[index].get("tier", 1))
	var why := tool_block_reason(tool, tier)
	if why != "":
		return {"ok": false, "msg": why}
	var mine := tool_opens(tool)
	var aside := {}
	for id in LootVault.tools.keys():
		var o := tool_opens(String(id))
		if String(id) != tool and o >= tier and o < mine:
			aside[id] = LootVault.tools[id]
			LootVault.tools.erase(id)
	var r: Dictionary = LootVault.open_crate(index, rng)
	for id in aside:
		var cur: Array = LootVault.tools.get(id, [])
		LootVault.tools[id] = (aside[id] as Array) + cur
	if not aside.is_empty():
		LootVault.save_game()
	return r


# ------------------------------------------------------------------ build
func _ready() -> void:
	HomeKit.collider(self, Vector3(4.4, 1.0, 0.9), Vector3(0.0, 0.5, 0.0))
	_build_bench()
	_build_rack()
	_build_vice()
	_build_pegboard()
	loot_root = Node3D.new()
	loot_root.name = "Loot"
	add_child(loot_root)
	# Status strip: a little LCD on the back rail.
	HomeKit.box(self, Vector3(1.26, 0.09, 0.02), Vector3(0.22, TOP_Y + 0.13, -0.385), HomeKit.paint(Color(0.08, 0.09, 0.1), 0.3))
	HomeKit.box(self, Vector3(1.2, 0.065, 0.004), Vector3(0.22, TOP_Y + 0.13, -0.373), HomeKit.glow(Color(0.12, 0.08, 0.02), 1.0))
	status_label = HomeKit.label(self, Vector3(0.22, TOP_Y + 0.13, -0.369), "", Color(1.0, 0.75, 0.35), 30, 0.0011)
	status_label.outline_size = 0
	HomeKit.plaque(self, slot, Vector3(-1.78, 2.02, 0.29))
	interact = HubInteractable.make("Open crates at the workbench", start, 2.0)
	interact.position = Vector3(-0.4, 1.0, 1.0)
	add_child(interact)
	LootVault.changed.connect(_on_vault_changed)
	refresh()


func _exit_tree() -> void:
	if LootVault.changed.is_connected(_on_vault_changed):
		LootVault.changed.disconnect(_on_vault_changed)
	if hub and hub.focus_owner == self:
		hub.end_focus(0.0)


func _build_bench() -> void:
	var oak := HomeKit.wood("oak")
	var frame := HomeKit.paint(Color(0.18, 0.2, 0.23), 0.45)
	var steel := HomeKit.metal("steel")
	# Butcher-block top: glued strips with a steel front edge.
	var x0 := -1.32
	var x1 := 2.18
	var w := x1 - x0
	var cx := (x0 + x1) / 2
	for i in 6:
		HomeKit.box(self, Vector3(w, 0.07, 0.14), Vector3(cx, TOP_Y - 0.035, -0.35 + i * 0.141), oak, Vector3.ZERO, 0.008)
	HomeKit.box(self, Vector3(w + 0.02, 0.035, 0.03), Vector3(cx, TOP_Y - 0.05, 0.44), steel)
	# Frame: square-tube legs with feet, stretchers, a lower shelf with bins.
	for x in [x0 + 0.06, cx, x1 - 0.06]:
		for z in [-0.36, 0.36]:
			HomeKit.box(self, Vector3(0.06, TOP_Y - 0.07, 0.06), Vector3(x, (TOP_Y - 0.07) / 2, z), frame)
			HomeKit.cyl(self, 0.045, 0.02, Vector3(x, 0.01, z), HomeKit.rubber())
	HomeKit.box(self, Vector3(w - 0.05, 0.05, 0.05), Vector3(cx, TOP_Y - 0.12, 0.38), frame)
	HomeKit.box(self, Vector3(w - 0.05, 0.03, 0.74), Vector3(cx, 0.26, 0), HomeKit.metal("dark"))
	var bin_cols := [Color(0.75, 0.3, 0.18), Color(0.22, 0.42, 0.7), Color(0.8, 0.66, 0.18), Color(0.3, 0.55, 0.32), Color(0.75, 0.3, 0.18)]
	for i in 5:
		var bx := x0 + 0.35 + i * 0.68
		var bin := HomeKit.box(self, Vector3(0.5, 0.2, 0.42), Vector3(bx, 0.38, 0.1), HomeKit.paint(bin_cols[i], 0.4))
		bin.rotation.x = 0.0
		HomeKit.box(self, Vector3(0.2, 0.05, 0.02), Vector3(bx, 0.42, 0.32), HomeKit.paint(Color(0.9, 0.9, 0.85), 0.7))
	# Drawer unit under the side-project end.
	for i in 3:
		var dy := 0.55 + i * 0.12
		HomeKit.box(self, Vector3(0.62, 0.1, 0.05), Vector3(1.6, dy, 0.38), HomeKit.paint(Color(0.28, 0.3, 0.34), 0.4))
		HomeKit.box(self, Vector3(0.16, 0.018, 0.03), Vector3(1.6, dy, 0.415), HomeKit.chrome())
	# Back rail with a power strip and an LED task strip under the pegboard.
	HomeKit.box(self, Vector3(w, 0.06, 0.05), Vector3(cx, TOP_Y + 0.05, -0.41), frame)
	HomeKit.box(self, Vector3(0.5, 0.04, 0.05), Vector3(1.4, TOP_Y + 0.03, -0.36), HomeKit.paint(Color(0.85, 0.85, 0.82), 0.5))
	for i in 4:
		HomeKit.box(self, Vector3(0.03, 0.012, 0.01), Vector3(1.22 + i * 0.1, TOP_Y + 0.05, -0.333), HomeKit.rubber())
	HomeKit.box(self, Vector3(0.012, 0.012, 0.012), Vector3(1.62, TOP_Y + 0.05, -0.333), HomeKit.glow(Color(1, 0.3, 0.2), 3.0))
	HomeKit.box(self, Vector3(w - 0.1, 0.015, 0.02), Vector3(cx, TOP_Y + 1.33, -0.33), HomeKit.glow(Color(1.0, 0.92, 0.78), 1.2))
	# Task light over the bench (one omni, no shadows).
	var task := Hub.light(self, Vector3(-0.5, TOP_Y + 1.25, 0.45), Color(1.0, 0.9, 0.75), 1.3, 3.6)
	task.shadow_enabled = false
	# Bench mat where the loot lands.
	HomeKit.box(self, Vector3(1.0, 0.006, 0.42), Vector3((MAT_X.x + MAT_X.y) / 2, TOP_Y + 0.003, 0.12), HomeKit.rubber(Color(0.1, 0.1, 0.11)))
	for i in 9:
		HomeKit.box(self, Vector3(0.003, 0.002, 0.4), Vector3(MAT_X.x - 0.04 + i * 0.12, TOP_Y + 0.0065, 0.12), HomeKit.glow(Color(0.95, 0.55, 0.2), 0.15))


func _build_rack() -> void:
	var frame := HomeKit.paint(Color(0.55, 0.12, 0.08), 0.4)
	var grate := HomeKit.metal("dark")
	var h := 1.95
	for x in [RACK_X - 0.4, RACK_X + 0.4]:
		for z in [-0.3, 0.3]:
			HomeKit.box(self, Vector3(0.05, h, 0.05), Vector3(x, h / 2, z), frame)
	for y in SHELF_Y:
		HomeKit.box(self, Vector3(0.84, 0.03, 0.62), Vector3(RACK_X, y + 0.05, 0), grate)
		HomeKit.box(self, Vector3(0.86, 0.06, 0.04), Vector3(RACK_X, y + 0.06, 0.31), frame)
	HomeKit.box(self, Vector3(0.86, 0.06, 0.62), Vector3(RACK_X, h, 0), frame)
	# Diagonal braces at the back.
	HomeKit.strut(self, Vector3(RACK_X - 0.38, 0.1, -0.3), Vector3(RACK_X + 0.38, h - 0.1, -0.3), 0.025, grate, false)
	HomeKit.strut(self, Vector3(RACK_X + 0.38, 0.1, -0.3), Vector3(RACK_X - 0.38, h - 0.1, -0.3), 0.025, grate, false)
	HomeKit.label(self, Vector3(RACK_X, h + 0.12, 0.3), "VAULT", Color(1.0, 0.7, 0.3), 30, 0.0022)
	count_label = HomeKit.label(self, Vector3(RACK_X, SHELF_Y[0] + 0.03, 0.335), "", Color(0.95, 0.9, 0.8), 20, 0.0015)
	rack_root = Node3D.new()
	rack_root.name = "Rack"
	add_child(rack_root)


func _build_vice() -> void:
	var cast := HomeKit.paint(Color(0.2, 0.36, 0.55), 0.35)
	var steel := HomeKit.metal("steel")
	var p := VICE_POS
	HomeKit.box(self, Vector3(0.5, 0.06, 0.18), p + Vector3(0, 0.03, -0.14), cast)
	HomeKit.box(self, Vector3(0.1, 0.16, 0.12), p + Vector3(-0.22, 0.11, -0.14), cast)
	HomeKit.box(self, Vector3(0.02, 0.12, 0.1), p + Vector3(-0.16, 0.13, -0.14), HomeKit.metal("dark"))
	jaw = Node3D.new()
	jaw.position = p + Vector3(0.24, 0, -0.14)
	add_child(jaw)
	HomeKit.box(jaw, Vector3(0.1, 0.16, 0.12), Vector3(0, 0.11, 0), cast)
	HomeKit.box(jaw, Vector3(0.02, 0.12, 0.1), Vector3(-0.06, 0.13, 0), HomeKit.metal("dark"))
	HomeKit.cyl(jaw, 0.015, 0.3, Vector3(0.18, 0.08, 0), steel, Vector3(0, 0, PI / 2))
	HomeKit.cyl(jaw, 0.012, 0.18, Vector3(0.33, 0.08, 0), steel, Vector3(PI / 2, 0, 0))
	for z in [-0.09, 0.09]:
		HomeKit.sphere(jaw, 0.02, Vector3(0.33, 0.08, z), HomeKit.rubber(Color(0.6, 0.1, 0.08)))
	# Vice pad where the crate sits.
	HomeKit.box(self, Vector3(0.42, 0.012, 0.3), p + Vector3(0, 0.006, 0.05), HomeKit.rubber())


func _build_pegboard() -> void:
	var board := StandardMaterial3D.new()
	board.albedo_color = Color(0.82, 0.7, 0.5)
	board.albedo_texture = HomeKit.pegboard_tex()
	board.uv1_scale = Vector3(13, 7, 1)
	board.roughness = 0.85
	var bw := 1.85
	var bc := Vector3(-0.38, TOP_Y + 0.72, -0.42)
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(bw, 1.0)
	mi.mesh = q
	mi.position = bc + Vector3(0, 0, 0.012)
	mi.material_override = board
	add_child(mi)
	HomeKit.box(self, Vector3(bw + 0.06, 1.06, 0.02), bc, HomeKit.wood("walnut"))
	HomeKit.label(self, bc + Vector3(0, 0.42, 0.02), "CRACKING TOOLS", Color(0.15, 0.1, 0.06), 30, 0.0018)
	peg_root = Node3D.new()
	peg_root.name = "Pegboard"
	add_child(peg_root)


## Where tool slot i hangs on the pegboard.
func _peg_pos(i: int) -> Vector3:
	return Vector3(-1.08 + i * 0.35, TOP_Y + 0.7, PEG_Z + 0.03)


# ----------------------------------------------------------- crate models
## A small lockable crate for tier `tier` (body colour, bands and a glowing
## lock plate per tier). Returns the root; its "Lid" child is hinged at the back.
static func crate_model(tier: int) -> Node3D:
	var root := Node3D.new()
	var info := Loot.crate_info(tier)
	var c: Array = info.get("color", [0.5, 0.5, 0.5])
	var body_c := Color(float(c[0]), float(c[1]), float(c[2]))
	var rim := Loot.crate_color(tier)
	var s := CRATE_SIZE
	var body := HomeKit.paint(body_c, 0.55 if tier > 1 else 0.8)
	var band := HomeKit.metal("dark") if tier != 1 else HomeKit.metal("copper")
	HomeKit.box(root, Vector3(s.x, s.y * 0.8, s.z), Vector3(0, s.y * 0.4, 0), body)
	# Ribs / planks.
	for i in 3:
		HomeKit.box(root, Vector3(s.x + 0.01, 0.018, s.z + 0.01), Vector3(0, 0.03 + i * s.y * 0.3, 0), band)
	# Corner caps.
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			HomeKit.box(root, Vector3(0.04, s.y * 0.8 + 0.01, 0.04), Vector3(sx * (s.x / 2 - 0.012), s.y * 0.4, sz * (s.z / 2 - 0.012)), band)
	# Handles on the sides.
	for sx in [-1, 1]:
		HomeKit.torus(root, 0.012, 0.022, Vector3(sx * (s.x / 2 + 0.01), s.y * 0.5, 0), HomeKit.chrome(), Vector3(0, 0, PI / 2))
	# Lock plate with a glowing keyway in the tier colour.
	HomeKit.box(root, Vector3(0.09, 0.08, 0.012), Vector3(0, s.y * 0.55, s.z / 2 + 0.006), HomeKit.metal("steel"))
	HomeKit.box(root, Vector3(0.045, 0.012, 0.006), Vector3(0, s.y * 0.55, s.z / 2 + 0.014), HomeKit.glow(rim, 3.0))
	HomeKit.rivets(root, [Vector3(-0.035, s.y * 0.55 + 0.03, s.z / 2 + 0.013), Vector3(0.035, s.y * 0.55 + 0.03, s.z / 2 + 0.013),
		Vector3(-0.035, s.y * 0.55 - 0.03, s.z / 2 + 0.013), Vector3(0.035, s.y * 0.55 - 0.03, s.z / 2 + 0.013)], 0.005)
	if tier >= 3:
		# Glowing seams on the high tiers.
		for sz in [-1, 1]:
			HomeKit.box(root, Vector3(s.x * 0.9, 0.006, 0.004), Vector3(0, s.y * 0.75, sz * (s.z / 2 + 0.003)), HomeKit.glow(rim, 2.0))
	HomeKit.label(root, Vector3(-s.x * 0.3, s.y * 0.25, s.z / 2 + 0.008), "T%d" % tier, Color(0.95, 0.92, 0.8), 28, 0.0012)
	# Lid on a hinge at the back edge.
	var lid := Node3D.new()
	lid.name = "Lid"
	lid.position = Vector3(0, s.y * 0.8, -s.z / 2)
	root.add_child(lid)
	HomeKit.box(lid, Vector3(s.x + 0.012, s.y * 0.2, s.z + 0.012), Vector3(0, s.y * 0.1, s.z / 2), body)
	HomeKit.box(lid, Vector3(s.x + 0.016, 0.018, s.z + 0.016), Vector3(0, 0.01, s.z / 2), band)
	HomeKit.label(lid, Vector3(0, s.y * 0.2 + 0.002, s.z / 2), String(info.get("name", "Crate")).to_upper(), Color(0.95, 0.9, 0.75), 18, 0.0011, Vector3(-PI / 2, 0, 0))
	return root


# ------------------------------------------------------------ tool models
## Small model of a cracking tool, ~0.3 m long, hanging along +Y.
static func tool_model(id: String) -> Node3D:
	var r := Node3D.new()
	var col := Loot.crate_color(tool_opens(id))
	match id:
		"pry_bar":
			var m := HomeKit.paint(Color(0.75, 0.15, 0.1), 0.35)
			HomeKit.cyl(r, 0.012, 0.32, Vector3(0, 0, 0), m)
			HomeKit.box(r, Vector3(0.06, 0.012, 0.016), Vector3(0.022, -0.165, 0), HomeKit.metal("steel"), Vector3(0, 0, 0.5))
			HomeKit.box(r, Vector3(0.045, 0.014, 0.018), Vector3(-0.012, 0.17, 0), HomeKit.metal("steel"), Vector3(0, 0, -0.6))
		"arc_cutter":
			HomeKit.box(r, Vector3(0.07, 0.16, 0.05), Vector3(0, -0.04, 0), HomeKit.paint(Color(0.95, 0.7, 0.12), 0.35))
			HomeKit.box(r, Vector3(0.05, 0.09, 0.045), Vector3(0, -0.15, 0), HomeKit.rubber())
			HomeKit.cyl(r, 0.06, 0.01, Vector3(0, 0.08, 0.03), HomeKit.metal("steel"), Vector3(PI / 2, 0, 0))
			HomeKit.cyl(r, 0.045, 0.012, Vector3(0, 0.08, 0.03), HomeKit.glow(col, 2.0), Vector3(PI / 2, 0, 0))
		"cipher_spike":
			HomeKit.cyl(r, 0.022, 0.12, Vector3(0, -0.08, 0), HomeKit.rubber(Color(0.2, 0.16, 0.28)))
			HomeKit.torus(r, 0.018, 0.03, Vector3(0, -0.015, 0), HomeKit.metal("brass"))
			HomeKit.cone(r, 0.016, 0.002, 0.18, Vector3(0, 0.08, 0), HomeKit.chrome())
			HomeKit.sphere(r, 0.014, Vector3(0, 0.17, 0), HomeKit.glow(col, 3.0))
		"codebreaker":
			HomeKit.box(r, Vector3(0.11, 0.17, 0.035), Vector3(0, 0, 0), HomeKit.paint(Color(0.15, 0.16, 0.18), 0.3))
			HomeKit.box(r, Vector3(0.08, 0.06, 0.004), Vector3(0, 0.04, 0.019), HomeKit.glow(Color(0.3, 1.0, 0.55), 1.6))
			for i in 6:
				HomeKit.box(r, Vector3(0.018, 0.014, 0.006), Vector3(-0.025 + (i % 3) * 0.025, -0.025 - int(i / 3.0) * 0.022, 0.019), HomeKit.metal("steel"))
			HomeKit.cyl(r, 0.006, 0.06, Vector3(0.035, 0.11, 0), HomeKit.metal("dark"))
		"null_key":
			HomeKit.torus(r, 0.03, 0.045, Vector3(0, 0.1, 0), HomeKit.metal("gun"), Vector3(PI / 2, 0, 0))
			HomeKit.sphere(r, 0.022, Vector3(0, 0.1, 0), HomeKit.glow(col, 3.5))
			HomeKit.box(r, Vector3(0.018, 0.16, 0.012), Vector3(0, -0.02, 0), HomeKit.metal("gun"))
			for i in 3:
				HomeKit.box(r, Vector3(0.03, 0.014, 0.012), Vector3(0.018, -0.07 + i * 0.03, 0), HomeKit.metal("gun"))
		_:
			HomeKit.box(r, Vector3(0.04, 0.28, 0.03), Vector3.ZERO, HomeKit.metal("steel"))
	return r


## Flat painted outline of a tool you don't own (on the pegboard).
static func tool_outline(parent: Node3D, pos: Vector3) -> void:
	var m := HomeKit.paint(Color(0.25, 0.2, 0.15), 0.9)
	HomeKit.box(parent, Vector3(0.012, 0.38, 0.002), pos + Vector3(-0.055, 0, 0), m)
	HomeKit.box(parent, Vector3(0.012, 0.38, 0.002), pos + Vector3(0.055, 0, 0), m)
	HomeKit.box(parent, Vector3(0.11, 0.012, 0.002), pos + Vector3(0, 0.19, 0), m)
	HomeKit.box(parent, Vector3(0.11, 0.012, 0.002), pos + Vector3(0, -0.19, 0), m)


# ------------------------------------------------------------------ state
func _on_vault_changed() -> void:
	if phase != "opening":
		refresh()


## Rebuilds the rack (crates) and the pegboard (tools) from LootVault.
func refresh() -> void:
	if rack_root == null:
		return
	for c in rack_root.get_children():
		c.queue_free()
	crate_clicks.clear()
	var shown := 0
	for i in LootVault.vault.size():
		if i == vice_index and phase != "idle":
			continue
		if shown >= RACK_SLOTS:
			break
		var tier := int(LootVault.vault[i].get("tier", 1))
		var pos := Vector3(RACK_X + (-0.19 if shown % 2 == 0 else 0.19), SHELF_Y[int(shown / 2.0)] + 0.065, 0.02)
		var cm := crate_model(tier)
		cm.position = pos
		cm.rotation.y = (0.06 if shown % 3 == 0 else -0.05)
		rack_root.add_child(cm)
		var idx := i
		var cc := HubClickable.make(rack_root, CRATE_SIZE + Vector3(0.02, 0.04, 0.02), pos + Vector3(0, CRATE_SIZE.y / 2, 0),
			"%s (tier %d): put it in the vice" % [Loot.crate_name(tier), tier], func(_b: int, _p: Vector3) -> void: load_crate(idx))
		cc.payload = idx
		cc.highlight = cm.get_child(0) as MeshInstance3D
		crate_clicks.append(cc)
		shown += 1
	var extra := LootVault.vault.size() - shown - (1 if vice_index >= 0 and phase != "idle" else 0)
	count_label.text = "%d / %d slots%s" % [LootVault.vault.size(), LootVault.vault_slots, ("  +%d more" % extra) if extra > 0 else ""]
	_refresh_pegboard()
	_update_status()


func _refresh_pegboard() -> void:
	for c in peg_root.get_children():
		c.queue_free()
	tool_clicks.clear()
	tool_nodes.clear()
	var tier := _vice_tier()
	for i in TOOL_ORDER.size():
		var id := TOOL_ORDER[i]
		var p := _peg_pos(i)
		# Two pegs per hook.
		for dx in [-0.04, 0.04]:
			HomeKit.cyl(peg_root, 0.006, 0.06, p + Vector3(dx, 0.17, 0.0), HomeKit.chrome(), Vector3(PI / 2, 0, 0))
		var charges := LootVault.tool_charges(id)
		var nm := Loot.item_name(id)
		if charges <= 0:
			tool_outline(peg_root, p + Vector3(0, 0, -0.01))
			var gl := HomeKit.label(peg_root, p + Vector3(0, -0.27, 0.0), nm.to_upper(), Color(0.42, 0.34, 0.26), 30, 0.0012)
			gl.outline_size = 0
			continue
		var tm := tool_model(id)
		tm.position = p
		tm.scale = Vector3.ONE * 1.3
		peg_root.add_child(tm)
		tool_nodes[id] = tm
		var col := Loot.crate_color(tool_opens(id))
		var tl := HomeKit.label(peg_root, p + Vector3(0, -0.27, 0.0), "%s  x%d" % [nm.to_upper(), charges], Color(0.1, 0.07, 0.04), 30, 0.0012)
		tl.outline_size = 0
		HomeKit.box(peg_root, Vector3(0.05, 0.012, 0.004), p + Vector3(0, -0.31, 0.0), HomeKit.glow(col, 2.0))
		var tip := "%s: %d charge%s, opens up to %s" % [nm, charges, "" if charges == 1 else "s", Loot.crate_name(tool_opens(id))]
		if tier > 0:
			var why := tool_block_reason(id, tier)
			tip = ("Use the %s (%d left)" % [nm, charges]) if why == "" else why
		var tc := HubClickable.make(peg_root, Vector3(0.16, 0.36, 0.1), p, tip, func(_b: int, _p: Vector3) -> void: use_tool(id))
		tc.payload = id
		tc.highlight = tm.get_child(0) as MeshInstance3D
		tool_clicks[id] = tc


func _vice_tier() -> int:
	if vice_index < 0 or vice_index >= LootVault.vault.size() or phase != "loaded":
		return 0
	return int(LootVault.vault[vice_index].get("tier", 1))


func _update_status() -> void:
	if status_label == null:
		return
	match phase:
		"loaded":
			var tier := _vice_tier()
			status_label.text = "%s in the vice. Pick a tool (needs %s or better)." % [Loot.crate_name(tier), Loot.item_name(LootVault.tool_needed_for(tier))]
		"opening":
			status_label.text = "Cracking..."
		"done":
			status_label.text = "OPEN: +%d Cr and %d drop%s banked" % [int(last_result.get("credits", 0)), (last_result.get("drops", []) as Array).size(), "" if (last_result.get("drops", []) as Array).size() == 1 else "s"]
		_:
			status_label.text = "Click a crate on the rack." if not LootVault.vault.is_empty() else "No crates in your vault. Bring some home from the red zone."


# ---------------------------------------------------------------- focus
func start() -> void:
	if hub == null or hub.is_focused():
		return
	hub.focus_view(self, Hub.view(to_global(Vector3(-0.6, 2.05, 2.1)), to_global(Vector3(-0.6, TOP_Y + 0.2, -0.2))),
		_hint(), _on_exit, 0.8)
	refresh()


func _hint() -> String:
	return "Click a crate, then a tool   1-6 crate / tool   Space best tool   R return crate   Esc back"


func _on_exit() -> void:
	if _tw and _tw.is_valid():
		_tw.kill()
	_finish_open()
	_return_vice()
	for c in loot_root.get_children():
		c.queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if hub == null or hub.focus_owner != self or not (event is InputEventKey) or not event.pressed or event.is_echo():
		return
	var k := (event as InputEventKey).keycode
	if k >= KEY_1 and k <= KEY_6:
		var n := int(k - KEY_1)
		get_viewport().set_input_as_handled()
		if phase == "loaded":
			var owned := owned_tools()
			if n < owned.size():
				use_tool(owned[n])
		elif n < crate_clicks.size():
			load_crate(int(crate_clicks[n].payload))
	elif k == KEY_SPACE:
		get_viewport().set_input_as_handled()
		if phase == "loaded":
			var best := LootVault.best_tool_for(_vice_tier())
			if best != "":
				use_tool(best)
		elif not crate_clicks.is_empty() and phase == "idle":
			load_crate(int(crate_clicks[0].payload))
	elif k == KEY_R:
		get_viewport().set_input_as_handled()
		_return_vice()


# --------------------------------------------------------------- actions
## Moves vault crate `index` from the rack into the vice.
func load_crate(index: int) -> bool:
	if phase == "opening" or index < 0 or index >= LootVault.vault.size():
		return false
	if phase == "done":
		_finish_open()
	if phase == "loaded":
		_return_vice()
	for c in loot_root.get_children():
		c.queue_free()
	var from := Vector3(RACK_X, 1.0, 0.0)
	for cc in crate_clicks:
		if int(cc.payload) == index:
			from = cc.position - Vector3(0, CRATE_SIZE.y / 2, 0)
	vice_index = index
	phase = "loaded"
	vice_crate = crate_model(int(LootVault.vault[index].get("tier", 1)))
	vice_crate.position = from
	add_child(vice_crate)
	var vc := HubClickable.make(vice_crate, CRATE_SIZE + Vector3(0.02, 0.04, 0.02), Vector3(0, CRATE_SIZE.y / 2, 0), "Put the crate back on the rack", func(_b: int, _p: Vector3) -> void: _return_vice())
	vc.highlight = vice_crate.get_child(0) as MeshInstance3D
	var dest := VICE_POS + Vector3(0, 0.012, 0.0)
	var tw := vice_crate.create_tween()
	tw.tween_property(vice_crate, "position", (from + dest) / 2 + Vector3(0, 0.25, 0.15), 0.22 * time_scale)
	tw.tween_property(vice_crate, "position", dest, 0.2 * time_scale)
	var jt := jaw.create_tween()
	jt.tween_interval(0.4 * time_scale)
	jt.tween_property(jaw, "position:x", VICE_POS.x + CRATE_SIZE.x / 2 + 0.07, 0.25 * time_scale)
	refresh()
	return true


## Puts the crate in the vice back on the rack (no tool used).
func _return_vice() -> void:
	if phase == "opening":
		return
	if vice_crate and is_instance_valid(vice_crate):
		vice_crate.queue_free()
	vice_crate = null
	vice_index = -1
	phase = "idle"
	if jaw:
		jaw.position.x = VICE_POS.x + 0.24
	refresh()


## Clicks a tool on the pegboard: opens the crate in the vice with it.
func use_tool(tool: String) -> Dictionary:
	if phase != "loaded":
		if hub:
			hub.announce("Put a crate in the vice first.", 1.6, HubUI.BAD)
		return {"ok": false, "msg": "No crate in the vice."}
	var tier := _vice_tier()
	var open_time := float(Loot.crate_info(tier).get("open_time", 3.0))
	var tool_node: Node3D = tool_nodes.get(tool)
	phase = "opening"   # keeps the rack/pegboard still while LootVault changes
	var r := open_with(vice_index, tool)
	last_result = r
	if not bool(r.get("ok", false)):
		phase = "loaded"
		if hub:
			hub.announce(String(r.get("msg", "")), 2.2, HubUI.BAD)
		if tool_node:
			var sh := tool_node.create_tween()
			sh.tween_property(tool_node, "rotation:z", 0.25, 0.06)
			sh.tween_property(tool_node, "rotation:z", -0.25, 0.08)
			sh.tween_property(tool_node, "rotation:z", 0.0, 0.06)
		return r
	phase = "opening"
	vice_index = -1   # it's out of the vault now
	_update_status()
	_play_open(tool, tool_node, r, open_time)
	crate_opened.emit(r)
	return r


func _play_open(tool: String, tool_node: Node3D, r: Dictionary, open_time: float) -> void:
	var work := maxf(0.8, SalvageBay.reveal_time(open_time) * 0.7) * time_scale
	var crate := vice_crate
	var held: Node3D = null
	if tool_node:
		held = tool_model(tool)
		held.global_transform = tool_node.global_transform
		add_child(held)
		held.global_transform = tool_node.global_transform
		tool_node.visible = false
	var at := VICE_POS + Vector3(0.0, CRATE_SIZE.y * 0.6, CRATE_SIZE.z / 2 + 0.09)
	_tw = create_tween()
	if held:
		_tw.tween_property(held, "position", at, 0.35 * time_scale).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_tw.parallel().tween_property(held, "rotation", Vector3(-PI / 2, 0, 0.3), 0.35 * time_scale)
	_tw.tween_callback(func() -> void: _shake = work)
	var sparks := maxi(1, int(work / 0.35))
	for i in sparks:
		_tw.tween_callback(func() -> void:
			if is_instance_valid(crate):
				HubBaseKit.sparks(self, VICE_POS + Vector3(0, CRATE_SIZE.y * 0.6, CRATE_SIZE.z / 2), Loot.crate_color(int(r.get("tier", 1))).lerp(Color(1, 0.8, 0.4), 0.5), 16)
			if held and is_instance_valid(held):
				held.rotation.z = 0.3 + (0.25 if i % 2 == 0 else -0.25))
		_tw.tween_interval(work / sparks)
	# Lid pops.
	_tw.tween_callback(func() -> void:
		_shake = 0.0
		if held and is_instance_valid(held):
			held.queue_free()
		if is_instance_valid(crate):
			var lid := crate.get_node_or_null("Lid") as Node3D
			if lid:
				lid.create_tween().tween_property(lid, "rotation:x", -1.9, 0.25 * time_scale).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			HubFX.float_text(self, VICE_POS + Vector3(0, 0.5, 0.1), "OPEN!", Color(1, 0.9, 0.5), 40, 0.25, 1.0))
	_tw.tween_interval(0.3 * time_scale)
	# Loot pops out, one at a time, onto the mat.
	var drops: Array = r.get("drops", [])
	var items: Array = []
	if int(r.get("credits", 0)) > 0:
		items.append({"kind": "credits", "amount": int(r["credits"])})
	items.append_array(drops)
	for i in items.size():
		var d: Dictionary = items[i]
		var slot_i := i
		_tw.tween_callback(func() -> void: _pop_loot(d, slot_i, items.size()))
		_tw.tween_interval(0.32 * time_scale)
	_tw.tween_interval(0.6 * time_scale)
	_tw.tween_callback(func() -> void:
		phase = "done"
		_update_status()
		if hub:
			hub.announce(String(r.get("msg", "")), 3.0, HubUI.GOOD))
	_tw.tween_interval(1.2 * time_scale)
	_tw.tween_callback(_finish_open)


## Clears the opened crate shell from the vice (loot stays on the mat).
func _finish_open() -> void:
	if phase != "opening" and phase != "done":
		return
	if vice_crate and is_instance_valid(vice_crate):
		var vc := vice_crate
		var t := vc.create_tween()
		t.tween_property(vc, "scale", Vector3(0.01, 0.01, 0.01), 0.25 * time_scale)
		t.tween_callback(vc.queue_free)
		if time_scale <= 0.0:
			vc.queue_free()
	vice_crate = null
	vice_index = -1
	phase = "idle"
	if jaw:
		jaw.position.x = VICE_POS.x + 0.24
	refresh()


## One drop jumps out of the crate and lands on the mat, with its name.
func _pop_loot(d: Dictionary, i: int, n: int) -> void:
	var m := loot_model(d)
	var from := VICE_POS + Vector3(0, CRATE_SIZE.y, 0)
	var cols := mini(n, 5)
	var x := lerpf(MAT_X.x, MAT_X.y, (float(i % 5) + 0.5) / float(cols))
	var to := Vector3(x, TOP_Y + 0.01, 0.06 + 0.13 * int(i / 5.0))
	m.position = from
	m.scale = Vector3.ONE * 0.4
	loot_root.add_child(m)
	var t := m.create_tween().set_parallel(true)
	t.tween_property(m, "position:x", to.x, 0.45 * time_scale)
	t.tween_property(m, "position:z", to.z, 0.45 * time_scale)
	t.tween_property(m, "scale", Vector3.ONE * 1.8, 0.3 * time_scale)
	var ty := m.create_tween()
	ty.tween_property(m, "position:y", from.y + 0.28, 0.2 * time_scale).set_ease(Tween.EASE_OUT)
	ty.tween_property(m, "position:y", to.y, 0.25 * time_scale).set_ease(Tween.EASE_IN)
	var label := "+%d Cr" % int(d["amount"]) if String(d["kind"]) == "credits" else Loot.describe_drop(d)
	var col := Color(1.0, 0.85, 0.3) if String(d["kind"]) == "credits" else Loot.drop_color(d)
	HubFX.float_text(self, to + Vector3(0, 0.18, 0.05), label, col, 26, 0.2, 1.4)
	# A little tag that stays by the item until the bench is cleared.
	var tag := HomeKit.label(loot_root, to + Vector3(0, 0.15 + 0.05 * (i % 2), 0.02), label.split(" (")[0], col.lightened(0.2), 22, 0.0011)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true


## Small model for a loot drop (part box, coin stack, scrap, gadget, item, crate).
static func loot_model(d: Dictionary) -> Node3D:
	var r := Node3D.new()
	match String(d.get("kind", "")):
		"credits":
			for k in 4:
				HomeKit.cyl(r, 0.03, 0.008, Vector3(0.004 * (k % 2), 0.005 + k * 0.009, 0), HomeKit.metal("brass"))
			HomeKit.cyl(r, 0.03, 0.008, Vector3(0.05, 0.005, 0.02), HomeKit.metal("brass"))
		"part":
			var col := Loot.drop_color(d)
			HomeKit.box(r, Vector3(0.09, 0.05, 0.07), Vector3(0, 0.025, 0), HomeKit.metal("dark"))
			HomeKit.box(r, Vector3(0.095, 0.01, 0.075), Vector3(0, 0.045, 0), HomeKit.glow(col, 1.8))
			HomeKit.cyl(r, 0.012, 0.05, Vector3(0.05, 0.025, 0), HomeKit.chrome(), Vector3(0, 0, PI / 2))
		"scrap":
			HomeKit.box(r, Vector3(0.05, 0.02, 0.04), Vector3(0, 0.01, 0), HomeKit.metal("copper"), Vector3(0, 0.4, 0))
			HomeKit.box(r, Vector3(0.04, 0.02, 0.03), Vector3(0.025, 0.02, 0.015), HomeKit.metal("steel"), Vector3(0.3, -0.3, 0))
			HomeKit.cyl(r, 0.01, 0.03, Vector3(-0.025, 0.02, 0.01), HomeKit.metal("steel"), Vector3(PI / 2, 0, 0.4))
		"gadget":
			HomeKit.cyl(r, 0.022, 0.07, Vector3(0, 0.035, 0), HomeKit.paint(Loot.drop_color(d), 0.35))
			HomeKit.cyl(r, 0.024, 0.012, Vector3(0, 0.072, 0), HomeKit.metal("dark"))
		"crate":
			var cm := crate_model(int(d.get("tier", 1)))
			cm.scale = Vector3.ONE * 0.35
			r.add_child(cm)
		_:
			var col2 := Loot.drop_color(d)
			HomeKit.sphere(r, 0.025, Vector3(0, 0.025, 0), HomeKit.glow(col2, 1.2))
			HomeKit.torus(r, 0.024, 0.032, Vector3(0, 0.02, 0), HomeKit.metal("brass"))
	return r


func _process(delta: float) -> void:
	_t += delta
	if _shake > 0.0 and vice_crate and is_instance_valid(vice_crate):
		_shake = maxf(0.0, _shake - delta)
		vice_crate.rotation = Vector3(sin(_t * 47.0) * 0.03, 0, sin(_t * 61.0) * 0.04)
	elif vice_crate and is_instance_valid(vice_crate):
		vice_crate.rotation = Vector3.ZERO
