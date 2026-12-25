class_name SurfaceMats
extends RefCounted
## Shared surface materials.
##
## The look comes from baked, tiling texture pairs in art/surfaces/ (asphalt,
## brick, granite pavers, enamel, rust, brushed steel, boards, cladding...),
## made by tools/textures/bake_surfaces.py. No surface is a flat colour with a
## soft dark cloud over it: a material shows what it is made of.
##
##   family(name)    map / hub material for vertex-coloured geometry:
##                   surface_family.gdshader with the FAMILIES settings
##                   (surface_family_lean.gdshader on Medium)
##   solid(name, c)  the same material in one colour, for a plain mesh
##   detail_family() gives a StandardMaterial3D (robots, props) one of the
##                   OBJECT_FAMILIES
##   detail(m, ...)  the same from a finish the caller already chose
##   ground(c)       a standalone ground material
##   world_vc()      plain single vertex-colour material (tests, tools)
##
## Textures are cached statically, so every material shares the same few
## GPU textures. Materials themselves are NOT shared: robot code tints them
## per mesh (damage darkening, paint), so each caller gets its own.

## Texture pairs: [metres covered by one repeat, gain]. The numbers are printed
## by bake_surfaces.py; a texel of 1.0 means gain x the base colour.
const SURFACES := {
	"concrete": [Vector2(4.00, 4.00), 1.175],
	"asphalt": [Vector2(2.00, 2.00), 2.600],
	"pavement": [Vector2(2.40, 2.40), 1.583],
	"brick": [Vector2(2.00, 1.95), 1.482],
	"block": [Vector2(2.40, 2.40), 1.397],
	"plaster": [Vector2(4.00, 4.00), 1.122],
	"paint": [Vector2(2.40, 2.40), 1.115],
	"rust": [Vector2(2.40, 2.40), 1.996],
	"steel": [Vector2(2.00, 2.00), 1.218],
	"panel": [Vector2(4.80, 4.80), 1.139],
	"corrugated": [Vector2(2.56, 2.56), 1.213],
	"wood": [Vector2(2.56, 1.28), 1.656],
	"plank": [Vector2(2.00, 0.50), 1.482],
	"rubber": [Vector2(1.00, 1.00), 1.191],
	"tarp": [Vector2(1.00, 1.00), 1.111],
	"rock": [Vector2(4.00, 4.00), 1.420],
	"dirt": [Vector2(3.00, 3.00), 1.470],
	"sand": [Vector2(3.00, 3.00), 1.216],
	"powder": [Vector2(1.00, 1.00), 1.053],
	"cloth": [Vector2(0.50, 0.50), 1.207],
	"card": [Vector2(1.00, 1.00), 1.129],
	"oxide": [Vector2(2.40, 2.40), 1.000],   # rust for objects: brings its own orange-brown
}

static var _cache := {}
static var _world_mats: Array = []   # WeakRefs to world_vc materials (rain wetness)
static var wetness: float = 0.0


## Slow noise over many metres, for edges and drifts in ground shaders.
static func broad_noise() -> Texture2D:
	return _raw_noise("raw_fbm", FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.012, 5, 4242, 256)


## Any shader with a `wetness` uniform can follow the rain with the families.
static func follow_rain(m: ShaderMaterial) -> void:
	m.set_shader_parameter("wetness", wetness)
	_world_mats.append(weakref(m))


## Colour ("c") or normal / roughness / cavity ("n") texture of a surface.
static func surface_tex(surface: String, part: String) -> Texture2D:
	var key := "surf_" + surface + part
	if not _cache.has(key):
		_cache[key] = load("res://art/surfaces/%s_%s.webp" % [surface, part])
	return _cache[key]


## Lays a baked surface on a StandardMaterial3D with triplanar mapping. The
## base colour, metallic and roughness stay the caller's (roughness is the
## texture's upper end).
static func lay(m: StandardMaterial3D, surface: String, world: bool = false, normal_strength: float = 1.0,
		size_k: float = 1.0) -> StandardMaterial3D:
	m.albedo_texture = surface_tex(surface, "c")
	var nrm := surface_tex(surface, "n")
	m.normal_enabled = true
	m.normal_texture = nrm
	m.normal_scale = normal_strength
	m.roughness_texture = nrm
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	m.uv1_triplanar = true
	m.uv1_world_triplanar = world
	m.uv1_triplanar_sharpness = 6.0
	var size: Vector2 = SURFACES[surface][0]
	m.uv1_scale = Vector3(1.0 / size.x, 1.0 / size.y, 1.0 / size.x) / size_k
	if PostFX.quality() == "ultra":
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


