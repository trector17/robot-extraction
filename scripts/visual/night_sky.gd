class_name NightSky
extends RefCounted
## Procedural night-city sky for the hub: deep blue-violet gradient, a warm
## light-pollution band on the horizon, twinkling stars and a soft moon.
## Pure shader, no textures.

const SHADER := """
shader_type sky;

uniform vec3 top_color : source_color = vec3(0.01, 0.015, 0.045);
uniform vec3 horizon_color : source_color = vec3(0.09, 0.05, 0.13);
uniform vec3 glow_color : source_color = vec3(0.55, 0.22, 0.38);
uniform vec3 moon_dir = vec3(-0.45, 0.42, -0.78);
uniform float star_density = 0.0025;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float h = clamp(d.y, -1.0, 1.0);
	vec3 col = mix(horizon_color, top_color, smoothstep(0.0, 0.55, h));
	// City light pollution hugging the horizon.
	col += glow_color * exp(-max(h, 0.0) * 14.0) * 0.55;
	// Stars: hashed cells on the view sphere, fading toward the horizon glow.
	vec3 cell = floor(d * 220.0);
	float s = hash(cell);
	float star = step(1.0 - star_density, s);
	float tw = 0.6 + 0.4 * sin(TIME * (2.0 + s * 5.0) + s * 40.0);
	col += vec3(0.9, 0.92, 1.0) * star * tw * smoothstep(0.08, 0.35, h) * 1.6;
	// Moon disc with a halo.
	vec3 md = normalize(moon_dir);
	float m = dot(d, md);
	col += vec3(0.85, 0.88, 1.0) * smoothstep(0.9993, 0.9996, m) * 4.0;
	col += vec3(0.25, 0.28, 0.45) * pow(max(m, 0.0), 180.0) * 0.8;
	if (h < 0.0) {
		col = mix(horizon_color * 0.6, vec3(0.01), smoothstep(0.0, -0.3, h));
	}
	COLOR = col;
}
"""


static func make() -> Sky:
	var sh := Shader.new()
	sh.code = SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	var sky := Sky.new()
	sky.sky_material = mat
	# Godot 4.8 forces real-time skies to 256. Requesting a smaller map
	# produces a warning every time the bay loads and saves no memory.
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	sky.process_mode = Sky.PROCESS_MODE_REALTIME
	return sky
