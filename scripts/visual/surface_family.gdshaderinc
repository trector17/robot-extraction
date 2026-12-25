// Material-family surface for WorldGen's vertex-coloured geometry and for the
// big plain meshes the automatic pass picks up.
//
// One shader, many materials: every family (asphalt, brick, wood, rust,
// enamel, cladding...) brings its own baked texture pair from art/surfaces/
// (see tools/textures/bake_surfaces.py) plus a few settings from
// SurfaceMats.FAMILIES. The mesh's vertex colour stays the base colour, and
// the textures say what the material does with it: grain, chips, pores, seams.
//
// Mapping, cheapest first:
//   framed   boxes and cylinders from WorldGen._Geo carry their own flat frame
//            (UV in metres, UV2 = half size of the face). Grain runs along the
//            part, whichever way it is turned, and edges can wear. 2 samples.
//   triplanar everything else, in world space (seamless between pieces) or
//            object space (building shells). 2 samples per facing side.
//
// Shared by two shaders, picked by SurfaceMats from the graphics quality:
//   surface_family.gdshader       High and Ultra
//   surface_family_lean.gdshader  Medium (LEAN): the same look, but one surface
//                                 copy per pixel instead of two blended ones,
//                                 fewer sides on slopes, no anisotropic filter
#ifdef LEAN
#define MAP_FILTER filter_linear_mipmap
#define SIDE_CUT 0.2
#else
#define MAP_FILTER filter_linear_mipmap_anisotropic
#define SIDE_CUT 0.02
#endif

uniform sampler2D col_map : source_color, MAP_FILTER, repeat_enable;
uniform sampler2D nrm_map : hint_default_white, MAP_FILTER, repeat_enable;
// One-piece timber: used instead of the board texture on narrow framed faces.
uniform sampler2D alt_col : source_color, MAP_FILTER, repeat_enable;
uniform sampler2D alt_nrm : hint_default_white, MAP_FILTER, repeat_enable;
uniform sampler2D noise_fbm : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform vec2 tile = vec2(2.0);               // metres covered by one texture repeat
uniform float gain = 1.0;                    // texture 1.0 = gain x base colour
uniform vec2 alt_tile = vec2(2.0, 0.5);
uniform float alt_gain = 1.0;
uniform float alt_below = 0.0;               // framed faces narrower than this (m) use the alt pair

uniform bool local_space = false;
uniform bool framed = false;
uniform bool mineral = false;                // takes puddles
uniform vec4 tint : source_color = vec4(1.0);   // base colour for meshes without vertex colours
uniform vec4 pull : source_color = vec4(0.5, 0.5, 0.5, 0.0);   // a = how far the base colour moves toward this one
uniform float detail_on = 1.0;

uniform float bump = 1.0;
uniform float detile = 0.0;                  // 1 = second, turned copy blended in, so big floors do not repeat
uniform float macro = 0.06;                  // faint change over many metres
uniform vec2 joint_cell = vec2(0.0);         // cast joints every x, y metres (0 = none)
uniform float joint_width = 0.006;

uniform vec4 edge_color : source_color = vec4(0.5, 0.5, 0.5, 0.0);   // a = how much the edges wear
uniform float edge_width = 0.012;
uniform float edge_metal = 0.0;
uniform float curve_wear = 0.0;              // wear on small rounded edges of meshes without a frame

uniform float rough_base = 0.85;
uniform float metal_base = 0.0;
uniform float specular_base = 0.5;
uniform float wetness = 0.0;

varying vec3 v_pos;
varying vec3 v_nrm;

void vertex() {
	if (local_space) {
		v_pos = VERTEX;
		v_nrm = NORMAL;
	} else {
		v_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		v_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	}
}

