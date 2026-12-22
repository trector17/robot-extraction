class_name RobotPaint
extends RefCounted
## Robot paint jobs: colour schemes, finishes, wear, emblems and a hull
## number, applied as a pass AFTER RobotBuilder.build() so the mesh code
## stays untouched.
##
## Paint dict (all keys optional):
##   scheme: preset id ("factory" = no paint, keep tier colours)
##   primary / secondary / trim / glow: "#rrggbb"
##   finish: id from FINISHES      wear: 0..1
##   emblem: id from EMBLEMS ("" = none)   emblem_color: "#rrggbb"
##   number: up to 3 characters painted on the hull ("" = none)
##
## Which colour a mesh gets: its "paint_role" meta if set ("primary",
## "secondary", "trim", "glow", "none"), else inferred from its slot pivot
## and base colour (see _infer_role).
##
## Paint is opt-in: the pilot's own robots call paint_pilot() (player robot
## in the field, mech bay preview, base display). apply() only paints a
## robot whose loadout carries a "paint" dictionary, so companions, NPC
## arena bots and the plaza statue keep their own look.

const ROLES: Array[String] = ["primary", "secondary", "trim", "glow"]
const RUST := Color(0.42, 0.24, 0.12)

## Finishes. pattern: "" plain, or a procedural texture.
const FINISHES := {
	"satin":   {"name": "Satin",        "rough": 0.55, "metal": 0.35, "pattern": "",        "unlock": {}},
	"matte":   {"name": "Matte",        "rough": 0.92, "metal": 0.05, "pattern": "",        "unlock": {}},
	"metal":   {"name": "Brushed metal", "rough": 0.35, "metal": 0.6, "pattern": "brushed", "unlock": {}},
	"camo":    {"name": "Yard camo",    "rough": 0.8,  "metal": 0.1,  "pattern": "camo",    "unlock": {"runs": 2}},
	"hazard":  {"name": "Hazard stripe", "rough": 0.6, "metal": 0.25, "pattern": "hazard",  "unlock": {"runs": 4}},
	"digital": {"name": "Digital camo", "rough": 0.75, "metal": 0.15, "pattern": "digital", "unlock": {"extracts": 3}},
	"carbon":  {"name": "Carbon weave", "rough": 0.4,  "metal": 0.45, "pattern": "carbon",  "unlock": {"extracts": 5}},
	"chrome":  {"name": "Chrome",       "rough": 0.14, "metal": 0.72,  "pattern": "",        "unlock": {"extracts": 8}},
	# Pilot-level finishes (C43): goals for the Lv13-30 stretch.
	"anodized": {"name": "Anodized",    "rough": 0.3,  "metal": 0.7,  "pattern": "brushed", "unlock": {"level": 14}},
	"gold_leaf": {"name": "Gold leaf",  "rough": 0.2,  "metal": 0.9,  "pattern": "",        "unlock": {"level": 21}},
	"mirror":  {"name": "Mirror polish", "rough": 0.04, "metal": 0.95, "pattern": "",       "unlock": {"level": 28}},
	# Link Sync finishes (C91): goals past Lv30 (scripts/progression/link_sync.gd).
	"sync_pearl": {"name": "Sync pearl", "rough": 0.12, "metal": 0.5, "pattern": "",       "unlock": {"sync": 2}},
	"ghost_weave": {"name": "Ghost weave", "rough": 0.18, "metal": 0.85, "pattern": "carbon", "unlock": {"sync": 7}},
	"prism_grid": {"name": "Prism grid", "rough": 0.08, "metal": 0.9, "pattern": "digital", "unlock": {"sync": 15}},
}
const FINISH_ORDER: Array[String] = ["satin", "matte", "metal", "camo", "hazard", "digital", "carbon", "chrome", "anodized", "gold_leaf", "mirror", "sync_pearl", "ghost_weave", "prism_grid"]

