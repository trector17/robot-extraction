class_name SignKit
extends RefCounted
## One way to put text on a sign board so it always reads right:
##  - the text faces the same way as the board's front (never mirrored,
##    never a billboard that swings away from its board),
##  - the font shrinks until the text fits inside the board (with a margin),
##  - single-sided, so it can't show through backwards from behind.
## Every sign built with on_board() carries meta "sign_board" (Vector2 board
## size in metres) so tests/sign_test.gd can check fit and facing.

const MARGIN := 0.86   # text may use this share of the board's width/height
const LIFT := 0.03     # metres in front of the board face (no z-fighting)


## Rendered size of a Label3D's text in metres (before node scale).
static func text_size(l: Label3D) -> Vector2:
	var font: Font = l.font if l.font else ThemeDB.fallback_font
	var w := l.width if l.autowrap_mode != TextServer.AUTOWRAP_OFF else -1.0
	var dim := font.get_multiline_string_size(l.text, l.horizontal_alignment, w, l.font_size, -1,
		TextServer.BREAK_MANDATORY | (TextServer.BREAK_WORD_BOUND if w > 0 else 0))
	var lines := l.text.count("\n") + 1
	dim.y += l.line_spacing * maxf(0, lines - 1)
	return Vector2(dim.x, dim.y) * l.pixel_size


## Largest font size <= size whose text fits max_w x max_h metres.
static func fit_size(text: String, max_w: float, max_h: float, size: int, pixel: float, font: Font = null) -> int:
	var f: Font = font if font else ThemeDB.fallback_font
	var s := size
	while s > 8:
		var dim := f.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, s)
		if dim.x * pixel <= max_w and dim.y * pixel <= max_h:
			break
		s -= 2
	return s


## Puts text on the front face of a board.
## board: transform of the board's centre in parent space; its +Z is the
##   direction the readable face looks toward.
## size: board face width x height (metres); depth: board thickness.
## opts: font_size (max), pixel, color, outline, outline_color, back (also
##   letter the back face, readable from behind), name.
static func on_board(parent: Node3D, board: Transform3D, size: Vector2, depth: float, text: String, opts: Dictionary = {}) -> Label3D:
	var l := _make(board, size, depth, text, opts)
	l.name = String(opts.get("name", "SignText"))
	parent.add_child(l)
	if bool(opts.get("back", false)):
		var b := _make(board * Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO), size, depth, text, opts)
		b.name = l.name + "Back"
		parent.add_child(b)
	return l


static func _make(board: Transform3D, size: Vector2, depth: float, text: String, opts: Dictionary) -> Label3D:
	var l := Label3D.new()
	l.text = text
	var pixel := float(opts.get("pixel", 0.01))
	l.pixel_size = pixel
	l.font_size = fit_size(text, size.x * MARGIN, size.y * MARGIN, int(opts.get("font_size", 64)), pixel)
	var ol := int(opts.get("outline", 10))
	l.outline_size = mini(ol, maxi(2, l.font_size / 6))
	l.modulate = opts.get("color", Color(1, 1, 1))
	l.outline_modulate = opts.get("outline_color", Color(0, 0, 0))
	l.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	l.double_sided = false
	l.transform = board.orthonormalized() * Transform3D(Basis(), Vector3(0, 0, depth * 0.5 + LIFT))
	l.set_meta("sign_board", size)
	return l
