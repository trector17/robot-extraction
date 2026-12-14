class_name HubEvents
extends RefCounted
## C101: scheduled hub events. The hub keeps its own clock (one hub day =
## cycle_minutes real minutes, see data/hub/hub_events.json) and each hub day
## rolls a small schedule from its day number, so the lineup is the same for
## every pilot at the same moment:
##   fight_night    THE RING: ranked win purses x purse_mult, exhibition pools
##                  with house_fee (no cut by default), a packed crowd
##   gearhead_sale  GEARHEAD'S: discount on the best part(s) of today's shelf
##   qm_sale        QUARTERMASTER: discount on a couple of supply lines
##   happy_hour     LUCKY BOLT: bonus Chips on every Chip bought at the cage
## Pure logic (no nodes). The world side is scripts/hub/modules/event_board.gd
## (the plaza events board, venue banners, PA calls).
##
## For the news ticker / morning paper: headlines() -> [{text, kind}] and
## today_lines() give ready-made lines about what is on and what is next.

const DATA_PATH := "res://data/hub/hub_events.json"

## Tests pin the clock here (unix seconds); < 0 = the real clock.
static var now_override: float = -1.0
## The hub test suite turns events off so prices and purses stay at base.
static var enabled: bool = true
static var _data: Dictionary = {}
static var _cache_day: int = -2147483648
static var _cache: Array = []


static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(DATA_PATH, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(f.get_as_text()) if f else null
		_data = parsed if parsed is Dictionary else {}
	return _data


static func def(id: String) -> Dictionary:
	for e in data().get("events", []):
		if String(e.get("id", "")) == id:
			return e
	return {}


static func color(id: String) -> Color:
	var c: Array = def(id).get("color", [1, 1, 1])
	return Color(float(c[0]), float(c[1]), float(c[2]))


# ------------------------------------------------------------------ clock
static func now() -> float:
	return now_override if now_override >= 0.0 else Time.get_unix_time_from_system()


## Real seconds in one hub day.
static func day_seconds() -> float:
	return maxf(60.0, float(data().get("cycle_minutes", 60)) * 60.0)


static func day_index(t: float = -1.0) -> int:
	if t < 0.0:
		t = now()
	return int(floor(t / day_seconds()))


## Hub-clock minute of the day, 0..1440.
static func hub_minute(t: float = -1.0) -> float:
	if t < 0.0:
		t = now()
	return fposmod(t, day_seconds()) / day_seconds() * 1440.0


## "19:40" on the hub clock.
static func clock_text(t: float = -1.0) -> String:
	var m := int(hub_minute(t))
	return "%02d:%02d" % [m / 60, m % 60]


static func _hhmm(minute: int) -> String:
	return "%02d:%02d" % [(minute / 60) % 24, minute % 60]


## Real unix time of hub minute m on hub day d.
static func at(d: int, minute: float) -> float:
	return float(d) * day_seconds() + minute / 1440.0 * day_seconds()


# --------------------------------------------------------------- schedule
## The events of hub day d, by start: [{id, title, venue, start, end, day}]
## (start/end in hub minutes). Deterministic for d.
static func schedule(d: int) -> Array:
	if d == _cache_day:
		return _cache
	var out: Array = []
	for e in data().get("events", []):
		var id := String(e.get("id", ""))
		var rng := RandomNumberGenerator.new()
		rng.seed = hash("hub_events|%d|%s" % [d, id])
		if rng.randf() >= float(e.get("chance", 1.0)):
			continue
		var sh: Array = e.get("start_hours", [12, 12])
		var start := rng.randi_range(int(sh[0]), int(sh[1])) * 60
		var end := mini(1440, start + int(round(float(e.get("hours", 2)) * 60.0)))
		out.append({"id": id, "title": String(e.get("title", id)), "venue": String(e.get("venue", "")),
			"start": start, "end": end, "day": d})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["start"]) < int(b["start"]))
	_cache_day = d
	_cache = out
	return out