## Preset schemes (original names and palettes).
const SCHEMES := {
	"factory":     {"name": "Factory (tier colours)"},
	"rust_runner": {"name": "Rust Runner", "primary": "#c8641e", "secondary": "#3a3d44", "trim": "#1c1d21", "glow": "#38e8ff", "finish": "satin"},
	"yard_dog":    {"name": "Yard Dog",    "primary": "#f2c02a", "secondary": "#26272b", "trim": "#111214", "glow": "#ff8a1c", "finish": "hazard"},
	"night_shift": {"name": "Night Shift", "primary": "#1d2a44", "secondary": "#2c3442", "trim": "#0c0f16", "glow": "#3cf0ff", "finish": "matte"},
	"bone_saw":    {"name": "Bone Saw",    "primary": "#e3dcc8", "secondary": "#8e1f1f", "trim": "#2a2420", "glow": "#ff3b2e", "finish": "satin"},
	"toxic":       {"name": "Toxic Spill", "primary": "#7bdc2e", "secondary": "#4a2a6e", "trim": "#16121c", "glow": "#c46bff", "finish": "satin"},
	"ironclad":    {"name": "Ironclad",    "primary": "#6c7480", "secondary": "#4a5059", "trim": "#22262c", "glow": "#ffb347", "finish": "metal"},
	"whiteout":    {"name": "Whiteout",    "primary": "#e8edf2", "secondary": "#9aa4ad", "trim": "#4b535a", "glow": "#7fd6ff", "finish": "camo"},
	"dune":        {"name": "Dune Raider", "primary": "#c9a76b", "secondary": "#7a6542", "trim": "#3b3122", "glow": "#ffd36a", "finish": "camo"},
	"blood_moon":  {"name": "Blood Moon",  "primary": "#7c0f16", "secondary": "#1b1416", "trim": "#0b0809", "glow": "#ff2a2a", "finish": "satin"},
	"neon_tide":   {"name": "Neon Tide",   "primary": "#13a6a0", "secondary": "#ff4fa3", "trim": "#121a24", "glow": "#ff4fa3", "finish": "satin"},
	"grid_ghost":  {"name": "Grid Ghost",  "primary": "#5a6470", "secondary": "#2f363e", "trim": "#14181c", "glow": "#9dff6a", "finish": "digital"},
	"sunflare":    {"name": "Sunflare",    "primary": "#e8b53a", "secondary": "#8a5a1a", "trim": "#2b1d0c", "glow": "#fff1a8", "finish": "chrome"},
	"stealth":     {"name": "Blackout",    "primary": "#1a1b1e", "secondary": "#25272b", "trim": "#0a0a0b", "glow": "#ff2d55", "finish": "carbon"},
}
const SCHEME_ORDER: Array[String] = ["factory", "rust_runner", "yard_dog", "night_shift", "bone_saw", "toxic", "ironclad",
	"whiteout", "dune", "blood_moon", "neon_tide", "grid_ghost", "sunflare", "stealth"]

## Emblems are drawn procedurally (see _emblem_alpha). unlock like FINISHES.
const EMBLEMS := {
	"":         {"name": "None", "unlock": {}},
	"cog":      {"name": "Cog", "unlock": {}},
	"bolt":     {"name": "Bolt", "unlock": {}},
	"star":     {"name": "Star", "unlock": {}},
	"target":   {"name": "Target", "unlock": {}},
	"chevrons": {"name": "Chevrons", "unlock": {}},
	"hex":      {"name": "Hex Nut", "unlock": {}},
	"eye":      {"name": "Optic", "unlock": {"runs": 1}},
	"fang":     {"name": "Fangs", "unlock": {"runs": 3}},
	"flame":    {"name": "Flame", "unlock": {"extracts": 1}},
	"crown":    {"name": "Crown", "unlock": {"extracts": 4}},
	"skullbot": {"name": "Scrap Skull", "unlock": {"extracts": 6}},
	"wings":    {"name": "Wings", "unlock": {"extracts": 10}},
	"laurel":   {"name": "Laurel", "unlock": {"level": 17}},
	"shield":   {"name": "Legend Shield", "unlock": {"level": 25}},
	"ace":      {"name": "Ace of Spades", "unlock": {"level": 30}},
}
const EMBLEM_ORDER: Array[String] = ["", "cog", "bolt", "star", "target", "chevrons", "hex", "eye", "fang", "flame", "crown", "skullbot", "wings", "laurel", "shield", "ace"]

