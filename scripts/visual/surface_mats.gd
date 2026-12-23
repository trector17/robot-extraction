class_name SurfaceMats
extends RefCounted
## Shared surface textures and procedural detail maps.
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

const ENAMEL := preload("res://art/enamel.png")
const AGGREGATE := preload("res://art/aggregate.png")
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


## Roughness breakup: smudged patches where the paint is polished or wet.
static func rough_tex() -> Texture2D:
	if _cache.has("rough"):
		return _cache["rough"]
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


## Armour panel normal map: hammered dents plus recessed panel seams and
## bolt heads in a tiling layout, so painted robot armour reads as plates
## bolted together instead of one smooth block. Built once (C++ image ops).
static func panel_normal() -> Texture2D:
	if _cache.has("panel_n"):
		return _cache["panel_n"]
	return _noise_tex("panel_n", func() -> Texture2D:
		const SZ := 512
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = 0.02
		n.fractal_octaves = 4
		n.seed = 778
		var img := n.get_seamless_image(SZ, SZ)
		img.convert(Image.FORMAT_RGBA8)
		# Squash the dent noise toward mid grey so the seams dominate.
		img.adjust_bcs(1.0, 0.35, 1.0)
		var rng := RandomNumberGenerator.new()
		rng.seed = 5150
		var seam := Color(0.08, 0.08, 0.08)
		var bolt := Color(0.95, 0.95, 0.95)
		var x := 0
		while x < SZ:
			var w := rng.randi_range(110, 210)
			if SZ - (x + w) < 90:
				w = SZ - x
			img.fill_rect(Rect2i(x, 0, 3, SZ), seam)
			var y := rng.randi_range(0, 120)
			var first := y
			while y < first + SZ:
				var h := rng.randi_range(120, 260)
				if first + SZ - (y + h) < 90:
					h = first + SZ - y
				var yy := y % SZ
				img.fill_rect(Rect2i(x, yy, w, 3), seam)
				for corner in [Vector2i(x + 9, yy + 9), Vector2i(x + w - 12, yy + 9),
						Vector2i(x + 9, (yy + h - 12) % SZ), Vector2i(x + w - 12, (yy + h - 12) % SZ)]:
					if rng.randf() < 0.75:
						img.fill_rect(Rect2i(corner.x, corner.y, 4, 4), bolt)
				y += h
			x += w
		img.bump_map_to_normal_map(5.0)
		img.generate_mipmaps()
		return ImageTexture.create_from_image(img))


static func ground_normal() -> Texture2D:
	if _cache.has("ground_n"):
		return _cache["ground_n"]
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
	if PostFX.quality() == "ultra":
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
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
	var mineral := fam_name in ["concrete", "block", "pavement", "asphalt", "rock", "sand", "dirt", "brick", "plaster"]
	m.set_shader_parameter("finish", AGGREGATE if mineral else ENAMEL)
	m.set_shader_parameter("mineral", mineral)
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


# =====================================================================
# Object families (robots, loot containers, crates, pickups)
# =====================================================================
## Moving objects keep StandardMaterial3D (tinting and paint code edit
## albedo_color per mesh), but each family gets its own noise textures,
## texture scale and roughness / metal response:
##   paint  smooth armour paint: soft grime, small chips, satin sheen
##   steel  bare / brushed metal: streaky, shiny, faint dents
##   gunmetal dark trim plates: glossy dark metal with a clear coat
##   rust   corroded metal: orange-tinted cellular blotches, rough, pitted
##   rubber tyres, hoses, grips: fine speckle, matte, no metal
##   wood   planks: stretched grain, matte
##   cloth  canvas / nylon: fine weave bumps, matte, soft folds
##   card   cardboard / paper: fibrous, matte, flat
##   matte  soft grime only, never metallic (automatic pass on props / people)
const OBJECT_FAMILIES := ["paint", "steel", "gunmetal", "rust", "rubber", "wood", "cloth", "card", "matte"]


