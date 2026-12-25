// Dirt track, cheap version (Medium). See the include.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx;

#define LEAN
#include "dirt_road.gdshaderinc"
