extends Node
## Headless test for map biomes (scripts/deploy/biome.gd, cave_features.gd,
## moon_features.gd): The Underworks (underground) and Selene Breakers
## (lunar). Data and unlocks, WorldGen pieces (roof, ledges, walls, craters,
## hulls, domes), reachability of every extract and the crate lift, the
## environment (no sky weather underground, lunar sky, harsh sun), gravity,
## and every condition firing headless.
## Run:  godot --headless --path . res://tests/biome_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const MAPS := ["the_underworks", "moon_breakers"]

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


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _secs(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _run() -> void:
	print("== Biome test ==")
	_data()
	await _worldgen()
	await _deploy("the_underworks")
	await _deploy("moon_breakers")
	check(is_equal_approx(Robot.world_gravity, Robot.GRAVITY), "gravity is back to normal after the raids (%.1f)" % Robot.world_gravity)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


# ------------------------------------------------------------------- data
func _data() -> void:
	check(Biome.id_of("rustfield") == Biome.SURFACE and Biome.id_of("the_crucible") == Biome.SURFACE, "existing maps stay on the surface")
	check(Biome.id_of("the_underworks") == Biome.UNDERGROUND, "The Underworks is underground")
	check(Biome.id_of("moon_breakers") == Biome.LUNAR, "Selene Breakers is lunar")
	check(String(MapDB.get_map("the_underworks")["name"]) == "The Underworks" and String(MapDB.get_map("moon_breakers")["name"]) == "Selene Breakers", "map names")
	check(MapDB.map_ids().slice(-2) == MAPS, "the new maps come last on the ladder: %s" % [MapDB.map_ids()])
	check(is_equal_approx(Biome.gravity("the_underworks"), Robot.GRAVITY) and is_equal_approx(Biome.gravity("rustfield"), Robot.GRAVITY), "default gravity unchanged off the Moon")
	check(Biome.gravity("moon_breakers") < Robot.GRAVITY * 0.5, "low gravity on the Moon (%.1f)" % Biome.gravity("moon_breakers"))
	var cr := MapDB.get_map("the_crucible")
	var big := 0.0
	for mid in ["rustfield", "smelter_row", "static_docks", "the_crucible"]:
		big = maxf(big, float(MapDB.get_map(mid).get("half_size", 0)))
	var prev_level := int(cr.get("unlock_level", 0))
	for mid in MAPS:
		var m := MapDB.get_map(mid)
		check(int(m["unlock_level"]) > prev_level and int(m["unlock_rank"]) >= int(cr["unlock_rank"]), "%s unlocks late (Lv %d, rank %d)" % [mid, m["unlock_level"], m["unlock_rank"]])
		prev_level = int(m["unlock_level"])
		check(MapAccess.recommended_rating(mid) > MapAccess.recommended_rating("the_crucible") and MapAccess.entry_fee(mid) > MapAccess.entry_fee("the_crucible"), "%s asks more than the Crucible (rating %d, fee %d)" % [mid, MapAccess.recommended_rating(mid), MapAccess.entry_fee(mid)])
		check(int(MapDB.zone(mid, "outer")["loot_tier_cap"]) > int(MapDB.zone("the_crucible", "outer")["loot_tier_cap"]) and Loot.zone_cap(mid, "red") >= Loot.zone_cap("the_crucible", "red"), "%s pays better loot than the Crucible" % mid)
		check(float(m["half_size"]) >= 400.0 and float(m["half_size"]) >= big * 0.85, "%s is as big as the 2x surface maps (half_size %d)" % [mid, m["half_size"]])
		check(int(MapDB.raid_clock(mid).get("total_seconds", 0)) == 2400, "%s raid clock is 40 min" % mid)
		var crate_lifts := 0
		for e in MapDB.extracts(mid):
			if ExitPlan.is_crate_lift(e) and String(e.get("zone", "")) == "outer":
				crate_lifts += 1
		check(crate_lifts >= 1, "%s has an Outer Yard crate lift" % mid)
		# enemy density: no higher than the Crucible's per square metre
		for zid in ["outer", "red"]:
			check(_density(mid, zid) <= _density("the_crucible", zid) + 1e-9, "%s %s enemy density %.1f <= Crucible %.1f per km2" % [mid, zid, _density(mid, zid) * 1e6, _density("the_crucible", zid) * 1e6])
		check(not MapDB.zone(mid, "red").get("rivals", {}).is_empty() and not (m.get("alert", {}) as Dictionary).is_empty() and m.has("safe_zone"), "%s has rivals, alert and a safe zone" % mid)
		check((m.get("districts", []) as Array).size() >= 8, "%s has %d named districts" % [mid, (m["districts"] as Array).size()])
		# no sky weather: no rain / thunder looks in the patterns
		var wet := []
		for pid in (m["weather"]["patterns"] as Dictionary):
			var look := String(m["weather"]["patterns"][pid].get("look", pid))
			if look in ["rain", "thunderstorm"]:
				wet.append(pid)
		check(wet.is_empty(), "%s weather has no rain or storms %s" % [mid, wet])
	check(Biome.briefing_line("the_underworks") != "" and Biome.briefing_line("rustfield") == "", "briefing line only off the surface")
	check(Biome.bed_targets("the_underworks", false).has("hum") and not Biome.bed_targets("moon_breakers", false).has("wind") and Biome.bed_targets("rustfield", false).is_empty(), "ambient beds: cave hum, no wind in vacuum, surface unchanged")
	var card := MapCard.info_text("moon_breakers")
	check(card.contains("Lunar"), "map card names the biome")


func _density(mid: String, zid: String) -> float:
	var m := MapDB.get_map(mid)
	var hs := float(m.get("half_size", 240))
	var z := MapDB.zone(mid, zid)
	var area := 0.0
	var red: Dictionary = MapDB.zone(mid, "red").get("bounds", {})
	var red_area := (float(red["x"][1]) - float(red["x"][0])) * (float(red["z"][1]) - float(red["z"][0]))
	area = red_area if zid == "red" else hs * hs * 4.0 - red_area
	var n := 0
	for e in z.get("roster", []):
		n += int(e.get("count", 1))
	return float(n) / maxf(area, 1.0)


# --------------------------------------------------------------- worldgen
func _worldgen() -> void:
	for mid in MAPS:
		var cfg := WorldGen.config(mid)
		var spawn := MapDB.v3(cfg["spawn"])
		var keep: Array = [{"pos": spawn, "radius": 18.0}]
		for e in MapDB.extracts(mid):
			keep.append({"pos": MapDB.v3(e["pos"]), "radius": MapDB.extract_radius() + 8.0})
		var holder := Node3D.new()
		add_child(holder)
		var rng := RandomNumberGenerator.new()
		rng.seed = 4242
		var t0 := Time.get_ticks_msec()
		var info := WorldGen.build(holder, mid, rng, keep)
		print("  INFO  %s built in %d ms, %d nodes" % [mid, Time.get_ticks_msec() - t0, _count(holder)])
		await _frames(3)
		var b: Dictionary = info.get("biome", {})
		check(not b.is_empty() and String(b["kind"]) == Biome.id_of(mid), "%s: world_info carries the biome" % mid)
		check(_count(holder) < 3200, "%s: node count stays modest (%d)" % [mid, _count(holder)])
		var lights: Array = b.get("lights", [])
		check(lights.size() >= 6 and lights.size() <= 48, "%s: %d work lights (no shadows)" % [mid, lights.size()])
		var shadowless := true
		for l in lights:
			shadowless = shadowless and not (l as Light3D).shadow_enabled
		check(shadowless, "%s: biome lights cast no shadows" % mid)
		var space := holder.get_world_3d().direct_space_state
		# reachability of every extract (incl. the crate lift) from the drop zone
		var reach := _flood(info["nav"], spawn)
		var bad: Array = []
		for e in MapDB.extracts(mid):
			if not _reached_near(info["nav"], reach, MapDB.v3(e["pos"]), 6.0):
				bad.append(String(e["id"]))
		check(bad.is_empty(), "%s: every extract and the crate lift is reachable from the drop zone %s" % [mid, bad])
		var sp_names: Array = b.get("set_pieces", [])
		print("  INFO  %s set pieces: %s" % [mid, ", ".join(PackedStringArray(sp_names))])
		if mid == "the_underworks":
			var mesh: Variant = b.get("ceiling_mesh")
			check(mesh is MeshInstance3D and is_instance_valid(mesh), "underworks: the rock roof mesh is built")
			var low := INF
			for k in 40:
				var x := -400.0 + float(k % 8) * 110.0
				var z := -400.0 + float(k / 8) * 190.0
				low = minf(low, CaveFeatures.ceiling_y(b, x, z))
			check(low >= 28.0, "underworks: the roof stays high over the play space (lowest %.1f m)" % low)
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(spawn + Vector3(0, 3, 0), spawn + Vector3(0, 80, 0), 1))
			check(hit.is_empty(), "underworks: the roof has no collision over the drop zone")
			var ledges := 0
			for h in info.get("hills", []):
				if String(h.get("kind", "")) == "ledge":
					ledges += 1
					var top := space.intersect_ray(PhysicsRayQueryParameters3D.create((h["pos"] as Vector3) + Vector3(0, 20, 0), (h["pos"] as Vector3) + Vector3(0, -1, 0), 1))
					check(not top.is_empty() and absf((top["position"] as Vector3).y - CaveFeatures.LEDGE_H1) < 0.3, "underworks: ledge %s has a walkable top" % h["name"])
			check(ledges >= 6, "underworks: %d multi-level ledges" % ledges)
			check((b.get("perches", []) as Array).size() == ledges, "underworks: a container spot on every ledge top")
			var walls := 0
			for n in sp_names:
				if String(n).contains("Wall") or String(n).contains("Divider"):
					walls += 1
			check(walls >= 5, "underworks: %d cavern walls built" % walls)
			check(sp_names.has("Old Bertha") or sp_names.has("Mole No. 4"), "underworks: a tunnel borer set piece")
			check(sp_names.has("Core Vault Door"), "underworks: the Core Vault door")
			check((b.get("flood", []) as Array).size() == 4, "underworks: flood pools placed")
			check(int(b.get("arches", 0)) >= 10, "underworks: %d support arches" % int(b.get("arches", 0)))
			var styles: Array = []
			for w in info.get("water", []):
				styles.append(String(w["style"]))
			check(styles.has("chasm") and styles.has("flood"), "underworks: a chasm and a flooded gallery %s" % [styles])
			check(holder.find_child("ChasmVoid", true, false) != null, "underworks: the chasm reads as a black drop")
		else:
			var craters: Array = info.get("craters", [])
			check(craters.size() >= 6, "moon: %d craters" % craters.size())
			var crater_ok := 0
			for c in craters:
				var cp: Vector3 = c["pos"]
				var rim := space.intersect_ray(PhysicsRayQueryParameters3D.create(cp + Vector3(float(c["r_in"]) + (float(c["r_out"]) - float(c["r_in"])) * 0.5, 30, 0), cp + Vector3(float(c["r_in"]) + (float(c["r_out"]) - float(c["r_in"])) * 0.5, -1, 0), 1))
				if _reached_near(info["nav"], reach, cp, 4.0):
					crater_ok += 1
				check(not rim.is_empty(), "moon: crater %s has a solid rim" % c.get("name", ""))
			check(crater_ok >= craters.size() - 1, "moon: crater floors are reachable through their breaches (%d/%d)" % [crater_ok, craters.size()])
			var shelters: Array = b.get("shelters", [])
			check(shelters.size() >= 6, "moon: %d flare shelters (hulls, domes)" % shelters.size())
			check(sp_names.has("The Leviathan"), "moon: the Drydock's capital ship")
			var hulls := 0
			for n in sp_names:
				for hn in ["Marigold", "Halvard", "Okonkwo", "Corvette", "Hauler", "Vane"]:
					if String(n).contains(hn):
						hulls += 1
			check(hulls >= 4, "moon: %d broken hulls to walk into" % hulls)
			check(sp_names.has("Selene Mass Driver"), "moon: the mass driver rail")
			var pads := 0
			for n in sp_names:
				if String(n).contains("Pad"):
					pads += 1
			check(pads >= 3, "moon: %d launch pads" % pads)
			# hulls are walkable inside: the centre of a hull shelter is reachable
			var inside := 0
			for s in shelters:
				if s.has("half") and _reached_near(info["nav"], reach, s["pos"], 3.0):
					inside += 1
			check(inside >= 4, "moon: %d hull interiors reachable on foot" % inside)
			check(holder.find_child("LunarHorizon", true, false) != null and holder.find_child("DomeGlass", true, false) != null, "moon: horizon and dome glass built")
		holder.queue_free()
		await _frames(2)


