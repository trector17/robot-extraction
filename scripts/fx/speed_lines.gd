class_name SpeedLines
extends CanvasLayer
## Screen-edge speed lines for the dash (and shoulder ram). One full-screen
## quad with a tiny procedural shader (no textures, no per-frame allocation),
## hidden - so it costs nothing - whenever the intensity is zero. The centre
## of the screen stays clear: the crosshair and the fight are never covered.
## PilotCamera drives it from its dash envelope.

const SHADER := """
shader_type canvas_item;
uniform float intensity = 0.0;
uniform float t = 0.0;
float hash(float n) { return fract(sin(n * 91.345) * 47453.5453); }
void fragment() {
	vec2 p = UV - 0.5;
	p.x *= SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;   // square units: 0.5 = top edge
	float r = length(p);
	float a = atan(p.y, p.x);
	// 90 spokes; each flickers a few times a second and has its own inner radius.
	float id = floor(a * 14.3);
	float h = hash(id + floor(t * 14.0) * 7.31);
	float inner = 0.3 + 0.22 * hash(id * 1.7);
	float spoke = smoothstep(0.55, 0.9, h);
	float across = abs(fract(a * 14.3) - 0.5);
	float width = mix(0.05, 0.2, hash(id * 3.1));
	float core = smoothstep(width, 0.0, across);
	float reach = smoothstep(inner, inner + 0.3, r);
	float edge = smoothstep(0.35, 0.8, r);
	float a_out = spoke * core * reach * 0.55 + edge * 0.16;
	COLOR = vec4(0.82, 0.93, 1.0, a_out * intensity);
}
"""

static var _shader: Shader = null

var _rect: ColorRect
var _mat: ShaderMaterial


func _init() -> void:
	layer = 4   # over the 3D view, under the HUD
	name = "SpeedLines"
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = _shader
	_rect = ColorRect.new()
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.material = _mat
	_rect.visible = false
	add_child(_rect)


## 0 hides it; 1 is the full dash look.
func set_intensity(v: float) -> void:
	var on := v > 0.01
	if _rect.visible != on:
		_rect.visible = on
	if on:
		_mat.set_shader_parameter("intensity", clampf(v, 0.0, 1.0))
		_mat.set_shader_parameter("t", Time.get_ticks_msec() / 1000.0)
