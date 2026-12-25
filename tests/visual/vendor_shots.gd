extends Node3D
## One Vendor Row stall at a time, with its keeper behind the counter. Much
## lighter than the whole hub, so it draws on a software renderer.
## tests/visual/vendor_shots.tscn -- --dir=/tmp/vendors [--only=broker,ramen]
## [--views=front,greet,close,back,side,figure,shop]

const HubScript := preload("res://scripts/hub/hub.gd")
const Vendors := preload("res://scripts/hub/modules/vendors.gd")
const VIEWS := {
	# name: [camera, look at, action, seconds into it]
	"front": [Vector3(30.7, 1.62, 0.45), Vector3(33.2, 1.38, 0.25), "", 0.0],
	"side": [Vector3(31.3, 1.7, -1.15), Vector3(33.2, 1.3, 0.3), "", 1.3],
	"greet": [Vector3(30.9, 1.62, 0.9), Vector3(33.2, 1.42, 0.2), "wave", 0.6],
	"reach": [Vector3(31.2, 1.7, 1.2), Vector3(33.0, 1.3, 0.2), "reach", 0.6],
	"inspect": [Vector3(31.2, 1.7, 1.2), Vector3(33.0, 1.3, 0.2), "inspect", 0.6],
	"close": [Vector3(32.35, 1.66, 0.12), Vector3(33.2, 1.60, 0.3), "", 0.0],
	"hands": [Vector3(32.25, 1.75, 0.55), Vector3(32.85, 1.12, 0.25), "", 0.0],
	"back": [Vector3(35.0, 1.8, 1.1), Vector3(33.2, 1.25, 0.25), "", 0.0],
	"shop": [Vector3(27.2, 1.7, 0.6), Vector3(33.0, 1.9, 0.0), "", 0.0],
}


func _ready() -> void:
	var dir := "/tmp/vendors"
	var only: PackedStringArray = []
	var views: PackedStringArray = ["front", "greet", "close"]
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--dir="):
			dir = arg.trim_prefix("--dir=")
		elif arg.begins_with("--only="):
			only = arg.trim_prefix("--only=").split(",")
		elif arg == "--plain":
			NpcPilot.figures_on = false
		elif arg.begins_with("--views="):
			views = arg.trim_prefix("--views=").split(",")
	DirAccess.make_dir_recursive_absolute(dir)
	HubState.profile["created"] = true
	var hub: Hub = HubScript.new()   # never enters the tree: only its helpers are used
	hub._build_environment()
	var env := (hub.find_children("*", "WorldEnvironment", true, false)[0] as WorldEnvironment).environment
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var moon := DirectionalLight3D.new()
	moon.rotation = Vector3(-0.9, 0.7, 0)
	moon.light_energy = 0.35
	add_child(moon)
	var cam := Camera3D.new()
	cam.fov = 42
	add_child(cam)
	for i in Vendors.SHOPS.size():
		var key := String(Vendors.SHOPS[i]["key"])
		if not only.is_empty() and key not in only:
			continue
		var row: Node3D = Vendors.new()
		row.hub = hub
		add_child(row)
		row.set_process(false)
		row._build_stall(i)
		var root: Node3D = row.shop_roots[key]
		for view in views:
			var v: Array = VIEWS[view]
			cam.global_transform = root.global_transform * Transform3D(Basis(), v[0])
			cam.look_at(root.to_global(v[1]))
			for k: Dictionary in row.keepers:
				var tt: float = k["phase"] + float(v[3])
				k["action"] = v[2]
				k["action_t"] = 5.0 if v[2] != "" else 0.0
				row.t = float(v[3])
				row._animate_keeper(k, 1.0)
				var fig := NpcPilot.of(k["parts"])
				if fig:
					fig.show_detail(true)
					fig.pose()
			for n in 3:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_jpg("%s/%s_%s.jpg" % [dir, key, view], 0.9)
			print("saved ", key, " ", view, " ", Time.get_ticks_msec())
		row.queue_free()
		await get_tree().process_frame
	hub.free()
	get_tree().quit()
