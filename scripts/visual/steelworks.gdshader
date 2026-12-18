shader_type sky;

// Distant steelworks below a moving cloud deck. Mirror alternate sectors
// to keep the horizon continuous, including where longitude wraps.
uniform sampler2D works : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D clouds : repeat_enable, filter_linear_mipmap;
uniform vec3 zenith : source_color;
uniform vec3 haze : source_color;
uniform vec3 earth : source_color;
uniform float storm;
uniform float exposure;

void sky() {
	vec3 ray = EYEDIR;
	float alt = ray.y;
	vec2 uv = vec2(1.0 - abs(fract((SKY_COORDS.x + 0.06) * 2.0) * 2.0 - 1.0),
		0.89 - 1.67 * alt);
	vec3 stacks = texture(works, uv).rgb;
	vec3 tint = mix(haze, zenith, smoothstep(0.0, 0.86, alt));
	vec2 drift = ray.xz * (0.27 / max(0.1, alt + 0.15)) + TIME * vec2(0.001, 0.00023);
	float veil = texture(clouds, drift).a;
	vec3 upper = tint * (0.95 + veil * 0.6);
	vec3 industrial = mix(stacks * 2.35, vec3(0.16 + storm * 0.45), 0.21 + storm * 0.29) * tint;
	vec3 result = mix(industrial, upper, smoothstep(0.31, 0.53, alt));
	if (LIGHT0_ENABLED) {
		float d = max(0.0, dot(ray, LIGHT0_DIRECTION));
		float glare = pow(d, 12.0) * 0.32 + pow(d, 350.0) * 1.3 + smoothstep(0.99985, 0.99996, d) * 5.0;
		result += LIGHT0_COLOR * LIGHT0_ENERGY * glare * (1.0 - storm) * smoothstep(0.03, 0.26, stacks.r);
	}
	COLOR = mix(earth, result, smoothstep(-0.12, 0.0, alt)) * exposure;
}
