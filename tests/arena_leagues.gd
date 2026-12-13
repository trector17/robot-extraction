extends Node
## Ring league rival picker (a tool, not a CI suite: no _test in the name).
## Rolls many random part-tier-capped builds per weight class, rates each
## against the free starter build with ArenaSim, and keeps a spread of
## matchups (see TARGETS) so the low Ring divisions are a fair fight rather
## than a walkover. Writes data/hub/arena_leagues.json (ArenaRivals.LEAGUES_PATH).
## Re-run arena_calibrate afterwards (the ratings fingerprint changes).
##
## Run:  godot --headless --path . res://tests/arena_leagues.tscn

## part tier cap -> the starter's win chance wanted against each rival in a
## class (one rival per entry).
const TARGETS := {2: [0.7, 0.5, 0.3], 3: [0.4, 0.2]}
const CANDIDATES := 90
const FIGHTS := 20


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var starter := PartDB.starter_loadout.duplicate()
	var out: Array = []
	var t0 := Time.get_ticks_msec()
	for cap in TARGETS:
		for cls in ArenaRivals.CLASSES:
			var rng := RandomNumberGenerator.new()
			rng.seed = ("league-pick-%d-%s" % [cap, cls]).hash()
			var cands: Array = []
			var seen := {}
			for k in CANDIDATES:
				var lo := ArenaRivals.random_build(rng, cls, int(cap))
				var dress := RandomNumberGenerator.new()
				dress.seed = rng.randi()
				lo = ArenaRivals.dress_build(lo, dress, int(cap))
				var key := JSON.stringify(lo, "", true)
				if seen.has(key) or ArenaRivals.weight_class(lo) != cls or ArenaRivals.max_tier(lo) > int(cap):
					continue
				seen[key] = true
				var insts := ArenaRivals.rival_instances(lo, dress)
				var p := ArenaCalibration.estimate(starter, {}, lo, insts, FIGHTS, k)
				cands.append({"lo": lo, "p": p})
			for target in TARGETS[cap]:
				var best := -1
				for i in cands.size():
					if best < 0 or absf(float(cands[i]["p"]) - float(target)) < absf(float(cands[best]["p"]) - float(target)):
						best = i
				if best < 0:
					continue
				var c: Dictionary = cands[best]
				cands.remove_at(best)
				print("cap %d %-6s target %.2f got %.2f  %s" % [cap, cls, target, float(c["p"]), ArenaRivals.build_summary(c["lo"])])
				out.append({"cap": int(cap), "cls": cls, "starter_p": snappedf(float(c["p"]), 0.01), "loadout": c["lo"]})
	var f := FileAccess.open(ArenaRivals.LEAGUES_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify({
		"_readme": "Ring league rivals (playtest 2 ECON-3): builds capped at a part tier so the low Fame divisions draw rivals on low-tier parts. Picked by tests/arena_leagues.tscn for a spread of matchups against the free starter build (starter_p = the starter's sim win chance). Ids are L<cap>_<n> in file order per cap.",
		"leagues": out}, "  "))
	f.close()
	print("wrote %s (%d rivals) in %.1f s" % [ArenaRivals.LEAGUES_PATH, out.size(), (Time.get_ticks_msec() - t0) / 1000.0])
	get_tree().quit()
