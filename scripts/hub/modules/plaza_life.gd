extends Node3D
## Plaza life module: pilot creator (first run + Base mirror), the plaza
## centrepiece and set dressing (PlazaDecor), the walking crowd
## (PlazaCrowd) and named NPCs you can talk to.

const WELCOME := "New pilot registered at Scrapline. Who are you?"
const MIRROR_POS := Vector3(13.65, 0, 30)
const WALKERS := 28
const GROUP_CENTERS: Array[Vector3] = [Vector3(-10, 0, -12), Vector3(10, 0, -1), Vector3(-6, 0, 9.4)]

## Named NPCs: name, position, look, dialogue lines.
const TALKERS: Array[Dictionary] = [
	{
		"name": "Old Sprocket", "pos": Vector3(-7.4, 0, -9.2), "title": "Veteran pilot",
		"look": {"body": 2, "skin": 4, "jacket": Color(0.35, 0.3, 0.22), "headset": 1, "visor": 3},
		"lines": [
			"Forty years linking into bots and I still get the shakes before a drop. Good. Means you're alive.",
			"Your link rig is in your Base. Sit in it to build your bot and deploy to the Yard.",
			"Out there, nothing you carry is yours until you extract. Die with a full hold and it's all gone.",
			"See that bronze giant? Brass Tusk. I was in the stands the night it went forty-nil. Never lost a part.",
		],
	},
	{
		"name": "Mira", "pos": Vector3(4.6, 0, 10.0), "title": "Mechanic",
		"look": {"body": 0, "skin": 1, "jacket": Color(0.2, 0.35, 0.55), "headset": 0, "visor": 6},
		"lines": [
			"Hey, rookie. Mira. I fix what you break, for a price.",
			"Broke? Take the junkyard bot. It's free, every time. Lose it out there and nobody cries.",
			"Bring parts home intact. Cut limbs off wrecks instead of blasting them to slag.",
			"Watch your power and weight budgets in the rig. An overloaded core is a dead core.",
		],
	},
	{
		"name": "Lucky Lou", "pos": Vector3(-15.4, 0, -15.0), "title": "Bookie",
		"look": {"body": 1, "skin": 2, "jacket": Color(0.6, 0.1, 0.15), "headset": 2, "visor": 3},
		"lines": [
			"Psst. Pilot. You look like someone who knows a winner when they see one.",
			"The Lucky Bolt runs on Chips. Buy them with Credits at the cashier. Cash out any time, small fee.",
			"There's a daily cap on Chip buys. The house likes you coming back tomorrow. So do I.",
			"Ring fights never destroy parts, so the bots go all out. Makes for honest odds. Mostly.",
		],
	},
	{
		"name": "Wire", "pos": Vector3(9.0, 0, -16.4), "title": "News vendor",
		"look": {"body": 0, "skin": 5, "jacket": Color(0.85, 0.75, 0.2), "headset": 3, "visor": 0},
		"lines": [
			"Extra, extra! Scrap prices up, harvester swarms out by the rail yard!",
			"Arena's got a fight tonight. Win or lose, every part walks out of the Ring in one piece.",
			"Word is the deeper Yard spits out Mystic-tier cores. Word is also that nobody comes back from there.",
		],
	},
	{
		"name": "Dex", "pos": Vector3(15.4, 0, -1.6), "title": "Arcade regular",
		"look": {"body": 0, "skin": 0, "jacket": Color(0.5, 0.2, 0.7), "headset": 0, "visor": 4},
		"lines": [
			"You play? The arcade's right behind me. I hold three high scores. Four if you count the broken cabinet.",
			"Fame's what gets you noticed around here. Win in the Ring, top the boards, extract big.",
			"Vendor Row has new paint jobs. I'm saving up for the violet visor. Don't tell anyone.",
		],
	},
]

const PLAQUE_TEXT := "BRASS TUSK\nArena champion of the Second Era\n\nA siege-walker built from a single salvage run that its pilot, Hollis \"Tusk\" Varga, dragged home through a three-day dust storm. Forty fights, forty wins, and not one part lost to the scrap pile.\n\nWhen Varga retired, the bot was cast in bronze where the old extraction beacon once stood, so every pilot leaving for the Yard walks past it.\n\n\"Bring it home. All of it.\""

