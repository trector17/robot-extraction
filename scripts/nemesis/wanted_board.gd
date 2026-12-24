extends Node3D
## The Wanted board: a physical board on the back wall of your Base with a
## poster for each of your top nemeses (portrait in their colours, callsign,
## rank, trait, what they stole from you, bounty). Readable in the 3D world;
## press E at it for a one-line summary toast. Loaded as a hub module by
## scripts/hub/modules/wanted_board.gd.

const BOARD_POS := Vector3(0, 0, 35.7)   # Base back wall, facing the door
const POSTERS := 3
const PAPER := Color(0.82, 0.76, 0.62)
const INK := Color(0.12, 0.08, 0.06)
const RED := Color(0.75, 0.1, 0.08)

var hub: Node3D
var posters: Array = []        # pilot dicts shown, in order
var labels: Array[Label3D] = []


func setup(p_hub: Node3D) -> void:
	hub = p_hub
	position = BOARD_POS
	rotation.y = PI
	build()


func build() -> void:
	for c in get_children():
		c.queue_free()
	labels.clear()
	# Frame: dark steel board with a lit header strip.
	RobotBuilder.add_box(self, Vector3(7.6, 3.5, 0.12), Vector3(0, 2.55, 0), Color(0.09, 0.08, 0.07))
	# Absorb the task light in the cork, so the poster text isn't crossed by
	# a hard specular reflection. Keep the original diffuse illumination.
	var cork := RobotBuilder.add_box(self, Vector3(7.4, 3.3, 0.04), Vector3(0, 2.5, 0.07), Color(0.35, 0.24, 0.14))
	cork.material_override = RobotBuilder.make_mat(Color(0.39, 0.273, 0.167), false, 2.0, "card")
	RobotBuilder.add_box(self, Vector3(7.6, 0.08, 0.16), Vector3(0, 4.33, 0.02), RED.lightened(0.3), true)
	_label("WANTED · RED YARD GRUDGES", Vector3(0, 4.62, 0.05), RED.lightened(0.45), 64, true)
	var light := OmniLight3D.new()
	light.position = Vector3(0, 3.4, 1.6)
	light.light_color = Color(1.0, 0.85, 0.7)
	light.light_energy = 2.4
	light.light_specular = 0.06
	light.omni_range = 6.0
	add_child(light)

	posters = NemesisRoster.wanted(POSTERS)
	var known := NemesisRoster.active().filter(func(p: Dictionary) -> bool: return not NemesisRoster.is_nemesis(p))
	known.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["encounters"]) > int(b["encounters"]) if int(a["encounters"]) != int(b["encounters"]) else String(a["id"]) < String(b["id"]))
	var shown := posters.duplicate()
	for p in known:
		if shown.size() >= POSTERS:
			break
		shown.append(p)
	if shown.is_empty():
		_label("NO OPEN GRUDGES\n\nRival pilots who kill you in the Red Yard\nget a poster here: what they took, and\nwhat they're worth to bring down.", Vector3(0, 2.5, 0.12), PAPER, 40, false)
		return
	for i in shown.size():
		var x := (float(i) - (shown.size() - 1) * 0.5) * 2.4
		_poster(shown[i], Vector3(x, 2.45, 0.1), posters.has(shown[i]))

	var it := HubInteractable.make("Read the Wanted board", _summary, 3.2)
	it.position = Vector3(0, 0, 1.4)
	add_child(it)