func _count(n: Node) -> int:
	var c := 1
	for ch in n.get_children():
		c += _count(ch)
	return c


func _cell_of(nav: Dictionary, p: Vector3) -> Vector2i:
	var nc: int = nav["nc"]
	var half: float = nav["half"]
	var cs: float = nav["cell"]
	return Vector2i(clampi(int(floor((p.x + half) / cs)), 0, nc - 1), clampi(int(floor((p.z + half) / cs)), 0, nc - 1))


func _flood(nav: Dictionary, from: Vector3) -> PackedByteArray:
	var nc: int = nav["nc"]
	var grid: PackedByteArray = nav["grid"]
	var seen := PackedByteArray()
	seen.resize(nc * nc)
	var start := _cell_of(nav, from)
	var q := [start.y * nc + start.x]
	seen[q[0]] = 1
	var head := 0
	while head < q.size():
		var i: int = q[head]
		head += 1
		var x := i % nc
		var z := i / nc
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx: int = x + d.x
			var nz: int = z + d.y
			if nx < 0 or nz < 0 or nx >= nc or nz >= nc:
				continue
			var j := nz * nc + nx
			if seen[j] == 1 or grid[j] == WorldGen.SOLID:
				continue
			seen[j] = 1
			q.append(j)
	return seen


func _reached_near(nav: Dictionary, seen: PackedByteArray, p: Vector3, r: float) -> bool:
	var nc: int = nav["nc"]
	var c := _cell_of(nav, p)
	var k := int(ceil(r / float(nav["cell"])))
	for dz in range(-k, k + 1):
		for dx in range(-k, k + 1):
			var x := c.x + dx
			var z := c.y + dz
			if x >= 0 and z >= 0 and x < nc and z < nc and seen[z * nc + x] == 1:
				return true
	return false


