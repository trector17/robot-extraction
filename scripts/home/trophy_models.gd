class_name TrophyModels
extends RefCounted
## The 3D trophies on the home trophy wall (C88). Each builder puts one model
## on the floor point of `root` (local +Z faces the room). `metal` is the
## trophy's tier (0 bronze, 1 silver, 2 gold): it changes the metal AND adds
## ornaments (silver: engraved bands, a second ring; gold: lid, gem, crown,
## glow). Locked trophies are built at bronze and turned into a dark shadow
## with shade() so the wall doubles as a chase list.

const SHADOW := Color(0.045, 0.047, 0.055)
const WOOD := Color(0.3, 0.17, 0.09)
const STONE := Color(0.13, 0.13, 0.15)
const BRASS := Color(0.62, 0.48, 0.24)


static func metal_mat(metal: int) -> StandardMaterial3D:
	var c := Trophies.metal_color(metal)
	var m := RobotBuilder.make_mat(c, false, 2.0, Trophies.metal_family(metal))
	m.metallic = [0.55, 0.8, 0.45][clampi(metal, 0, 2)]
	m.roughness = [0.55, 0.3, 0.32][clampi(metal, 0, 2)]
	if metal >= 2:
		# a faint warm glow keeps gold reading gold under the cool room light
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 0.3
	return m


static func _mi(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _cyl(top: float, bottom: float, h: float, segs: int = 20) -> CylinderMesh:
	var cm := CylinderMesh.new()
	cm.top_radius = top
	cm.bottom_radius = bottom
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 1
	return cm


static func _torus(inner: float, outer: float) -> TorusMesh:
	var t := TorusMesh.new()
	t.inner_radius = inner
	t.outer_radius = outer
	t.rings = 24
	t.ring_segments = 8
	return t


static func _plinth(root: Node3D, w: float, d: float, h: float) -> void:
	# black stone foot with a wooden step and a brass trim line
	var stone := RobotBuilder.make_mat(STONE, false, 2.0, "rock")
	_mi(root, MeshKit.bevel_box(Vector3(w, h * 0.55, d), 0.01), Vector3(0, h * 0.275, 0), stone)
	var wood := RobotBuilder.make_mat(WOOD, false, 2.0, "wood")
	_mi(root, MeshKit.bevel_box(Vector3(w * 0.8, h * 0.45, d * 0.8), 0.008), Vector3(0, h * 0.775, 0), wood)
	_mi(root, MeshKit.bevel_box(Vector3(w * 0.82, 0.008, d * 0.82), 0.002), Vector3(0, h * 0.56, 0), RobotBuilder.make_mat(BRASS, false, 2.0, "steel"))


## Every mesh under root turns into a flat dark shadow (a locked slot).
static func shade(root: Node) -> void:
	var m := StandardMaterial3D.new()
	m.albedo_color = SHADOW
	m.roughness = 1.0
	m.metallic = 0.0
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).material_override = m
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for l in root.find_children("*", "Light3D", true, false):
		l.queue_free()


static func build(root: Node3D, e: Dictionary) -> Node3D:
	var metal := maxi(0, int(e.get("metal", -1)))
	var m := Node3D.new()
	m.name = "Trophy_" + String(e.get("id", ""))
	root.add_child(m)
	match String(e.get("kind", "cup")):
		"boss_head":
			boss_head(m, metal)
		"tags":
			tags(m, metal)
		"beacon":
			beacon(m, metal, e.get("color", Color(0.3, 0.8, 1.0)))
		"pedestal":
			pedestal(m, String(e.get("part", "")), int(e.get("tier", 3)))
		_:
			cup(m, metal)
	if int(e.get("metal", -1)) < 0:
		shade(m)
	return m


# ================================================================== cup
## A loving cup: stepped plinth, stem, flared bowl, two ear handles.
## Silver adds engraved bands, gold a lid with a gem finial.
static func cup(root: Node3D, metal: int) -> void:
	_plinth(root, 0.2, 0.2, 0.09)
	var mm := metal_mat(metal)
	var y := 0.09
	_mi(root, _cyl(0.035, 0.06, 0.03), Vector3(0, y + 0.015, 0), mm)
	_mi(root, _cyl(0.014, 0.018, 0.09), Vector3(0, y + 0.075, 0), mm)
	_mi(root, _torus(0.014, 0.026), Vector3(0, y + 0.075, 0), mm)            # knop
	_mi(root, _cyl(0.1, 0.035, 0.15), Vector3(0, y + 0.195, 0), mm)          # bowl
	_mi(root, _torus(0.094, 0.106), Vector3(0, y + 0.27, 0), mm)             # rim
	for sx in [-1.0, 1.0]:
		_mi(root, _torus(0.032, 0.045), Vector3(sx * 0.1, y + 0.2, 0), mm, Vector3(PI / 2, 0, 0))
	if metal >= 1:
		var band := metal_mat(maxi(0, metal - 1))
		_mi(root, _torus(0.068, 0.075), Vector3(0, y + 0.16, 0), band)
		_mi(root, _torus(0.084, 0.09), Vector3(0, y + 0.22, 0), band)
	if metal >= 2:
		_mi(root, _cyl(0.02, 0.1, 0.04), Vector3(0, y + 0.29, 0), mm)        # lid
		var gem := RobotBuilder.add_sphere(root, 0.022, Vector3(0, y + 0.33, 0), Color(0.9, 0.15, 0.25), true)
		gem.scale = Vector3(1, 1.3, 1)


