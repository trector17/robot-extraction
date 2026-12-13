class_name RaidClock
extends Node
## Raid clock (Tyler, 2026-12-13; decision D3). The raid has a fixed length
## (data/maps.json "raid_clock"). As it counts down, the Outer Yard
## extracts close one by one, each announced `warning_seconds` ahead. Once
## the last Outer Yard extract closes (about 10 minutes left), the only way
## out is a Red Yard call-in lift, so pilots who stayed in the Outer Yard
## have to go through a one-way gate into the PvP zone to extract.
## When the clock hits 0 the link is severed: DeployWorld.end_run(false)
## with the zone's normal death rule.
##
## Self-contained: DeployWorld creates it after the extracts are built and
## listens to the signals for banners and the log. Extract visuals and
## state live in ExtractPoint (set_closing / close_for_good). The HUD timer
## is RaidClockWidget, added to the HUD by attach_widget().

signal warning(point: ExtractPoint, seconds: float)  # an Outer Yard extract closes soon
signal extract_closed(point: ExtractPoint, left_open: int)  # left_open = Outer Yard extracts still open
signal outer_offline()                                # the last Outer Yard extract just closed
signal final_warning(seconds: float)                  # little time left in the raid
signal expired()                                      # 0:00, link severed

var total: float = 1800.0
var remaining: float = 1800.0
var warning_seconds: float = 60.0
var final_warning_seconds: float = 120.0
## [{point: ExtractPoint, at: float (seconds remaining when it closes), warned: bool, done: bool}]
## sorted by `at`, descending (the first entry closes first).
var schedule: Array = []
var running: bool = true
var is_expired: bool = false
var _final_warned: bool = false


## `points` are the run's ExtractPoints; only Outer Yard ones get scheduled.
func setup(cfg: Dictionary, points: Array, rng: RandomNumberGenerator) -> void:
	total = float(cfg.get("total_seconds", 1800))
	remaining = total
	warning_seconds = float(cfg.get("warning_seconds", 60))
	final_warning_seconds = float(cfg.get("final_warning_seconds", 120))
	var outer: Array = []
	for p in points:
		if p is ExtractPoint and (p as ExtractPoint).zone != "red":
			outer.append(p)
	if String(cfg.get("close_order", "random")) == "random":
		# Fisher-Yates with the run's rng so a seeded run is repeatable.
		for i in range(outer.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var t: Variant = outer[i]
			outer[i] = outer[j]
			outer[j] = t
	var marks: Array = (cfg.get("outer_close_remaining", []) as Array).duplicate()
	marks.sort()
	marks.reverse()
	if marks.is_empty():
		return
	for i in outer.size():
		# More extracts than marks: the extras share the last mark.
		var at := float(marks[mini(i, marks.size() - 1)])
		schedule.append({"point": outer[i], "at": clampf(at, 0.0, total), "warned": false, "done": false})


func _process(delta: float) -> void:
	var w := get_parent()
	if w != null and bool(w.get("run_over")):
		return
	if running and not is_expired:
		advance(delta)


## Moves the clock forward. Tests call this to skip ahead.
func advance(seconds: float) -> void:
	if is_expired:
		return
	remaining = maxf(0.0, remaining - seconds)
	for e in schedule:
		if e["done"]:
			continue
		var p: ExtractPoint = e["point"]
		if not is_instance_valid(p):
			e["done"] = true
			continue
		var left := remaining - float(e["at"])
		if left <= 0.0:
			e["done"] = true
			p.close_for_good()
			var open_now := outer_open_count()
			extract_closed.emit(p, open_now)
			if open_now == 0:
				outer_offline.emit()
		elif left <= warning_seconds:
			p.set_closing(left)
			if not e["warned"]:
				e["warned"] = true
				warning.emit(p, left)
	if not _final_warned and remaining <= final_warning_seconds and remaining > 0.0:
		_final_warned = true
		final_warning.emit(remaining)
	if remaining <= 0.0:
		is_expired = true
		expired.emit()


func outer_open_count() -> int:
	var n := 0
	for e in schedule:
		if not e["done"]:
			n += 1
	return n


## The next Outer Yard extract to close, as {point, in} (seconds until it
## closes), or {} once they are all gone.
func next_closure() -> Dictionary:
	for e in schedule:
		if not e["done"] and is_instance_valid(e["point"]):
			return {"point": e["point"], "in": maxf(0.0, remaining - float(e["at"]))}
	return {}


## Seconds left on the clock when the Outer Yard goes dark (0 if it never does).
func outer_offline_at() -> float:
	var lowest := INF
	for e in schedule:
		lowest = minf(lowest, float(e["at"]))
	return 0.0 if lowest == INF else lowest


func attach_widget(hud: CanvasLayer) -> RaidClockWidget:
	var w := RaidClockWidget.new()
	w.clock = self
	w.name = "RaidClockWidget"
	hud.add_child(w)
	return w


## 1234.5 -> "20:34"; under a minute -> "0:45".
static func fmt(seconds: float) -> String:
	var s := maxi(0, ceili(seconds))
	return "%d:%02d" % [s / 60, s % 60]
