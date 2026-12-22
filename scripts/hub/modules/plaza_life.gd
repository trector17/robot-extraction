extends Node3D
## Plaza life module: pilot creator (first run + Base mirror), the plaza
## centrepiece and set dressing (PlazaDecor), the walking crowd
## (PlazaCrowd), in-world conversations with named NPCs (PlazaTalk), props
## you use in place (PlazaProps: plaque, vending machine, benches) and the
## ambient chatter / scrap pigeons (PlazaAmbient). Your nemeses and Ring
## rivals walk with the crowd and taunt you (PlazaRivals, C98).

const WELCOME := "New pilot registered at Scrapline. Who are you?"
const MIRROR_POS := Vector3(13.65, 0, 30)
const WALKERS := 28
const GROUP_CENTERS: Array[Vector3] = [Vector3(-10, 0, -12), Vector3(10, 0, -1), Vector3(-6, 0, 9.4)]

## Named NPCs: name, position, look. Their conversations live in PlazaDialogue.
const TALKERS: Array[Dictionary] = [
	{
		"name": "Old Sprocket", "pos": Vector3(-7.4, 0, -9.2), "title": "Veteran pilot",
		"look": {"body": 2, "skin": 4, "jacket": Color(0.35, 0.3, 0.22), "headset": 1, "visor": 3},
	},
	{
		"name": "Mira", "pos": Vector3(4.6, 0, 10.0), "title": "Mechanic",
		"look": {"body": 0, "skin": 1, "jacket": Color(0.2, 0.35, 0.55), "headset": 0, "visor": 6},
	},
	{
		"name": "Lucky Lou", "pos": Vector3(-15.4, 0, -15.0), "title": "Bookie",
		"look": {"body": 1, "skin": 2, "jacket": Color(0.6, 0.1, 0.15), "headset": 2, "visor": 3},
	},
	{
		"name": "Wire", "pos": Vector3(9.0, 0, -16.4), "title": "News vendor",
		"look": {"body": 0, "skin": 5, "jacket": Color(0.85, 0.75, 0.2), "headset": 3, "visor": 0},
	},
	{
		"name": "Dex", "pos": Vector3(15.4, 0, -1.6), "title": "Arcade regular",
		"look": {"body": 0, "skin": 0, "jacket": Color(0.5, 0.2, 0.7), "headset": 0, "visor": 4},
	},
]

var hub: Hub
var crowd: PlazaCrowd
var decor: PlazaDecor
var creator: PlazaPilotCreator
var talk: PlazaTalk
var props: PlazaProps
var ambient: PlazaAmbient
var rivals: PlazaRivals
var statue: Node3D
var mirror_light: OmniLight3D
var talkers: Array[Dictionary] = []   # {name, node, fig, parts, signs, phase}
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
	talk = PlazaTalk.new()
	talk.name = "Talk"
	talk.hub = hub
	add_child(talk)
	props = PlazaProps.new()
	props.name = "Props"
	add_child(props)
	props.build(hub, decor, crowd)
	_build_mirror()
	_build_talkers()
	# C98: each nemesis / Ring rival takes a crowd walker's place (same crowd cost).
	var picks := PlazaRivals.pick()
	crowd.spawn(maxi(0, WALKERS - picks.size()), GROUP_CENTERS)
	rivals = PlazaRivals.new()
	rivals.name = "Rivals"
	add_child(rivals)
	rivals.build(hub, crowd, picks)
	ambient = PlazaAmbient.new()
	ambient.name = "Ambient"
	add_child(ambient)
	ambient.build(hub, crowd, decor, talkers, talk)
	if not bool(HubState.profile.get("created", false)):
		open_creator.call_deferred(WELCOME)