## Swatch palette used by the paint shop.
const PALETTE: Array[String] = [
	"#e8edf2", "#9aa4ad", "#5a6470", "#2c3138", "#141619",
	"#c8641e", "#f2c02a", "#e3dcc8", "#c9a76b", "#7a6542",
	"#8e1f1f", "#d6332c", "#ff4fa3", "#7c3fbf", "#3b5bd6",
	"#1d2a44", "#13a6a0", "#3cf0ff", "#7bdc2e", "#2f6b3a",
]

const TEX_SIZE := 96
const EMBLEM_SIZE := 96
const TEX_CACHE_MAX := 24

static var _tex_cache: Dictionary = {}
static var _emblem_cache: Dictionary = {}


# --------------------------------------------------------------- public API
static func default_paint() -> Dictionary:
	return {"scheme": "factory", "primary": "#c8641e", "secondary": "#3a3d44", "trim": "#1c1d21", "glow": "#38e8ff",
		"finish": "satin", "wear": 0.15, "emblem": "", "emblem_color": "#f2f2f2", "number": ""}


## The scheme as a full paint dict (keeps the current emblem / number / wear).
static func from_scheme(id: String, base: Dictionary = {}) -> Dictionary:
	var p := default_paint()
	p.merge(base, true)
	p["scheme"] = id
	var s: Dictionary = SCHEMES.get(id, {})
	for k in ["primary", "secondary", "trim", "glow", "finish"]:
		if s.has(k):
			p[k] = s[k]
	return p


static func is_factory(paint: Dictionary) -> bool:
	return paint.is_empty() or String(paint.get("scheme", "")) == "factory"


## Unlock check: {"runs": n} / {"extracts": n} against the pilot's record,
## {"level": n} against the pilot level (C43), {"sync": n} against the
## post-Lv30 Link Sync rank (C91).
static func unlocked(req: Dictionary) -> bool:
	if req.has("runs") and GameState.runs < int(req["runs"]):
		return false
	if req.has("extracts") and GameState.extracts < int(req["extracts"]):
		return false
	if req.has("level") and Progression.level() < int(req["level"]):
		return false
	if req.has("sync") and LinkSync.rank() < int(req["sync"]):
		return false
	return true


static func unlock_text(req: Dictionary) -> String:
	if req.has("sync"):
		return "Unlocks at Link Sync rank %d (past pilot level %d)" % [int(req["sync"]), Progression.max_level()]
	if req.has("level"):
		return "Unlocks at pilot level %d" % int(req["level"])
	if req.has("extracts"):
		return "Unlocks after %d extracts" % int(req["extracts"])
	if req.has("runs"):
		return "Unlocks after %d runs" % int(req["runs"])
	return ""


static func color_of(paint: Dictionary, role: String) -> Color:
	var d := default_paint()
	return Color.from_string(String(paint.get(role, d.get(role, "#ffffff"))), Color.WHITE)


## Called at the end of RobotBuilder.build(). Safe with any loadout / team.
static func apply(root: Node3D, loadout: Dictionary, team: String) -> void:
	# Idempotent: build() may call this from more than one hook.
	if root == null or root.has_meta("_painted"):
		return
	var lp: Variant = loadout.get("paint", null)
	if not (lp is Dictionary) or (lp as Dictionary).is_empty():
		return
	root.set_meta("_painted", true)
	paint_tree(root, lp, loadout)


