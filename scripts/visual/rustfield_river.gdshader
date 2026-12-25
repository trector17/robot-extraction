// Rust River remains opaque. Two scrolling samples of the shared metal
// normal map break up sky reflections without a refraction or screen pass.
shader_type spatial;
render_mode cull_back, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

uniform sampler2D ripples : hint_normal, filter_linear_mipmap, repeat_enable;
varying vec2 world_xz;

void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec2 a = texture(ripples, world_xz * vec2(0.044, 0.18) - vec2(TIME * 0.009, TIME * 0.012)).rg * 2.0 - 1.0;
	vec2 b = texture(ripples, world_xz.yx * vec2(0.29, 0.09) + vec2(TIME * 0.016, -TIME * 0.02)).gr * 2.0 - 1.0;
	vec2 slope = (a + b * 0.49) * vec2(0.28, 0.54);
	float bank = smoothstep(0.55, 1.0, abs(COLOR.a * 2.0 - 1.0) + slope.y * 0.16);
	vec3 normal_ws = normalize(vec3(slope.x, 1.0, slope.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(normal_ws, 0.0)).xyz);
	ALBEDO = (OUTPUT_IS_SRGB ? COLOR.rgb : pow(COLOR.rgb, vec3(2.2))) * (0.86 + 0.32 * slope.y - 0.24 * bank);
	ROUGHNESS = clamp(0.41 + bank * 0.32 + a.x * 0.11, 0.29, 0.85);
	SPECULAR = mix(0.19, 0.065, bank);
}