var hub: Hub
var crowd: PlazaCrowd
var decor: PlazaDecor
var creator: PlazaPilotCreator
var statue: Node3D
var mirror_light: OmniLight3D
var talkers: Array[Dictionary] = []   # {name, node, parts, lines}
var dialogue_label: Label
var dialogue_next_button: Button
var dialogue_lines: Array = []
var dialogue_index: int = 0
var _t: float = 0.0
var _mirror_mat: StandardMaterial3D


func setup(p_hub: Hub) -> void:
	hub = p_hub
	crowd = PlazaCrowd.new()
	crowd.name = "Crowd"
	crowd.hub = hub
	add_child(crowd)
	decor = PlazaDecor.new()
	decor.name = "Decor"
	add_child(decor)
	decor.build(hub, crowd)
	statue = decor.statue_root
	_build_plaque()
	_build_mirror()
	_build_talkers()
	crowd.spawn(WALKERS, GROUP_CENTERS)
	if not bool(HubState.profile.get("created", false)):
		open_creator.call_deferred(WELCOME)


# --------------------------------------------------------------- creator
## Opens the pilot creator panel. Returns the creator so callers can drive it.
func open_creator(welcome: String = "") -> PlazaPilotCreator:
	var first := not bool(HubState.profile.get("created", false))
	var w := HubUI.window("PILOT REGISTRY" if first else "CHANGE YOUR LOOK", Vector2(900, 580), HubUI.CYAN)
	creator = PlazaPilotCreator.new()
	creator.setup(welcome)
	(w["body"] as VBoxContainer).add_child(creator)
	creator.confirmed.connect(func() -> void:
		hub.close_panel()
		hub.toast(("Welcome to Scrapline, %s." if first else "Looking sharp, %s.") % String(HubState.profile.get("callsign", "pilot"))))
	hub.open_panel(w["root"])
	return creator


# ---------------------------------------------------------------- mirror
func _build_mirror() -> void:
	var m := Node3D.new()
	m.name = "Mirror"
	m.position = MIRROR_POS
	m.rotation.y = -PI / 2   # faces west, into the Base
	add_child(m)
	var frame_c := HubUI.CYAN
	RobotBuilder.add_box(m, Vector3(1.6, 2.7, 0.1), Vector3(0, 1.45, 0.0), Color(0.08, 0.08, 0.1))
	var glass := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(1.3, 2.4)
	glass.mesh = q
	glass.position = Vector3(0, 1.45, 0.06)
	_mirror_mat = StandardMaterial3D.new()
	_mirror_mat.albedo_color = Color(0.55, 0.62, 0.72)
	_mirror_mat.metallic = 1.0
	_mirror_mat.roughness = 0.05
	_mirror_mat.emission_enabled = true
	_mirror_mat.emission = Color(0.2, 0.35, 0.45)
	_mirror_mat.emission_energy_multiplier = 0.4
	glass.material_override = _mirror_mat
	m.add_child(glass)
	for e in [[Vector3(1.7, 0.08, 0.12), Vector3(0, 2.84, 0.04)], [Vector3(1.7, 0.08, 0.12), Vector3(0, 0.06, 0.04)],
			[Vector3(0.08, 2.86, 0.12), Vector3(-0.81, 1.45, 0.04)], [Vector3(0.08, 2.86, 0.12), Vector3(0.81, 1.45, 0.04)]]:
		RobotBuilder.add_box(m, e[0], e[1], frame_c, true)
	hub.add_sign("MIRROR", Vector3(0, 3.1, 0.06), frame_c, 32, m)
	mirror_light = Hub.light(m, Vector3(0, 2.2, 1.2), frame_c, 1.2, 5)
	mirror_light.shadow_enabled = false
	var it := HubInteractable.make("Change your look", func() -> void: open_creator(), 2.2)
	it.position = Vector3(0, 0, 1.0)
	m.add_child(it)


# ---------------------------------------------------------------- plaque
func _build_plaque() -> void:
	var it := HubInteractable.make("Read the plaque", open_plaque, 1.9)
	it.position = PlazaDecor.STATUE_POS + Vector3(0, 0, 2.6)
	add_child(it)


func open_plaque() -> void:
	var w := HubUI.window("THE BRASS TUSK", Vector2(620, 440), Color(1.0, 0.8, 0.45))
	(w["body"] as VBoxContainer).add_child(HubUI.wrap_label(PLAQUE_TEXT, 17, Color(0.95, 0.88, 0.75)))
	hub.open_panel(w["root"])