# ============================================================ boss head
## The Vault Warden's head mounted on a wooden shield: armoured skull box,
## a glowing visor slit, jaw plate, bolts and antennae. The plaque trim is
## the metal; silver adds crossed spikes behind, gold a crown of horns.
static func boss_head(root: Node3D, metal: int) -> void:
	var mm := metal_mat(metal)
	var wood := RobotBuilder.make_mat(WOOD, false, 2.0, "wood")
	# shield plaque hangs on the wall (back at z 0)
	var shield := _mi(root, MeshKit.bevel_box(Vector3(0.62, 0.52, 0.045), 0.03), Vector3(0, 0.3, 0.025), wood)
	shield.name = "Shield"
	for sx in [-1.0, 1.0]:
		_mi(root, MeshKit.bevel_box(Vector3(0.025, 0.52, 0.05), 0.008), Vector3(sx * 0.31, 0.3, 0.03), mm)
	_mi(root, MeshKit.bevel_box(Vector3(0.64, 0.025, 0.05), 0.008), Vector3(0, 0.56, 0.03), mm)
	_mi(root, MeshKit.wedge(Vector3(0.62, 0.12, 0.045), 0.15), Vector3(0, -0.02, 0.025), wood, Vector3(PI, 0, 0))
	if metal >= 1:
		for a in [-0.75, 0.75]:
			_mi(root, _cyl(0.0, 0.018, 0.75, 8), Vector3(0, 0.3, 0.0), metal_mat(metal - 1), Vector3(0, 0, a))
	# the head
	var steel := RobotBuilder.make_mat(Color(0.22, 0.24, 0.28), false, 2.0, "steel")
	var dark := RobotBuilder.make_mat(Color(0.09, 0.09, 0.11), false, 2.0, "paint")
	var hz := 0.2
	_mi(root, MeshKit.bevel_box(Vector3(0.18, 0.12, 0.08), 0.01), Vector3(0, 0.27, 0.09), dark)           # neck mount
	_mi(root, MeshKit.bevel_box(Vector3(0.3, 0.24, 0.26), 0.035), Vector3(0, 0.34, hz), steel)              # skull
	_mi(root, MeshKit.bevel_box(Vector3(0.32, 0.06, 0.24), 0.02), Vector3(0, 0.47, hz - 0.01), dark)        # brow ridge
	_mi(root, MeshKit.bevel_box(Vector3(0.24, 0.08, 0.06), 0.015), Vector3(0, 0.25, hz + 0.12), dark)       # jaw
	for k in 4:
		_mi(root, MeshKit.bevel_box(Vector3(0.03, 0.04, 0.012), 0.004), Vector3(-0.075 + k * 0.05, 0.25, hz + 0.155), steel)
	RobotBuilder.add_glow(root, Vector3(0.22, 0.03, 0.01), Vector3(0, 0.36, hz + 0.132), Color(0.3, 0.7, 1.0), 4.0)
	for sx in [-1.0, 1.0]:
		_mi(root, MeshKit.bevel_box(Vector3(0.04, 0.14, 0.16), 0.01), Vector3(sx * 0.165, 0.34, hz), dark)    # ear plates
		RobotBuilder.add_sphere(root, 0.012, Vector3(sx * 0.188, 0.38, hz + 0.03), Color(0.6, 0.6, 0.65))
		RobotBuilder.add_sphere(root, 0.012, Vector3(sx * 0.188, 0.3, hz + 0.03), Color(0.6, 0.6, 0.65))
		RobotBuilder.add_rod(root, 0.006, 0.14, Vector3(sx * 0.09, 0.56, hz - 0.05), Vector3(0, 0, -sx * 0.25))
	if metal >= 2:
		for k in 5:
			var x := -0.12 + k * 0.06
			_mi(root, _cyl(0.0, 0.018, 0.07 + (0.03 if k == 2 else 0.0), 8), Vector3(x, 0.53 + (0.015 if k == 2 else 0.0), hz), mm)
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(0.4, 0.75, 1.0)
	lamp.light_energy = 0.5
	lamp.omni_range = 0.6
	lamp.position = Vector3(0, 0.36, hz + 0.25)
	root.add_child(lamp)


