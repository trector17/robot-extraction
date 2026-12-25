// Hand-modelled raid props (scripts/deploy/world_props.gd). One baked texture
// set per model. The instance colour recolours only the paint (albedo alpha),
// so rust, rubber, glass and lettering keep their own colours.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D orm_map : hint_default_white, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float wetness = 0.0;

void fragment() {
	vec4 tex = texture(albedo_map, UV);
	vec3 orm = texture(orm_map, UV).rgb;
	vec3 base = tex.rgb * mix(vec3(1.0), COLOR.rgb, tex.a);
	float wet = wetness * (1.0 - orm.b);
	ALBEDO = base * mix(1.0, 0.68, wet);
	AO = orm.r;
	AO_LIGHT_AFFECT = 0.35;
	ROUGHNESS = mix(orm.g, 0.22, wetness * 0.7);
	METALLIC = orm.b;
	NORMAL_MAP = texture(normal_map, UV).rgb;
}