## Paints a robot with the pilot's saved paint job (Customize.robot_paint).
static func paint_pilot(root: Node3D, loadout: Dictionary) -> void:
	if root == null or root.has_meta("_painted"):
		return
	var cz := _customize()
	if cz == null:
		return
	var paint: Dictionary = cz.get("robot_paint")
	if paint == null or paint.is_empty():
		return
	root.set_meta("_painted", true)
	paint_tree(root, sanitize(paint), loadout)


## Drops finishes / emblems the pilot hasn't unlocked (e.g. after a reset).
static func sanitize(paint: Dictionary) -> Dictionary:
	var p := paint.duplicate()
	var fin := String(p.get("finish", "satin"))
	if not FINISHES.has(fin) or not unlocked((FINISHES[fin] as Dictionary).get("unlock", {})):
		p["finish"] = "satin"
	var em := String(p.get("emblem", ""))
	if not EMBLEMS.has(em) or not unlocked((EMBLEMS[em] as Dictionary).get("unlock", {})):
		p["emblem"] = ""
	return p


## Recolours every robot mesh under `root` and adds emblem / number decals.
static func paint_tree(root: Node3D, paint: Dictionary, loadout: Dictionary = {}) -> void:
	if root == null:
		return
	var factory := is_factory(paint)
	var fin: Dictionary = FINISHES.get(String(paint.get("finish", "satin")), FINISHES["satin"])
	var wear := clampf(float(paint.get("wear", 0.0)), 0.0, 1.0)
	if not factory:
		for pivot in root.get_children():
			if not (pivot is Node3D):
				continue
			var meshes := (pivot as Node).find_children("*", "MeshInstance3D", true, false)
			var max_lum := 0.0
			for m in meshes:
				var mm := (m as MeshInstance3D).material_override as StandardMaterial3D
				if (m as MeshInstance3D).has_meta("base_color") and not (mm and mm.emission_enabled):
					max_lum = maxf(max_lum, _lum(m.get_meta("base_color")))
			for m in meshes:
				var mi := m as MeshInstance3D
				if mi.has_meta("paint_decal"):
					continue
				var role := String(mi.get_meta("paint_role")) if mi.has_meta("paint_role") else _infer_role(mi, String(pivot.name), max_lum)
				if role == "none" or role == "":
					continue
				var mat := make_material(role, paint, fin, wear)
				if mi.has_meta("enamel"):
					RobotModels.coat(mat)
				mi.material_override = mat
				# Damage tinting (Robot._tint_pivot) darkens from base_color:
				# keep it the painted colour (WHITE for textured materials).
				mi.set_meta("base_color", mat.albedo_color)
	_add_decals(root, paint, loadout)


