shader_type spatial;
render_mode cull_back;
// Animated tread belt for the GLB part models (see PartModels._make_belt).
// The whole belt of one side is a single mesh. Every vertex knows which shoe
// it belongs to (UV2.x); sliding the belt means moving each shoe to the rest
// pose of the shoe `offset` places further round the loop.

uniform vec3 shoe_pos[32];
uniform vec4 shoe_rot[32];   // quaternion xyzw of each shoe, relative to shoe 0
uniform int count = 28;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform bool use_tex = false;
uniform vec4 albedo_tint : source_color = vec4(0.55, 0.57, 0.6, 1.0);
instance uniform float offset = 0.0;

vec3 qrot(vec4 q, vec3 v) {
	return v + 2.0 * cross(q.xyz, cross(q.xyz, v) + q.w * v);
}

void vertex() {
	int k = int(UV2.x + 0.5);
	float o = offset - floor(offset / float(count)) * float(count);   // wrap into [0, count)
	int f = int(floor(o));
	float t = o - float(f);
	int a = (k + f) % count;
	int b = (a + 1) % count;
	vec4 qk = shoe_rot[k];
	vec3 local = qrot(vec4(-qk.xyz, qk.w), VERTEX - shoe_pos[k]);   // into the shoe's own frame
	vec4 qa = shoe_rot[a];
	vec4 qb = shoe_rot[b];
	if (dot(qa, qb) < 0.0) { qb = -qb; }
	vec4 qi = normalize(mix(qa, qb, t));
	vec3 pi = mix(shoe_pos[a], shoe_pos[b], t);
	VERTEX = qrot(qi, local) + pi;
	// normal: undo the shoe's rest rotation, apply the new one
	vec3 nl = qrot(vec4(-qk.xyz, qk.w), NORMAL);
	NORMAL = qrot(qi, nl);
}

void fragment() {
	vec3 c = albedo_tint.rgb;
	if (use_tex) {
		c *= texture(albedo_tex, UV * 2.0).rgb * 1.6;
	}
	ALBEDO = c;
	METALLIC = 0.58;
	ROUGHNESS = 0.34;
}
