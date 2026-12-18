// Material-family surface for WorldGen's vertex-coloured geometry.
//
// One shader, many looks: every family (concrete, brick, plaster, corrugated
// sheet, painted metal, rust, steel, wood, rubber, tarp, rock, dirt, sand,
// asphalt, glass) sets its own pattern, noise scales, stains, relief and
// roughness/metal response through uniforms (see SurfaceMats.FAMILIES).
// Patterns (bricks, slabs, planks, corrugation, weave, ripples) are analytic,
// so they cost no texture memory; three shared noise textures supply grime,
// stains, speckle and grain at family-specific scales. Triplanar mapping in
// world space (static scenery: seamless between pieces) or object space
// (building shells: bricks stay aligned on rotated buildings).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D noise_fbm : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_cell : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_fine : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform sampler2D finish : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool mineral;
uniform bool local_space = false;
uniform vec4 tint : source_color = vec4(1.0);   // base colour for meshes without vertex colours
uniform float detail_on = 1.0;

// 0 none, 1 rows of blocks (bricks / slabs / cinder block), 2 planks,
// 3 corrugation, 4 weave, 5 wind ripples
uniform int pattern = 0;
uniform vec2 cell = vec2(1.0, 1.0);          // pattern cell in metres (u, v)
uniform float joint = 0.01;                  // joint / mortar / gap half width (m)
uniform float stagger = 0.0;                 // row offset (0.5 = running bond)
uniform float pattern_depth = 1.0;           // relief of the pattern (0..1)
uniform float tile_var = 0.0;                // per-cell brightness variation
uniform float pattern_shade = 0.0;           // albedo shading from the pattern relief
uniform vec4 joint_color : source_color = vec4(0.5, 0.5, 0.5, 0.0);  // a = blend

uniform float grime_scale = 0.15;            // tiles per metre
uniform float grime_amount = 0.3;
uniform float streak_amount = 0.0;           // vertical run-off streaks on walls
uniform vec4 stain_color : source_color = vec4(0.3, 0.15, 0.06, 1.0);
uniform float stain_scale = 0.3;
uniform float stain_amount = 0.0;
uniform float stain_cover = 0.6;             // higher = fewer stains
uniform float stain_soft = 0.08;             // stain edge softness
uniform float speck_scale = 2.0;
uniform float speck_amount = 0.1;
uniform vec2 grain_scale = vec2(0.5, 10.0);  // stretched noise (wood grain, brushing)
uniform float grain_amount = 0.0;
uniform float strata_amount = 0.0;           // horizontal banding (rock)

uniform float bump_fine = 0.3;
uniform float bump_cell = 0.0;
uniform float cell_bump_scale = 0.4;
uniform float relief = 0.01;                 // physical relief depth (m)

