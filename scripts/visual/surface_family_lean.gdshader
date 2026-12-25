// Material-family surface, cheap version (Medium). See the include.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#define LEAN
#include "surface_family.gdshaderinc"
