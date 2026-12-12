class_name LockdownVaultEvent
extends RaidEvent
## Lockdown Vault: a sealed bunker appears on the map with `terminals` vault
## terminals in the district around it. Hack every one and the blast door
## lifts, but `guards` rogue bots (existing roster types) deploy to defend
## it. Inside: a high-tier locked crate and two rich containers. The vault
## stays sealed until hacked, so it resolves at run end if ignored.

const COL := Color(1.0, 0.35, 0.25)
const OPEN_COL := Color(0.3, 1.0, 0.5)
const SIZE := Vector3(9.0, 4.6, 9.0)

var terminals: Array = []
var door: Node3D
var opened: bool = false
var guards: Array = []
var _door_light: OmniLight3D
var _label: Label3D
var _beam: MeshInstance3D


func begin() -> bool:
	var avoid: Array = director.avoid_list() if director else []
	var spots := RaidEventDB.open_spots(world_info(), map_id(), zone, 9.0, avoid)
	if spots.is_empty():
		spots = RaidEventDB.open_spots(world_info(), map_id(), "", 9.0, avoid)
	if spots.is_empty():
		return false
	# Prefer spots away from the player's start.
	spots.sort_custom(func(a: Vector3, b: Vector3) -> bool: return dist_to_player(a) > dist_to_player(b))
	var pool := spots.slice(0, maxi(1, spots.size() / 2))
	pool.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.x < b.x if a.x != b.x else a.z < b.z)
	# Pick a site whose district can hold every vault terminal: try a few
	# sites, then a wider ring. A vault with fewer locks than configured
	# could never open, so give up (the director skips the event) instead.
	var need := int(cfg.get("terminals", 2))
	var dr := RaidEventDB.range2(cfg.get("terminal_distance", [30, 65]), Vector2(30, 65))
	var plan: Array = []
	var order: Array = []
	var first := rng.randi() % pool.size()
	for i in mini(pool.size(), 6):
		order.append(pool[(first + i) % pool.size()])
	for widen in [Vector2(1.0, 1.0), Vector2(0.6, 1.6)]:
		for cand in order:
			plan = _plan_terminals(cand, dr.x * widen.x, dr.y * widen.y, need)
			if plan.size() >= need:
				site = cand
				break
		if plan.size() >= need:
			break
	if need < 1 or plan.size() < need:
		return false
	position = site
	rotation.y = float(rng.randi() % 4) * PI * 0.5
	_build()
	_place_terminals(plan)
	banner("LOCKDOWN VAULT DETECTED\nHack %d terminals near %s" % [terminals.size(), place_name(site)], 3.5)
	log_msg("A sealed vault surfaced at %s. Hack its %d vault terminals to lift the door. Expect guards." % [place_name(site), terminals.size()])
	return true


