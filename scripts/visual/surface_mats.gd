class_name SurfaceMats
extends RefCounted
## Shared procedural surface textures (no image files: everything is noise
## generated at load, so it stays original and costs no download size).
##
##   grime_tex()     greyscale grime/wear mask, multiplied into albedo
##   dent_normal()   fine hammered-metal normal map
##   ground_normal() coarse broken-concrete normal map
##   detail(m, ...)  adds grime + normal + roughness breakup to a material
##   world_vc()      the old single vertex-colour material (low quality fallback)
##   family(name)    a per-family map material (concrete, brick, rust, ...):
##                   surface_family.gdshader with the FAMILIES settings
##   ground(c)       a standalone ground material
##
## Textures are cached statically, so every material shares the same few
## GPU textures. Materials themselves are NOT shared: robot code tints them
## per mesh (damage darkening, paint), so each caller gets its own.

static var _cache := {}
static var _world_mats: Array = []   # WeakRefs to world_vc materials (rain wetness)
static var wetness: float = 0.0


static func _noise_tex(key: String, build: Callable) -> Texture2D:
	if not _cache.has(key):
		_cache[key] = build.call()
	return _cache[key]


## Greyscale grime/wear mask, multiplied into albedo. `soft` is the subtle
## variant for painted robot armour; the default is for weathered scenery.
static func grime_tex(soft: bool = false) -> Texture2D:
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


## Roughness breakup: smudged patches where the paint is polished or wet.
static func rough_tex() -> Texture2D:
	return _noise_tex("rough", func() -> Texture2D:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_CELLULAR
		n.frequency = 0.03
		n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
		n.fractal_type = FastNoiseLite.FRACTAL_FBM
		n.fractal_octaves = 3
		n.seed = 99
		var ramp := Gradient.new()
		ramp.set_color(0, Color(0.55, 0.55, 0.55))
		ramp.set_color(1, Color(1, 1, 1))
		var t := NoiseTexture2D.new()
		t.width = 256
		t.height = 256
		t.seamless = true
		t.noise = n
		t.color_ramp = ramp
		return t)


static func dent_normal() -> Texture2D:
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


static func ground_normal() -> Texture2D:
	return _noise_tex("ground_n", func() -> Texture2D:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_CELLULAR
		n.frequency = 0.02
		n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_DIV
		n.fractal_type = FastNoiseLite.FRACTAL_FBM
		n.fractal_octaves = 4
		n.seed = 31
		var t := NoiseTexture2D.new()
		t.width = 512
		t.height = 512
		t.seamless = true
		t.as_normal_map = true
		t.bump_strength = 6.0
		t.noise = n
		t.generate_mipmaps = true
		return t)


## Adds grime, dents and roughness breakup to `m`. `scale` is texture tiles
## per metre. `world` uses world-space triplanar (static scenery: no seams
## between pieces); otherwise object-space (moving robots: grime sticks).
static func detail(m: StandardMaterial3D, scale: float = 0.6, world: bool = false,
		normal_strength: float = 0.35, ground: bool = false) -> StandardMaterial3D:
	if not PostFX.detail_textures():
		return m
	m.albedo_texture = grime_tex(not world)
	m.roughness_texture = rough_tex()
	m.normal_enabled = true
	m.normal_texture = ground_normal() if ground else dent_normal()
	m.normal_scale = normal_strength
	m.uv1_triplanar = true
	m.uv1_world_triplanar = world
	m.uv1_triplanar_sharpness = 4.0
	m.uv1_scale = Vector3.ONE * scale
	return m


## WorldGen's single map material (every building, road and prop is vertex
## coloured geometry in one material, which keeps draw calls low).
static func world_vc() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.9
	m.metallic = 0.1
	detail(m, 0.22, true, 0.45)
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
	m.roughness = 0.95
	m.metallic = 0.0
	detail(m, 0.12, true, 0.7, true)
	return m


