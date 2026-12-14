extends RefCounted
## C108 visual regression snapshots: pixel comparison of two renders.
## Used by tests/visual/snapshot_compare.gd (the CLI behind snapshot.sh) and
## tests/snapshot_diff_test.gd. Pure Image maths, so it runs headless.

## Panel layout of a diff image: baseline | current | heat map.
const PANELS := 3
const DIM := 0.35            # current frame brightness under the heat map
const BOX := Color(1.0, 0.2, 1.0)


## Compares two images. A pixel counts as changed when any colour channel
## differs by more than `tolerance` (0-255). Returns:
##   ok (bool, false if sizes differ), size, changed (pixel count),
##   changed_pct (0-100), mean_delta (0-255, over all pixels), max_delta,
##   bbox (Rect2i around the changed pixels, empty if none), diff (Image).
static func compare(baseline: Image, current: Image, tolerance: int = 16) -> Dictionary:
	var a := _rgb(baseline)
	var b := _rgb(current)
	if a.get_size() != b.get_size():
		return {"ok": false, "size": b.get_size(), "base_size": a.get_size(), "changed": a.get_width() * a.get_height(),
			"changed_pct": 100.0, "mean_delta": 255.0, "max_delta": 255, "bbox": Rect2i(), "diff": _size_mismatch(a, b)}
	var w := a.get_width()
	var h := a.get_height()
	var da := a.get_data()
	var db := b.get_data()
	var heat := PackedByteArray()
	heat.resize(da.size())
	var changed := 0
	var total := 0
	var max_d := 0
	var x0 := w
	var y0 := h
	var x1 := -1
	var y1 := -1
	var i := 0
	for y in h:
		for x in w:
			var d := maxi(absi(da[i] - db[i]), maxi(absi(da[i + 1] - db[i + 1]), absi(da[i + 2] - db[i + 2])))
			total += d
			if d > max_d:
				max_d = d
			if d > tolerance:
				changed += 1
				x0 = mini(x0, x)
				y0 = mini(y0, y)
				x1 = maxi(x1, x)
				y1 = maxi(y1, y)
				# Red for small changes, through orange to yellow for big ones.
				heat[i] = 255
				heat[i + 1] = clampi(60 + d, 60, 255)
				heat[i + 2] = 0
			else:
				var g := int((db[i] * 0.3 + db[i + 1] * 0.59 + db[i + 2] * 0.11) * DIM)
				heat[i] = g
				heat[i + 1] = g
				heat[i + 2] = g
			i += 3
	var n := w * h
	var bbox := Rect2i(x0, y0, x1 - x0 + 1, y1 - y0 + 1) if x1 >= 0 else Rect2i()
	var heat_img := Image.create_from_data(w, h, false, Image.FORMAT_RGB8, heat)
	return {"ok": true, "size": Vector2i(w, h), "changed": changed,
		"changed_pct": 100.0 * changed / maxf(1.0, n), "mean_delta": float(total) / maxf(1.0, n),
		"max_delta": max_d, "bbox": bbox, "diff": _panels(a, b, heat_img, bbox)}


## PASS when the share of changed pixels is at or under `threshold_pct`.
static func passes(result: Dictionary, threshold_pct: float) -> bool:
	return bool(result.get("ok", false)) and float(result.get("changed_pct", 100.0)) <= threshold_pct


static func _rgb(img: Image) -> Image:
	var c := img.duplicate() as Image
	if c.is_compressed():
		c.decompress()
	if c.get_format() != Image.FORMAT_RGB8:
		c.convert(Image.FORMAT_RGB8)
	return c


## baseline | current | heat map, with the changed area boxed on all three.
static func _panels(a: Image, b: Image, heat: Image, bbox: Rect2i) -> Image:
	var w := a.get_width()
	var h := a.get_height()
	var gap := 6
	var out := Image.create_empty(w * PANELS + gap * (PANELS - 1), h, false, Image.FORMAT_RGB8)
	out.fill(Color(0.08, 0.08, 0.09))
	var srcs := [a, b, heat]
	for p in PANELS:
		var ox := p * (w + gap)
		out.blit_rect(srcs[p], Rect2i(0, 0, w, h), Vector2i(ox, 0))
		if bbox.has_area():
			_box(out, Rect2i(bbox.position + Vector2i(ox, 0), bbox.size).grow(3), Rect2i(ox, 0, w, h))
	return out


static func _box(img: Image, r: Rect2i, clip: Rect2i) -> void:
	r = r.intersection(clip)
	if not r.has_area():
		return
	for t in 2:
		img.fill_rect(Rect2i(r.position.x, r.position.y + t, r.size.x, 1).intersection(clip), BOX)
		img.fill_rect(Rect2i(r.position.x, r.end.y - 1 - t, r.size.x, 1).intersection(clip), BOX)
		img.fill_rect(Rect2i(r.position.x + t, r.position.y, 1, r.size.y).intersection(clip), BOX)
		img.fill_rect(Rect2i(r.end.x - 1 - t, r.position.y, 1, r.size.y).intersection(clip), BOX)


## Different sizes: show both side by side on a red field.
static func _size_mismatch(a: Image, b: Image) -> Image:
	var out := Image.create_empty(a.get_width() + b.get_width() + 6, maxi(a.get_height(), b.get_height()), false, Image.FORMAT_RGB8)
	out.fill(Color(0.5, 0.05, 0.05))
	out.blit_rect(a, Rect2i(Vector2i.ZERO, a.get_size()), Vector2i.ZERO)
	out.blit_rect(b, Rect2i(Vector2i.ZERO, b.get_size()), Vector2i(a.get_width() + 6, 0))
	return out