vec3 srgb_to_linear(vec3 c) {
	return mix(pow((c + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), c * (1.0 / 12.92), lessThan(c, vec3(0.04045)));
}

// Colour (rgb relative to the base, a = own colour) and normal / roughness /
// cavity at p metres.
void take(vec2 p, float turn, out vec4 c, out vec4 n) {
	vec2 uv = vec2(p.x, -p.y) / tile;
#ifdef LEAN
	// One copy or the other instead of a blend: half the reads. The mip level
	// comes from the unturned mapping, so no line shows where the copies meet.
	vec2 texel = vec2(textureSize(col_map, 0));
	vec2 gx = dFdx(uv) * texel;
	vec2 gy = dFdy(uv) * texel;
	float lod = 0.5 * log2(max(max(dot(gx, gx), dot(gy, gy)), 1e-8));
	bool turned = turn > 0.5;
	const mat2 r = mat2(vec2(0.7547, 0.6561), vec2(-0.6561, 0.7547));
	if (turned) {
		uv = r * uv * 0.83 + vec2(0.37, 0.61);
	}
	c = textureLod(col_map, uv, lod);
	n = textureLod(nrm_map, uv, lod);
	if (turned) {
		n.xy = (transpose(r) * ((n.xy - 0.5) * vec2(1.0, -1.0))) * vec2(1.0, -1.0) + 0.5;
	}
#else
	c = texture(col_map, uv);
	n = texture(nrm_map, uv);
	if (turn > 0.001) {
		// The same surface again, turned 41 degrees and shifted.
		vec2 q = mat2(vec2(0.7547, 0.6561), vec2(-0.6561, 0.7547)) * uv * 0.83 + vec2(0.37, 0.61);
		vec4 c2 = texture(col_map, q);
		vec4 n2 = texture(nrm_map, q);
		n2.xy = (transpose(mat2(vec2(0.7547, 0.6561), vec2(-0.6561, 0.7547))) * ((n2.xy - 0.5) * vec2(1.0, -1.0))) * vec2(1.0, -1.0) + 0.5;
		c = mix(c, c2, turn);
		n = mix(n, n2, turn);
	}
#endif
}

void fragment() {
	vec3 base = (OUTPUT_IS_SRGB ? COLOR.rgb : srgb_to_linear(COLOR.rgb)) * tint.rgb;
	base = mix(base, pull.rgb, pull.a);
	if (detail_on < 0.5) {
		ALBEDO = base * mix(1.0, 0.65, wetness);
		ROUGHNESS = mix(rough_base, 0.2, wetness);
		METALLIC = metal_base;
	} else {
		vec3 n = normalize(v_nrm);
		vec4 c = vec4(0.0);
		vec4 m = vec4(0.0);
		vec3 bent = vec3(0.0);
		float k = gain;
		vec2 fp = v_pos.xz * 0.021 + vec2(v_pos.y * 0.017, 0.0);
		float slow = texture(noise_fbm, fp).r;
		bool own_frame = framed && UV2.y > 0.0;
		if (own_frame) {
			// Every part starts somewhere else in the texture.
			vec2 p = UV + fract(vec2(UV2.x * 7.31 + COLOR.r * 37.7, UV2.y * 11.9 + COLOR.g * 53.1)) * 9.0;
			if (UV2.y * 2.0 < alt_below) {
				vec2 uv = vec2(p.x, -p.y) / alt_tile;
				c = texture(alt_col, uv);
				m = texture(alt_nrm, uv);
				k = alt_gain;
			} else {
				take(p, 0.0, c, m);
			}
			// Tangent frame from the flat mapping itself.
			vec3 px = dFdx(v_pos);
			vec3 py = dFdy(v_pos);
			vec2 ux = dFdx(UV);
			vec2 uy = dFdy(UV);
			vec3 a = cross(py, n);
			vec3 b = cross(n, px);
			vec3 t = a * ux.x + b * uy.x;
			vec3 s = a * ux.y + b * uy.y;
			float l = inversesqrt(max(max(dot(t, t), dot(s, s)), 1e-20));
			vec2 d = (m.xy * 2.0 - 1.0) * bump;
			bent = (t * d.x + s * d.y) * l;
		} else {
			float turn = detile > 0.0 ? detile * smoothstep(0.42, 0.58, texture(noise_fbm, v_pos.xz * 0.043 + v_pos.y * 0.031).r) : 0.0;
			vec3 w = pow(abs(n), vec3(6.0));
			w /= (w.x + w.y + w.z);
			w = max(w - vec3(SIDE_CUT), vec3(0.0));   // sides that barely face this way cost nothing
			w /= (w.x + w.y + w.z);
			vec4 ci;
			vec4 mi;
			if (w.x > 0.0) {
				take(v_pos.zy, turn, ci, mi);
				c += ci * w.x;
				m += mi * w.x;
				bent += vec3(0.0, mi.y * 2.0 - 1.0, mi.x * 2.0 - 1.0) * w.x;
			}
			if (w.y > 0.0) {
				take(v_pos.xz, turn, ci, mi);
				c += ci * w.y;
				m += mi * w.y;
				bent += vec3(mi.x * 2.0 - 1.0, 0.0, mi.y * 2.0 - 1.0) * w.y;
			}
			if (w.z > 0.0) {
				take(v_pos.xy, turn, ci, mi);
				c += ci * w.z;
				m += mi * w.z;
				bent += vec3(mi.x * 2.0 - 1.0, mi.y * 2.0 - 1.0, 0.0) * w.z;
			}
			bent *= bump;
		}
		float own = c.a;
		vec3 alb = c.rgb * k * mix(base, vec3(1.0), own);
		alb *= 1.0 + (slow - 0.5) * macro * 2.0;
		float rough = rough_base * m.b;
		float metal = metal_base * (1.0 - own);
		float cav = m.a;

		if (joint_cell.x > 0.0) {
			// Cast joints: a crisp groove with a lit and a shaded lip.
			vec2 p = abs(n.y) > 0.7 ? v_pos.xz : vec2(abs(n.x) > abs(n.z) ? v_pos.z : v_pos.x, v_pos.y);
			vec2 cellv = abs(n.y) > 0.7 ? vec2(joint_cell.x) : joint_cell;
			vec2 f = abs(fract(p / cellv + 0.5) - 0.5) * cellv;
			float px = max(length(fwidth(p)), 1e-5);
			float g = 1.0 - smoothstep(joint_width, joint_width + max(px, 0.004), min(f.x, f.y));
			g *= clamp(joint_width * 2.5 / px, 0.0, 1.0);
			alb *= 1.0 - 0.55 * g;
			cav *= 1.0 - 0.6 * g;
		}

		// Edge wear: a thin, broken line where hands, boots and cargo rub.
		if (edge_color.a > 0.0) {
			float wear = 0.0;
			float px = max(length(fwidth(v_pos)), 1e-5);
			vec2 np = own_frame || UV2.y > 0.0 ? UV + UV2 * 3.7 : v_pos.xz + v_pos.y;
			if (UV2.y > 0.0) {
				vec2 e = UV2 - abs(UV);
				float width = min(edge_width, UV2.y * 0.3);
				float d = min(e.x, e.y);
				// The noise can push wear at most 2.73 widths in, and far away the
				// line is too thin to see: skip the reads for everything else.
				if (d < width * 2.73 + max(px, width * 0.35) && px < width * 24.0) {
					float nib = textureLod(noise_fbm, np * 0.83, 0.0).r * 0.75 + textureLod(noise_fbm, np * 4.1, 0.0).r * 0.45;
					wear = 1.0 - smoothstep(0.0, max(px, width * 0.35), d - width * (nib * 3.4 - 1.35));
					wear *= clamp(width * 1.6 / px, 0.0, 1.0);
				}
			} else if (curve_wear > 0.0) {
				float bend = length(fwidth(n)) / px;
				if (bend > 18.0) {
					float nib = textureLod(noise_fbm, np * 0.9, 0.0).r * 0.7 + textureLod(noise_fbm, np * 3.7, 0.0).r * 0.5;
					wear = curve_wear * smoothstep(18.0, 45.0, bend) * smoothstep(0.52, 0.66, nib);
				}
			}
			wear *= edge_color.a;
			alb = mix(alb, edge_color.rgb * (0.7 + 0.6 * c.g), wear);
			metal = mix(metal, edge_metal, wear);
			rough = mix(rough, edge_metal > 0.5 ? 0.42 : rough, wear);
		}

		vec3 nn = normalize(n + bent);
		alb *= mix(0.72, 1.0, cav);

		// Rain: darker, glossy; flat ground pools more than walls. Water
		// collects in basins, the aggregate stays visible between puddles.
		if (wetness > 0.0) {
			float basin = textureLod(noise_fbm, v_pos.xz * 0.068, 0.0).r;
			float pool = smoothstep(0.62, 0.7, basin + wetness * 0.26 - (1.0 - cav) * 0.2);
			float up = clamp(n.y, 0.0, 1.0);
			float wet = wetness * (0.48 + 0.52 * pool * up);
			if (mineral && n.y > 0.95) {
				float film = pool * wetness;
				rough = mix(rough, 0.09, film);
				nn = normalize(mix(nn, n, film));
				alb *= 1.0 - 0.42 * film;
			}
			alb *= mix(1.0, 0.62, wet);
			rough = mix(rough, 0.12, wet * (0.5 + 0.5 * cav));
		}
		ALBEDO = alb;
		ROUGHNESS = clamp(rough, 0.05, 1.0);
		METALLIC = metal;
		SPECULAR = specular_base;
		AO = mix(0.55, 1.0, cav);
		AO_LIGHT_AFFECT = 0.25;
		vec3 nw = local_space ? normalize(mat3(MODEL_MATRIX) * nn) : nn;
		NORMAL = normalize(mat3(VIEW_MATRIX) * nw);
	}
}