## A painted material for one role.
static func make_material(role: String, paint: Dictionary, fin: Dictionary, wear: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var c := color_of(paint, role)
	if role == "glow":
		m.albedo_color = c
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 2.6
		m.roughness = 0.4
		return m
	var pattern := String(fin.get("pattern", ""))
	m.roughness = clampf(float(fin.get("rough", 0.6)) + wear * 0.25, 0.0, 1.0)
	m.metallic = clampf(float(fin.get("metal", 0.3)) * (1.0 - wear * 0.4), 0.0, 1.0)
	if role == "trim":
		m.roughness = clampf(m.roughness + 0.1, 0.0, 1.0)
	if pattern == "" and wear < 0.02:
		m.albedo_color = c
		return m
	# Patterned / worn: bake a small tiling texture, mapped triplanar so
	# primitive meshes need no UVs.
	var other := color_of(paint, "secondary" if role == "primary" else "trim")
	if role == "trim":
		other = c.darkened(0.35)
	if role == "secondary" and pattern in ["camo", "digital"]:
		other = color_of(paint, "primary").darkened(0.2)
	var pat := pattern
	if role == "trim" and pattern != "carbon":
		pat = ""
	elif role == "secondary" and pattern == "hazard":
		pat = ""   # stripes on the main armour only
	if pat == "" and wear < 0.02:
		m.albedo_color = c
		return m
	m.albedo_texture = pattern_texture(pat, c, other, wear)
	m.albedo_color = Color.WHITE
	m.uv1_triplanar = true
	m.uv1_world_triplanar = false
	m.uv1_scale = Vector3.ONE * (1.4 if pattern in ["camo", "digital"] else 2.2)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return m


# ---------------------------------------------------------------- inference
static func _lum(c: Variant) -> float:
	if not (c is Color):
		return 0.0
	var col := c as Color
	return col.r * 0.299 + col.g * 0.587 + col.b * 0.114


static func _infer_role(mi: MeshInstance3D, pivot: String, max_lum: float) -> String:
	var mat := mi.material_override as StandardMaterial3D
	var emissive := mat != null and mat.emission_enabled
	var base: Variant = mi.get_meta("base_color") if mi.has_meta("base_color") else (mat.albedo_color if mat else Color.GRAY)
	var lum := _lum(base)
	if emissive:
		# Eyes and locomotion glow take the glow colour; weapon emitters and
		# the core keep their own (they tell you the damage type / core).
		return "glow" if pivot in ["chassis", "legs"] else "none"
	if lum < 0.16:
		return "none"   # tyres, barrels, dark mechanicals
	var main := "secondary"
	if pivot in ["chassis", "legs"]:
		main = "primary"
	elif pivot == "core":
		return "trim"
	if max_lum > 0.0 and lum < max_lum * 0.8:
		return "trim"
	return main


# ---------------------------------------------------------------- textures
static func pattern_texture(pattern: String, a: Color, b: Color, wear: float) -> ImageTexture:
	var key := "%s|%s|%s|%.2f" % [pattern, a.to_html(false), b.to_html(false), snappedf(wear, 0.05)]
	if _tex_cache.has(key):
		return _tex_cache[key]
	if _tex_cache.size() >= TEX_CACHE_MAX:
		_tex_cache.clear()   # colour drags make many one-off textures
	var img := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGB8)
	var n := FastNoiseLite.new()
	n.seed = 1337
	n.frequency = 0.035
	n.fractal_octaves = 3
	var rust_n := FastNoiseLite.new()
	rust_n.seed = 99
	rust_n.frequency = 0.09
	rust_n.fractal_octaves = 4
	var s := float(TEX_SIZE)
	for y in TEX_SIZE:
		for x in TEX_SIZE:
			var c := a
			match pattern:
				"camo":
					var v := _tile_noise(n, x, y, s)
					if v > 0.18:
						c = b
					elif v < -0.22:
						c = a.lerp(b, 0.5).darkened(0.25)
				"digital":
					var bx := floori(x / 8.0) * 8
					var by := floori(y / 8.0) * 8
					var v2 := _tile_noise(n, bx, by, s)
					if v2 > 0.15:
						c = b
					elif v2 < -0.2:
						c = a.darkened(0.3)
				"hazard":
					var band := int(floor((x + y) / (s / 4.0))) % 2
					c = a if band == 0 else b.darkened(0.1)
				"carbon":
					var cx := (x / 4) % 2
					var cy := (y / 4) % 2
					var weave := 0.88 if cx == cy else 1.0
					var sheen := 0.94 + 0.06 * sin(float(x + y) * 0.4)
					c = a * weave * sheen
					c.a = 1.0
				"brushed":
					var line := 0.94 + 0.06 * sin(float(y) * 2.1 + _tile_noise(n, x, y, s) * 6.0)
					c = a * line
					c.a = 1.0
			if wear > 0.0:
				var r := _tile_noise(rust_n, x, y, s)
				var edge := clampf((r - (0.55 - wear * 0.7)) * 4.0, 0.0, 1.0)
				c = c.lerp(RUST.lerp(Color(0.6, 0.6, 0.62), 0.3 if r > 0.6 else 0.0), edge * 0.85)
				c = c.darkened(wear * 0.12 * (0.5 + 0.5 * r))
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[key] = tex
	return tex


