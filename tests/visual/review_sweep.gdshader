// A matte studio sweep or a weathered service floor with recessed seams.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec4 wall_color : source_color;
uniform vec4 floor_color : source_color;
uniform sampler2D wear : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool detail;
uniform bool industrial;
uniform bool hub;

varying vec3 point;

void vertex() {
	point = VERTEX;
}

void fragment() {
	vec2 p = point.xz;
	float back = smoothstep(0.8, 2.35, -point.z);
	float glow = exp(-1.35 * dot(point.xy - vec2(0.04, 0.47), point.xy - vec2(0.04, 0.47)));
	float grain = detail ? texture(wear, p * 1.55).g - (hub ? 0.84 : 0.5) : 0.0;
	vec3 surface = floor_color.rgb * (1.0 + grain * (industrial ? 1.5 : 0.55));
	float rough = hub ? 0.42 : 0.73;
	if (industrial) {
		vec2 tile = abs(fract(p / vec2(1.15, 0.59) + 0.5) - 0.5);
		float seam = smoothstep(0.494, 0.5, max(tile.x, tile.y));
		float paint = 1.0 - smoothstep(0.005, 0.009, abs(abs(p.x) - 0.61));
		if (abs(p.x) > 0.624 && abs(p.x) < 0.68) {
			paint = step(0.55, fract((p.y - abs(p.x)) * 12.0));
		}
		paint *= smoothstep(-0.19, -0.08, grain) * smoothstep(-1.02, -0.99, p.y);
		surface = mix(surface, hub ? vec3(0.13, 0.25, 0.31) : vec3(0.47, 0.23, 0.046), paint);
		surface *= 1.0 - 0.84 * seam;
		rough += 0.23 * seam;
	}
	float edge = 1.0 - 0.65 * smoothstep(0.4, 1.7, length(p));
	ALBEDO = max(surface, vec3(0.0)) * (1.0 - back) * edge;
	ROUGHNESS = mix(clamp(rough + grain * 0.6, 0.24, 1.0), 1.0, back);
	METALLIC = hub ? 0.16 * (1.0 - back) : 0.0;
	SPECULAR = (1.0 - back) * 0.22;
	EMISSION = wall_color.rgb * (0.19 + 0.94 * glow) * back;
}
