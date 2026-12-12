extends Control
## Renders every inventory icon onto a contact sheet and saves a PNG.
##   godot --path . --resolution 1600x900 res://tests/visual/item_icons_sheet.tscn -- --kind=item --out=/tmp/items.png
## --kind=item|attachment|part, --page=N (60 per page).

const Style := preload("res://scripts/garage/garage_style.gd")


func _ready() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var kind := String(args.get("kind", "item"))
	var page := int(args.get("page", "0"))
	var ids: Array = []
	match kind:
		"item":
			ids = Loot.section("items").keys()
		"attachment":
			ids = Attachments.all_ids()
		"part":
			for t in ["chassis", "legs", "weapon", "core", "chip"]:
				ids.append_array(PartDB.ids_of_type(t))
	ids.sort()
	var ladder := args.has("ladder")
	if ladder:
		# Same model at every rarity: --ladder=part:scout_wheels,attachment:hunter_optic,...
		var spec := String(args["ladder"]).split(",")
		ids = []
		for sp in spec:
			for t in 6:
				ids.append("%s|%d" % [sp, t])
	var per := int(args.get("per", "60"))
	ids = ids.slice(page * per, page * per + per)
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.055, 0.07)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var g := GridContainer.new()
	g.columns = 12
	g.position = Vector2(10, 10)
	g.add_theme_constant_override("h_separation", 6)
	g.add_theme_constant_override("v_separation", 4)
	add_child(g)
	var rects: Array = []
	if ladder:
		g.columns = 6
		page = 0
	for id in ids:
		var e := {"kind": kind, "id": String(id), "size": Vector2i.ONE}
		if ladder:
			var bits := String(id).split("|")
			var kk := bits[0].split(":")
			e = {"kind": kk[0], "id": kk[1], "size": Vector2i.ONE, "tier": int(bits[1])}
		var v := VBoxContainer.new()
		var cw := 200 if ladder else 124
		v.custom_minimum_size = Vector2(cw, 140)
		var tr := TextureRect.new()
		tr.custom_minimum_size = Vector2(cw, 116)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var tier := int(e["tier"]) if e.has("tier") else InvItems.tier_of(e)
		var pc := PanelContainer.new()
		pc.add_theme_stylebox_override("panel", Style.box(Style.tier_color(tier).darkened(0.75), Style.tier_color(tier), 1, 4, 2))
		pc.add_child(tr)
		v.add_child(pc)
		var l := Label.new()
		l.text = String(id) if not ladder else "%s  %s" % [String(e["id"]), PartDB.TIER_NAMES[int(e["tier"])]]
		l.add_theme_font_size_override("font_size", 10)
		l.clip_text = true
		l.custom_minimum_size = Vector2(124, 0)
		v.add_child(l)
		g.add_child(v)
		rects.append([tr, e])
	for i in 600:
		var waiting := 0
		for r in rects:
			var re: Dictionary = r[1]
			var t := ItemIcons.icon(re["kind"], re["id"], Vector2i.ONE, int(re["tier"])) if re.has("tier") else ItemIcons.for_entry(re)
			if t == null:
				waiting += 1
			else:
				(r[0] as TextureRect).texture = t
		if i % 20 == 0:
			print("waiting ", waiting, " pending ", ItemIcons.pending())
		if waiting == 0 and i > 3:
			break
		await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var out := String(args.get("out", "/tmp/icons_%s.png" % kind))
	get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	get_tree().quit(0)