## Events running at time t.
static func active(t: float = -1.0) -> Array:
	if not enabled:
		return []
	if t < 0.0:
		t = now()
	var m := hub_minute(t)
	var out: Array = []
	for ev in schedule(day_index(t)):
		if m >= float(ev["start"]) and m < float(ev["end"]):
			out.append(ev)
	return out


## The running event with this id, or {}.
static func live(id: String, t: float = -1.0) -> Dictionary:
	for ev in active(t):
		if String(ev["id"]) == id:
			return ev
	return {}


static func is_live(id: String, t: float = -1.0) -> bool:
	return not live(id, t).is_empty()


## Events still to come: the rest of today, then tomorrow's (n at most).
static func upcoming(t: float = -1.0, n: int = 4) -> Array:
	if t < 0.0:
		t = now()
	var d := day_index(t)
	var m := hub_minute(t)
	var out: Array = []
	for ev in schedule(d):
		if float(ev["start"]) > m:
			out.append(ev)
	for ev in schedule(d + 1):
		out.append(ev)
	return out.slice(0, n)


## Real seconds from t until the event starts (<= 0 once it has).
static func secs_to_start(ev: Dictionary, t: float = -1.0) -> float:
	return at(int(ev["day"]), float(ev["start"])) - (now() if t < 0.0 else t)


## Real seconds from t until the event ends.
static func secs_left(ev: Dictionary, t: float = -1.0) -> float:
	return at(int(ev["day"]), float(ev["end"])) - (now() if t < 0.0 else t)


## "4:05" (real minutes:seconds).
static func mmss(secs: float) -> String:
	var s := maxi(0, int(ceil(secs)))
	return "%d:%02d" % [s / 60, s % 60]


## "19:00-23:00" on the hub clock.
static func window_text(ev: Dictionary) -> String:
	return "%s-%s" % [_hhmm(int(ev["start"])), _hhmm(int(ev["end"]))]


# ---------------------------------------------------------------- effects
## Ranked win purse multiplier (1.0 unless Fight Night is on).
static func purse_mult(t: float = -1.0) -> float:
	return float(def("fight_night").get("purse_mult", 1.0)) if is_live("fight_night", t) else 1.0


## Exhibition pool house cut right now (base outside Fight Night).
static func house_fee(base: float, t: float = -1.0) -> float:
	return float(def("fight_night").get("house_fee", base)) if is_live("fight_night", t) else base


## Extra fans in the Ring stands right now.
static func extra_crowd(t: float = -1.0) -> int:
	return int(def("fight_night").get("extra_crowd", 0)) if is_live("fight_night", t) else 0


## Bonus Chips for buying n Chips at the cage right now.
static func chip_bonus(n: int, t: float = -1.0) -> int:
	if n <= 0 or not is_live("happy_hour", t):
		return 0
	return int(floor(float(n) * float(def("happy_hour").get("chip_bonus", 0.0))))


static func discount(id: String) -> float:
	return clampf(float(def(id).get("discount", 0.0)), 0.0, 0.9)


## The part(s) Gearhead's has on flash sale on hub day d: the highest tier
## of today's shelf (ties broken by the day seed).
static func gearhead_items(d: int = -2147483648) -> Array:
	if d == -2147483648:
		d = day_index()
	var stock: Array = VendorLogic.daily_stock()
	var ids: Array = []
	for e in stock:
		ids.append(String(e["id"]))
	ids.sort()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("hub_events_gh|%d" % d)
	var keyed: Array = []
	for id in ids:
		keyed.append([int(PartDB.get_part(id).get("tier", 0)), rng.randf(), id])
	keyed.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0] if a[0] != b[0] else a[1] < b[1])
	var out: Array = []
	for k in mini(int(def("gearhead_sale").get("items", 1)), keyed.size()):
		out.append(String(keyed[k][2]))
	return out


