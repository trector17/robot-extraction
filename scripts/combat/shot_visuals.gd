extends RefCounted
## Shot appearance follows the weapon model. Signature parts can override the
## shape or palette without changing how their shots resolve damage.

const MODELS := {
	"gun": "round", "rifle": "rifle", "smg": "smg", "chaingun": "rivet",
	"shotgun": "pellets", "sniper": "precision", "railgun": "rail",
	"laser": "laser", "prism": "prism", "beam_cutter": "cutter", "tesla": "arc",
	"plasma": "plasma", "cannon": "shell", "howitzer": "mortar",
	"rocket_pod": "rocket", "missile_pod": "missile", "flamer": "flame",
	"scatter": "pellets", "burst": "rifle", "focus_beam": "prism", "flak": "shell",
	"grapple": "harpoon",
}
const SIGNATURES := {
	"rivet_gun": "rivet", "comp_tack_driver": "rivet", "tack_spitter": "smg",
	"staple_driver": "rivet", "rivet_storm": "rivet", "hook_harpoon": "harpoon",
	"comp_arc_zapper": "arc", "comp_needle_laser": "laser",
}
const PALETTES := {
	"round": Color("#ffbc60"), "rifle": Color("#ffdc91"), "smg": Color("#ffe7b3"),
	"rivet": Color("#f2a85b"), "pellets": Color("#ffd48a"), "precision": Color("#fff1bc"),
	"rail": Color("#71d8ff"), "harpoon": Color("#b5d8df"), "laser": Color("#61f4ee"),
	"prism": Color("#c48aff"), "cutter": Color("#ff944f"), "arc": Color("#91b6ff"),
	"plasma": Color("#65ffb1"), "shell": Color("#f6bd6d"), "mortar": Color("#f99349"),
	"rocket": Color("#ff984d"), "missile": Color("#ffdc83"), "flame": Color("#ff7939"),
}
const SIGNATURE_COLORS := {
	"comp_needle_laser": Color("#a1fff8"), "tempest_coil": Color("#83b8ff"),
	"ninefold_halo": Color("#ff627d"), "molten_lance": Color("#ff6e28"),
	"last_argument": Color("#ff4c5e"), "flare_pistol": Color("#ff6444"),
	"sunflare_lobber": Color("#ffcf5b"), "slag_mortar": Color("#ff6939"),
	"hailstorm_pod": Color("#a9eaff"), "thunderclap": Color("#fff0ac"),
	"kiln_mother": Color("#ff522a"), "pyre_lance": Color("#ffae59"),
}


static func style(weapon: Dictionary) -> String:
	var id := String(weapon.get("id", ""))
	var model := String(weapon.get("model", ""))
	var fallback := "laser" if weapon.get("dmg_type") == "energy" else "round"
	return SIGNATURES.get(id, MODELS.get(model, fallback))


static func color(weapon: Dictionary, kind: String) -> Color:
	return SIGNATURE_COLORS.get(String(weapon.get("id", "")), PALETTES[kind])


static func aim_basis(direction: Vector3) -> Basis:
	if direction.is_zero_approx():
		return Basis.IDENTITY
	var dir := direction.normalized()
	var up := Vector3.UP if absf(dir.y) < 0.98 else Vector3.FORWARD
	return Basis.looking_at(dir, up)


static func glow(tint: Color, energy: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = tint
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.emission_enabled = true
	mat.emission = tint
	mat.emission_energy_multiplier = energy * A11y.flash_scale()
	return mat


## Local -Z is forward. The shape starts at the shot position, with any
## trail extending behind it along the path it has already covered.
static func flight(owner: Node3D, kind: String, tint: Color, width: float) -> void:
	var bright := glow(tint.lerp(Color.WHITE, 0.35), 2.0)
	match kind:
		"pellets":
			for i in 5:
				var angle := TAU * i / 5.0
				var offset := Vector3(cos(angle) * width * 0.52, sin(angle) * width * 0.52, 0.39)
				_box(owner, Vector3(width * 0.24, width * 0.24, 0.46 + i * 0.065), offset, bright)
			return
		"plasma":
			_sphere(owner, 0.17, 0.42, Vector3.ZERO, bright)
			_sphere(owner, 0.26, 0.55, Vector3.ZERO, glow(Color(tint, 0.27), 1.2))
			return
		"rocket", "missile":
			var radius := 0.12 if kind == "rocket" else 0.075
			var length := 0.48 if kind == "rocket" else 0.62
			var metal := StandardMaterial3D.new()
			metal.albedo_color = Color("#8a999b")
			_cylinder(owner, radius, radius * 0.5, length, Vector3(0, 0, length * 0.4), metal)
			_box(owner, Vector3(radius * 3.3, radius * 0.5, 0.17), Vector3(0, 0, length * 0.7), metal)
			_sphere(owner, radius * 0.75, length * 0.76, Vector3(0, 0, length), bright)
			return
		"shell", "mortar":
			var radius := 0.19 if kind == "mortar" else 0.12
			var shell := StandardMaterial3D.new()
			shell.albedo_color = tint.darkened(0.28)
			shell.metallic = 0.65
			_cylinder(owner, radius, radius * 0.48, 0.46, Vector3(0, 0, 0.16), shell)
			_sphere(owner, radius * 0.66, 0.24, Vector3(0, 0, 0.4), bright)
			return
		"harpoon":
			_cylinder(owner, width * 0.4, width * 0.14, 1.1, Vector3(0, 0, 0.55), bright)
			_cylinder(owner, width * 1.8, 0.0, 0.26, Vector3.ZERO, bright)
			return

	var lengths := {"round": 1.25, "rifle": 1.8, "smg": 0.72, "rivet": 0.64, "precision": 2.3, "rail": 4.5}
	var length := float(lengths.get(kind, 1.25))
	var head_width := width * (1.25 if kind == "rivet" else 0.64)
	_box(owner, Vector3(head_width, head_width, minf(length, 0.4)), Vector3(0, 0, 0.19), bright)
	_box(owner, Vector3(width * 0.47, width * 0.47, length), Vector3(0, 0, length * 0.5), glow(Color(tint, 0.58), 1.45))


static func _mesh(owner: Node3D, shape: Mesh, pos: Vector3, mat: StandardMaterial3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = shape
	mi.position = pos
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	owner.add_child(mi)
	return mi


static func _box(owner: Node3D, size: Vector3, pos: Vector3, mat: StandardMaterial3D) -> void:
	var shape := BoxMesh.new()
	shape.size = size
	_mesh(owner, shape, pos, mat)


static func _sphere(owner: Node3D, radius: float, length: float, pos: Vector3, mat: StandardMaterial3D) -> void:
	var shape := SphereMesh.new()
	shape.radius = radius
	shape.height = length
	shape.radial_segments = 12
	shape.rings = 6
	_mesh(owner, shape, pos, mat).rotation.x = -PI / 2.0


static func _cylinder(owner: Node3D, radius: float, tip: float, length: float, pos: Vector3, mat: StandardMaterial3D) -> void:
	var shape := CylinderMesh.new()
	shape.radial_segments = 10
	shape.bottom_radius = radius
	shape.top_radius = tip
	shape.height = length
	_mesh(owner, shape, pos, mat).rotation.x = -PI / 2.0