## Seamless noise: blend four samples so the texture tiles.
static func _tile_noise(n: FastNoiseLite, x: float, y: float, s: float) -> float:
	var u := x / s
	var v := y / s
	var a := n.get_noise_2d(x, y)
	var b := n.get_noise_2d(x - s, y)
	var c := n.get_noise_2d(x, y - s)
	var d := n.get_noise_2d(x - s, y - s)
	return lerpf(lerpf(a, b, u), lerpf(c, d, u), v)


## White emblem shape on transparent background (tint with albedo_color).
static func emblem_texture(id: String) -> ImageTexture:
	if id == "" or not EMBLEMS.has(id):
		return null
	if _emblem_cache.has(id):
		return _emblem_cache[id]
	var img := Image.create(EMBLEM_SIZE, EMBLEM_SIZE, false, Image.FORMAT_RGBA8)
	var s := float(EMBLEM_SIZE)
	var ss := 2   # supersampling per axis
	for y in EMBLEM_SIZE:
		for x in EMBLEM_SIZE:
			var acc := 0.0
			for sy in ss:
				for sx in ss:
					var p := Vector2((x + (sx + 0.5) / ss) / s * 2.0 - 1.0, (y + (sy + 0.5) / ss) / s * 2.0 - 1.0)
					acc += _emblem_alpha(id, p)
			var al := acc / float(ss * ss)
			img.set_pixel(x, y, Color(1, 1, 1, al))
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_emblem_cache[id] = tex
	return tex


