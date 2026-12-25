shader_type spatial;
render_mode cull_back;
// One surface per hub NPC. The merged mesh (tools/bake_npc_pilots.gd) keeps
// the colour, roughness, metal, cloth texture and dye slot of every part of
// the assembled pilot on its vertices, so a whole figure is a single draw and
// the wardrobe colours are per-instance values.
//   COLOR.rgb   authored colour, sRGB (a neutral white on textured cloth)
//   CUSTOM0.r   dye slot + 32 * piece (1 hair, 2 headset), in 1/255 steps
//   CUSTOM0.g   texture layer (0 none), in 1/255 steps
//   CUSTOM0.b/a roughness / metallic
uniform sampler2D cotton : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D fleece : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D twill : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D leather : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D plate : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D complexion : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D iris : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D strands : source_color, filter_linear_mipmap_anisotropic, repeat_enable;

instance uniform vec3 coat : source_color = vec3(0.85, 0.39, 0.13);
instance uniform vec3 trousers : source_color = vec3(0.21, 0.235, 0.28);
instance uniform vec3 skin : source_color = vec3(0.81, 0.58, 0.42);
instance uniform vec3 hair : source_color = vec3(0.23, 0.13, 0.1);
instance uniform vec3 accent : source_color = vec3(0.85, 0.39, 0.13);
instance uniform vec4 visor : source_color = vec4(0.34, 0.87, 0.95, 1.0);
// x: hair on, y: headset on
instance uniform vec2 pieces = vec2(1.0, 1.0);

varying flat vec4 v_info;  // layer, roughness, metallic, glow
varying vec3 v_tint;

vec3 lin(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}

void vertex() {
	int code = int(CUSTOM0.r * 255.0 + 0.5);
	int piece = code / 32;
	int dye = code - piece * 32;
	vec3 col = lin(COLOR.rgb);
	float glow = 0.0;
	if (dye == 1) { col *= coat; }
	else if (dye == 2) { col *= skin; }
	else if (dye == 3) { col *= hair * 0.45; }          // brows
	else if (dye == 4) { col *= hair * 0.68; }          // roots, lashes
	else if (dye == 5) { col *= hair * 1.1; }           // locks
	else if (dye == 6) { col *= skin * vec3(0.24, 0.1, 0.1); } // lip seam
	else if (dye == 7) { col *= trousers; }
	else if (dye == 8) { col *= accent; }
	else if (dye == 9) { col = visor.rgb; glow = visor.a; }
	v_tint = col;
	v_info = vec4(float(int(CUSTOM0.g * 255.0 + 0.5)), CUSTOM0.b, CUSTOM0.a, glow);
	if ((piece == 1 && pieces.x < 0.5) || (piece == 2 && pieces.y < 0.5)) {
		// The option is off: fold these triangles away.
		VERTEX = vec3(0.0, 1.0, 0.0);
	}
}

void fragment() {
	vec2 dx = dFdx(UV);
	vec2 dy = dFdy(UV);
	vec3 col = v_tint;
	int layer = int(v_info.x + 0.5);
	// The cloth textures were painted in the pilot's own colours. Divide by
	// each one's average so only its weave, wear and shading remain.
	if (layer == 1) { col *= textureGrad(cotton, UV, dx, dy).rgb / vec3(0.701, 0.130, 0.0160); }
	else if (layer == 2) { col *= textureGrad(fleece, UV, dx, dy).rgb / vec3(0.783, 0.133, 0.0123); }
	else if (layer == 3) { col *= textureGrad(twill, UV, dx, dy).rgb / vec3(0.0356, 0.0452, 0.0648); }
	else if (layer == 4) { col *= textureGrad(leather, UV, dx, dy).rgb; }
	else if (layer == 5) { col *= textureGrad(plate, UV, dx, dy).rgb; }
	else if (layer == 6) { col *= textureGrad(complexion, UV, dx, dy).rgb / vec3(0.624, 0.292, 0.150); }
	else if (layer == 7) { col *= textureGrad(iris, UV, dx, dy).rgb; }
	else if (layer == 8) { col *= textureGrad(strands, UV, dx, dy).rgb / vec3(0.0423, 0.0144, 0.0097); }
	ALBEDO = clamp(col, vec3(0.0), vec3(1.0));
	ROUGHNESS = v_info.y;
	METALLIC = v_info.z;
	EMISSION = v_tint * v_info.w * 1.6;
}