func _build() -> void:
	var wall := Color(0.3, 0.29, 0.28)
	var trim := Color(0.55, 0.18, 0.12)
	var body := StaticBody3D.new()
	body.name = "VaultBody"
	add_child(body)
	var t := 0.6
	var hx := SIZE.x * 0.5
	var hz := SIZE.z * 0.5
	var door_w := 3.4
	var walls := [
		[Vector3(SIZE.x, SIZE.y, t), Vector3(0, SIZE.y * 0.5, -hz)],                      # back
		[Vector3(t, SIZE.y, SIZE.z), Vector3(-hx, SIZE.y * 0.5, 0)],                      # left
		[Vector3(t, SIZE.y, SIZE.z), Vector3(hx, SIZE.y * 0.5, 0)],                       # right
		[Vector3((SIZE.x - door_w) * 0.5, SIZE.y, t), Vector3(-(hx + door_w * 0.5) * 0.5, SIZE.y * 0.5, hz)],
		[Vector3((SIZE.x - door_w) * 0.5, SIZE.y, t), Vector3((hx + door_w * 0.5) * 0.5, SIZE.y * 0.5, hz)],
		[Vector3(door_w, 1.0, t), Vector3(0, SIZE.y - 0.5, hz)],                          # lintel
		[Vector3(SIZE.x + 0.4, 0.5, SIZE.z + 0.4), Vector3(0, SIZE.y + 0.25, 0)],         # roof
	]
	for w in walls:
		RobotBuilder.add_box(self, w[0], w[1], wall)
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = w[0]
		cs.shape = bs
		cs.position = w[1]
		body.add_child(cs)
	# Hazard trim and corner pylons.
	RobotBuilder.add_box(self, Vector3(SIZE.x + 0.5, 0.3, 0.2), Vector3(0, SIZE.y - 0.1, hz + 0.35), trim)
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			RobotBuilder.add_box(self, Vector3(0.9, SIZE.y + 0.8, 0.9), Vector3(sx * hx, (SIZE.y + 0.8) * 0.5, sz * hz), wall.darkened(0.25))
			RobotBuilder.add_sphere(self, 0.18, Vector3(sx * hx, SIZE.y + 0.95, sz * hz), COL, true)
	# Blast door.
	door = StaticBody3D.new()
	door.name = "Door"
	door.position = Vector3(0, (SIZE.y - 1.0) * 0.5, hz)
	add_child(door)
	RobotBuilder.add_box(door, Vector3(door_w, SIZE.y - 1.0, 0.4), Vector3.ZERO, Color(0.42, 0.4, 0.36))
	for i in 5:
		RobotBuilder.add_box(door, Vector3(door_w * 0.9, 0.18, 0.06), Vector3(0, -1.4 + i * 0.7, 0.22), COL if i % 2 == 0 else Color(0.1, 0.1, 0.1))
	var dcs := CollisionShape3D.new()
	var dbs := BoxShape3D.new()
	dbs.size = Vector3(door_w, SIZE.y - 1.0, 0.4)
	dcs.shape = dbs
	door.add_child(dcs)
	_door_light = EventFx.light(self, COL, 10.0, 2.0, Vector3(0, SIZE.y - 0.4, hz + 1.2))
	_label = EventFx.label(self, "LOCKDOWN VAULT\nSEALED 0/0", COL, SIZE.y + 2.2, 72, 160.0)
	_beam = EventFx.beam(self, COL, 50.0, 0.3, 0.22)
	_beam.position.y += SIZE.y


## Up to n open terminal spots dmin..dmax metres from the site, 18 m apart.
func _plan_terminals(at: Vector3, dmin: float, dmax: float, n: int) -> Array:
	var wi := world_info()
	var cands: Array = []
	for sp in RaidEventDB.open_spots(wi, map_id(), "", 2.5):
		var d := (sp as Vector3).distance_to(at)
		if d >= dmin and d <= dmax:
			cands.append(sp)
	var picked: Array = []
	var guard := 0
	while picked.size() < n and guard < 200:
		guard += 1
		var p: Vector3
		if not cands.is_empty():
			p = cands[rng.randi() % cands.size()]
		else:
			var ang := rng.randf_range(0, TAU)
			p = at + Vector3(cos(ang), 0, sin(ang)) * rng.randf_range(dmin, dmax)
			if not RaidEventDB.is_open(wi, p, 1.0):
				continue
		var ok := true
		for q in picked:
			if (q as Vector3).distance_to(p) < 18.0:
				ok = false
		if ok:
			picked.append(p)
	return picked


func _place_terminals(picked: Array) -> void:
	for i in picked.size():
		var t := HackTerminal.create("vault", rng.randi() | 1)
		t.display_name = "Vault Terminal %s" % ["A", "B", "C", "D"][i % 4]
		t.zone = MapDB.zone_at(map_id(), picked[i])
		t.director = director
		t.owner_event = self
		world.add_child(t)
		t.global_position = picked[i]
		var to := site - (picked[i] as Vector3)
		t.rotation.y = atan2(to.x, to.z) + PI
		t.hacked.connect(_on_terminal_hacked)
		terminals.append(t)
		if director and director.has_method("register_terminal"):
			director.register_terminal(t)
	_refresh_label()