## 1 inside the emblem shape, 0 outside. p in [-1, 1]^2, y down.
static func _emblem_alpha(id: String, p: Vector2) -> float:
	var r := p.length()
	var ang := atan2(p.y, p.x)
	match id:
		"cog":
			var teeth := 0.78 + 0.14 * clampf(sign(sin(ang * 8.0)) * 1.0, 0.0, 1.0)
			return 1.0 if r < teeth and r > 0.32 else 0.0
		"bolt":
			var pts := PackedVector2Array([Vector2(0.15, -0.95), Vector2(-0.5, 0.1), Vector2(-0.02, 0.1),
				Vector2(-0.2, 0.95), Vector2(0.5, -0.15), Vector2(0.05, -0.15), Vector2(0.28, -0.95)])
			return 1.0 if Geometry2D.is_point_in_polygon(p, pts) else 0.0
		"star":
			var k := fposmod(ang + PI / 2.0, TAU / 5.0) / (TAU / 5.0)
			var edge := lerpf(0.38, 0.92, pow(1.0 - absf(k - 0.5) * 2.0, 1.6))
			return 1.0 if r < edge else 0.0
		"target":
			if absf(p.x) < 0.06 and r < 0.98 or absf(p.y) < 0.06 and r < 0.98:
				return 1.0 if r > 0.18 else 0.0
			return 1.0 if (r > 0.72 and r < 0.86) or (r > 0.36 and r < 0.48) or r < 0.1 else 0.0
		"chevrons":
			for i in 3:
				var yy := p.y + 0.55 - i * 0.5
				var d := absf(yy - absf(p.x) * 0.8 + 0.2)
				if d < 0.12 and absf(p.x) < 0.85:
					return 1.0
			return 0.0
		"hex":
			var q := Vector2(absf(p.x), absf(p.y))
			var hexd := maxf(q.x * 0.866 + q.y * 0.5, q.y)
			return 1.0 if hexd < 0.85 and r > 0.36 else 0.0
		"eye":
			var lens := absf(p.y) < (0.55 * (1.0 - p.x * p.x)) and absf(p.x) < 1.0
			if r < 0.2:
				return 0.0
			if r < 0.38:
				return 1.0
			return 1.0 if lens and (absf(p.y) > 0.55 * (1.0 - p.x * p.x) - 0.12) else 0.0
		"fang":
			for cx: float in [-0.42, 0.42]:
				var lx := p.x - cx
				if p.y > -0.7 and p.y < 0.8 and absf(lx) < 0.28 * (0.8 - p.y) / 1.5:
					return 1.0
			return 1.0 if p.y > -0.9 and p.y < -0.62 and absf(p.x) < 0.85 else 0.0
		"flame":
			var w := 0.55 * sqrt(clampf((p.y + 1.0) / 1.9, 0.0, 1.0)) * (1.0 - clampf((p.y - 0.4) / 0.6, 0.0, 1.0) * 0.4)
			var wob := 0.12 * sin(p.y * 9.0)
			var outer := absf(p.x - wob * (1.0 - p.y) * 0.5) < w and p.y < 0.9
			var inner := absf(p.x) < w * 0.45 and p.y > 0.1 and p.y < 0.75
			return 1.0 if outer and not inner else 0.0
		"crown":
			if p.y > 0.3 and p.y < 0.65 and absf(p.x) < 0.85:
				return 1.0
			var spikes := p.y < 0.3 and p.y > -0.75 and absf(p.x) < 0.85
			var px := fposmod(p.x + 0.85, 0.85) / 0.85
			var tip := -0.75 + absf(px - 0.5) * 2.0 * 0.85
			return 1.0 if spikes and p.y > tip else 0.0
		"skullbot":
			var head := Rect2(-0.7, -0.8, 1.4, 1.1).has_point(p)
			var jaw := Rect2(-0.45, 0.3, 0.9, 0.45).has_point(p)
			var eye_l := (p - Vector2(-0.3, -0.25)).length() < 0.2
			var eye_r := (p - Vector2(0.3, -0.25)).length() < 0.2
			var teeth := jaw and p.y > 0.42 and fposmod(p.x + 0.45, 0.225) < 0.05
			var antenna := absf(p.x) < 0.05 and p.y < -0.8 and p.y > -1.0
			return 1.0 if (head or jaw or antenna) and not (eye_l or eye_r or teeth) else 0.0
		"wings":
			var ax := absf(p.x)
			var body := ax < 0.12 and absf(p.y) < 0.5
			var feather := false
			for i in 4:
				var y0 := -0.45 + i * 0.22
				if p.y > y0 and p.y < y0 + 0.14 and ax > 0.18 and ax < 0.95 - i * 0.16 - (p.y - y0) * 0.5:
					feather = true
			return 1.0 if body or feather else 0.0
		"laurel":
			# Two leafy arcs open at the top, tied at the bottom.
			if r < 0.55 or r > 0.92 or absf(p.x) < 0.14 and p.y < 0.0:
				return 0.0
			var leaf := fposmod(ang * 14.0 / TAU, 1.0)
			return 1.0 if r < 0.62 + 0.3 * sin(leaf * PI) else 0.0
		"shield":
			var outline := PackedVector2Array([Vector2(-0.75, -0.85), Vector2(0.75, -0.85), Vector2(0.75, 0.1), Vector2(0.0, 0.95), Vector2(-0.75, 0.1)])
			if not Geometry2D.is_point_in_polygon(p, outline):
				return 0.0
			return 0.0 if absf(p.x) < 0.1 and p.y > -0.7 and p.y < 0.6 else 1.0
		"ace":
			var lobe := (p - Vector2(-0.33, 0.12)).length() < 0.38 or (p - Vector2(0.33, 0.12)).length() < 0.38
			var top := Geometry2D.is_point_in_polygon(p, PackedVector2Array([Vector2(0.0, -0.92), Vector2(0.7, 0.05), Vector2(-0.7, 0.05)]))
			var stem := Geometry2D.is_point_in_polygon(p, PackedVector2Array([Vector2(0.0, 0.3), Vector2(0.32, 0.92), Vector2(-0.32, 0.92)]))
			return 1.0 if lobe or top or stem else 0.0
	return 0.0


