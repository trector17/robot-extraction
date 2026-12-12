extends Node
## Parts contact sheet: every lootable part of one slot. Columns are rarity
## tiers, rows are silhouettes (look / model / style / type; cores and chips
## without a look go by family), so a row reads one model across rarities.
## Needs a real renderer (see showcase.gd for the cloud command):
##   godot --path . --resolution 2400x2000 res://tests/visual/parts_sheet.tscn -- --slot=legs --out=/tmp/legs.png
##   --ids=a,b,c  close-up grid of just those parts (4 per row) instead
## Args: --slot=chassis|legs|head|weapon|core|chip  --out=/abs.png  --gap=1.1 (row spacing)

const CELL := 1.35
var args := {}

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv := a.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1]
	_run.call_deferred()

func _run() -> void:
	if args.has("ids"):
		await _closeups(String(args["ids"]).split(","))
		return
	var slot := String(args.get("slot", "weapon"))
	var by_tier := {}
	for id in PartDB.parts:
		var p: Dictionary = PartDB.parts[id]
		if String(p.get("slot", "")) != slot or bool(p.get("companion_only", false)):
			continue
		var t := int(p.get("tier", 1))
		if not by_tier.has(t):
			by_tier[t] = []
		by_tier[t].append(p)
	# Rows = base model (cores/chips share one model, so rows = family there).
	var row_of := func(p) -> String:
		if slot == "core" or slot == "chip":
			if String(p.get("look", "")) != "":
				return String(p["look"])
			var f := String(p.get("family", ""))
			return (String(PartDB.families.get(f, {}).get("name", f)) if f != "" else "No family")
		return String(p.get("look", p.get("model", p.get("style", p.get("type", "?")))))
	var grid := {}   # row -> tier -> [parts]
	var row_min := {}
	for t in by_tier:
		for p in by_tier[t]:
			var rk: String = row_of.call(p)
			if not grid.has(rk):
				grid[rk] = {}
				row_min[rk] = 9
			if not grid[rk].has(t):
				grid[rk][t] = []
			grid[rk][t].append(p)
			row_min[rk] = mini(row_min[rk], t)
	var rows: Array = grid.keys()
	rows.sort_custom(func(a, b): return row_min[a] < row_min[b] or (row_min[a] == row_min[b] and a < b))
	var sub := []
	for t in 6:
		var m := 1
		for rk in rows:
			m = maxi(m, (grid[rk].get(t, []) as Array).size())
		sub.append(m)
	var x := 2.2
	var max_r := 0
	var root := Node3D.new()
	add_child(root)
	var gap := float(args.get("gap", "1.1"))
	max_r = rows.size()
	for ri in rows.size():
		var ry := -ri * CELL * gap
		_label(root, String(rows[ri]).replace("_", " "), Vector3(0.6, ry, 0.3), Color(0.85, 0.85, 0.9), 44)
		var line := MeshInstance3D.new()
		var lm := BoxMesh.new()
		lm.size = Vector3(60, 0.01, 0.01)
		line.mesh = lm
		line.position = Vector3(30, ry - CELL * gap * 0.5 + 0.02, -1)
		root.add_child(line)
	for t in 6:
		var cols: int = sub[t]
		var tc: Color = Loot.tier_color(t)
		var hx := x + (cols - 1) * CELL * 0.5
		var cnt := (by_tier.get(t, []) as Array).size()
		_label(root, "%s (%d)" % [PartDB.TIER_NAMES[t], cnt], Vector3(hx, 1.0, 0), tc, 64)
		var band := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(cols * CELL - 0.08, 0.05, 0.02)
		band.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = tc
		mat.emission_enabled = true
		mat.emission = tc
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		band.material_override = mat
		band.position = Vector3(hx, 0.72, 0)
		root.add_child(band)
		for ri in rows.size():
			var list: Array = grid[rows[ri]].get(t, [])
			list.sort_custom(func(a, b): return String(a["name"]) < String(b["name"]))
			for i in list.size():
				var p: Dictionary = list[i]
				var pos := Vector3(x + i * CELL, -ri * CELL * gap, 0)
				var holder := Node3D.new()
				holder.position = pos
				root.add_child(holder)
				var pv := RobotBuilder.build_part_preview(holder, String(p["id"]), 0.95)
				pv.rotation = Vector3(0.0, (0.0 if slot in ["weapon", "head"] else (0.6 if slot in ["core", "chip"] else PI + 0.6)), 0.0)
				holder.rotation.x = 0.28
				_label(root, String(p.get("name", p["id"])), pos + Vector3(0, -0.6, 0.3), Color(0.95, 0.95, 0.95), 30)
		x += cols * CELL + 0.45
	var w := x - 0.45
	var h := max_r * CELL * gap + 1.0
	_env()
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	var vp := get_viewport().get_visible_rect().size
	var aspect := vp.x / vp.y
	cam.size = maxf(h + 0.4, (w + 0.5) / aspect)
	add_child(cam)
	cam.position = Vector3(w * 0.5 - 0.3, 1.2 - h * 0.5, 20)
	cam.make_current()
	for k in 30:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(String(args.get("out", "/tmp/sheet.png")))
	print("saved ", args.get("out"))
	get_tree().quit(0)

func _label(parent: Node3D, text: String, pos: Vector3, col: Color, size: int) -> void:
	var l := Label3D.new()
	l.text = text
	l.position = pos
	l.font_size = size
	l.pixel_size = 0.0035
	l.modulate = col
	l.outline_size = 8
	l.outline_modulate = Color(0, 0, 0, 0.9)
	l.no_depth_test = true
	l.fixed_size = false
	parent.add_child(l)


func _closeups(ids: PackedStringArray) -> void:
	var per := int(args.get("per", "4"))
	var cell := 2.2
	var root := Node3D.new()
	add_child(root)
	for i in ids.size():
		var p := PartDB.get_part(ids[i])
		var pos := Vector3((i % per) * cell, -(i / per) * cell * 1.15, 0)
		var holder := Node3D.new()
		holder.position = pos
		root.add_child(holder)
		var pv := RobotBuilder.build_part_preview(holder, ids[i], 1.75)
		pv.rotation.y = 0.0 if String(p.get("slot", "")) in ["weapon", "head"] else (0.6 if String(p.get("slot", "")) in ["core", "chip"] else PI + 0.6)
		holder.rotation.x = 0.3
		var t := int(p.get("tier", 1))
		_label(root, "%s  ·  %s" % [String(p.get("name", ids[i])), PartDB.TIER_NAMES[t]], pos + Vector3(0, -1.08, 0.5), Loot.tier_color(t).lerp(Color.WHITE, 0.25), 32)
	var cols := mini(per, ids.size())
	var rows := ceili(float(ids.size()) / per)
	_env()
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	var vp := get_viewport().get_visible_rect().size
	var w := cols * cell
	var h := rows * cell * 1.15
	cam.size = maxf(h, w / (vp.x / vp.y))
	add_child(cam)
	cam.position = Vector3((cols - 1) * cell * 0.5, -(rows - 1) * cell * 1.15 * 0.5 - 0.15, 20)
	cam.make_current()
	for k in 30:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(String(args.get("out", "/tmp/closeup.png")))
	print("saved ", args.get("out"))
	get_tree().quit(0)


func _env() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.085, 0.09, 0.1)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.57, 0.62)
	e.ambient_light_energy = 0.7
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.glow_enabled = true
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.8, 0.5, 0)
	sun.light_energy = 1.4
	add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation = Vector3(-0.3, PI - 0.6, 0)
	fill.light_energy = 0.5
	add_child(fill)
