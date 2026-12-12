class_name SurfaceMats
extends RefCounted
## Shared procedural surface textures (no image files: everything is noise
## generated at load, so it stays original and costs no download size).
##
##   grime_tex()     greyscale grime/wear mask, multiplied into albedo
##   dent_normal()   fine hammered-metal normal map
##   ground_normal() coarse broken-concrete normal map
##   detail(m, ...)  adds grime + normal + roughness breakup to a material
##   world_vc()      the vertex-colour material WorldGen builds the map with
##   ground(c)       a standalone ground material
##
## Textures are cached statically, so every material shares the same few
## GPU textures. Materials themselves are NOT shared: robot code tints them
## per mesh (damage darkening, paint), so each caller gets its own.

static var _cache := {}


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
	return m


static func ground(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.95
	m.metallic = 0.0
	detail(m, 0.12, true, 0.7, true)
	return m