# --------------------------------------------------------------- talkers
func _build_talkers() -> void:
	for d in TALKERS:
		var node := Node3D.new()
		node.name = String(d["name"]).replace(" ", "")
		node.position = d["pos"]
		add_child(node)
		var look_src: Dictionary = d["look"]
		var look := {
			"body": int(look_src["body"]),
			"skin": HubState.SKIN_TONES[int(look_src["skin"])],
			"jacket": look_src["jacket"],
			"pants": Color(0.16, 0.16, 0.19),
			"headset": int(look_src["headset"]),
			"visor": HubState.VISOR_COLORS[int(look_src["visor"])],
		}
		var fig := Node3D.new()
		node.add_child(fig)
		var parts := PilotModel.build(fig, look)
		var to_center := Vector3(0, 0, -6) - node.position
		fig.rotation.y = atan2(-to_center.x, -to_center.z)
		hub.add_sign(String(d["name"]), Vector3(0, 2.25, 0), HubUI.ACCENT, 34, node, true)
		hub.add_sign(String(d["title"]), Vector3(0, 2.02, 0), HubUI.DIM, 20, node, true)
		var nm := String(d["name"])
		var it := HubInteractable.make("Talk to " + nm, func() -> void: talk(nm), 2.2)
		node.add_child(it)
		talkers.append({"name": nm, "node": node, "fig": fig, "parts": parts, "lines": d["lines"], "phase": randf() * TAU})
		crowd.add_obstacle(node.position, 0.8)


func talk(npc_name: String) -> void:
	var lines: Array = []
	var title := ""
	for d in TALKERS:
		if String(d["name"]) == npc_name:
			lines = d["lines"]
			title = "%s  -  %s" % [npc_name, String(d["title"])]
	if lines.is_empty():
		return
	var w := HubUI.window(title, Vector2(640, 300))
	var body := w["body"] as VBoxContainer
	dialogue_lines = lines
	dialogue_index = 0
	dialogue_label = HubUI.wrap_label("", 19)
	dialogue_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(dialogue_label)
	var row := HubUI.hbox()
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	dialogue_next_button = HubUI.button("Next", dialogue_next, 120)
	row.add_child(dialogue_next_button)
	body.add_child(row)
	_show_line()
	hub.open_panel(w["root"])
	HubState.bump_stat("plaza_talks")


func _show_line() -> void:
	dialogue_label.text = "\"%s\"" % String(dialogue_lines[dialogue_index])
	var last := dialogue_index >= dialogue_lines.size() - 1
	dialogue_next_button.text = "Bye" if last else "Next  (%d/%d)" % [dialogue_index + 1, dialogue_lines.size()]


## Advances the dialogue; closes the panel after the last line.
func dialogue_next() -> void:
	dialogue_index += 1
	if dialogue_index >= dialogue_lines.size():
		hub.close_panel()
		return
	_show_line()


# --------------------------------------------------------------- animate
func _process(delta: float) -> void:
	_t += delta
	var pp := Vector3(9999, 0, 9999)
	if hub and hub.pilot:
		pp = hub.pilot.global_position
	for tk in talkers:
		var node := tk["node"] as Node3D
		var fig := tk["fig"] as Node3D
		var parts: Dictionary = tk["parts"]
		var ph := float(tk["phase"])
		var to := pp - node.position
		to.y = 0.0
		if to.length() < 5.0:
			fig.rotation.y = lerp_angle(fig.rotation.y, atan2(-to.x, -to.z), clampf(4.0 * delta, 0.0, 1.0))
		var head := parts.get("head") as Node3D
		if head:
			head.rotation.y = sin(_t * 0.6 + ph) * 0.35
		var arm := parts.get("arm_r") as Node3D
		if arm:
			arm.rotation.x = -0.25 * maxf(0.0, sin(_t * 0.9 + ph)) + sin(_t * 1.7 + ph) * 0.05
	if _mirror_mat:
		_mirror_mat.emission_energy_multiplier = 0.35 + 0.1 * sin(_t * 1.5)
	if mirror_light:
		mirror_light.light_energy = 1.1 + 0.15 * sin(_t * 2.3)