# =====================================================================
# Material families for the deploy map
# =====================================================================
## Every family has its own pattern, noise scales, stains, relief and
## roughness / metal response, so concrete, brick, rusted sheet, painted
## steel, wood, rubber, cloth, rock and dirt no longer share one look.
## Keys are surface_family.gdshader uniforms. Vertex colour stays the base
## colour, so existing palettes still apply.
const FAMILIES := {
	"concrete": {"pattern": 1, "cell": Vector2(3.0, 1.5), "joint": 0.012, "pattern_depth": 0.6, "tile_var": 0.05,
		"grime_scale": 0.09, "grime_amount": 0.45, "streak_amount": 0.6,
		"stain_color": Color(0.17, 0.16, 0.14), "stain_scale": 0.12, "stain_amount": 0.3, "stain_cover": 0.58,
		"speck_scale": 1.3, "speck_amount": 0.22, "bump_fine": 0.6, "bump_cell": 0.25, "cell_bump_scale": 0.5,
		"relief": 0.008, "rough_base": 0.93, "rough_var": 0.05, "metal_base": 0.0},
	"block": {"pattern": 1, "cell": Vector2(0.4, 0.2), "joint": 0.008, "stagger": 0.5, "pattern_depth": 1.0, "tile_var": 0.12,
		"joint_color": Color(0.62, 0.6, 0.56, 0.5),
		"grime_scale": 0.12, "grime_amount": 0.4, "streak_amount": 0.4,
		"stain_color": Color(0.2, 0.19, 0.16), "stain_scale": 0.2, "stain_amount": 0.25, "stain_cover": 0.6,
		"speck_scale": 2.5, "speck_amount": 0.3, "bump_fine": 0.8, "relief": 0.01, "rough_base": 0.95, "rough_var": 0.04},
	"pavement": {"pattern": 1, "cell": Vector2(1.2, 1.2), "joint": 0.018, "stagger": 0.0, "pattern_depth": 0.8, "tile_var": 0.14,
		"joint_color": Color(0.16, 0.17, 0.12, 0.6),
		"grime_scale": 0.06, "grime_amount": 0.4,
		"stain_color": Color(0.12, 0.11, 0.1), "stain_scale": 0.1, "stain_amount": 0.3, "stain_cover": 0.6,
		"speck_scale": 1.8, "speck_amount": 0.25, "bump_fine": 0.5, "relief": 0.01, "rough_base": 0.9, "rough_var": 0.08},
	"asphalt": {"pattern": 0, "grime_scale": 0.05, "grime_amount": 0.3,
		"stain_color": Color(0.05, 0.05, 0.05), "stain_scale": 0.15, "stain_amount": 0.45, "stain_cover": 0.6,
		"speck_scale": 2.5, "speck_amount": 0.6, "bump_fine": 1.0, "bump_cell": 0.4, "cell_bump_scale": 0.3,
		"relief": 0.004, "rough_base": 0.86, "rough_var": 0.12},
	"plaster": {"pattern": 0, "grime_scale": 0.14, "grime_amount": 0.35, "streak_amount": 0.8,
		"stain_color": Color(0.62, 0.34, 0.24), "stain_scale": 0.12, "stain_amount": 0.9, "stain_cover": 0.72,
		"speck_scale": 3.0, "speck_amount": 0.12, "bump_fine": 1.0, "bump_cell": 0.5, "cell_bump_scale": 0.9,
		"relief": 0.006, "rough_base": 0.96, "rough_var": 0.03, "stain_soft": 0.1},
	"brick": {"pattern": 1, "cell": Vector2(0.25, 0.075), "joint": 0.006, "stagger": 0.5, "pattern_depth": 1.0, "tile_var": 0.28,
		"joint_color": Color(0.6, 0.57, 0.52, 0.85),
		"grime_scale": 0.12, "grime_amount": 0.35, "streak_amount": 0.4,
		"stain_color": Color(0.1, 0.09, 0.08), "stain_scale": 0.15, "stain_amount": 0.35, "stain_cover": 0.62,
		"speck_scale": 4.0, "speck_amount": 0.2, "bump_fine": 0.4, "relief": 0.012, "rough_base": 0.9, "rough_var": 0.06},
	"corrugated": {"pattern": 3, "cell": Vector2(0.16, 1.0), "pattern_depth": 1.0,
		"grime_scale": 0.15, "grime_amount": 0.35, "streak_amount": 0.9,
		"stain_color": Color(0.52, 0.26, 0.11), "stain_scale": 0.16, "stain_amount": 0.75, "stain_cover": 0.6,
		"speck_scale": 2.0, "speck_amount": 0.12, "bump_fine": 0.2, "relief": 0.02,
		"rough_base": 0.55, "rough_var": 0.18, "metal_base": 0.5, "stain_soft": 0.2, "pattern_shade": 0.12},
	"paint": {"pattern": 0, "grime_scale": 0.2, "grime_amount": 0.22, "streak_amount": 0.15,
		"stain_color": Color(0.5, 0.25, 0.1), "stain_scale": 0.3, "stain_amount": 0.7, "stain_cover": 0.68,
		"speck_scale": 6.0, "speck_amount": 0.04, "bump_fine": 0.12, "bump_cell": 0.08, "relief": 0.01,
		"rough_base": 0.36, "rough_var": 0.15, "metal_base": 0.35, "stain_soft": 0.12},
	"rust": {"pattern": 0, "grime_scale": 0.3, "grime_amount": 0.4,
		"stain_color": Color(0.56, 0.27, 0.11), "stain_scale": 0.35, "stain_amount": 0.8, "stain_cover": 0.32,
		"speck_scale": 3.0, "speck_amount": 0.5, "bump_fine": 1.0, "bump_cell": 0.5, "cell_bump_scale": 1.2,
		"relief": 0.008, "rough_base": 0.82, "rough_var": 0.1, "metal_base": 0.4, "stain_soft": 0.3},
	"steel": {"pattern": 0, "grime_scale": 0.25, "grime_amount": 0.25,
		"stain_color": Color(0.5, 0.25, 0.1), "stain_scale": 0.5, "stain_amount": 0.45, "stain_cover": 0.66,
		"speck_scale": 5.0, "speck_amount": 0.06, "grain_scale": Vector2(14.0, 0.35), "grain_amount": 0.18,
		"bump_fine": 0.1, "relief": 0.006, "rough_base": 0.38, "rough_var": 0.12, "metal_base": 0.75},
	"wood": {"pattern": 2, "cell": Vector2(1.8, 0.16), "joint": 0.005, "pattern_depth": 0.8, "tile_var": 0.3,
		"grime_scale": 0.2, "grime_amount": 0.3, "grain_scale": Vector2(0.5, 11.0), "grain_amount": 0.35,
		"stain_color": Color(0.36, 0.34, 0.31), "stain_scale": 0.4, "stain_amount": 0.4, "stain_cover": 0.55,
		"speck_scale": 3.0, "speck_amount": 0.08, "bump_fine": 0.3, "relief": 0.008, "rough_base": 0.86, "rough_var": 0.06},
	"rubber": {"pattern": 0, "grime_scale": 0.3, "grime_amount": 0.2,
		"stain_color": Color(0.27, 0.24, 0.2), "stain_scale": 0.5, "stain_amount": 0.35, "stain_cover": 0.62,
		"speck_scale": 6.0, "speck_amount": 0.2, "bump_fine": 0.4, "relief": 0.004, "rough_base": 0.72, "rough_var": 0.12},
	"tarp": {"pattern": 4, "cell": Vector2(0.03, 0.03), "pattern_depth": 0.5,
		"grime_scale": 0.25, "grime_amount": 0.35,
		"stain_color": Color(0.32, 0.27, 0.2), "stain_scale": 0.3, "stain_amount": 0.4, "stain_cover": 0.6,
		"speck_scale": 4.0, "speck_amount": 0.08, "bump_fine": 0.2, "bump_cell": 1.0, "cell_bump_scale": 0.6,
		"relief": 0.012, "rough_base": 0.95, "rough_var": 0.04},
	"rock": {"pattern": 0, "grime_scale": 0.07, "grime_amount": 0.5, "strata_amount": 0.25,
		"stain_color": Color(0.36, 0.37, 0.27), "stain_scale": 0.18, "stain_amount": 0.3, "stain_cover": 0.64,
		"speck_scale": 1.0, "speck_amount": 0.3, "bump_fine": 1.0, "bump_cell": 1.2, "cell_bump_scale": 0.22,
		"relief": 0.06, "rough_base": 0.92, "rough_var": 0.06},
	"dirt": {"pattern": 0, "grime_scale": 0.08, "grime_amount": 0.55,
		"stain_color": Color(0.52, 0.46, 0.36), "stain_scale": 0.07, "stain_amount": 0.35, "stain_cover": 0.55,
		"speck_scale": 1.0, "speck_amount": 0.6, "bump_fine": 0.8, "bump_cell": 0.9, "cell_bump_scale": 0.7,
		"relief": 0.03, "rough_base": 0.97, "rough_var": 0.03},
	"sand": {"pattern": 5, "cell": Vector2(0.9, 1.0), "pattern_depth": 0.5,
		"grime_scale": 0.03, "grime_amount": 0.35,
		"stain_color": Color(0.3, 0.26, 0.2), "stain_scale": 0.06, "stain_amount": 0.25, "stain_cover": 0.6,
		"speck_scale": 2.5, "speck_amount": 0.45, "bump_fine": 0.25, "relief": 0.04, "rough_base": 0.98, "rough_var": 0.02, "pattern_shade": 0.1},
	"glass": {"pattern": 0, "grime_scale": 0.3, "grime_amount": 0.25,
		"stain_color": Color(0.42, 0.4, 0.36), "stain_scale": 0.4, "stain_amount": 0.4, "stain_cover": 0.62,
		"speck_scale": 6.0, "speck_amount": 0.05, "bump_fine": 0.0, "relief": 0.0,
		"rough_base": 0.08, "rough_var": 0.06, "metal_base": 0.3},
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
	if not _cache.has("family_shader"):
		_cache["family_shader"] = load("res://scripts/visual/surface_family.gdshader")
	return _cache["family_shader"]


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
	m.set_shader_parameter("noise_fbm", _raw_noise("raw_fbm", FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.012, 5, 4242, 256))
	m.set_shader_parameter("noise_cell", _raw_noise("raw_cell", FastNoiseLite.TYPE_CELLULAR, 0.03, 3, 31, 256,
		FastNoiseLite.RETURN_DISTANCE2_SUB))
	m.set_shader_parameter("noise_fine", _raw_noise("raw_fine", FastNoiseLite.TYPE_VALUE_CUBIC, 0.06, 3, 777, 256))
	m.set_shader_parameter("local_space", local)
	for k in FAMILIES[fam_name]:
		m.set_shader_parameter(k, FAMILIES[fam_name][k])
	m.set_shader_parameter("wetness", wetness)
	_family_cache[key] = m
	_world_mats.append(weakref(m))
	return m
