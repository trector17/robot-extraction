extends Control
## Front door to the two existing economies. Profile files remain separate.
const DISPLAY := preload("res://art/barlow/BarlowCondensed-Black.ttf")
const SEMIBOLD := preload("res://art/barlow/BarlowCondensed-SemiBold.ttf")
const GOLD := Color("ffad37")
const PAPER := Color("f5f2e6")
const INK := Color("0c1316")
const CHOICES := ["CAREER", "FREE PLAY", "SETTINGS", "QUIT"]
const NOTES := [
	"Start with 750 credits. Build a bot, salvage parts and\nreach a live exit before the link goes dark.",
	"Experiment with a funded workshop and open maps.\nFree Play has its own pilot and stash.",
	"Adjust graphics, audio, controls and accessibility.",
	"Close Scrapline."
]

var choices: Array[Button] = []
var note: Label
var console := Control.new()
var loading := false


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var art := TextureRect.new()
	art.texture = preload("res://art/rustfield.png")
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	add_child(art)
	art.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var shade := TextureRect.new()
	var fade := GradientTexture2D.new()
	fade.gradient = Gradient.new()
	fade.gradient.offsets = PackedFloat32Array([0, 0.26, 0.65])
	fade.gradient.colors = PackedColorArray([Color("061016aa"), Color("06101688"), Color("06101600")])
	shade.texture = fade
	add_child(shade)
	shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(console)
	resized.connect(_layout)
	_layout()
	for i in 3:
		var bar := Polygon2D.new()
		bar.position = Vector2(9 + i * 17, 26)
		bar.polygon = PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(0, 21), Vector2(-10, 21)])
		bar.color = GOLD
		console.add_child(bar)
	_text("F O U N D R Y     /     0 1", Vector2(62, 22), 20, GOLD)
	_text("SCRAPLINE", Vector2(-6, 17), 151, PAPER, DISPLAY)
	if PartModels.enabled:   # the separate model test build (scrapline/glb_parts): easy to tell from the normal game
		_text("MODELS TEST  -  ChatGPT part models ON", Vector2(0, 184), 22, Color("ff6f4d"))
		DisplayServer.window_set_title(String(ProjectSettings.get_setting("application/config/name", "Scrapline")) + " - MODELS TEST")
	note = _text("", Vector2(0, 536), 23, Color("dadeda"))
	for i in CHOICES.size():
		var b := Button.new()
		b.name = CHOICES[i].to_pascal_case()
		b.text = CHOICES[i]
		b.position = Vector2(0, 230 + i * 69)
		b.size = Vector2(362, 59)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_override("font", SEMIBOLD)
		b.add_theme_font_size_override("font_size", 27)
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		b.mouse_entered.connect(b.grab_focus)
		b.focus_entered.connect(_select.bind(i))
		b.pressed.connect(_choose.bind(i))
		console.add_child(b)
		choices.append(b)
	choices[int(SaveProfile.from_command_line() and not SaveProfile.is_real())].grab_focus()


func _layout() -> void:
	var k := minf(size.y / 900.0, size.x / 1450.0)
	console.position = Vector2(size.x * 0.074, (size.y - 630 * k) * 0.5)
	console.scale = Vector2.ONE * k


func _text(value: String, at: Vector2, pixels: int, color: Color, font: Font = SEMIBOLD) -> Label:
	var l := Label.new()
	l.text = value
	l.position = at
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", pixels)
	l.add_theme_color_override("font_color", color)
	console.add_child(l)
	return l


func _select(index: int) -> void:
	if loading:
		return
	SoundKit.ui("hover")
	note.text = NOTES[index]
	for i in choices.size():
		var active := i == index
		var b := choices[i]
		var box := StyleBoxFlat.new()
		box.bg_color = GOLD if active else Color("10181cbd")
		box.content_margin_left = 20
		box.border_width_left = 4
		box.border_color = PAPER if active else Color("596161")
		for state in ["normal", "hover", "pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(state, box)
		for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
			b.add_theme_color_override(key, INK if active else PAPER)


func _choose(i: int) -> void:
	if loading or PauseMenu.is_open:
		return
	SoundKit.ui("confirm")
	match i:
		2:
			PauseMenu.open_settings()
			PauseMenu.closed.connect(choices[i].grab_focus, CONNECT_ONE_SHOT)
		3:
			get_tree().quit()
		_:
			loading = true
			note.text = "CONNECTING TO PILOT BAY..."
			await get_tree().process_frame
			await get_tree().process_frame
			SaveProfile.switch_to(SaveProfile.REAL if i == 0 else SaveProfile.PLAYTEST)
			get_tree().change_scene_to_file("res://scenes/main.tscn")
