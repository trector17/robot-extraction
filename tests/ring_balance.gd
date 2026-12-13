extends Node
## Piloted-bout balance tool (not a CI suite). Runs real RingFight bouts
## headless with a scripted pilot ("auto": face the rival, hold both
## triggers, strafe) against each rival and prints bout length and winner.
## Run: godot --headless --fixed-fps 60 --path . res://tests/ring_balance.tscn -- --hp=3.5 --dmg=1.0 --n=2 --rivals=r0,r1 [--cls=Light|Medium|Heavy|all]

const RingFightScript := preload("res://scripts/hub/arena/ring_fight.gd")

var ring: Node3D
var strafe_t := 0.0


func _ready() -> void:
	_run.call_deferred()


func _physics_process(delta: float) -> void:
	if ring == null or not is_instance_valid(ring) or ring.run_over or ring.clock <= 0.0:
		return
	var p: PlayerRobot = ring.player
	var r: Robot = ring.rival
	if p.dead or r.dead:
		return
	var aim: Vector3 = r.chest_point()
	p.yaw = atan2(-(aim.x - p.global_position.x), -(aim.z - p.global_position.z))
	for slot in ["weapon_l", "weapon_r"]:
		if p.weapon_ready(slot):
			p.fire_weapon(slot, aim)
	strafe_t += delta


func _run() -> void:
	var hp := 3.5
	var dmg := 1.0
	var n := 2
	var ids: Array = []
	var cls := "Light"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--hp="): hp = float(a.substr(5))
		elif a.begins_with("--dmg="): dmg = float(a.substr(6))
		elif a.begins_with("--n="): n = int(a.substr(4))
		elif a.begins_with("--rivals="): ids = Array(a.substr(9).split(","))
		elif a.begins_with("--cls="): cls = a.substr(6)
	GameState.save_path = "user://ring_bal_game.json"
	GameState.new_game()
	HubState.save_path = "user://ring_bal_hub.json"
	HubState.new_game()
	if ids.is_empty():
		for r in ArenaRivals.generate_pool(4242):
			if cls == "all" or String(r["cls"]) == cls:
				ids.append(String(r["id"]))
	var cal := ArenaCalibration.ratings_for(ArenaRivals.generate_pool(4242))
	var durs: Array = []
	var wins := 0
	var total := 0
	for id in ids:
		for k in n:
			HubState.flags["arena"] = {"piloting": {"rival_id": id, "pool_seed": 4242, "rival_elo": int(cal.get("elo", {}).get(id, 1000)), "names": ["Rookie", "Rival"], "title": "RANKED"}}
			ring = RingFightScript.new()
			ring.hp_mult = hp
			ring.dmg_mult = dmg
			add_child(ring)
			await get_tree().physics_frame
			ring.clock = -0.01
			while not ring.run_over:
				await get_tree().physics_frame
			var res: Dictionary = ring.result
			durs.append(float(res["duration"]))
			total += 1
			wins += 1 if bool(res["won"]) else 0
			print("%-4s %-18s %s %-8s %5.1fs  dealt %d:%d" % [id, ring.rival.display_name, "WIN " if res["won"] else "LOSS", res["method"], float(res["duration"]), int(res["dealt"][0]), int(res["dealt"][1])])
			ring.queue_free()
			await get_tree().physics_frame
	durs.sort()
	print("hp x%.2f dmg x%.2f: %d bouts, wins %d, median %.1fs, min %.1fs, max %.1fs" % [hp, dmg, total, wins, durs[durs.size() / 2], durs[0], durs[-1]])
	get_tree().quit()