# ------------------------------------------------------------- deployment
func _unlock_all() -> void:
	GameState.extracts = 99
	HubState.fame = FameRank.threshold(4)
	Progression.xp = Progression.xp_for_level(20)
	for mid in MapDB.map_ids():
		HubState.stats["extracts_" + String(mid)] = 5
		HubState.stats["boss_kills_" + String(mid)] = 2


func _deploy(mid: String) -> void:
	GameState.save_path = "user://biome_test_save.json"
	GameState.new_game()
	_unlock_all()
	GameState.deploying_junk = false
	check(GameState.map_unlocked(mid), "%s opens once its ladder rules are met" % mid)
	GameState.deploy_map = mid
	var t0 := Time.get_ticks_msec()
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(10)
	print("  INFO  %s raid built in %d ms" % [mid, Time.get_ticks_msec() - t0])
	check(w.map_id == mid, "the raid runs on %s" % mid)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	var b := w.get_node_or_null("Biome") as Biome
	check(b != null and b.kind == Biome.id_of(mid), "%s: the biome conditions node is running" % mid)
	var wx := w.weather
	check(wx.biome == Biome.id_of(mid), "%s: weather knows the biome" % mid)
	check(w.get_node_or_null("Skyline") == null, "%s: no city skyline" % mid)
	check(w.minimap != null and w.minimap.world == w, "%s: minimap bound" % mid)
	# every pattern: no rain, no splashes, no lightning
	var dry := true
	for pid in wx.pattern_ids():
		wx.force(String(pid))
		await _frames(2)
		dry = dry and not wx.rain_particles.emitting and not wx.splash_particles.emitting and float(wx.current_visual.get("lightning", 0.0)) < 0.5
	check(dry, "%s: no rain, splashes or lightning in any weather" % mid)
	var rows := DeployBriefing.build_rows(w)
	check(String(rows[0]["sub"]) == Biome.briefing_line(mid), "%s: the briefing names the biome" % mid)
	var crate_live := false
	for p in w.extract_points:
		if p.kind == "crate":
			crate_live = true
	check(crate_live, "%s: the crate lift is live this raid" % mid)
	var bad_extract: Array = []
	for p in w.extract_points:
		if not WorldGen.is_walkable(w.world_info, p.global_position, 0.5):
			bad_extract.append(p.id)
	check(bad_extract.is_empty(), "%s: every live extract stands on open ground %s" % [mid, bad_extract])
	if mid == "the_underworks":
		await _underground(w, b)
	else:
		await _lunar(w, b)
	w.queue_free()
	await _frames(3)


