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
signal low_time(seconds: float)                       # 60 s and 30 s left (Tyler 12/19: an alert like supply drops)
signal expired()                                      # 0:00, link severed
signal last_call_warning(seconds: float)              # the last moment to call a lift is close
signal lifts_grounded()                               # too late to call any lift that isn't already coming

## A Red Yard lift called with less time left than this can't arrive and
## be held before 0:00 (playtest 2, RAID-1). Calls are refused after that.
const LIFT_MARGIN := 3.0
const LAST_CALL_WARNING := 30.0

var total: float = 1800.0
var remaining: float = 1800.0
var warning_seconds: float = 60.0
var final_warning_seconds: float = 120.0
## [{point: ExtractPoint, at: float (seconds remaining when it closes), warned: bool, done: bool}]
## sorted by `at`, descending (the first entry closes first).
var schedule: Array = []
var running: bool = true
var is_expired: bool = false
var hold_seconds: float = 5.0    # extract hold, set by DeployWorld (perks change it)
var world: Node = null           # DeployWorld, to see whether the player is mid-extract
var _final_warned: bool = false
const LOW_TIME_MARKS: Array[float] = [60.0, 30.0]
var _low_fired: Array[float] = []
var _last_call_warned: bool = false
var _grounded: bool = false
var _lifts: Array = []           # Red Yard call-in ExtractPoints


## `points` are the run's ExtractPoints; only Outer Yard ones get scheduled.
func setup(cfg: Dictionary, points: Array, rng: RandomNumberGenerator) -> void:
	total = float(cfg.get("total_seconds", 1800))
	remaining = total
	warning_seconds = float(cfg.get("warning_seconds", 60))
	final_warning_seconds = float(cfg.get("final_warning_seconds", 120))
	var outer: Array = []
	for p in points:
		if p is ExtractPoint and (p as ExtractPoint).kind == "crate":
			continue  # crate lifts (Tyler 12/16) aren't pilot exits: they stay up all raid
		if p is ExtractPoint and (p as ExtractPoint).zone != "red":
			outer.append(p)
		elif p is ExtractPoint and (p as ExtractPoint).mode == "call_in":
			_lifts.append(p)
			(p as ExtractPoint).raid_clock = self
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
	# C47: only some Outer Yard exits are live. Fewer exits than marks use
	# the latest marks, so the Outer Yard still goes dark at the lowest one.
	var skip := maxi(0, marks.size() - outer.size())
	for i in outer.size():
		# More extracts than marks: the extras share the last mark.
		var at := float(marks[mini(i + skip, marks.size() - 1)])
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
		if left <= 0.0 and _player_holding(p) and left > -hold_seconds - 0.5:
			p.set_closing(0.0)  # playtest 2, RAID-2: an extraction already under way finishes
			continue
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
	if not _lifts.is_empty():
		var to_cutoff := remaining - lift_need()
		if not _last_call_warned and to_cutoff <= LAST_CALL_WARNING and to_cutoff > 0.0:
			_last_call_warned = true
			last_call_warning.emit(to_cutoff)
		if not _grounded and to_cutoff <= 0.0 and remaining > 0.0:
			_grounded = true
			_last_call_warned = true
			lifts_grounded.emit()
	if not _final_warned and remaining <= final_warning_seconds and remaining > 0.0:
		_final_warned = true
		final_warning.emit(remaining)
	var crossed := -1.0
	for mark in LOW_TIME_MARKS:
		if remaining <= mark and remaining > 0.0 and not _low_fired.has(mark):
			_low_fired.append(mark)
			crossed = mark if crossed < 0.0 else minf(crossed, mark)
	if crossed > 0.0:
		low_time.emit(remaining)   # one alert even if a big skip crossed both marks
	if remaining <= 0.0:
		is_expired = true
		expired.emit()


## Seconds the fastest lift needs from the call to a finished extract:
## the last moment any lift can still be called. Each lift also checks its
## own call time (can_call), so a slower one shows TOO LATE earlier.
func lift_need() -> float:
	var need := INF
	for p in _lifts:
		if is_instance_valid(p):
			need = minf(need, (p as ExtractPoint).call_seconds)
	if need == INF:
		need = 0.0
	return need + hold_seconds + LIFT_MARGIN


## True while a lift called now still arrives and can be held before 0:00.
func can_call(p: ExtractPoint) -> bool:
	return remaining >= p.call_seconds + hold_seconds + LIFT_MARGIN


## Seconds until the last moment a lift can be called (<= 0: too late).
func last_call_in() -> float:
	return remaining - lift_need()


func _player_holding(p: ExtractPoint) -> bool:
	if world == null or not is_instance_valid(world):
		return false
	var pl: Variant = world.get("player")
	return float(world.get("extract_timer")) > 0.0 and pl is Node3D and is_instance_valid(pl) and p.contains((pl as Node3D).global_position)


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


## C121: the raid time (seconds left on the clock) at which `p` goes dark,
## or -1 when it isn't on the schedule (Red Yard lifts, unscheduled exits).
func close_at(p: Object) -> float:
	for e in schedule:
		if e["point"] == p:
			return float(e["at"])
	return -1.0


## C121: short HUD tag for a beacon: its first word, upper case
## ("Rust Town Beacon" -> "RUST"), at most 7 letters.
static func short_name(display_name: String) -> String:
	var words := display_name.strip_edges().split(" ", false)
	if words.is_empty():
		return "?"
	return String(words[0]).to_upper().left(7)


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