static func _obj_tex(key: String, type: int, freq: float, octaves: int, seed_v: int, lo: Color, hi: Color,
		lo_at: float = 0.2, hi_at: float = 0.7, cell_ret: int = -1, normal: float = 0.0) -> Texture2D:
	if _cache.has(key):
		return _cache[key]
	return _noise_tex(key, func() -> Texture2D:
		var n := FastNoiseLite.new()
		n.noise_type = type
		n.frequency = freq
		n.fractal_type = FastNoiseLite.FRACTAL_FBM
		n.fractal_octaves = octaves
		n.seed = seed_v
		if cell_ret >= 0:
			n.cellular_return_type = cell_ret
		var t := NoiseTexture2D.new()
		t.width = 256
		t.height = 256
		t.seamless = true
		t.noise = n
		if normal > 0.0:
			t.as_normal_map = true
			t.bump_strength = normal
		else:
			var ramp := Gradient.new()
			ramp.set_color(0, lo)
			ramp.set_color(1, hi)
			ramp.set_offset(0, lo_at)
			ramp.set_offset(1, hi_at)
			t.color_ramp = ramp
		t.generate_mipmaps = true
		return t)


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
	var SC := FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	var CE := FastNoiseLite.TYPE_CELLULAR
	var VC := FastNoiseLite.TYPE_VALUE_CUBIC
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
	if PostFX.quality() == "ultra":
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.normal_enabled = true
	m.uv1_triplanar = true
	m.uv1_world_triplanar = false
	m.uv1_triplanar_sharpness = 4.0
	match fam_name:
		"steel", "gunmetal":
			m.albedo_texture = _obj_tex("o_steel", SC, 0.02, 4, 61, Color(0.78, 0.78, 0.8), Color(1, 1, 1), 0.25, 0.65)
			m.roughness_texture = _obj_tex("o_steel_r", VC, 0.05, 3, 62, Color(0.6, 0.6, 0.6), Color(1, 1, 1))
			m.normal_texture = dent_normal()
			m.normal_scale = 0.15
			m.uv1_scale = Vector3(5.0, 0.35, 5.0)   # streaks run down the part
		"rust":
			m.albedo_texture = _obj_tex("o_rust", CE, 0.035, 4, 63, Color(1.4, 0.6, 0.26), Color(0.85, 0.78, 0.72), 0.3, 0.62,
				FastNoiseLite.RETURN_DISTANCE2_SUB)
			m.roughness_texture = rough_tex()
			m.normal_texture = _obj_tex("o_rust_n", CE, 0.05, 3, 64, Color.BLACK, Color.WHITE, 0.2, 0.7,
				FastNoiseLite.RETURN_DISTANCE2_SUB, 5.0)
			m.normal_scale = 0.7
			m.uv1_scale = Vector3.ONE * 0.9
		"rubber":
			m.albedo_texture = _obj_tex("o_rubber", VC, 0.12, 2, 65, Color(0.75, 0.75, 0.75), Color(1.15, 1.15, 1.15), 0.3, 0.7)
			m.roughness_texture = rough_tex()
			m.normal_texture = _obj_tex("o_rubber_n", VC, 0.15, 2, 66, Color.BLACK, Color.WHITE, 0.2, 0.7, -1, 2.0)
			m.normal_scale = 0.35
			m.uv1_scale = Vector3.ONE * 1.5
		"wood":
			m.albedo_texture = _obj_tex("o_wood", SC, 0.03, 5, 67, Color(0.68, 0.6, 0.52), Color(1.08, 1.04, 1.0), 0.3, 0.7)
			m.roughness_texture = rough_tex()
			m.normal_texture = _obj_tex("o_wood_n", SC, 0.04, 4, 68, Color.BLACK, Color.WHITE, 0.2, 0.7, -1, 3.0)
			m.normal_scale = 0.4
			m.uv1_scale = Vector3(0.25, 4.0, 0.25)   # long grain along the boards
		"cloth":
			m.albedo_texture = _obj_tex("o_cloth", CE, 0.02, 3, 69, Color(0.8, 0.8, 0.78), Color(1.05, 1.05, 1.05), 0.2, 0.7,
				FastNoiseLite.RETURN_DISTANCE)
			m.roughness_texture = rough_tex()
			m.normal_texture = _obj_tex("o_cloth_n", VC, 0.5, 1, 70, Color.BLACK, Color.WHITE, 0.2, 0.7, -1, 1.5)
			m.normal_scale = 0.5
			m.uv1_scale = Vector3.ONE * 2.0
		"matte":
			m.albedo_texture = grime_tex(true)
			m.roughness_texture = rough_tex()
			m.normal_texture = dent_normal()
			m.normal_scale = 0.1
			m.uv1_scale = Vector3.ONE * 0.8
		"card":
			m.albedo_texture = _obj_tex("o_card", VC, 0.06, 4, 71, Color(0.86, 0.84, 0.8), Color(1.04, 1.03, 1.0), 0.25, 0.7)
			m.roughness_texture = rough_tex()
			m.normal_texture = _obj_tex("o_card_n", VC, 0.08, 3, 72, Color.BLACK, Color.WHITE, 0.2, 0.7, -1, 1.2)
			m.normal_scale = 0.2
			m.uv1_scale = Vector3.ONE * 1.2
		_:
			# paint: soft grime with sparse chipped spots
			m.albedo_texture = ENAMEL
			m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			m.roughness_texture = _obj_tex("o_paint_r", SC, 0.015, 4, 74, Color(0.65, 0.65, 0.65), Color(1, 1, 1))
			m.normal_texture = panel_normal()
			m.normal_scale = 0.55
			m.uv1_scale = Vector3.ONE * 0.8
	return m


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
		var key := fam + c.to_html()
		if not _big_cache.has(key):
			var base := family(fam, false)
			if base is ShaderMaterial:
				var sm := (base as ShaderMaterial).duplicate() as ShaderMaterial
				sm.set_shader_parameter("tint", c)
				sm.set_meta("surface_family", fam)
				_big_cache[key] = sm
			else:
				_big_cache[key] = null
		if _big_cache[key] != null:
			return _big_cache[key]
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
