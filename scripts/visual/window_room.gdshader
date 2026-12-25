// A window you can look into, on one flat pane. The fragment follows the view
// ray into a small box room (side walls, floor, ceiling light, back wall with
// shelves and pictures), so the view shifts as you walk past. No extra
// geometry, no lights, no texture reads: one draw call covers a whole street.
//
// Meant for a BoxMesh / QuadMesh pane whose +Z side faces out. Every pane
// (MultiMesh instance or node) gets its own room from its world position.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform float lit : hint_range(0.0, 1.0) = 0.68;      // share of rooms with the light on
uniform float warm : hint_range(0.0, 1.0) = 0.62;     // of those, share with warm light
uniform float energy = 0.95;
uniform vec4 glass : source_color = vec4(0.025, 0.035, 0.05, 1.0);

varying vec3 v_pos;            // metres from the pane's centre
varying vec3 v_ray;            // eye to point, in the pane's own turn
varying flat vec2 v_half;
varying flat vec4 v_id;

float h1(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

void vertex() {
	vec3 sc = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	mat3 turn = mat3(MODEL_MATRIX[0].xyz / sc.x, MODEL_MATRIX[1].xyz / sc.y, MODEL_MATRIX[2].xyz / sc.z);
	v_pos = VERTEX * sc;
	v_half = sc.xy * 0.5;
	vec3 eye = PROJECTION_MATRIX[2][3] == 0.0 ? -INV_VIEW_MATRIX[2].xyz * 100.0 : (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - CAMERA_POSITION_WORLD;
	v_ray = transpose(turn) * eye;
	vec2 seat = floor(MODEL_MATRIX[3].xz * 3.0) + floor(MODEL_MATRIX[3].y * 3.0) * vec2(17.0, 31.0);
	v_id = vec4(h1(seat), h1(seat + 7.7), h1(seat + 19.1), h1(seat + 41.3));
}

void fragment() {
	vec3 d = normalize(v_ray);
	d.z = min(d.z, -0.02);
	vec3 p = vec3(v_pos.xy, 0.0);
	// Room box around the pane: wider and taller than the opening.
	vec2 lo = vec2(-v_half.x - 0.35 - v_id.z * 0.5, -1.35);
	vec2 hi = vec2(v_half.x + 0.35 + v_id.w * 0.5, 1.05);
	float depth = 1.9 + v_id.y * 1.3;
	vec3 inv = 1.0 / d;
	float tz = -depth * inv.z;
	float tx = ((d.x > 0.0 ? hi.x : lo.x) - p.x) * inv.x;
	float ty = ((d.y > 0.0 ? hi.y : lo.y) - p.y) * inv.y;
	tx = abs(d.x) < 1e-4 ? 1e5 : tx;
	ty = abs(d.y) < 1e-4 ? 1e5 : ty;
	float t = min(tz, min(tx, ty));
	vec3 q = p + d * t;
	float px = max(length(fwidth(v_pos.xy)) * 1.5, 0.004);

	bool on = v_id.x < lit;
	bool is_warm = v_id.y < warm;
	vec3 lamp = is_warm ? vec3(1.0, 0.70, 0.40) : (v_id.y < warm + 0.2 ? vec3(0.55, 0.80, 1.0) : vec3(0.92, 0.94, 1.0));
	vec3 wall = mix(vec3(0.62, 0.55, 0.47), vec3(0.42, 0.50, 0.58), step(0.5, v_id.z)) * (0.75 + 0.4 * v_id.w);
	vec3 c;
	if (t == tz) {
		// Back wall: a shelf unit or framed screens, and a door frame's shadow.
		c = wall;
		float u = q.x - mix(lo.x, hi.x, 0.15 + 0.5 * v_id.w);
		if (v_id.z > 0.45) {
			vec2 s = vec2(u, q.y + 1.35);
			float in_unit = step(abs(s.x), 0.5) * step(s.y, 1.95);
			vec2 g = vec2(fract(s.x * 4.0), fract(s.y / 0.39));
			float item = step(0.12, g.x) * step(g.y, 0.35 + 0.5 * h1(floor(vec2(s.x * 4.0, s.y / 0.39)) + v_id.zw * 90.0));
			vec3 goods = 0.18 + 0.55 * vec3(h1(floor(s * vec2(4.0, 2.56)) + 3.0), h1(floor(s * vec2(4.0, 2.56)) + 9.0), h1(floor(s * vec2(4.0, 2.56)) + 5.0));
			c = mix(c, mix(vec3(0.07, 0.06, 0.055), goods, item * step(0.1, g.y)), in_unit);
		} else {
			float frame = step(abs(u), 0.44) * step(abs(q.y - 0.1), 0.29);
			float art = step(abs(u), 0.40) * step(abs(q.y - 0.1), 0.25);
			c = mix(c, vec3(0.05), frame);
			c = mix(c, 0.25 + 0.5 * vec3(v_id.w, v_id.x, 1.0 - v_id.w), art * (0.6 + 0.4 * step(0.0, u * 0.6 - q.y + 0.1)));
		}
		c *= 1.0 - 0.45 * smoothstep(0.35, 0.0, min(q.x - lo.x, hi.x - q.x));
	} else if (t == ty) {
		c = d.y < 0.0 ? vec3(0.17, 0.13, 0.10) : wall * 1.05;
	} else {
		c = wall * 0.72;
	}
	// Ceiling lamp: brightest near it, corners fall off.
	vec3 bulb = vec3(0.5 * (lo.x + hi.x), 1.0, -depth * 0.55);
	vec3 to = q - bulb;
	float shine = 0.16 + 1.15 / (1.0 + 1.6 * dot(to, to));
	if (d.y > 0.0 && t == ty) {
		vec2 plate = abs(q.xz - bulb.xz);
		c = mix(c, vec3(5.0), step(max(plate.x * 0.5, plate.y), 0.16));
	}
	vec3 room = c * lamp * shine;
	if (!on) {
		// Lights off: street light reaches the first half metre or so; one
		// room in four has a screen on.
		float screen = step(0.75, v_id.w) * (0.75 + 0.25 * sin(TIME * 2.1 + v_id.z * 40.0) * sin(TIME * 5.3));
		room = c * (vec3(0.035, 0.045, 0.07) * exp(q.z * 0.9) + vec3(0.10, 0.18, 0.34) * screen * shine);
	}

	// Drapes just behind the glass on some windows, a half-lowered blind on others.
	vec3 e = p + d * (-0.09 * inv.z);
	float cover = 0.0;
	vec3 cloth = vec3(0.0);
	if (v_id.w < 0.42) {
		float open = v_half.x * mix(0.38, 0.85, v_id.z);
		cover = smoothstep(open - px, open + px, abs(e.x));
		float fold = 0.62 + 0.38 * sin(e.x * 62.0 + sin(e.y * 3.0) * 0.6);
		cloth = mix(vec3(0.62, 0.44, 0.30), vec3(0.36, 0.42, 0.55), step(0.5, v_id.y)) * fold;
	} else if (v_id.w < 0.72) {
		float hem = mix(-0.25, 0.75, v_id.z) * v_half.y;
		cover = smoothstep(hem - px, hem + px, e.y);
		float slat = fract(e.y * 13.0);
		cloth = vec3(0.60, 0.58, 0.54) * mix(0.45, 1.0, smoothstep(0.0, 0.35, slat)) ;
	}
	room = mix(room, cloth * (on ? lamp * 0.42 : vec3(0.04, 0.045, 0.06)), cover);

	// The reveal shades the edge of the pane.
	vec2 edge = v_half - abs(v_pos.xy);
	room *= smoothstep(0.0, 0.10, min(edge.x, edge.y)) * 0.55 + 0.45;
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	EMISSION = room * energy * mix(0.35, 1.0, smoothstep(0.05, 0.55, facing));
	ALBEDO = glass.rgb;
	ROUGHNESS = 0.07;
	METALLIC = 0.0;
	SPECULAR = 0.75;
}