## C98: re-picks the nemeses / Ring rivals walking the Plaza (the Ring calls
## this after every ranked bout settles). Plain walkers make room for new
## rivals so the Plaza keeps the same figure budget (C52).
func refresh_rivals() -> void:
	if rivals == null or crowd == null:
		return
	var picks := PlazaRivals.pick()
	rivals.rebuild(picks)
	var plain: Array = crowd.walkers.filter(func(w: PlazaCrowd.Walker) -> bool: return not w.quiet)
	var extra := plain.size() - maxi(0, WALKERS - picks.size())
	for i in maxi(0, extra):
		crowd.remove_walker((plain[plain.size() - 1 - i] as PlazaCrowd.Walker).node)


# --------------------------------------------------------------- creator
## Opens the pilot creator panel. Returns the creator so callers can drive it.
func open_creator(welcome: String = "") -> PlazaPilotCreator:
	var first := not bool(HubState.profile.get("created", false))
	var w := HubUI.window("PILOT REGISTRY" if first else "CHANGE YOUR LOOK", Vector2(900, 580), HubUI.CYAN)
	creator = PlazaPilotCreator.new()
	creator.setup(welcome, first and not Onboarding.everything_open())
	(w["body"] as VBoxContainer).add_child(creator)
	creator.confirmed.connect(func() -> void:
		hub.close_panel()
		hub.toast(("Welcome to Scrapline, %s." if first else "Looking sharp, %s.") % String(HubState.profile.get("callsign", "pilot"))))
	var root: Control = w["root"]
	if first:
		root.add_child(BuildInfo.corner_label())  # C56: which build the new pilot is on
	hub.open_panel(root)
	if first:
		# C24: the first Close only warns that it skips registration.
		var c := creator
		creator.guard_close = true
		root.disconnect("close_requested", hub.close_panel)
		root.connect("close_requested", func() -> void:
			if c.request_close():
				hub.close_panel())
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
		var s1 := hub.add_sign(String(d["name"]), Vector3(0, 2.25, 0), HubUI.ACCENT, 34, node, true)
		var s2 := hub.add_sign(String(d["title"]), Vector3(0, 2.02, 0), HubUI.DIM, 20, node, true)
		var nm := String(d["name"])
		var it := HubInteractable.make("Talk to " + nm, func() -> void: talk_to(nm), 2.2)
		node.add_child(it)
		talkers.append({"name": nm, "node": node, "fig": fig, "parts": parts, "signs": [s1, s2], "phase": randf() * TAU, "shout": 0.0})
		crowd.add_obstacle(node.position, 0.8)


## Starts an in-world conversation with a named NPC (camera two-shot,
## speech bubbles, clickable replies). Returns false if it can't start.
func talk_to(npc_name: String) -> bool:
	for tk in talkers:
		if String(tk["name"]) == npc_name:
			return talk.start(tk)
	return false


# --------------------------------------------------------------- animate
func _process(delta: float) -> void:
	_t += delta
	var pp := Vector3(9999, 0, 9999)
	if hub and hub.pilot:
		pp = hub.pilot.global_position
	for tk in talkers:
		if talk.is_talking() and talk.npc_name == String(tk["name"]):
			continue   # PlazaTalk poses the NPC it is talking with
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
		var shout := float(tk.get("shout", 0.0))
		if shout > 0.0:
			# Wire waves the paper overhead while shouting a headline.
			tk["shout"] = shout - delta
			if arm:
				arm.rotation.x = lerpf(arm.rotation.x, -2.7 + sin(_t * 8.0) * 0.25, clampf(8.0 * delta, 0.0, 1.0))
			if head:
				head.rotation.x = -0.15
		elif arm:
			arm.rotation.x = lerpf(arm.rotation.x, -0.25 * maxf(0.0, sin(_t * 0.9 + ph)) + sin(_t * 1.7 + ph) * 0.05, clampf(5.0 * delta, 0.0, 1.0))
			if head:
				head.rotation.x = lerpf(head.rotation.x, 0.0, clampf(5.0 * delta, 0.0, 1.0))
	if _mirror_mat:
		_mirror_mat.emission_energy_multiplier = 0.35 + 0.1 * sin(_t * 1.5)
	if mirror_light:
		mirror_light.light_energy = 1.1 + 0.15 * sin(_t * 2.3)
