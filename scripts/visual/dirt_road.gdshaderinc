// A dirt track worn into whatever lies under it: no straight border anywhere.
// The ribbon mesh is wider than the track; the shader decides how far the dirt
// reaches at every point, so the edge wanders, breaks up into loose grit and
// spills over asphalt. Two wheel ruts and a stony crown run along it.
//
//   UV    metres across from the centre line, metres along
//   UV2   metres to the nearest end of the track (negative past it), half width
//   COLOR base colour
#ifdef LEAN
#define MAP_FILTER filter_linear_mipmap
#else
#define MAP_FILTER filter_linear_mipmap_anisotropic
#endif

uniform sampler2D col_map : source_color, MAP_FILTER, repeat_enable;
uniform sampler2D nrm_map : hint_default_white, MAP_FILTER, repeat_enable;
uniform sampler2D noise_fbm : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec2 tile = vec2(3.0);
uniform float gain = 1.47;
uniform float detail_on = 1.0;
uniform float wetness = 0.0;

varying vec3 v_pos;

void vertex() {
	v_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec3 srgb_to_linear(vec3 c) {
	return mix(pow((c + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), c * (1.0 / 12.92), lessThan(c, vec3(0.04045)));
}

void fragment() {
	vec3 base = OUTPUT_IS_SRGB ? COLOR.rgb : srgb_to_linear(COLOR.rgb);
	vec2 w = v_pos.xz;
	float slow = texture(noise_fbm, w * 0.012).r - 0.5;
	float mid = texture(noise_fbm, w * 0.047 + 0.31).r - 0.5;
	float fine = texture(noise_fbm, w * 0.21 + 0.67).r - 0.5;
	// How deep inside the dirt this point is, in metres.
	float reach = UV2.y + slow * 3.4 + mid * 2.6 + fine * 0.9;
	float inside = min(reach - abs(UV.x), UV2.x + 2.2 + slow * 3.0 + mid * 3.6 + fine * 1.3);
	float cover = smoothstep(-0.7, 1.1, inside);

	vec2 uv = vec2(w.x, -w.y) / tile;
	vec4 c = vec4(vec3(1.0 / gain), 0.0);
	vec4 m = vec4(0.5, 0.5, 1.0, 1.0);
	if (detail_on > 0.5) {
		const mat2 r = mat2(vec2(0.7547, 0.6561), vec2(-0.6561, 0.7547));
#ifdef LEAN
		// One copy or the other instead of a blend: half the reads.
		vec2 texel = vec2(textureSize(col_map, 0));
		vec2 gx = dFdx(uv) * texel;
		vec2 gy = dFdy(uv) * texel;
		float lod = 0.5 * log2(max(max(dot(gx, gx), dot(gy, gy)), 1e-8));
		if (mid > 0.0) {
			uv = r * uv * 0.83 + 0.37;
		}
		c = textureLod(col_map, uv, lod);
		m = textureLod(nrm_map, uv, lod);
#else
		vec2 q = r * uv * 0.83 + 0.37;
		float turn = smoothstep(-0.08, 0.08, mid);
		c = mix(texture(col_map, uv), texture(col_map, q), turn);
		m = mix(texture(nrm_map, uv), texture(nrm_map, q), turn);
#endif
	}
	// Thin dirt lies in the hollows first and grit stands up out of it.
	float grit = (dot(c.rgb, vec3(0.3333)) * gain - 1.0) * 0.8 + fine * 0.9;
	ALPHA = smoothstep(0.32, 0.68, cover + grit * (1.0 - abs(cover * 2.0 - 1.0)));

	// Wheel ruts wander with the driver and fade where the track fans out.
	float u = UV.x + mid * 0.9 + slow * 0.8;
	float r = abs(abs(u) - 1.05);
	float deep = smoothstep(-1.0, 2.5, UV2.x) * (0.55 + 0.9 * smoothstep(-0.25, 0.3, slow + mid));
	float rut = smoothstep(0.55, 0.16, r + fine * 0.25) * deep;
	float lip = smoothstep(0.24, 0.0, abs(r - 0.52 - fine * 0.2)) * deep;
	float tread = sin(UV.y * 21.0 + sign(u) * 1.7 + abs(u) * 7.0) * rut;
	float crown = smoothstep(0.75, 0.2, abs(u)) * deep;

	vec3 alb = c.rgb * gain * mix(base, vec3(1.0), c.a);
	alb *= 1.0 + slow * 0.22;
	alb *= 1.0 - 0.27 * rut - 0.05 * tread + 0.12 * lip + 0.07 * crown;
	alb = mix(alb, alb * vec3(1.18, 1.14, 1.06), smoothstep(1.4, -0.2, inside) * 0.7);   // dry, thin rim

	// Normal: grain, then the slopes of the ruts across the track.
	vec3 n = normalize(vec3((m.x * 2.0 - 1.0), 1.0, (m.y * 2.0 - 1.0)));
	vec3 px = dFdx(v_pos);
	vec3 py = dFdy(v_pos);
	vec2 ux = dFdx(UV);
	vec2 uy = dFdy(UV);
	float det = ux.x * uy.y - ux.y * uy.x;
	vec3 across = (px * uy.y - py * ux.y) * (abs(det) > 1e-12 ? sign(det) : 1.0);
	across = normalize(across + vec3(1e-6, 0.0, 0.0));
	float wall = smoothstep(0.62, 0.42, r) * smoothstep(0.10, 0.34, r) * deep;
	n += across * wall * sign(abs(u) - 1.05) * sign(u) * -0.34;
	n = normalize(n);
	float rough = 0.96 * m.b;
	if (wetness > 0.0) {
		float pool = smoothstep(0.35, 0.9, rut + wetness * 0.5 + mid * 0.6) * wetness;
		alb *= mix(1.0, 0.52, wetness * (0.5 + 0.5 * pool));
		rough = mix(rough, 0.12, pool);
		n = normalize(mix(n, vec3(0.0, 1.0, 0.0), pool * 0.8));
	}
	ALBEDO = alb * mix(0.72, 1.0, m.a);
	ROUGHNESS = clamp(rough, 0.05, 1.0);
	METALLIC = 0.0;
	SPECULAR = 0.25;
	NORMAL = normalize(mat3(VIEW_MATRIX) * n);
}