func _underground(w: DeployWorld, b: Biome) -> void:
	var env := w.weather.env
	check(env.background_mode == Environment.BG_COLOR and env.background_color.v < 0.1, "underground: no sky, a dark rock background")
	check(not w.weather.sun.shadow_enabled and w.weather.sun.light_energy < 0.5, "underground: the day/night sun doesn't light the cave (fill %.2f)" % w.weather.sun.light_energy)
	w.weather.hour = 12.0
	await _frames(2)
	check(w.weather.sun.light_energy < 0.5, "underground: noon outside changes nothing in here")
	check(env.ambient_light_energy >= 0.4, "underground: never full dark (ambient %.2f)" % env.ambient_light_energy)
	check(is_equal_approx(Robot.world_gravity, Robot.GRAVITY), "underground: normal gravity")
	# tremor: shake + telegraphed rockfall that lands and hurts
	b.fire("tremor")
	check(b.pending.size() >= 3 and int(b.fired.get("tremor", 0)) == 1, "tremor: %d rocks telegraphed" % b.pending.size())
	check(b.dust_bump > 0.5, "tremor: kicks up dust")
	var pl := w.player
	var hp0 := float(pl.parts["chassis"]["hp"])
	b._telegraph(pl.global_position, 0.3, 4.0, 20.0, "Rockfall", "rock")
	for i in 40:  # rocks land on the physics clock: wait for them, not for wall time
		if b.pending.is_empty():
			break
		await _secs(0.5)
	check(b.pending.is_empty(), "tremor: every rock has landed")
	check(float(pl.parts["chassis"]["hp"]) < hp0, "tremor: a rock on the marker damages the bot (%.0f -> %.0f)" % [hp0, float(pl.parts["chassis"]["hp"])])
	# Playtest 3 (P3-5): the first rock is aimed at the pilot and the warning is long enough to walk away
	var tc: Dictionary = b.cond["tremor"]
	check(float(tc.get("warn", 0.0)) >= 2.0 and float(tc.get("aim_reach", 0.0)) > 0.0, "tremor: warning of 2 s or more, first rock aimed at the pilot")
	for s in pl.parts:
		pl.parts[s]["hp"] = pl.parts[s]["max_hp"]
	var hp_still := HpSum.total_hp(pl)
	b.pending.clear()
	var aimed := b._near_player(30.0, true, float(tc["radius"]) * float(tc["aim_reach"]))
	check(Vector2(aimed.x - pl.global_position.x, aimed.z - pl.global_position.z).length() <= float(tc["radius"]) * float(tc["aim_reach"]) + 0.01, "tremor: the aimed rock lands inside its blast radius of the pilot")
	b._telegraph(aimed, float(tc["warn"]), float(tc["radius"]), float(tc["damage"]), "Rockfall", "rock")
	await _secs(float(tc["warn"]) + 0.6)
	var hp_after := HpSum.total_hp(pl)
	check(hp_still - hp_after >= float(tc["damage"]) * 0.7, "tremor: standing in the aimed marker costs most of a rock (%.0f hp)" % (hp_still - hp_after))
	for s in pl.parts:
		pl.parts[s]["hp"] = pl.parts[s]["max_hp"]
	var away := pl.global_position
	b._telegraph(aimed, float(tc["warn"]), float(tc["radius"]), float(tc["damage"]), "Rockfall", "rock")
	pl.global_position = away + Vector3(12.0, 0.0, 0.0)
	await _secs(float(tc["warn"]) + 0.6)
	check(HpSum.total_hp(pl) >= hp_still - 0.1, "tremor: walking off the marker during the warning costs nothing")
	pl.global_position = away
	# power flicker
	b.fire("flicker")
	var dipped := false
	for i in 30:
		await _frames(1)
		dipped = dipped or b.power < 0.99
	check(dipped, "flicker: the work lights dip")
	await _secs(4.0)
	check(is_equal_approx(b.power, 1.0), "flicker: the power comes back")
	# flooding
	b.fire("flood")
	await _secs(1.5)
	check(b.flood_level() > 0.02, "flood: the pools rise (%.2f)" % b.flood_level())


