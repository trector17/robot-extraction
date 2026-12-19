extends Node
## Map size / performance report (12-18 big maps). Builds every map
## headless and prints WorldGen.build time, MeshInstance3D count, total
## vertices, node count and (when present) relief / level stats.
## Run:  godot --headless --path . res://tests/map_perf_report.tscn

const SEED := 12345


func _ready() -> void:
	_run.call_deferred()


func _walk(n: Node, acc: Dictionary) -> void:
	acc["nodes"] += 1
	if n is MeshInstance3D:
		acc["meshes"] += 1
		var m := (n as MeshInstance3D).mesh
		if m:
			for s in m.get_surface_count():
				var arr := m.surface_get_arrays(s)
				acc["verts"] += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		if (n as MeshInstance3D).visibility_range_end > 0.0:
			acc["ranged"] += 1
	elif n is OmniLight3D or n is SpotLight3D:
		acc["lights"] += 1
	for c in n.get_children():
		_walk(c, acc)


func _run() -> void:
	print("== map perf report ==")
	print("map            half  build_ms  ms/km2  meshes  ranged  verts     nodes  lights  bld  spots(c/s/p)")
	for map_id in MapDB.map_ids():
		var cfg := WorldGen.config(String(map_id))
		var sp: Array = cfg["spawn"]
		var keep: Array = [{"pos": Vector3(float(sp[0]), 0, float(sp[1])), "radius": 18.0}]
		for e in MapDB.extracts(String(map_id)):
			keep.append({"pos": MapDB.v3(e["pos"]), "radius": MapDB.extract_radius() + 8.0})
		var world := Node3D.new()
		add_child(world)
		var rng := RandomNumberGenerator.new()
		rng.seed = SEED
		var t0 := Time.get_ticks_usec()
		var info := WorldGen.build(world, String(map_id), rng, keep)
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		var acc := {"nodes": 0, "meshes": 0, "verts": 0, "ranged": 0, "lights": 0}
		_walk(world, acc)
		var half := float(cfg["half_size"])
		var km2 := pow(half * 2.0, 2.0) / 1.0e6
		print("%-14s %4d  %8.0f  %6.0f  %6d  %6d  %8d  %5d  %6d  %3d  %d/%d/%d" % [map_id, half, ms, ms / km2, acc["meshes"], acc["ranged"], acc["verts"],
			acc["nodes"], acc["lights"], (info["buildings"] as Array).size(), (info["container_spots"] as Array).size(),
			(info["spawn_spots"] as Array).size(), (info["patrol_points"] as Array).size()])
		if info.has("relief"):
			var rel: Dictionary = info["relief"]
			var lo := 0.0
			var hi := 0.0
			for v in (rel["h"] as PackedFloat32Array):
				lo = minf(lo, v)
				hi = maxf(hi, v)
			var hills: Array = []
			for h in info.get("hills", []):
				hills.append("%.0f" % float(h["height"]))
			print("    relief: height %.1f..%.1f m, chunks %s, steep quads %d, hills %s, canyons %d, decks %d, holes %d" % [lo, hi,
				rel.get("chunks", {}), int(rel.get("steep_quads", 0)), hills, (info.get("canyons", []) as Array).size(),
				(info.get("decks", []) as Array).size(), (rel["hole_rects"] as Array).size()])
		if info.has("levels"):
			var lv: Dictionary = info["levels"]
			print("    levels: %s" % [lv.get("summary", {})])
		world.free()
		await get_tree().process_frame
	print("== done ==")
	get_tree().quit(0)
