class_name GridBag
extends RefCounted
## A grid inventory model (no UI). Items are rectangles of cells keyed by a
## string. Each placed item has a base footprint (w, h), a position (x, y)
## and a rotation flag (rot = true swaps w and h). Used for the robot's
## cargo bag mid-run and for the garage stash.
##
##   var bag := GridBag.new(6, 3)
##   bag.add("p_12", Vector2i(1, 2))          # auto-places, rotating if needed
##   bag.place("p_12", 0, 0, false)           # move it (false if blocked)
##   bag.layout_dict()                        # {key: [x, y, rot]} for saving

var width: int = 1
var height: int = 1
## key -> {"x", "y", "w", "h", "rot"}  (w, h = base footprint before rotation)
var items: Dictionary = {}
## Keys that could not be placed (bag overfilled by older saves or tests).
var overflow: Array = []


func _init(w: int = 1, h: int = 1) -> void:
	width = maxi(1, w)
	height = maxi(1, h)


static func dims(size: Vector2i, rot: bool) -> Vector2i:
	return Vector2i(size.y, size.x) if rot else size


func has(key: String) -> bool:
	return items.has(key)


func get_item(key: String) -> Dictionary:
	return items.get(key, {})


func rect_of(key: String) -> Rect2i:
	var it: Dictionary = items.get(key, {})
	if it.is_empty():
		return Rect2i()
	var d := dims(Vector2i(int(it["w"]), int(it["h"])), bool(it["rot"]))
	return Rect2i(int(it["x"]), int(it["y"]), d.x, d.y)


## Key of the item covering a cell, or "".
func key_at(cell: Vector2i) -> String:
	for k in items:
		if rect_of(String(k)).has_point(cell):
			return String(k)
	return ""


## True if a w x h rect (after rotation) at x, y is inside and free.
## `ignore` lets an item test a move onto its own old cells.
func can_place(size: Vector2i, x: int, y: int, rot: bool, ignore: String = "") -> bool:
	var d := dims(size, rot)
	if x < 0 or y < 0 or x + d.x > width or y + d.y > height:
		return false
	var r := Rect2i(x, y, d.x, d.y)
	for k in items:
		if String(k) != ignore and rect_of(String(k)).intersects(r):
			return false
	return true


## First free spot for a footprint, scanning rows top to bottom. Tries the
## given rotation first, then the other one. Returns {x, y, rot} or {}.
func find_spot(size: Vector2i, prefer_rot: bool = false, ignore: String = "") -> Dictionary:
	for rot in [prefer_rot, not prefer_rot]:
		if size.x == size.y and rot != prefer_rot:
			continue
		for y in height:
			for x in width:
				if can_place(size, x, y, rot, ignore):
					return {"x": x, "y": y, "rot": rot}
	return {}


func fits(size: Vector2i) -> bool:
	return not find_spot(size).is_empty()


## Puts (or moves) an item at an exact spot. Returns false if blocked.
func place(key: String, x: int, y: int, rot: bool, size: Vector2i = Vector2i.ZERO) -> bool:
	var s := size
	if s == Vector2i.ZERO:
		var it: Dictionary = items.get(key, {})
		if it.is_empty():
			return false
		s = Vector2i(int(it["w"]), int(it["h"]))
	if not can_place(s, x, y, rot, key):
		return false
	items[key] = {"x": x, "y": y, "w": s.x, "h": s.y, "rot": rot}
	overflow.erase(key)
	return true


## Auto-places a new item. Returns false (and lists it in overflow) if full.
func add(key: String, size: Vector2i, prefer_rot: bool = false) -> bool:
	var spot := find_spot(size, prefer_rot)
	if spot.is_empty():
		if not overflow.has(key):
			overflow.append(key)
		return false
	items[key] = {"x": int(spot["x"]), "y": int(spot["y"]), "w": size.x, "h": size.y, "rot": bool(spot["rot"])}
	return true


func remove(key: String) -> void:
	items.erase(key)
	overflow.erase(key)


func used_cells() -> int:
	var n := 0
	for k in items:
		var r := rect_of(String(k))
		n += r.size.x * r.size.y
	return n


func total_cells() -> int:
	return width * height


## {key: [x, y, rot]} for saving a layout.
func layout_dict() -> Dictionary:
	var out := {}
	for k in items:
		var it: Dictionary = items[k]
		out[k] = [int(it["x"]), int(it["y"]), bool(it["rot"])]
	return out


## Builds a bag from a list of {key, size: Vector2i} entries, keeping saved
## positions (`saved` = layout_dict()) where they still fit and auto-placing
## the rest in list order (biggest first for a tidy pack).
static func build(w: int, h: int, entries: Array, saved: Dictionary = {}) -> GridBag:
	var bag := GridBag.new(w, h)
	var pending: Array = []
	for e in entries:
		var key := String(e["key"])
		var size: Vector2i = e["size"]
		var s: Variant = saved.get(key)
		if s is Array and (s as Array).size() >= 3 and bag.place(key, int(s[0]), int(s[1]), bool(s[2]), size):
			continue
		pending.append(e)
	pending.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa: Vector2i = a["size"]
		var sb: Vector2i = b["size"]
		return sa.x * sa.y > sb.x * sb.y)
	for e in pending:
		bag.add(String(e["key"]), e["size"])
	return bag