uniform float rough_base = 0.85;
uniform float rough_var = 0.1;
uniform float metal_base = 0.0;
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

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec3 srgb_to_linear(vec3 c) {
	return mix(pow((c + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), c * (1.0 / 12.92), lessThan(c, vec3(0.04045)));
}

// x = height 0..1, y = surface mask (1 = face of the block, 0 = joint), z = cell random
vec3 pat(vec2 p, float fade) {
	if (pattern == 0 || fade <= 0.001) {
		return vec3(0.5, 1.0, 0.5);
	}
	if (pattern == 3) {
		float s = sin(p.x * 6.2831853 / cell.x);
		return vec3(mix(0.5, 0.5 + 0.5 * s, fade), 1.0, 0.5);
	}
	if (pattern == 4) {
		vec2 q = p / cell;
		float a = sin(q.x * 6.2831853) * sin(q.y * 6.2831853);
		return vec3(mix(0.5, 0.5 + 0.5 * a, fade), 1.0, 0.5);
	}
	if (pattern == 5) {
		float w = texture(noise_fbm, p * 0.04).r;
		float s = sin((p.x * 0.7 + p.y * 0.25 + w * 6.0) * 6.2831853 / cell.x);
		return vec3(mix(0.5, 0.5 + 0.5 * s * s * sign(s), fade), 1.0, 0.5);
	}
	vec2 q = p / cell;
	float row = floor(q.y);
	q.x += (pattern == 2) ? hash12(vec2(row, 7.0)) * 3.0 : stagger * mod(row, 2.0);
	vec2 id = vec2(floor(q.x), row);
	vec2 f = fract(q);
	vec2 dm = min(f, 1.0 - f) * cell;
	float d = min(dm.x, dm.y);
	float m = smoothstep(joint, joint * 1.8 + 0.003, d);
	float bevel = smoothstep(joint * 1.8, joint * 5.0 + 0.01, d);
	float h = m * (0.55 + 0.45 * bevel);
	return vec3(mix(0.5, h, fade), mix(1.0, m, fade), hash12(id));
}

float height(vec2 p, float fade) {
	float h = pat(p, fade).x * pattern_depth;
	h += (texture(noise_fine, p * speck_scale).r - 0.5) * bump_fine;
	h += (texture(noise_fine, p * speck_scale * 0.21 + 0.53).r - 0.5) * bump_fine * 0.8;
	if (bump_cell > 0.0) {
		h += (texture(noise_cell, p * cell_bump_scale).r - 0.5) * bump_cell;
	}
	return h;
}

// Full surface sample for one triplanar projection.
void surf(vec2 p, float fade, float vert, out vec3 alb, out float rough, out float stain, out float jm) {
	vec3 pt = pat(p, fade);
	float g = texture(noise_fbm, p * grime_scale).r;
	float sp = texture(noise_fine, p * speck_scale).r;
	float sp2 = texture(noise_fine, p * speck_scale * 0.21 + 0.53).r;   // mid-scale clods / mottling
	float sf = mix(texture(noise_cell, p * stain_scale).r, texture(noise_fbm, p * stain_scale * 2.3 + 0.37).r, 0.5);
	float gm = 1.0 - grime_amount * smoothstep(0.3, 0.75, 1.0 - g);
	alb = vec3(gm);
	alb *= 1.0 + (pt.z - 0.5) * tile_var * 2.0;
	alb *= 1.0 + (sp - 0.5) * speck_amount * 2.0;
	alb *= 1.0 + (sp2 - 0.5) * speck_amount * 1.6;
	alb *= 1.0 + (pt.x - 0.5) * pattern_shade * 2.0;
	if (grain_amount > 0.0) {
		float gr = texture(noise_fbm, p * grain_scale).r;
		alb *= 1.0 + (gr - 0.5) * grain_amount * 2.0;
	}
	if (streak_amount > 0.0 && vert > 0.5) {
		float st = texture(noise_fbm, vec2(p.x * 0.55, p.y * 0.05)).r;
		alb *= 1.0 - streak_amount * smoothstep(0.45, 0.8, st) * 0.45;
	}
	if (strata_amount > 0.0 && vert > 0.3) {
		float band = texture(noise_fbm, vec2(p.x * 0.03, p.y * 0.9)).r;
		alb *= 1.0 + (band - 0.5) * strata_amount * 2.0;
	}
	// joints: darker, optionally a mortar colour (mixed in later in linear space)
	jm = 1.0 - pt.y;
	alb *= 1.0 - jm * 0.25;
	stain = smoothstep(stain_cover - stain_soft * 0.5, stain_cover + stain_soft, sf + (sp2 - 0.5) * 0.12);
	stain *= stain_amount * (0.8 + 0.4 * sp);
	rough = rough_base + (sp - 0.5) * rough_var * 2.0 + jm * 0.08;
	// encode the joint mask in the sign-free range of stain by returning it via alb alpha-free trick
	rough = clamp(rough, 0.04, 1.0);
	alb = max(alb, vec3(0.0));
}

void fragment() {
	vec3 base = (OUTPUT_IS_SRGB ? COLOR.rgb : srgb_to_linear(COLOR.rgb)) * tint.rgb;
	if (detail_on < 0.5) {
		ALBEDO = base * mix(1.0, 0.65, wetness);
		ROUGHNESS = mix(rough_base, 0.2, wetness);
		METALLIC = metal_base;
	} else {
		vec3 n = normalize(v_nrm);
		vec3 w = pow(abs(n), vec3(4.0));
		w /= (w.x + w.y + w.z);
		float fw = max(length(fwidth(v_pos)), 1e-5);
		float fade = 1.0 - smoothstep(min(cell.x, cell.y) * 0.12, min(cell.x, cell.y) * 0.45, fw);
		if (pattern == 3) {
			fade = 1.0 - smoothstep(cell.x * 0.08, cell.x * 0.3, fw);
		}
		float eps = clamp(fw * 0.75, 0.002, 0.08);
		float vert = 1.0 - abs(n.y);
		vec3 alb = vec3(0.0);
		float rough = 0.0;
		float stain = 0.0;
		float joint_m = 0.0;
		vec3 pert = vec3(0.0);
		// three projections: X faces use (z, y), Y faces (x, z), Z faces (x, y)
		for (int i = 0; i < 3; i++) {
			float wi = (i == 0) ? w.x : ((i == 1) ? w.y : w.z);
			if (wi < 0.01) {
				continue;
			}
			vec2 p;
			vec3 U;
			vec3 V;
			if (i == 0) {
				p = v_pos.zy; U = vec3(0.0, 0.0, 1.0); V = vec3(0.0, 1.0, 0.0);
			} else if (i == 1) {
				p = v_pos.xz; U = vec3(1.0, 0.0, 0.0); V = vec3(0.0, 0.0, 1.0);
			} else {
				p = v_pos.xy; U = vec3(1.0, 0.0, 0.0); V = vec3(0.0, 1.0, 0.0);
			}
			vec3 a;
			float r;
			float s;
			float jm;
			surf(p, fade, vert, a, r, s, jm);
			// Sample the raw finish as a relative reflectance mask, so
			// the material's tint still comes from the district palette.
			vec3 grit = texture(finish, p * (mineral ? 0.16 : 0.39)).rgb;
			vec3 mask = grit * (mineral ? 1.98 : 1.16);
			a *= clamp(mask * mask, vec3(0.1), vec3(1.75));
			r += (mask.g - 1.0) * 0.27;
			alb += a * wi;
			rough += r * wi;
			stain += s * wi;
			joint_m += jm * wi;
			float h0 = height(p, fade);
			float hu = height(p + vec2(eps, 0.0), fade);
			float hv = height(p + vec2(0.0, eps), fade);
			vec2 grad = vec2(hu - h0, hv - h0) / eps * relief;
			pert += (U * grad.x + V * grad.y) * wi;
		}
		vec3 nn = normalize(n - pert);
		vec3 col = base * alb;
		if (joint_color.a > 0.0) {
			col = mix(col, joint_color.rgb * alb, joint_m * joint_color.a);
		}
		vec3 stain_lin = stain_color.rgb;
		col = mix(col, stain_lin * (0.75 + 0.5 * alb), stain);
		float metal = metal_base * (1.0 - stain);
		rough = mix(rough, max(rough, 0.85), stain);
		// rain: darker, glossy; flat ground pools more than walls
		// Water collects in irregular basins. Keep the aggregate
		// visible on raised, dry patches between puddles.
		float basin = texture(noise_fbm, v_pos.xz * 0.068).r;
		float pool = smoothstep(0.62, 0.7, basin + wetness * 0.26 - joint_m * 0.2);
		float wet = wetness * (0.48 + 0.52 * pool * w.y);
		if (mineral && n.y > 0.95) {
			float film = pool * mix(0.36, 1.0, wetness);
			rough = mix(rough, 0.09, film);
			nn = normalize(mix(nn, n, film));
			col *= 1.0 - 0.42 * film;
		}
		col *= mix(1.0, 0.62, wet);
		rough = mix(rough, 0.12, wet * (1.0 - joint_m * 0.5));
		ALBEDO = col;
		ROUGHNESS = rough;
		METALLIC = metal;
		vec3 nw = local_space ? normalize(mat3(MODEL_MATRIX) * nn) : nn;
		NORMAL = normalize(mat3(VIEW_MATRIX) * nw);
	}
}
