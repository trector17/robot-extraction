extends Node
## Part look rule (Tyler, 2026-12-12): no two lootable parts of the same slot
## and rarity share a silhouette, and a Legendary or Mystic part never reuses
## a model that a lower-rarity part uses. Also builds every signature look
## (robot and preview) so a broken model fails here, not in a raid.
##
## Run headless:  godot --headless --path . res://tests/part_looks_test.tscn

var failures: int = 0
var checks: int = 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


## The silhouette key the game draws for a part (RobotBuilder dispatch).
static func silhouette(p: Dictionary) -> String:
	var slot := String(p.get("slot", ""))
	var look := String(p.get("look", ""))
	if look != "" and PartLooks.has(slot, look):
		return look
	match slot:
		"chassis":
			var st := String(p.get("style", "boxy"))
			return st if RobotStyles.has_torso(st) else "stock_hull"
		"legs": return String(p.get("type", "wheels"))
		"weapon": return String(p.get("model", "gun"))
		"head": return String(p.get("style", "visor"))
		"core": return "caged_orb"
		"chip": return "circuit_board"
	return "?"


func _run() -> void:
	print("== Part looks test ==")
	var lowest := {}   # slot/silhouette -> lowest tier using it
	var seen := {}     # slot/tier/silhouette -> part id
	var ids: Array = PartDB.parts.keys()
	ids.sort()
	for id in ids:
		var p: Dictionary = PartDB.parts[id]
		if bool(p.get("companion_only", false)):
			continue
		var slot := String(p.get("slot", ""))
		var sil := silhouette(p)
		var t := int(p.get("tier", 1))
		var k := "%s/%s" % [slot, sil]
		lowest[k] = mini(int(lowest.get(k, 9)), t)
		var key := "%s/%d/%s" % [slot, t, sil]
		check(not seen.has(key), "%s (%s %s) has its own look at its rarity%s" % [id, slot, sil,
			"" if not seen.has(key) else ", but shares it with " + String(seen[key])])
		seen[key] = id
		if String(p.get("look", "")) != "":
			check(PartLooks.has(slot, String(p["look"])), "%s look '%s' is drawn" % [id, p["look"]])
	for id in ids:
		var p: Dictionary = PartDB.parts[id]
		var t := int(p.get("tier", 1))
		if t < PartDB.TIER_LEGENDARY or bool(p.get("companion_only", false)):
			continue
		var k := "%s/%s" % [String(p["slot"]), silhouette(p)]
		check(int(lowest[k]) >= PartDB.TIER_LEGENDARY, "%s (%s) does not reuse a lower-rarity model (%s)" % [id, PartDB.TIER_NAMES[t], silhouette(p)])
	# Gameplay fields untouched: looks never replace type/model.
	for id in ids:
		var p: Dictionary = PartDB.parts[id]
		if String(p.get("look", "")) == "":
			continue
		match String(p["slot"]):
			"weapon": check(String(p.get("model", "")) != "" and not PartLooks.has("weapon", String(p["model"])), "%s keeps a gameplay model" % id)
			"legs": check(RobotBuilder.LEG_HEIGHTS.has(String(p.get("type", ""))), "%s keeps a gameplay leg type" % id)
	# Every look builds, both as a preview and fitted on a robot.
	var built := 0
	for id in ids:
		var p: Dictionary = PartDB.parts[id]
		if String(p.get("look", "")) == "":
			continue
		var holder := Node3D.new()
		add_child(holder)
		RobotBuilder.build_part_preview(holder, id, 0.9)
		var meshes := holder.find_children("*", "MeshInstance3D", true, false).size()
		check(meshes >= 6, "%s preview builds (%d meshes)" % [id, meshes])
		var slot := String(p["slot"])
		if slot in ["chassis", "legs", "weapon", "core"]:
			var root := Node3D.new()
			add_child(root)
			var lo := {"chassis": "light_frame", "legs": "scout_wheels", "weapon_r": "scrap_rifle", "core": "battery_core"}
			lo["weapon_r" if slot == "weapon" else slot] = id
			var info := RobotBuilder.build(root, lo, "enemy")
			check((info["slots"] as Dictionary).has("weapon_r" if slot == "weapon" else slot), "%s builds on a robot" % id)
			if slot == "weapon":
				var mz: Node3D = info["muzzles"]["weapon_r"]
				if String(p["look"]) == "vls_box":
					# Vertical launch box: missiles leave straight up out of an open
					# top hatch (robot_builder._weapon_muzzle, pinned exactly by
					# weapon_models_test), so the outlet is on the lid, not the nose.
					check(mz.position.y > 0.41, "%s muzzle sits on the launch hatches (%.2f)" % [id, mz.position.y])
				else:
					check(mz.position.z < -0.3, "%s muzzle sits forward (%.2f)" % [id, mz.position.z])
			root.queue_free()
		holder.queue_free()
		built += 1
	check(built >= 50, "signature looks built (%d)" % built)
	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