func _poster(p: Dictionary, at: Vector3, wanted: bool) -> void:
	var root := Node3D.new()
	root.position = at
	root.rotation.z = deg_to_rad(float(int(p["seed"]) % 5 - 2))  # pinned slightly crooked
	add_child(root)
	var paper := PAPER if wanted else PAPER.darkened(0.25)
	RobotBuilder.add_box(root, Vector3(2.1, 2.9, 0.02), Vector3.ZERO, paper)
	RobotBuilder.add_box(root, Vector3(0.1, 0.1, 0.05), Vector3(0, 1.36, 0.02), RED, true)  # pin
	var head := "WANTED" if wanted else "KNOWN RIVAL"
	if wanted and String(p.get("grudge_kind", "")) == "revenge":
		head = "REVENGE"
	_label(head, Vector3(0, 1.14, 0.03), RED if wanted else INK.lightened(0.3), 54, false, root)
	_portrait(root, p, Vector3(0, 0.42, 0.02))
	_label(String(p["callsign"]).to_upper(), Vector3(0, -0.24, 0.03), INK, 34, false, root)
	var tname := String(NemesisRoster.trait_cfg(String(p["trait"])).get("name", p["trait"]))
	_label("RANK %d %s %s\n%s" % [int(p["rank"]), _stars(int(p["rank"])), NemesisRoster.rank_title(p).to_upper(), tname.to_upper()],
		Vector3(0, -0.5, 0.03), INK.lightened(0.15), 24, false, root)
	var stolen := NemesisRoster.stolen_names(p)
	var took := "SEEN %d TIMES" % int(p["encounters"])
	if not stolen.is_empty():
		took = "STOLE: " + ", ".join(stolen)
	elif wanted and String(p.get("grudge_kind", "")) == "revenge":
		took = "YOU SCRAPPED THEM. THEY REMEMBER."
	elif wanted:
		took = "KILLED YOU %d×" % int(p["kills"])
	var tl := _label(took.to_upper(), Vector3(0, -0.86, 0.03), RED.darkened(0.2) if not stolen.is_empty() else INK, 24, false, root)
	tl.width = 360
	tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if wanted:
		_label("%d CR" % NemesisRoster.bounty_for(p), Vector3(0, -1.2, 0.03), RED, 46, false, root)
	else:
		_label("NO BOUNTY", Vector3(0, -1.2, 0.03), INK.lightened(0.35), 30, false, root)


## A little pilot portrait built from boxes, varied by the pilot's seed.
func _portrait(root: Node3D, p: Dictionary, at: Vector3) -> void:
	var col := NemesisRoster.color_of(p)
	var seed := int(p["seed"])
	var frame := Node3D.new()
	frame.position = at
	root.add_child(frame)
	RobotBuilder.add_box(frame, Vector3(1.1, 0.9, 0.02), Vector3.ZERO, col.darkened(0.55))
	var hw := 0.42 + float(seed % 3) * 0.06
	RobotBuilder.add_box(frame, Vector3(hw, 0.5, 0.03), Vector3(0, 0.0, 0.02), Color(0.16, 0.16, 0.18))   # helmet
	RobotBuilder.add_box(frame, Vector3(hw + 0.24, 0.2, 0.03), Vector3(0, -0.35, 0.02), Color(0.2, 0.2, 0.22))  # shoulders
	match seed % 3:
		0:
			RobotBuilder.add_box(frame, Vector3(hw * 0.8, 0.08, 0.02), Vector3(0, 0.04, 0.04), col, true)  # slit visor
		1:
			for sx in [-0.09, 0.09]:
				RobotBuilder.add_box(frame, Vector3(0.09, 0.09, 0.02), Vector3(sx, 0.05, 0.04), col, true)  # twin optics
		_:
			RobotBuilder.add_box(frame, Vector3(0.14, 0.14, 0.02), Vector3(0, 0.04, 0.04), col, true)  # cyclops
	if (seed / 3) % 2 == 0:
		RobotBuilder.add_box(frame, Vector3(0.03, 0.22, 0.02), Vector3(hw * 0.35, 0.35, 0.02), col.lightened(0.2))  # antenna
	_label(String(p.get("emblem", "")).to_upper(), Vector3(0.4, -0.36, 0.04), col.lightened(0.3), 18, false, frame)


func _stars(n: int) -> String:
	return "*".repeat(clampi(n, 1, 5))


func _label(text: String, pos: Vector3, col: Color, size: int, outline: bool, parent: Node3D = null) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = 0.005
	l.modulate = col
	l.outline_size = 10 if outline else 0
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.position = pos
	l.double_sided = false
	(parent if parent else self).add_child(l)
	labels.append(l)
	return l


func _summary() -> void:
	if posters.is_empty():
		_toast("No nemeses yet. Rivals who kill you in the Red Yard get a poster.")
		return
	var bits: Array[String] = []
	for p in posters:
		var s := "%s (rank %d, %d Cr)" % [p["callsign"], int(p["rank"]), NemesisRoster.bounty_for(p)]
		var st := NemesisRoster.stolen_names(p)
		if not st.is_empty():
			s += " has your " + ", ".join(st)
		bits.append(s)
	_toast("Wanted: " + "; ".join(bits))


func _toast(t: String) -> void:
	if hub and hub.has_method("toast"):
		hub.call("toast", t, 6.0)


## Text of every label (tests read the board without a renderer).
func board_text() -> String:
	var out: Array[String] = []
	for l in labels:
		if is_instance_valid(l):
			out.append(l.text)
	return "\n".join(out)
