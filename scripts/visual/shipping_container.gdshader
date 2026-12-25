// Shipping containers (scripts/deploy/shipping_containers.gd). One bake per
// length, ten liveries, any amount of rust: the paint is put on here instead
// of being baked, so every box in a yard is its own and still shares a batch.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D base_map : source_color, filter_linear_mipmap_anisotropic, repeat_disable;     // rust or bare part; a = paintable
uniform sampler2D fields_map : hint_default_black, filter_linear_mipmap_anisotropic, repeat_disable; // r rust, g chips, b dirt
uniform sampler2D orm_map : hint_default_white, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2DArray liveries : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 paints[10] : source_color;
uniform float wetness = 0.0;
// livery, rust 0..1, wear 0..1, fade 0..1. A lone MeshInstance3D has no
// instance data and sets `single` instead.
uniform vec4 single = vec4(-1.0);

varying flat vec4 look;

void vertex() {
	look = single.x < 0.0 ? INSTANCE_CUSTOM : single;
}

void fragment() {
	vec4 base = texture(base_map, UV);
	vec3 field = texture(fields_map, UV).rgb;
	vec3 orm = texture(orm_map, UV).rgb;
	int livery = clamp(int(look.x + 0.5), 0, 9);
	vec4 ink = texture(liveries, vec3(UV2, float(livery)));

	float at = 1.04 - 0.74 * look.y;
	float r = field.r * 1.5;
	float rusted = smoothstep(at, at + 0.05, r);
	float halo = smoothstep(at - 0.17, at + 0.03, r);
	float c = field.g * 1.35;
	float edge = 1.14 - 0.5 * look.z;
	float chip = smoothstep(edge, edge + 0.05, c);
	// Lettering is one thin coat over the paint and goes first.
	float letters = ink.a * (1.0 - smoothstep(edge - 0.16, edge - 0.09, c)) * (1.0 - 0.18 * look.w);

	vec3 coat = paints[livery] * COLOR.rgb;
	vec3 pale = coat * 0.80 + vec3(0.075);
	coat = mix(coat, pale, look.w);
	coat = mix(coat, ink.rgb * COLOR.rgb * 0.86, letters);
	coat = mix(coat, coat * 0.42 + vec3(0.085, 0.030, 0.010), halo * 0.6);
	coat = mix(coat, vec3(0.15, 0.14, 0.13), chip);
	coat = mix(coat, base.rgb, rusted);
	vec3 col = mix(base.rgb, coat, base.a);
	float dirt = clamp(0.05 + field.b * (0.55 + 0.5 * look.z), 0.0, 0.85);
	col = mix(col, vec3(0.115, 0.088, 0.062), dirt);

	float bare = chip * (1.0 - rusted);
	float rough = mix(mix(0.47 + 0.12 * look.w, 0.5, bare), 0.93, rusted);
	rough = mix(mix(orm.g, rough, base.a), 0.95, dirt);
	float metal = mix(orm.b, bare * 0.7, base.a) * (1.0 - dirt);
	float wet = wetness * (1.0 - metal);
	ALBEDO = col * mix(1.0, 0.68, wet);
	AO = orm.r;
	AO_LIGHT_AFFECT = 0.35;
	ROUGHNESS = mix(rough, 0.22, wetness * 0.7);
	METALLIC = metal;
	NORMAL_MAP = texture(normal_map, UV).rgb;
}