# ------------------------------------------------------------------ decals
static func _add_decals(root: Node3D, paint: Dictionary, loadout: Dictionary) -> void:
	var chassis := root.get_node_or_null("chassis") as Node3D
	if chassis == null:
		return
	var csize := Vector3(1.2, 1.0, 1.0)
	var cdata := PartDB.get_part(String(loadout.get("chassis", "")))
	var sz: Variant = cdata.get("size", null)
	if sz is Array and (sz as Array).size() == 3:
		csize = Vector3(float(sz[0]), float(sz[1]), float(sz[2]))
	var light_frame: bool = chassis.get_meta("authored_model", "") == "light_frame"
	var mounted := chassis.has_meta("authored_model") and not light_frame
	var emblem := String(paint.get("emblem", ""))
	var ecol := Color.from_string(String(paint.get("emblem_color", "#f2f2f2")), Color.WHITE)
	var tex := emblem_texture(emblem)
	if tex:
		# Flanks (upper rear, clear of the arm mounts) + the top deck.
		var fs := clampf(minf(csize.y, csize.z) * 0.36, 0.22, 0.5)
		for side in [-1.0, 1.0]:
			var q := _decal_quad(tex, ecol, fs)
			q.rotation = Vector3(0, side * PI / 2.0, 0)
			q.position = Vector3(side * (csize.x * 0.5 + 0.006), csize.y * 0.5 - fs * 0.5 - 0.04, csize.z * 0.5 - fs * 0.5 - 0.03)
			if light_frame:
				(q.mesh as QuadMesh).size = Vector2(0.14, 0.14)
				q.position = Vector3(side * 0.869, 0.308, 0.08)
			elif mounted:
				var anchor := chassis.find_child("BadgeR" if side > 0 else "BadgeL", true, false) as Node3D
				(q.mesh as QuadMesh).size = Vector2(0.145, 0.145)
				q.position = anchor.position
			chassis.add_child(q)
		var ts := clampf(minf(csize.x * 0.55, csize.z * 0.42), 0.22, 0.6)
		var top := _decal_quad(tex, ecol, ts)
		top.rotation = Vector3(-PI / 2.0, 0, 0)
		top.position = Vector3(0, csize.y * 0.5 + 0.086, csize.z * 0.45 * 0.9 - ts * 0.5)
		if light_frame:
			(top.mesh as QuadMesh).size = Vector2(0.195, 0.195)
			top.position = Vector3(0, 0.492, 0.279)
		elif mounted:
			(top.mesh as QuadMesh).size = Vector2(0.17, 0.17)
			top.position = (chassis.find_child("BadgeTop", true, false) as Node3D).position
		chassis.add_child(top)
	var num := String(paint.get("number", "")).strip_edges().left(3)
	var tag := chassis.find_child("FactoryTag", true, false) as Node3D
	if tag:
		tag.visible = num.is_empty()
	if num != "":
		var l := Label3D.new()
		l.name = "HullNumber"
		l.text = num
		l.font_size = 96
		l.pixel_size = clampf(csize.y * 0.0042, 0.0025, 0.0055)
		l.outline_size = 10
		l.modulate = ecol
		l.outline_modulate = Color(0, 0, 0, 0.85)
		l.double_sided = false
		l.shaded = true
		l.set_meta("paint_decal", true)
		# Front plate, below the optics.
		l.position = Vector3(0, -csize.y * 0.12, -csize.z * 0.5 - 0.006)
		if light_frame:
			l.pixel_size = 0.00169
			l.position = Vector3(0, -0.196, -0.582)
		elif tag:
			l.position = tag.position
			l.pixel_size = 0.00138
		l.rotation = Vector3(0, PI, 0)
		chassis.add_child(l)


static func _decal_quad(tex: Texture2D, col: Color, size: float) -> MeshInstance3D:
	var q := MeshInstance3D.new()
	q.name = "Emblem"
	var qm := QuadMesh.new()
	qm.size = Vector2(size, size)
	q.mesh = qm
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.albedo_color = col
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.alpha_scissor_threshold = 0.5
	mat.roughness = 0.5
	mat.metallic = 0.2
	q.material_override = mat
	q.set_meta("paint_decal", true)
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return q


static func _customize() -> Node:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root.get_node_or_null("Customize")
	return null