static func _noise_tex(key: String, build: Callable) -> Texture2D:
	if not _cache.has(key):
		_cache[key] = build.call()
	return _cache[key]


## Greyscale grime/wear mask, multiplied into albedo. `soft` is the subtle
## variant for painted robot armour; the default is for weathered scenery.
static func grime_tex(soft: bool = false) -> Texture2D:
	if _cache.has("grime_soft" if soft else "grime"):
		return _cache["grime_soft" if soft else "grime"]   # (skips building the maker closure below)
	return _noise_tex("grime_soft" if soft else "grime", func() -> Texture2D:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = 0.008 if soft else 0.012
		n.fractal_type = FastNoiseLite.FRACTAL_FBM
		n.fractal_octaves = 6
		n.fractal_gain = 0.55
		n.seed = 4242
		var ramp := Gradient.new()
		var lo := 0.84 if soft else 0.7
		ramp.set_color(0, Color(lo, lo * 0.97, lo * 0.94))
		ramp.set_color(1, Color(1, 1, 1))
		ramp.set_offset(0, 0.2)
		ramp.set_offset(1, 0.6)
		ramp.add_point(0.42, Color(lerpf(lo, 1.0, 0.75), lerpf(lo, 1.0, 0.74), lerpf(lo, 1.0, 0.73)))
		var t := NoiseTexture2D.new()
		t.width = 512
		t.height = 512
		t.seamless = true
		t.noise = n
		t.color_ramp = ramp
		t.generate_mipmaps = true
		return t)


static func dent_normal() -> Texture2D:
	if _cache.has("dent"):
		return _cache["dent"]
	return _noise_tex("dent", func() -> Texture2D:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = 0.045
		n.fractal_octaves = 4
		n.seed = 777
		var t := NoiseTexture2D.new()
		t.width = 256
		t.height = 256
		t.seamless = true
		t.as_normal_map = true
		t.bump_strength = 3.0
		t.noise = n
		return t)


## Gives `m` a real surface that suits its finish: bare metal is brushed plate,
## ground is concrete, everything else is sprayed enamel. `world` uses
## world-space triplanar (static scenery: no seams between pieces); otherwise
## object-space (moving things). `surface` names one of SURFACES instead.
## `_scale` is only kept so older callers still work: textures have a real size.
static func detail(m: StandardMaterial3D, _scale: float = 0.6, world: bool = false,
		normal_strength: float = 0.35, ground: bool = false, surface: String = "") -> StandardMaterial3D:
	if not PostFX.detail_textures():
		return m
	if surface == "":
		surface = "concrete" if ground else ("steel" if m.metallic >= 0.6 else "paint")
	return lay(m, surface, world, clampf(normal_strength * 2.5, 0.4, 1.0))


## WorldGen's single map material (every building, road and prop is vertex
## coloured geometry in one material, which keeps draw calls low).
static func world_vc() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.9
	m.metallic = 0.1
	detail(m, 0.22, true, 0.45, true)
	_world_mats = _world_mats.filter(func(w: WeakRef) -> bool: return w.get_ref() != null)
	_world_mats.append(weakref(m))
	_wet(m, wetness)
	return m


## Rain makes the map wet: darker albedo and a glossy, reflective surface
## (with SSR on high quality the street picks up lights and sky). 0..1.
static func set_wetness(w: float) -> void:
	w = clampf(w, 0.0, 1.0)
	if w < 0.01:
		w = 0.0   # snap so a drying fade always ends fully dry
	if absf(w - wetness) < 0.005 and (w != 0.0 or wetness == 0.0):
		return
	wetness = w
	for ref in _world_mats:
		var m: Material = ref.get_ref()
		if m is ShaderMaterial:
			(m as ShaderMaterial).set_shader_parameter("wetness", w)
		elif m:
			_wet(m as StandardMaterial3D, w)


static func _wet(m: StandardMaterial3D, w: float) -> void:
	m.roughness = lerpf(0.9, 0.22, w)
	m.metallic = lerpf(0.1, 0.25, w)
	var k := lerpf(1.0, 0.68, w)
	m.albedo_color = Color(k, k, k * 1.03)
	# Roughness texture keeps puddle-like patches: rough areas stay drier.
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED


