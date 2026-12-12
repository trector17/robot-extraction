class_name HomeStationSlot
extends Node3D
## One station bay in the home base. While the station isn't built it shows
## a cyan hologram blueprint (wireframe of the footprint, name, cost and the
## pilot level it needs) with an E prompt to build it. Once built it calls
## the owner's build callback so the real station appears, and calls it again
## after each upgrade. A short construction burst plays when you build.
##
##   var slot := HomeStationSlot.make(hub, "bed", Vector3(2.2, 1.0, 3.0), func(s: HomeStationSlot, lv: int) -> void:
##       # free s.content's children and build the level-`lv` bunk into s.content
##   )
##   slot.position = Vector3(...)
##   room.add_child(slot)
##
## Upgrades: call slot.try_build() from your own in-world control (a plaque
## or lever); it returns "" or the reason and plays the burst on success.

signal built(level: int)

var hub: Hub
var station_id: String = ""
var footprint := Vector3(2, 1, 2)
var on_build: Callable                    # func(slot: HomeStationSlot, level: int)
var content: Node3D                       # put the built station's nodes here
var blueprint: Node3D
var build_it: HubInteractable
var level: int = 0                        # level the content was last built at
var _label: Label3D
var _holo: StandardMaterial3D
var _t: float = 0.0


static func make(p_hub: Hub, id: String, size: Vector3, build_cb: Callable) -> HomeStationSlot:
	var s := HomeStationSlot.new()
	s.hub = p_hub
	s.station_id = id
	s.footprint = size
	s.on_build = build_cb
	s.name = "Station_" + id
	return s


func _ready() -> void:
	content = Node3D.new()
	content.name = "Content"
	add_child(content)
	_build_blueprint()
	HomeBase.events.changed.connect(refresh)
	refresh()


func _exit_tree() -> void:
	if HomeBase.events.changed.is_connected(refresh):
		HomeBase.events.changed.disconnect(refresh)


func display_name() -> String:
	return String(HomeBase.station_def(station_id).get("name", station_id))


func _build_blueprint() -> void:
	blueprint = Node3D.new()
	blueprint.name = "Blueprint"
	add_child(blueprint)
	_holo = StandardMaterial3D.new()
	_holo.albedo_color = Color(0.3, 0.85, 1.0, 0.25)
	_holo.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_holo.emission_enabled = true
	_holo.emission = Color(0.25, 0.8, 1.0)
	_holo.emission_energy_multiplier = 1.5
	_holo.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_holo.cull_mode = BaseMaterial3D.CULL_DISABLED
	var edge := 0.03
	var s := footprint
	# Wireframe: the 12 edges of the footprint box.
	for y in [0.0, s.y]:
		for z in [-s.z / 2, s.z / 2]:
			_bar(Vector3(s.x, edge, edge), Vector3(0, y, z))
		for x in [-s.x / 2, s.x / 2]:
			_bar(Vector3(edge, edge, s.z), Vector3(x, y, 0))
	for x in [-s.x / 2, s.x / 2]:
		for z in [-s.z / 2, s.z / 2]:
			_bar(Vector3(edge, s.y, edge), Vector3(x, s.y / 2, z))
	# Floor grid plate.
	var plate := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(s.x, 0.01, s.z)
	plate.mesh = pm
	plate.position.y = 0.02
	var fm := _holo.duplicate() as StandardMaterial3D
	fm.albedo_color.a = 0.08
	plate.material_override = fm
	blueprint.add_child(plate)
	_label = HubFX.text(blueprint, Vector3(0, s.y + 0.55, 0), "", Color(0.6, 0.95, 1.0), 40, 0.004)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.outline_size = 8
	build_it = HubInteractable.make("Build", func() -> void: try_build(), maxf(1.8, maxf(s.x, s.z) * 0.75))
	build_it.position = Vector3(0, 1.0, 0)
	build_it.locked_reason = func() -> String:
		var why := HomeBase.build_block_reason(station_id)
		return "" if why == "" else "%s blueprint: %s" % [display_name(), why]
	blueprint.add_child(build_it)


func _bar(size: Vector3, pos: Vector3) -> void:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	m.mesh = b
	m.position = pos
	m.material_override = _holo
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	blueprint.add_child(m)


## Shows the blueprint or the built station for the current level.
func refresh() -> void:
	var lv := HomeBase.station_level(station_id)
	blueprint.visible = lv == 0 and HomeBase.is_unlocked()
	build_it.prompt = "Build %s (%s)" % [display_name(), HomeBase.cost_text(HomeBase.next_cost(station_id))]
	var nd := HomeBase.level_def(station_id, 1)
	_label.text = "%s\nBLUEPRINT\n%s  -  Lv %d" % [display_name().to_upper(), HomeBase.cost_text(nd.get("cost", {})), int(nd.get("level", 1))]
	# Hide the interactable completely while it isn't a blueprint.
	build_it.process_mode = Node.PROCESS_MODE_INHERIT if blueprint.visible else Node.PROCESS_MODE_DISABLED
	if blueprint.visible:
		if not build_it.is_in_group("hub_interactable"):
			build_it.add_to_group("hub_interactable")
	elif build_it.is_in_group("hub_interactable"):
		build_it.remove_from_group("hub_interactable")
	if lv != level:
		level = lv
		# Upgrading from a plaque while focused on this station: the focused
		# node is about to be freed, so hand the camera back first.
		if hub and hub.is_focused() and hub.focus_owner is Node and is_instance_valid(hub.focus_owner) \
				and (hub.focus_owner == content or content.is_ancestor_of(hub.focus_owner as Node)):
			hub.end_focus(0.3)
		for c in content.get_children():
			c.queue_free()
		if lv > 0 and on_build.is_valid():
			on_build.call(self, lv)


## Builds (or upgrades) the station one level. Returns "" or the reason.
func try_build() -> String:
	var why := HomeBase.build(station_id)
	if why != "":
		if hub:
			hub.announce(why, 2.5, HubUI.BAD)
		return why
	refresh()
	burst()
	if hub:
		var lv := HomeBase.station_level(station_id)
		var nm := String(HomeBase.level_def(station_id, lv).get("name", ""))
		hub.announce("%s %s built" % [display_name(), nm] if lv == 1 or nm == "" else "%s upgraded to %s" % [display_name(), nm], 2.5, HubUI.GOOD)
	built.emit(HomeBase.station_level(station_id))
	return ""


## Construction sparks and a quick scale-in of the content.
func burst() -> void:
	content.scale = Vector3(1, 0.05, 1)
	content.create_tween().tween_property(content, "scale", Vector3.ONE, 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	for i in 6:
		var a := float(i) / 6.0 * TAU
		var p := Vector3(cos(a) * footprint.x * 0.45, footprint.y * 0.6, sin(a) * footprint.z * 0.45)
		HubFX.float_text(self, p, "*", Color(1.0, 0.8, 0.35), 72, 0.6, 0.5)


func _process(delta: float) -> void:
	if blueprint.visible:
		_t += delta
		_holo.emission_energy_multiplier = 1.2 + 0.5 * sin(_t * 3.0)