# ================================================================= tags
## Nemesis dog tags hanging off a little gallows rack on a wooden block.
## More tags (and finer metal) with every tier.
static func tags(root: Node3D, metal: int) -> void:
	_plinth(root, 0.26, 0.14, 0.07)
	var steel := Color(0.35, 0.36, 0.4)
	RobotBuilder.add_rod(root, 0.008, 0.3, Vector3(-0.1, 0.22, 0), Vector3.ZERO, steel)
	RobotBuilder.add_rod(root, 0.008, 0.3, Vector3(0.1, 0.22, 0), Vector3.ZERO, steel)
	RobotBuilder.add_rod(root, 0.007, 0.24, Vector3(0, 0.37, 0), Vector3(0, 0, PI / 2), steel)
	var mm := metal_mat(metal)
	var n := 2 + metal * 2
	for i in n:
		var x := lerpf(-0.085, 0.085, float(i) / maxf(1.0, n - 1))
		var drop := 0.05 + 0.03 * float(i % 2)
		RobotBuilder.add_rod(root, 0.0025, drop, Vector3(x, 0.37 - drop / 2, 0.01), Vector3.ZERO, Color(0.55, 0.55, 0.58))
		var t := _mi(root, MeshKit.bevel_box(Vector3(0.03, 0.05, 0.005), 0.008), Vector3(x, 0.37 - drop - 0.025, 0.012), mm)
		t.rotation.z = (float(i % 3) - 1.0) * 0.12
	# a red skull stamp on the block front
	RobotBuilder.add_sphere(root, 0.018, Vector3(0, 0.035, 0.072), Color(0.75, 0.1, 0.08)).scale = Vector3(1, 1, 0.3)


# =============================================================== beacon
## A desk model of an extraction beacon: hex foot, tripod legs, mast and a
## glowing lamp in the trophy's colour. Silver adds a second halo ring,
## gold a pennant and a brighter lamp.
static func beacon(root: Node3D, metal: int, col: Color) -> void:
	var mm := metal_mat(metal)
	var stone := RobotBuilder.make_mat(STONE, false, 2.0, "rock")
	_mi(root, _cyl(0.1, 0.115, 0.04, 6), Vector3(0, 0.02, 0), stone)
	_mi(root, _cyl(0.085, 0.09, 0.015, 6), Vector3(0, 0.047, 0), mm)
	for k in 3:
		var a := TAU * float(k) / 3.0
		RobotBuilder.add_strut(root, Vector3(cos(a) * 0.07, 0.05, sin(a) * 0.07), Vector3(0, 0.2, 0), 0.012, Color(0.3, 0.31, 0.34))
	RobotBuilder.add_rod(root, 0.01, 0.2, Vector3(0, 0.25, 0), Vector3.ZERO, Color(0.4, 0.41, 0.44))
	_mi(root, _cyl(0.03, 0.04, 0.03), Vector3(0, 0.36, 0), mm)
	var lamp := RobotBuilder.add_sphere(root, 0.032, Vector3(0, 0.395, 0), col, true)
	lamp.name = "Lamp"
	_mi(root, _torus(0.05, 0.058), Vector3(0, 0.395, 0), mm, Vector3(PI / 2, 0, 0))
	if metal >= 1:
		_mi(root, _torus(0.05, 0.058), Vector3(0, 0.395, 0), mm, Vector3(0, 0, PI / 2))
	if metal >= 2:
		RobotBuilder.add_rod(root, 0.004, 0.12, Vector3(0, 0.47, 0), Vector3.ZERO, Color(0.5, 0.5, 0.55))
		var flag := RobotBuilder.add_box(root, Vector3(0.07, 0.04, 0.003), Vector3(0.037, 0.51, 0), col)
		flag.material_override = RobotBuilder.make_mat(col.darkened(0.2), false, 2.0, "cloth")
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = 0.35 + 0.25 * metal
	l.omni_range = 0.5
	l.position = Vector3(0, 0.4, 0.08)
	root.add_child(l)