func _lunar(w: DeployWorld, b: Biome) -> void:
	var env := w.weather.env
	check(env.background_mode == Environment.BG_SKY and env.sky.sky_material.has_meta("space_sky"), "lunar: black starry sky with Earth in it")
	check(w.weather.sun.shadow_enabled and w.weather.sun.light_energy > 2.0, "lunar: harsh sun (%.1f)" % w.weather.sun.light_energy)
	var e0 := w.weather.sun.global_transform.basis.z
	w.weather.hour = fposmod(w.weather.hour + 6.0, 24.0)
	await _frames(2)
	check(w.weather.sun.global_transform.basis.z.is_equal_approx(e0), "lunar: the low sun doesn't move with the clock")
	check(env.fog_density < 0.01, "lunar: no air haze")
	check(Robot.world_gravity < Robot.GRAVITY * 0.5, "lunar: robots fall slowly (gravity %.1f)" % Robot.world_gravity)
	var g: Variant = PhysicsServer3D.area_get_param(w.get_world_3d().space, PhysicsServer3D.AREA_PARAM_GRAVITY)
	check(float(g) < 5.0, "lunar: loose debris falls slowly too (%.2f)" % float(g))
	# a fall takes longer on the Moon
	var pl := w.player
	pl.global_position = pl.global_position + Vector3(0, 6.0, 0)
	pl.velocity = Vector3.ZERO
	await _frames(20)
	check(pl.global_position.y > 2.0, "lunar: a 6 m drop is still falling after 20 frames (y %.1f)" % pl.global_position.y)
	if AudioServer.get_bus_index("SFX") >= 0:
		check(b.muffled(), "lunar: the quiet of vacuum muffles the SFX bus")
	# meteor shower
	b.fire("meteors")
	check(b.pending.size() >= 5, "meteors: %d impacts telegraphed" % b.pending.size())
	# Playtest 3 (P3-5): the first meteor is aimed at the pilot, with a warning long enough to leave
	var mc: Dictionary = b.cond["meteors"]
	check(float(mc.get("warn", 0.0)) >= 2.5 and float(mc.get("aim_reach", 0.0)) > 0.0 and float(mc.get("damage", 0.0)) >= 50.0, "meteors: 2.5 s or more of warning, aimed first strike, a hit that matters (%.0f)" % float(mc.get("damage", 0.0)))
	for e in b.pending:
		if is_instance_valid(e["marker"]):
			(e["marker"] as Node).queue_free()
		if is_instance_valid(e["body"]):
			(e["body"] as Node).queue_free()
	b.pending.clear()
	var mp := w.player
	for sl in mp.parts:
		mp.parts[sl]["hp"] = mp.parts[sl]["max_hp"]
	var m_hp0 := HpSum.total_hp(mp)
	var m_at := b._near_player(55.0, true, float(mc["radius"]) * float(mc["aim_reach"]))
	b._telegraph(m_at, 0.5, float(mc["radius"]), float(mc["damage"]), "Meteor strike", "meteor")
	await _secs(1.2)
	check(m_hp0 - HpSum.total_hp(mp) >= float(mc["damage"]) * 0.6, "meteors: standing under the aimed strike costs a real chunk (%.0f hp)" % (m_hp0 - HpSum.total_hp(mp)))
	# solar flare: heats a bot in the open, not one in a shelter
	b.cond["flare"]["warn"] = 0.2
	b.cond["flare"]["seconds"] = 2.0
	await _frames(30)
	pl.heat = 0.0
	b.fire("flare")
	await _secs(0.8)
	check(b.flare_active() and b.flare > 0.1, "flare: burning (glare %.2f)" % b.flare)
	check(pl.heat > 0.5 or b.sheltered(pl.global_position), "flare: a bot in the open heats up (%.1f)" % pl.heat)
	var shelters: Array = (w.world_info.get("biome", {}) as Dictionary).get("shelters", [])
	check(not shelters.is_empty() and b.sheltered(shelters[0]["pos"]), "flare: hulls and domes are shelter")
	await _secs(3.5)
	check(not b.flare_active(), "flare: passes")


## Total hp of a robot's parts (hazard checks).
class HpSum:
	static func total_hp(r: Robot) -> float:
		var t := 0.0
		for slot in r.parts:
			if not bool(r.parts[slot].get("destroyed", false)):
				t += float(r.parts[slot]["hp"])
		return t
