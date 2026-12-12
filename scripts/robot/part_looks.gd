class_name PartLooks
extends RefCounted
## Signature part models. A part may set "look" in its data
## (data/builder/5x_looks_*.json) to get its own silhouette instead of the
## shared one for its gameplay type/model/style. Gameplay never reads "look":
## combat, AI, sfx and controls keep using "type" / "model" / "style".
##
## Rule (Tyler, 2026-12-12): no two parts of the same slot and rarity may
## share a silhouette, and a Legendary or Mystic part never reuses a
## lower-rarity model. tests/part_looks_test.gd enforces it.
##
## Each slot's looks live in scripts/robot/looks/<slot>_looks.gd with
##   const LOOKS: Array[String]
##   static func build(look, pv, ctx: Dictionary) -> float
## ctx carries what that slot needs (size, colours, tier, anim).

const DIR := "res://scripts/robot/looks/%s_looks.gd"

static var _mods := {}


static func _mod(slot: String) -> Variant:
	if not _mods.has(slot):
		var path := DIR % slot
		_mods[slot] = load(path) if ResourceLoader.exists(path) else null
	return _mods[slot]


static func has(slot: String, look: String) -> bool:
	if look == "":
		return false
	var m: Variant = _mod(slot)
	return m != null and (m.LOOKS as Array).has(look)


static func legs(pv: Node3D, look: String, csize: Vector3, leg_h: float, col: Color, tier: int, anim: RobotAnim) -> void:
	_mod("legs").build(look, pv, {"csize": csize, "leg_h": leg_h, "col": col, "tier": tier, "anim": anim})


static func torso(pv: Node3D, look: String, w: float, h: float, d: float, col: Color, eye: Color, tier: int) -> void:
	_mod("chassis").build(look, pv, {"w": w, "h": h, "d": d, "col": col, "eye": eye, "tier": tier})


## Returns the muzzle / striking-end z (forward is -Z), like RobotBuilder._build_weapon.
static func weapon(pv: Node3D, look: String, col: Color, anim: RobotAnim) -> float:
	return float(_mod("weapon").build(look, pv, {"col": col, "anim": anim}))


static func core(pv: Node3D, look: String, tier: int, col: Color, gc: Color, anim: RobotAnim) -> void:
	_mod("core").build(look, pv, {"col": col, "glow": gc, "tier": tier, "anim": anim})


static func chip(pv: Node3D, p: Dictionary, col: Color) -> void:
	_mod("chip").build(String(p.get("look", "")), pv, {"col": col, "tier": int(p.get("tier", 1)), "part": p})