# ============================================================= pedestal
## A column pedestal under a glass dome holding the actual part you first
## brought home at that rarity, wearing its rarity look (TierStyle). An
## empty pedestal shows a dim question-mark hologram.
static func pedestal(root: Node3D, part_id: String, tier: int) -> void:
	var stone := RobotBuilder.make_mat(Color(0.2, 0.2, 0.23), false, 2.0, "rock")
	var trim := RobotBuilder.make_mat(TierStyle.seam_color(tier), true, 1.2) if part_id != "" else RobotBuilder.make_mat(Color(0.2, 0.2, 0.22))
	_mi(root, MeshKit.bevel_box(Vector3(0.3, 0.05, 0.3), 0.01), Vector3(0, 0.025, 0), stone)
	_mi(root, _cyl(0.09, 0.11, 0.16, 12), Vector3(0, 0.13, 0), stone)
	_mi(root, MeshKit.bevel_box(Vector3(0.28, 0.035, 0.28), 0.008), Vector3(0, 0.228, 0), stone)
	_mi(root, _torus(0.12, 0.13), Vector3(0, 0.215, 0), trim)
	var top := 0.246
	if part_id != "":
		var holder := Node3D.new()
		holder.name = "Exhibit"
		holder.position = Vector3(0, top + 0.13, 0)
		root.add_child(holder)
		RobotBuilder.build_part_preview(holder, part_id, 0.22, "player", tier)
		var l := OmniLight3D.new()
		l.light_color = TierStyle.seam_color(tier)
		l.light_energy = 0.6
		l.omni_range = 0.6
		l.position = Vector3(0, top + 0.3, 0.1)
		root.add_child(l)
	else:
		var q := Label3D.new()
		q.text = "?"
		q.font_size = 96
		q.pixel_size = 0.002
		q.modulate = Color(0.4, 0.7, 0.9, 0.35)
		q.position = Vector3(0, top + 0.12, 0)
		q.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		q.double_sided = false
		root.add_child(q)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.75, 0.88, 1.0, 0.1)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.05
	glass.metallic = 0.2
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	var dome := _mi(root, _cyl(0.12, 0.12, 0.28, 24), Vector3(0, top + 0.14, 0), glass)
	dome.name = "Dome"
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mi(root, _cyl(0.125, 0.125, 0.015, 24), Vector3(0, top + 0.287, 0), RobotBuilder.make_mat(Color(0.2, 0.2, 0.22), false, 2.0, "steel"))


# ================================================================= belt
## A small championship belt hung on the wall (C94 belts): leather strap,
## centre plate and side plates. A belt you lost is dull, a held one gold.
static func mini_belt(root: Node3D, div: String, lost: bool) -> void:
	var leather := RobotBuilder.make_mat(Color(0.1, 0.07, 0.06), false, 2.0, "rubber")
	_mi(root, MeshKit.bevel_box(Vector3(0.5, 0.075, 0.015), 0.006), Vector3(0, 0, 0.01), leather)
	var gold := RingTitleCase.BELT_GOLD.darkened(0.4) if lost else RingTitleCase.BELT_GOLD
	var gm := RobotBuilder.make_mat(gold, false, 2.0, "paint")
	gm.metallic = 0.4
	gm.roughness = 0.35
	_mi(root, MeshKit.bevel_box(Vector3(0.16, 0.12, 0.02), 0.012), Vector3(0, 0, 0.025), gm)
	_mi(root, MeshKit.bevel_box(Vector3(0.11, 0.08, 0.012), 0.008), Vector3(0, 0, 0.037), gm)
	for sx in [-1.0, 1.0]:
		_mi(root, MeshKit.bevel_box(Vector3(0.06, 0.07, 0.015), 0.006), Vector3(sx * 0.15, 0, 0.022), gm)
	var div_rank := 0
	for r in FameRank.count():
		if FameRank.division(r) == div:
			div_rank = r
	RobotBuilder.add_sphere(root, 0.018, Vector3(0, 0.006, 0.045), FameRank.color(div_rank).darkened(0.2), true).scale = Vector3(1, 1, 0.5)


# =============================================================== poster
## A framed WANTED poster of a nemesis you retired, a red RETIRED stamp
## across it.
static func poster(root: Node3D, p: Dictionary) -> void:
	var frame := RobotBuilder.make_mat(Color(0.12, 0.1, 0.09), false, 2.0, "wood")
	_mi(root, MeshKit.bevel_box(Vector3(0.3, 0.38, 0.025), 0.008), Vector3(0, 0, 0.012), frame)
	var paper := RobotBuilder.make_mat(Color(0.78, 0.72, 0.58), false, 2.0, "card")
	_mi(root, MeshKit.bevel_box(Vector3(0.25, 0.33, 0.004), 0.001), Vector3(0, 0, 0.027), paper)
	var col: Color = p.get("color", Color(1, 0.3, 0.3))
	RobotBuilder.add_sphere(root, 0.05, Vector3(0, 0.05, 0.03), col.darkened(0.15)).scale = Vector3(1, 1, 0.15)   # emblem
	var stamp := RobotBuilder.add_box(root, Vector3(0.27, 0.045, 0.002), Vector3(0, -0.03, 0.032), Color(0.7, 0.08, 0.06))
	stamp.rotation.z = 0.28