## Quartermaster lines on sale on hub day d (only lines with no rank lock).
static func qm_items(d: int = -2147483648) -> Array:
	if d == -2147483648:
		d = day_index()
	var ids: Array = []
	for e in Quartermaster.stock():
		if not e.has("rank"):
			ids.append(String(e["id"]))
	ids.sort()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("hub_events_qm|%d" % d)
	var out: Array = []
	for k in mini(int(def("qm_sale").get("items", 1)), ids.size()):
		out.append(ids.pop_at(rng.randi_range(0, ids.size() - 1)))
	return out


static func _sale_price(base: int, event_id: String) -> int:
	return maxi(1, int(round(float(base) * (1.0 - discount(event_id)))))


## Gearhead's shelf price for part id right now (base = VendorLogic.buy_price).
static func gearhead_price(id: String, base: int, t: float = -1.0) -> int:
	if gearhead_off(id, t) <= 0.0:
		return base
	return _sale_price(base, "gearhead_sale")


## Discount (0..1) on part id at Gearhead's right now.
static func gearhead_off(id: String, t: float = -1.0) -> float:
	var ev := live("gearhead_sale", t)
	if ev.is_empty() or not gearhead_items(int(ev["day"])).has(id):
		return 0.0
	return discount("gearhead_sale")


## Quartermaster price for line id right now.
static func qm_price(id: String, base: int, t: float = -1.0) -> int:
	if qm_off(id, t) <= 0.0:
		return base
	return _sale_price(base, "qm_sale")


static func qm_off(id: String, t: float = -1.0) -> float:
	var ev := live("qm_sale", t)
	if ev.is_empty() or not qm_items(int(ev["day"])).has(id):
		return 0.0
	return discount("qm_sale")


# ------------------------------------------------------------------ text
## What the event offers, e.g. "30% off Siege Body".
static func blurb(ev: Dictionary) -> String:
	var id := String(ev["id"])
	var e := def(id)
	var b := String(e.get("blurb", ""))
	match id:
		"gearhead_sale":
			var names: Array = []
			for pid in gearhead_items(int(ev["day"])):
				names.append(PartDB.part_name(String(pid)))
			return b % [int(round(discount(id) * 100.0)), " + ".join(names) if not names.is_empty() else "the shelf"]
		"qm_sale":
			var names: Array = []
			for qid in qm_items(int(ev["day"])):
				names.append(Quartermaster.display_name(Quartermaster.entry(String(qid))))
			return b % [int(round(discount(id) * 100.0)), " + ".join(names)]
		"happy_hour":
			return b % int(round(float(e.get("chip_bonus", 0.0)) * 100.0))
	return b


## One line per event for a status display: "NOW", "in 4:05" or "done".
static func status(ev: Dictionary, t: float = -1.0) -> String:
	if t < 0.0:
		t = now()
	if secs_to_start(ev, t) > 0.0:
		return "in " + mmss(secs_to_start(ev, t))
	if secs_left(ev, t) > 0.0:
		return "NOW  " + mmss(secs_left(ev, t)) + " left"
	return "done"


## Ticker / paper headlines: [{text, kind: "event"}], running events first.
static func headlines(t: float = -1.0) -> Array:
	if not enabled:
		return []
	if t < 0.0:
		t = now()
	var out: Array = []
	for ev in active(t):
		out.append({"text": "%s NOW at %s: %s (%s left)" % [ev["title"], ev["venue"], blurb(ev), mmss(secs_left(ev, t))], "kind": "event", "id": ev["id"]})
	for ev in upcoming(t, 2):
		out.append({"text": "COMING UP at %s: %s in %s, %s" % [ev["venue"], ev["title"], mmss(secs_to_start(ev, t)), blurb(ev)], "kind": "event", "id": ev["id"]})
	return out


## Today's lineup as plain lines (for a newspaper column).
static func today_lines(t: float = -1.0) -> Array:
	var out: Array = []
	for ev in schedule(day_index(t)):
		out.append("%s  %s at %s: %s" % [window_text(ev), ev["title"], ev["venue"], blurb(ev)])
	return out
