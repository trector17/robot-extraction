// The authored paint atlases use 4 x 4 cells, row zero at the top.
// Replace the binder only. The uncovered substrate and embedded dirt
// keep their original lighting, including the metallic and roughness maps.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D enamel : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 body_paint : source_color;
uniform vec4 trim_paint : source_color;
uniform int sheet;
uniform int primary_cell;
uniform float wear_phase;

// Measured median linear luminance in each original enamel cell. Dividing
// by these keeps the scratches and mottling when yellow becomes dark slate.
const float YARD[8] = float[8](0.112, 0.173, 0.257, 0.367, 0.140, 0.093, 0.089, 0.143);
const float SERVICE[4] = float[4](0.100, 0.280, 0.094, 0.212);

void fragment() {
	vec3 src = texture(enamel, UV).rgb;
	vec2 rm = texture(orm, UV).gb;
	float luminance = dot(src, vec3(0.2126, 0.7152, 0.0722));
	vec3 pigment = body_paint.rgb;
	float paint = 0.0;
	float reference = 1.0;
	if (sheet <= 2) {
		ivec2 tile = ivec2(floor(UV * 4.0));
		int cell = tile.y * 4 + tile.x;
		if (cell >= 0 && cell < (sheet == 1 ? 8 : 4)) {
			// Yard rows 0–1 and service row 0 are painted. Keep the
			// bottom rows (iron, rubber, glass, brass, decals) unchanged.
			bool pale = cell == (sheet == 1 ? 3 : 1);
			pigment = cell == primary_cell ? body_paint.rgb : trim_paint.rgb;
			if (pale) {
				pigment = mix(vec3(0.198, 0.168, 0.122), body_paint.rgb, 0.24);
			}
			if (sheet == 1) {
				reference = YARD[cell];
				// Oxidized streaks have a very rough, low-metal base.
				paint = smoothstep(0.040, 0.068, rm.y);
			} else {
				reference = SERVICE[cell];
				paint = smoothstep(0.005, 0.020, rm.y);
			}
		}
	} else if (sheet == 3) {
		// The freight box has markings printed directly over its blue
		// walls. Blue dominance excludes the cream ink, caution stripes,
		// oxide and neutral handles even when they share a UV island.
		paint = smoothstep(0.004, 0.038, src.b - src.r);
		reference = 0.069;
	} else if (sheet == 4 || sheet == 5) {
		// RF-17 body and heavily rubbed rolled edges.
		paint = smoothstep(0.003, 0.026, rm.y);
		reference = sheet == 4 ? 0.241 : 0.161;
		if (sheet == 5) { pigment *= 0.79; }
	} else if (sheet == 6) {
		// Stillage motor housing. Its intact surface is more metallic.
		paint = smoothstep(0.014, 0.067, src.g - src.r);
		reference = 0.113;
	} else if (sheet == 7) {
		// Faded tie-downs. No metal on the woven strap.
		paint = smoothstep(0.04, 0.21, src.r - src.g);
		pigment = trim_paint.rgb;
		reference = 0.185;
	}
	paint *= 1.0 - smoothstep(0.83, 0.91, rm.x);
	paint *= 1.0 - smoothstep(0.24, 0.46, rm.y);
	float lightness = clamp(luminance / reference, 0.15, 2.45);
	vec3 finish = pigment * lightness * wear_phase;
	ALBEDO = mix(src, finish, paint * 0.955);
	ROUGHNESS = rm.x;
	METALLIC = rm.y;
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
}