func locks_done() -> int:
	var n := 0
	for t in terminals:
		if is_instance_valid(t) and (t as HackTerminal).state == "done":
			n += 1
	return n


func _refresh_label() -> void:
	if _label == null:
		return
	if opened:
		_label.text = "LOCKDOWN VAULT\nOPEN"
		_label.modulate = OPEN_COL
	else:
		_label.text = "LOCKDOWN VAULT\nLOCKS %d/%d" % [locks_done(), terminals.size()]


func _on_terminal_hacked(_t: HackTerminal) -> void:
	_refresh_label()
	if locks_done() >= terminals.size():
		open_vault()
	else:
		log_msg("Vault lock released (%d/%d)." % [locks_done(), terminals.size()])


func open_vault() -> void:
	if opened:
		return
	opened = true
	var tw := create_tween()
	tw.tween_property(door, "position:y", SIZE.y + 1.6, 2.2).set_trans(Tween.TRANS_SINE)
	_door_light.light_color = OPEN_COL
	(_beam.material_override as StandardMaterial3D).albedo_color = Color(OPEN_COL, 0.25)
	(_beam.material_override as StandardMaterial3D).emission = OPEN_COL
	_refresh_label()
	EventFx.burst(world, global_position + global_transform.basis.z * SIZE.z * 0.5 + Vector3(0, 1.5, 0), Color(0.7, 0.7, 0.65), 40, 6.0, 1.8, 1.6, 0.3)
	_spawn_contents()
	_spawn_guards()
	banner("VAULT OPEN\nGuards deploying", 3.0)
	complete("Lockdown vault at %s opened." % place_name(site))
	log_msg("The vault door is lifting. %d guards deployed!" % guards.size())


## Contents appear when the door lifts, so nothing can be searched or
## lifted through the walls while it is sealed.
func _spawn_contents() -> void:
	var ct := RaidEventDB.range2(cfg.get("crate_tier", [2, 3]), Vector2(2, 3))
	var crate := LockedCrate.create(rng.randi_range(int(ct.x), int(ct.y)))
	add_child(crate)
	crate.position = Vector3(0, 0, -1.6)
	var kinds: Array = cfg.get("containers", ["safe", "server_rack"])
	for i in kinds.size():
		var c := LootContainer.create(String(kinds[i]), map_id(), zone, rng.randi() | 1)
		c.display_name = "Vault " + c.display_name
		add_child(c)
		c.position = Vector3(-2.4 + 4.8 * i, 0, -2.6)


func _spawn_guards() -> void:
	var n := int(cfg.get("guards", 3))
	var types: Array = cfg.get("guard_types", ["patrol", "brute"])
	var front := global_transform.basis.z
	for i in n:
		var a := (float(i) - (n - 1) * 0.5) * 0.7
		var p := global_position + front.rotated(Vector3.UP, a) * (SIZE.z * 0.5 + 5.0 + rng.randf_range(0, 3))
		var e := spawn_enemy(String(types[i % types.size()]), p, {"name": "Vault Guard"})
		if e:
			guards.append(e)
			wake(e)
			var pl := player()
			if pl and dist_to_player(p) < 90.0:
				e.target = pl
				e.investigate(pl.global_position, 20.0)


func markers() -> Array:
	var out: Array = []
	if state == "active" or opened:
		out.append({"pos": Vector2(site.x, site.z), "kind": "vault", "color": OPEN_COL if opened else COL,
			"label": "VAULT OPEN" if opened else "VAULT %d/%d" % [locks_done(), terminals.size()], "pin": state == "active"})
	return out


func objective() -> String:
	return "LOCKDOWN VAULT at %s: locks %d/%d (%dm)" % [place_name(site), locks_done(), terminals.size(), int(dist_to_player(site))]