static func ground(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	if PostFX.detail_textures():
		m.albedo_color = Color(c.r, c.g, c.b).srgb_to_linear() * float(SURFACES["concrete"][1])
		m.albedo_color = m.albedo_color.linear_to_srgb()
	m.roughness = 0.95
	m.metallic = 0.0
	detail(m, 0.12, true, 0.7, true)
	return m


# =====================================================================
# Material families for the deploy map
# =====================================================================
## Every family is one real material: a baked surface plus its settings.
## `surface` picks the texture pair (default: the family's own name); the other
## keys are surface_family.gdshader uniforms. Vertex colour stays the base
## colour, so existing palettes still apply. "framed" families follow each box
## or cylinder (grain along the part, worn edges); the rest are laid in world
## or building space so they run seamlessly from piece to piece.
const FAMILIES := {
	"concrete": {"bump": 1.0, "macro": 0.09, "detile": 1.0, "joint_cell": Vector2(3.0, 1.5), "rough_base": 0.95,
		"edge_color": Color(0.62, 0.6, 0.56, 0.55), "edge_width": 0.016, "specular_base": 0.35},
	"block": {"macro": 0.07, "rough_base": 0.97, "specular_base": 0.3},
	"pavement": {"macro": 0.08, "rough_base": 0.92, "specular_base": 0.4},
	"asphalt": {"macro": 0.10, "detile": 1.0, "rough_base": 0.95, "specular_base": 0.4},
	"plaster": {"macro": 0.06, "rough_base": 0.96, "specular_base": 0.3},
	"brick": {"macro": 0.08, "rough_base": 0.95, "specular_base": 0.3},
	"corrugated": {"macro": 0.05, "rough_base": 0.62, "metal_base": 0.45},
	"paint": {"framed": true, "macro": 0.03, "rough_base": 0.56, "metal_base": 0.0,
		"edge_color": Color(0.47, 0.47, 0.48, 0.85), "edge_width": 0.008, "edge_metal": 0.8, "curve_wear": 0.7},
	"rust": {"framed": true, "macro": 0.08, "pull": Color(0.40, 0.24, 0.155, 0.6), "rough_base": 0.94, "metal_base": 0.12,
		"edge_color": Color(0.50, 0.33, 0.22, 0.6), "edge_width": 0.014, "edge_metal": 0.3, "specular_base": 0.4},
	"steel": {"framed": true, "macro": 0.03, "rough_base": 0.5, "metal_base": 0.7,
		"edge_color": Color(0.74, 0.75, 0.77, 0.7), "edge_width": 0.006, "edge_metal": 0.9, "curve_wear": 0.5},
	"panel": {"macro": 0.03, "rough_base": 0.55, "metal_base": 0.25},
	"wood": {"framed": true, "alt_below": 0.62, "macro": 0.05, "rough_base": 0.93, "specular_base": 0.3,
		"edge_color": Color(0.62, 0.5, 0.36, 0.4), "edge_width": 0.010},
	"rubber": {"framed": true, "macro": 0.02, "rough_base": 0.85, "specular_base": 0.4},
	"tarp": {"framed": true, "macro": 0.03, "rough_base": 0.96, "specular_base": 0.25},
	"rock": {"macro": 0.10, "detile": 1.0, "rough_base": 0.95, "specular_base": 0.35},
	"dirt": {"macro": 0.12, "detile": 1.0, "rough_base": 1.0, "specular_base": 0.2},
	"sand": {"macro": 0.07, "detile": 1.0, "rough_base": 1.0, "specular_base": 0.2},
	"glass": {"surface": "steel", "bump": 0.0, "macro": 0.0, "rough_base": 0.12, "metal_base": 0.3},
}

static var _family_cache := {}


## Raw (un-ramped) greyscale noise for the family shader.
static func _raw_noise(key: String, type: int, freq: float, octaves: int, seed_v: int, size: int = 256,
		cellular_ret: int = -1) -> Texture2D:
	return _noise_tex(key, func() -> Texture2D:
		var n := FastNoiseLite.new()
		n.noise_type = type
		n.frequency = freq
		n.fractal_type = FastNoiseLite.FRACTAL_FBM
		n.fractal_octaves = octaves
		n.seed = seed_v
		if cellular_ret >= 0:
			n.cellular_return_type = cellular_ret
		var t := NoiseTexture2D.new()
		t.width = size
		t.height = size
		t.seamless = true
		t.normalize = true
		t.noise = n
		t.generate_mipmaps = true
		return t)


static func _family_shader() -> Shader:
	return tier_shader("surface_family")


## "surface_family" or "dirt_road" for the current quality: the full shader on
## High and Ultra, the lean one (same look, fewer texture reads) on Medium.
static func tier_shader(shader_name: String) -> Shader:
	return _shader("%s%s" % [shader_name, "" if PostFX.quality() in ["high", "ultra"] else "_lean"])


static func _shader(file: String) -> Shader:
	if not _cache.has(file):
		_cache[file] = load("res://scripts/visual/%s.gdshader" % file)
	return _cache[file]


## Moves live materials to the shader of the current quality (PostFX.refresh).
static func refresh_quality() -> void:
	for ref in _world_mats:
		var m := ref.get_ref() as ShaderMaterial
		if m == null or m.shader == null:
			continue
		var shader_name := m.shader.resource_path.get_file().get_basename().trim_suffix("_lean")
		if shader_name in ["surface_family", "dirt_road"]:
			m.shader = tier_shader(shader_name)


## Map material for one family. `local` maps the textures in object space
## (building shells, so bricks follow a rotated building); otherwise world
## space. Unknown names fall back to "concrete". Materials are shared per
## (family, space) and follow rain wetness. On low quality every family is
## the same plain vertex-colour material, so meshes collapse to one surface.
static func family(fam_name: String, local: bool = false) -> Material:
	if not PostFX.detail_textures():
		if not _family_cache.has("_plain"):
			var pm := StandardMaterial3D.new()
			pm.vertex_color_use_as_albedo = true
			pm.vertex_color_is_srgb = true
			pm.roughness = 0.9
			_family_cache["_plain"] = pm
			_world_mats.append(weakref(pm))
			_wet(pm, wetness)
		return _family_cache["_plain"]
	if not FAMILIES.has(fam_name):
		fam_name = "concrete"
	var key := fam_name + ("_l" if local else "_w")
	if _family_cache.has(key):
		return _family_cache[key]
	var m := ShaderMaterial.new()
	m.shader = _family_shader()
	var set_up: Dictionary = FAMILIES[fam_name]
	var surf := String(set_up.get("surface", fam_name))
	m.set_shader_parameter("mineral", fam_name in ["concrete", "block", "pavement", "asphalt", "rock", "sand", "dirt", "brick", "plaster"])
	m.set_shader_parameter("col_map", surface_tex(surf, "c"))
	m.set_shader_parameter("nrm_map", surface_tex(surf, "n"))
	m.set_shader_parameter("tile", SURFACES[surf][0])
	m.set_shader_parameter("gain", SURFACES[surf][1])
	if set_up.has("alt_below"):
		m.set_shader_parameter("alt_col", surface_tex("plank", "c"))
		m.set_shader_parameter("alt_nrm", surface_tex("plank", "n"))
		m.set_shader_parameter("alt_tile", SURFACES["plank"][0])
		m.set_shader_parameter("alt_gain", SURFACES["plank"][1])
	m.set_shader_parameter("noise_fbm", broad_noise())
	m.set_shader_parameter("local_space", local)
	for k in set_up:
		if k != "surface":
			m.set_shader_parameter(k, set_up[k])
	m.set_shader_parameter("wetness", wetness)
	_family_cache[key] = m
	_world_mats.append(weakref(m))
	return m


## One family in one colour, for a plain (not vertex-coloured) mesh. Shared per
## (family, colour, space); null on low quality, where the caller's own plain
## material is the right one.
static func solid(fam_name: String, c: Color, local: bool = false) -> ShaderMaterial:
	var key := fam_name + c.to_html() + ("_l" if local else "")
	if not _big_cache.has(key):
		var base := family(fam_name, local)
		if base is ShaderMaterial:
			var sm := (base as ShaderMaterial).duplicate() as ShaderMaterial
			sm.set_shader_parameter("tint", c)
			sm.set_shader_parameter("framed", false)
			sm.set_meta("surface_family", fam_name)
			_big_cache[key] = sm
			_world_mats.append(weakref(sm))
		else:
			_big_cache[key] = null
	return _big_cache[key]


# =====================================================================
# Object families (robots, loot containers, crates, pickups)
# =====================================================================
## Moving objects keep StandardMaterial3D (tinting and paint code edit
## albedo_color per mesh), but each family gets its own baked surface
## (OBJECT_SURFACES) and roughness / metal response:
##   paint  sprayed enamel: even colour, orange peel, scuffs, small chips
##   steel  bare / brushed metal: directional brushing, handling scratches
##   gunmetal dark trim plates: glossy dark metal with a clear coat
##   rust   corroded metal: layered oxide, pits, flaking plates
##   rubber tyres, hoses, grips: fine speckle, matte, no metal
##   wood   one-piece timber: growth rings, pores, matte
##   cloth  canvas / nylon: twill weave, matte, soft folds
##   card   cardboard / paper: flutes and fibres, matte
##   matte  powder coat / moulded plastic: a clean fine stipple, never metallic
##          (automatic pass on props / people)
const OBJECT_FAMILIES := ["paint", "steel", "gunmetal", "rust", "rubber", "wood", "cloth", "card", "matte"]
const OBJECT_SURFACES := {"paint": "paint", "steel": "steel", "gunmetal": "powder", "rust": "oxide", "rubber": "rubber",
	"wood": "plank", "cloth": "cloth", "card": "card", "matte": "powder"}


## Guess a family from a part colour: near-black -> rubber, unsaturated ->
## steel, saturated orange-brown -> rust, brassy light orange -> steel,
## everything else is painted.
static func guess_family(c: Color) -> String:
	var v := maxf(c.r, maxf(c.g, c.b))
	var s := c.s
	var h := c.h
	if v < 0.15 and s < 0.5:
		return "rubber"
	if s < 0.2:
		return "steel"
	if h > 0.02 and h < 0.13 and s > 0.35:
		if v < 0.6:
			return "rust"
		if s < 0.75:
			return "steel"   # brass, copper, gold trim
	return "paint"


## Apply an object family to `m` (object-space triplanar so the pattern
## sticks to a moving robot). Unknown names fall back to "paint".
static func detail_family(m: StandardMaterial3D, fam_name: String) -> StandardMaterial3D:
	m.set_meta("surface_family", fam_name)
	match fam_name:
		"steel":
			m.metallic = 0.92
			m.roughness = 0.24
			m.metallic_specular = 0.6
		"gunmetal":
			# dark trim: glossy blued metal / polymer that still picks up highlights
			m.metallic = 0.45
			m.roughness = 0.3
		"rust":
			m.metallic = 0.35
			m.roughness = 0.86
		"rubber":
			m.metallic = 0.0
			m.roughness = 0.88
		"wood", "card":
			m.metallic = 0.0
			m.roughness = 0.85 if fam_name == "wood" else 0.95
		"cloth":
			m.metallic = 0.0
			m.roughness = 0.97
		"matte":
			# keeps the author's finish, never turns cloth or plastic into metal
			m.metallic = minf(m.metallic, 0.1)
			m.roughness = maxf(m.roughness, 0.55)
		_:
			# semi-gloss enamel over steel: dielectric paint, shiny clear coat
			m.metallic = 0.18
			m.roughness = 0.38
			m.metallic_specular = 0.55
	if fam_name in ["paint", "steel", "gunmetal"]:
		# rim light so painted and bare metal parts pop off the background
		m.rim_enabled = true
		m.rim = 0.28 if fam_name == "paint" else 0.18
		m.rim_tint = 0.55
	if fam_name == "paint" or fam_name == "gunmetal":
		m.clearcoat_enabled = true
		m.clearcoat = 0.55 if fam_name == "paint" else 0.4
		m.clearcoat_roughness = 0.18
	if not PostFX.detail_textures():
		return m
	return lay(m, OBJECT_SURFACES.get(fam_name, "paint"), false, 0.8 if fam_name == "gunmetal" else 1.0)


# =====================================================================
# Automatic pass: every plain material in the game gets a family
# =====================================================================
## Started by PostFX.apply (hub, garage, deploy). Plain, opaque, untextured
## StandardMaterial3Ds on MeshInstance3Ds get a family: big floors and walls
## become the world family shader (concrete, brick, plaster, wood, carpet),
## small parts get an object family guessed from their colour. Glowing,
## transparent, unshaded or already textured materials are left alone, as
## is anything with meta "no_auto_surface". Visual only.
static var _watching := false
static var _big_cache := {}


static func watch(tree: SceneTree) -> void:
	if _watching or tree == null:
		return
	_watching = true
	tree.node_added.connect(func(n: Node) -> void:
		if n is MeshInstance3D:
			# Queue the instance id, not the node: a mesh freed in the same frame
			# (shelf/rank-board rebuilds, scene swaps, quit) would make a typed
			# deferred call fail with "Cannot convert argument 1" (C119). One
			# deferred flush takes the whole batch (a hub adds ~20,000 meshes in
			# one go; a deferred call each cost a noticeable slice of the load).
			_added_ids.append(n.get_instance_id())
			if not _flush_queued:
				_flush_queued = true
				_flush_added.call_deferred())
	(func() -> void: sweep(tree.root)).call_deferred()


## Apply the automatic pass to every mesh under `root` (also usable directly).
static func sweep(root: Node) -> void:
	if root == null:
		return
	for n in root.find_children("*", "MeshInstance3D", true, false):
		auto_surface(n)


static func _plain(m: Material) -> bool:
	if not (m is StandardMaterial3D) or m.has_meta("surface_family") or m.has_meta("no_auto_surface"):
		return false
	var s := m as StandardMaterial3D
	return s.albedo_texture == null and not s.emission_enabled and s.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED \
		and s.shading_mode == BaseMaterial3D.SHADING_MODE_PER_PIXEL and not s.vertex_color_use_as_albedo \
		and s.albedo_color.a > 0.99 and s.normal_texture == null and s.billboard_mode == BaseMaterial3D.BILLBOARD_DISABLED


static var _added_ids := PackedInt64Array()
static var _flush_queued := false


static func _flush_added() -> void:
	_flush_queued = false
	var ids := _added_ids
	_added_ids = PackedInt64Array()
	for id in ids:
		_auto_surface_id(id)


static func _auto_surface_id(id: int) -> void:
	var mi := instance_from_id(id) as MeshInstance3D
	if mi != null:
		auto_surface(mi)


static func auto_surface(mi: MeshInstance3D) -> void:
	if not is_instance_valid(mi) or not mi.is_inside_tree() or mi.has_meta("no_auto_surface") or not PostFX.detail_textures():
		return
	if mi.material_override != null:
		if _plain(mi.material_override):
			var r: Material = _family_for(mi, mi.material_override as StandardMaterial3D)
			if r != null:
				mi.material_override = r
		return
	if mi.mesh == null:
		return
	for i in mi.mesh.get_surface_count():
		var m: Material = mi.get_surface_override_material(i)
		if m == null:
			m = mi.mesh.surface_get_material(i)
		if m != null and _plain(m):
			var r: Material = _family_for(mi, m as StandardMaterial3D)
			if r != null:
				mi.set_surface_override_material(i, r)


## Returns a replacement material for big surfaces, or null after giving
## `m` an object family in place.
static func _family_for(mi: MeshInstance3D, m: StandardMaterial3D) -> Material:
	var c := m.albedo_color
	var sz := mi.get_aabb().size * mi.global_transform.basis.get_scale().abs()
	var dims := [sz.x, sz.y, sz.z]
	dims.sort()
	if float(dims[1]) >= 3.0:
		var fam := _big_family(c, sz.y < 0.3 * minf(sz.x, sz.z))
		var big := solid(fam, c)
		if big != null:
			return big
	var fam := guess_family(c)
	if fam == "paint" or (fam == "steel" and m.metallic < 0.5):
		fam = "matte"   # props, furniture and people: only metal where the author made it metal
	elif fam == "rust" and m.metallic < 0.3:
		fam = "matte"
	detail_family(m, fam)
	return null


static func _big_family(c: Color, floor_like: bool) -> String:
	var v := maxf(c.r, maxf(c.g, c.b))
	var brown := c.h > 0.03 and c.h < 0.12 and c.s > 0.3
	if floor_like:
		if brown:
			return "wood"
		if c.s > 0.3:
			return "tarp"   # carpet / felt
		return "asphalt" if v < 0.22 else "concrete"
	if c.h < 0.06 and c.s > 0.35 and v < 0.7:
		return "brick"
	if c.s > 0.25:
		return "plaster"
	return "concrete" if v > 0.15 else "steel"
