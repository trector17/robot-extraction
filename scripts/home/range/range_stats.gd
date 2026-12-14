class_name RangeStats
extends RefCounted
## C71 Firing Range numbers: what your build did to the dummies this session.
## Pure bookkeeping (no nodes), so the range world, the booth screen and the
## tests share it.
##
##   var s := RangeStats.new(5.0)
##   s.shot("weapon_l", t)            # a weapon fired (beams/flamers: a 10 Hz tick)
##   s.hit("weapon_l", 12.5, t)       # damage that landed on a target
##   s.heat(72.0, false)              # sample the robot's heat each frame
##   s.dps(t)                         # rolling DPS over the last `window` s
##   s.summary(t)                     # the saved report (booth screen)
##
## The Scrapline has no ammo counter: weapons are limited by heat, so the
## "ammo" column is shots fired per arm plus heat per shot.

const ARMS := ["weapon_l", "weapon_r"]

var window: float = 5.0
var arms: Dictionary = {}          # slot -> {damage, hits, shots, breaks}
var other_damage: float = 0.0      # burn, splash after the weapon changed, abilities
var total: float = 0.0
var first_t: float = -1.0          # time of the first shot or hit
var last_t: float = 0.0
var peak_dps: float = 0.0
var heat_now: float = 0.0
var heat_peak: float = 0.0
var overheats: int = 0
var kills: int = 0
var _events: Array = []            # [t, amount] inside the window
var _was_shut: bool = false


func _init(p_window: float = 5.0) -> void:
	window = maxf(0.5, p_window)
	reset()


func reset() -> void:
	arms = {}
	for a in ARMS:
		arms[a] = {"damage": 0.0, "hits": 0, "shots": 0, "breaks": 0}
	other_damage = 0.0
	total = 0.0
	first_t = -1.0
	last_t = 0.0
	peak_dps = 0.0
	heat_peak = heat_now
	overheats = 0
	kills = 0
	_events.clear()


func _start(t: float) -> void:
	if first_t < 0.0:
		first_t = t
	last_t = maxf(last_t, t)


func shot(slot: String, t: float) -> void:
	if not arms.has(slot):
		return
	_start(t)
	arms[slot]["shots"] = int(arms[slot]["shots"]) + 1


## Damage that landed. slot "" (or not an arm) goes to other_damage.
func hit(slot: String, amount: float, t: float, broke: bool = false) -> void:
	if amount <= 0.0:
		return
	_start(t)
	total += amount
	if arms.has(slot):
		var a: Dictionary = arms[slot]
		a["damage"] = float(a["damage"]) + amount
		a["hits"] = int(a["hits"]) + 1
		if broke:
			a["breaks"] = int(a["breaks"]) + 1
	else:
		other_damage += amount
	_events.append([t, amount])
	peak_dps = maxf(peak_dps, dps(t))


func kill() -> void:
	kills += 1


## Heat sample (0..100). `shut` is true while the robot is overheated; each
## new shutdown counts once.
func heat(value: float, shut: bool) -> void:
	heat_now = value
	heat_peak = maxf(heat_peak, value)
	if shut and not _was_shut:
		overheats += 1
	_was_shut = shut


## Rolling DPS: damage that landed in the last `window` seconds / window.
## Early on (less than a window since the first shot) it divides by the time
## so far, at least one second, so the first burst reads right.
func dps(t: float) -> float:
	while not _events.is_empty() and float(_events[0][0]) < t - window:
		_events.pop_front()
	var sum := 0.0
	for e in _events:
		sum += float(e[1])
	var span := window
	if first_t >= 0.0:
		span = clampf(t - first_t, 1.0, window)
	return sum / span


## Average DPS from the first shot to the last hit.
func session_dps() -> float:
	if first_t < 0.0:
		return 0.0
	return total / maxf(1.0, last_t - first_t)


func accuracy(slot: String) -> float:
	var a: Dictionary = arms.get(slot, {})
	var shots := int(a.get("shots", 0))
	return clampf(float(a.get("hits", 0)) / float(shots), 0.0, 1.0) if shots > 0 else 0.0


## The report saved for the booth screen (HubState.flags.range.last).
func summary(t: float, names: Dictionary = {}) -> Dictionary:
	var out := {
		"total": snappedf(total, 0.1), "peak_dps": snappedf(peak_dps, 0.1), "avg_dps": snappedf(session_dps(), 0.1),
		"heat_peak": snappedf(heat_peak, 0.1), "overheats": overheats, "kills": kills,
		"time": snappedf(maxf(0.0, t - first_t) if first_t >= 0.0 else 0.0, 0.1), "arms": {},
	}
	for s in ARMS:
		var a: Dictionary = arms[s]
		out["arms"][s] = {"name": String(names.get(s, "")), "damage": snappedf(float(a["damage"]), 0.1),
			"hits": int(a["hits"]), "shots": int(a["shots"]), "breaks": int(a["breaks"])}
	return out


## Board text (in the range and on the booth screen), from a summary() or
## live values. live_dps < 0 hides the live line (booth screen).
static func board_text(sm: Dictionary, live_dps: float = -1.0, heat_now_v: float = -1.0) -> String:
	var lines: Array[String] = []
	if live_dps >= 0.0:
		lines.append("DPS %5.1f    PEAK %5.1f    TOTAL %d" % [live_dps, float(sm.get("peak_dps", 0.0)), int(sm.get("total", 0.0))])
	else:
		lines.append("PEAK DPS %.1f    AVG %.1f    TOTAL %d" % [float(sm.get("peak_dps", 0.0)), float(sm.get("avg_dps", 0.0)), int(sm.get("total", 0.0))])
	var arms_d: Dictionary = sm.get("arms", {})
	for s in ARMS:
		var a: Dictionary = arms_d.get(s, {})
		var nm := String(a.get("name", ""))
		var side := "L" if s == "weapon_l" else "R"
		if nm == "":
			lines.append("%s  --  no weapon" % side)
			continue
		# Beams, flamers and splash can land more hits than trigger pulls:
		# the hit rate is capped at every shot landing.
		var shots := int(a.get("shots", 0))
		var landed := mini(int(a.get("hits", 0)), shots)
		var acc := 100.0 * float(landed) / float(shots) if shots > 0 else 0.0
		lines.append("%s  %s   %d dmg   %d/%d shots hit (%d%%)" % [side, nm.to_upper(), int(a.get("damage", 0.0)), landed, shots, int(round(acc))])
	var heat_line := "HEAT PEAK %d%%    OVERHEATS %d" % [int(sm.get("heat_peak", 0.0)), int(sm.get("overheats", 0))]
	if heat_now_v >= 0.0:
		heat_line = "HEAT %d%%    " % int(heat_now_v) + heat_line
	lines.append(heat_line)
	return "\n".join(lines)
