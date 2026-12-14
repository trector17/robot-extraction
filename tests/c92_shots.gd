extends Node
## C92 screenshots: the parts codex projector beside the Intel Table.
##   xvfb-run -a -s "-screen 0 1600x900x24" godot --rendering-driver opengl3 --path . \
##     --resolution 1600x900 res://tests/c92_shots.tscn -- --out=/abs/dir

const HubScript := preload("res://scripts/hub/hub.gd")

var out := "/tmp/c92"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): out = a.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/c92-%s.png" % [out, name])
	print("saved ", name)


func _run() -> void:
	GameState.save_path = "user://c92s_save.json"
	HubState.save_path = "user://c92s_hub.json"
	LootVault.save_path = "user://c92s_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	GameState.extracts = 6
	GameState.runs = 9
	# A mid-game pilot: about a third of the weapons found, a few several times.
	var w := PartCodex.catalog("weapon")
	for i in w.size():
		if i % 3 != 1:
			PartCodex.note_looted(w[i])
		if i % 5 == 0:
			PartCodex.note_looted(w[i])
			PartCodex.note_looted(w[i])
	for t in ["chassis", "legs", "core", "head", "chip"]:
		var ids := PartCodex.catalog(t)
		for i in ids.size():
			if i % 2 == 0:
				PartCodex.note_owned(ids[i], true)
	# Only the latest finds still carry a NEW badge.
	var keep := 0
	for id in PartCodex.unseen.keys():
		keep += 1
		if keep > 3:
			PartCodex.mark_seen(String(id))
	HomeBase.debug_unlock_all()
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(20)
	var t: HomeIntelTable = hub.find_children("*", "HomeIntelTable", true, false)[0]
	var c := t.codex
	c.set_tab("weapon")
	c.turn_page(-1)  # last page: the Refined to Mystic weapons
	# Pick a discovered high-tier weapon on this page.
	var best := ""
	for id in c.page_ids():
		if PartCodex.is_discovered(id) and (best == "" or Loot.part_tier(id) >= Loot.part_tier(best)):
			best = id
	c.select(best)
	for cl in c.find_children("*", "HubClickable", true, false):
		(cl as HubClickable).enabled = false
		(cl as HubClickable).tooltip = ""  # keep the hover tooltip out of the shot
	hub.focus_view(t, Hub.view(t.to_global(Vector3(-0.4, 2.4, 3.6)), t.to_global(Vector3(-1.0, 1.25, 0))), "", Callable(), 0.0)
	await _frames(40)
	await _save("table-and-codex")
	hub.focus_view(c, c.focus_transform(), "", Callable(), 0.0)
	await _frames(30)
	await _save("codex-discovered")
	var unk := ""
	for id in c.page_ids():
		if not PartCodex.is_discovered(id):
			unk = id
	c.select(unk)
	await _frames(20)
	await _save("codex-undiscovered")
	get_tree().quit()
