extends Node
## HubChips._atlas: the cached-layout version must draw the same pixels as the original.
const SPOTS := 8
static func color_of(d: int) -> Color:
	return HubChips.color_of(d)
static func accent_of(d: int) -> Color:
	return HubChips.accent_of(d)

static func old_atlas(denom: int) -> Image:
	var base := color_of(denom)
	var acc := accent_of(denom)
	var inlay := Color(0.96, 0.94, 0.88)
	var ink := base.darkened(0.15) if denom != 1 else acc
	if denom == 1000:
		ink = Color(0.55, 0.38, 0.05)
	var s := 256
	var img := Image.create(s, s + 64, false, Image.FORMAT_RGBA8)
	var f := FastNoiseLite.new()
	f.noise_type = FastNoiseLite.TYPE_VALUE
	f.frequency = 0.5
	f.seed = denom
	var c0 := s / 2.0
	for y in s:
		for x in s:
			var dx := (x + 0.5 - c0) / c0
			var dy := (y + 0.5 - c0) / c0
			var r := sqrt(dx * dx + dy * dy)
			var a := fposmod(atan2(dy, dx), TAU)
			var spot := fposmod(a * SPOTS / TAU, 1.0)
			var c := base
			if r > 0.8 and spot > 0.36 and spot < 0.64:
				c = acc
			elif r > 0.67 and r < 0.71:
				# Ring of short dashes between the inlay and the rim.
				var dash := fposmod(a * SPOTS * 3.0 / TAU, 1.0)
				c = acc if dash < 0.5 else base
			elif r < 0.6:
				c = inlay
				if r > 0.555:
					c = base.darkened(0.2)
				elif r > 0.52:
					c = inlay.lerp(base, 0.25)
			# Slight rim darkening and clay mottling.
			var k := 1.0 - maxf(0.0, r - 0.9) * 0.6 + f.get_noise_2d(x, y) * 0.03
			img.set_pixel(x, y, Color(c.r * k, c.g * k, c.b * k, 1.0))
	var txt := str(denom)
	var h := minf(64.0, 128.0 / (txt.length() * 0.74))
	CasinoArt.draw_text(img, txt, Vector2(c0, c0), h, ink, 0.16)
	# Edge strip: inserts across the middle of the edge band.
	for y in 64:
		var v := (y + 0.5) / 64.0
		for x in s:
			var a := (x + 0.5) / s * TAU
			var spot := fposmod(a * SPOTS / TAU, 1.0)
			var c := base
			if v > 0.2 and v < 0.8 and spot > 0.36 and spot < 0.64:
				c = acc
			var k := 1.0 + f.get_noise_2d(x * 3.0, y * 3.0) * 0.03
			img.set_pixel(x, s + y, Color(c.r * k, c.g * k, c.b * k, 1.0))
	img.generate_mipmaps()
	return img



func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	var bad := 0
	for d in HubChips.DENOMS:
		var a: Image = old_atlas(d)
		var b: Image = HubChips.atlas_image(d)
		var ok := a.get_size() == b.get_size()
		if ok:
			var da := a.get_data()
			var db := b.get_data()
			# the new atlas has mipmaps; compare the base level bytes only
			var n := a.get_width() * a.get_height() * 4
			for i in n:
				if da[i] != db[i]:
					ok = false
					break
		print("chips atlas %d: %s" % [d, "same" if ok else "DIFFERENT"])
		if not ok:
			bad += 1
	get_tree().quit(bad)
