class_name CourierUplink
extends Node
## C59 Courier Uplink: ship ONE find home mid-run.
##
## A rare terminal (data/events.json terminals.types.courier, placed by
## TerminalPlacer._add_courier, Outer Yard only). Hack it like any terminal;
## on success the dish starts a channel instead of an instant reward:
##   - the uplink fee (scrap_cost Scrap from cargo) is paid at once,
##   - the pilot must stay within `radius` metres for channel_seconds
##     (leaving pauses it; out for abandon_seconds drops the link and the
##     uplink locks out like a failed hack),
##   - it is loud: start_alert, alert_per_second while channelling and a
##     loot-noise ping at the dish every noise_every seconds (bots come),
##   - when it completes, the most valuable find in the cargo bag (one bag
##     entry: a part, a valuables stack or a mod) is banked to the stash at
##     once and saved, so it is safe even if the link is severed later.
## Raid clock: the uplink goes dark with the Outer Yard, and won't start a
## channel that can't finish before the link drops. Red Yard: no uplink
## there, and a pilot committed past the gate can't use one.
## Created by RaidEvents._reward; RaidEvents keeps `courier` (the live
## channel) and `courier_shipped` (names shipped this run) for the HUD,
## the maps and the LAST RUN line.

signal finished(ok: bool, what: String)

var director: Node            # RaidEvents
var terminal: HackTerminal
var info: Dictionary = {}
var pick_key: String = ""
var pick_name: String = ""
var pick_value: int = 0
var progress: float = 0.0     # seconds channelled
var out_time: float = 0.0     # seconds out of range in a row
var state: String = "channel" # channel | shipped | dropped
var time_scale: float = 1.0
var _noise_t: float = 0.0
var _beam: MeshInstance3D
var _ring: MeshInstance3D


static func cfg() -> Dictionary:
	return RaidEventDB.terminal_type("courier")


# ------------------------------------------------------------ static rules
## The bag entry the uplink would ship: the most valuable find. Parts you
## brought along (field swaps, the junk bot's own) never count. Mods are
## worth 0 to HaulValue, so they only go when nothing else is in the bag.
static func pick(p: PlayerRobot) -> Dictionary:
	if p == null:
		return {}
	var best: Dictionary = {}
	var bv := -1
	for e in p.cargo_entries():
		if String(e.get("kind", "")) == "part" and HaulValue._own(p, e.get("ref")):
			continue
		var v := HaulValue._found_value(p, e)
		if v > bv:
			bv = v
			best = e
	if not best.is_empty():
		best = best.duplicate()
		best["value"] = maxi(0, bv)
	return best


static func entry_name(e: Dictionary) -> String:
	var id := String(e.get("id", ""))
	match String(e.get("kind", "")):
		"part":
			return PartDB.part_name(id)
		"item":
			var n := int(e.get("count", 1))
			return Loot.item_name(id) + (" x%d" % n if n > 1 else "")
		"attachment":
			return Attachments.att_name(id)
	return id


## Why the uplink can't start a channel right now ("" = it can).
static func block_reason(dir: Node, p: PlayerRobot) -> String:
	var c := cfg()
	var w: Node = dir.get("world") if dir else null
	if dir and int(dir.get("courier_shipped").size()) >= int(c.get("per_run", 1)):
		return "Courier Uplink: one shipment per run, already sent"
	if w and bool(w.get("committed_red")):
		return "Courier Uplink: no signal from inside the Red Yard"
	var rc: Variant = w.get("raid_clock") if w else null
	if rc is RaidClock:
		var clock := rc as RaidClock
		if clock.outer_open_count() <= 0:
			return "Courier Uplink dark: the Outer Yard is offline"
		# The channel drops when the Outer Yard goes dark, not at raid end.
		var need := float(c.get("channel_seconds", 14.0)) + float(c.get("min_clock_seconds", 30.0))
		var left := clock.remaining - clock.outer_offline_at()
		if left < need:
			return "Courier Uplink: too late, a shipment needs %s and the Outer Yard goes dark in %s" % [RaidClock.fmt(need), RaidClock.fmt(maxf(0.0, left))]
	if p == null:
		return "Courier Uplink"
	if pick(p).is_empty():
		return "Courier Uplink: nothing in the bag to ship"
	var cost := int(c.get("scrap_cost", 15))
	if p.cargo_scrap < cost:
		return "Courier Uplink needs %d Scrap in cargo for the fee (you have %d)" % [cost, p.cargo_scrap]
	return ""


## Banks bag entry `key` to the stash right now (and saves). Returns its
## name, or "" if it is no longer in the bag.
static func ship(p: PlayerRobot, key: String) -> String:
	var e := CargoOps.entry(p, key)
	if e.is_empty():
		return ""
	var nm := entry_name(e)
	var got := CargoOps.take_out(p, key)
	match String(got.get("kind", "")):
		"part":
			var inst: Dictionary = got["ref"] if got.get("ref") is Dictionary else {}
			if Holds.is_container(inst):
				FieldSwap.settle_hold(p, inst)  # your own parts in its hold keep their identity
			if not inst.is_empty() and String(inst.get("id", "")) == String(got["id"]) \
					and (not bool(inst.get("plain", false)) or not Holds.is_empty(inst)):
				Holds.secure(inst)  # a shipped chassis goes home with its hold
				var mods := Attachments.mods_of(inst)
				for s in mods:
					var a: Dictionary = mods[s]
					a.erase("found")
					if GameState._att_uid_num(String(a.get("uid", ""))) <= 0:
						a["uid"] = GameState.claim_att_uid()
				var clean := inst.duplicate(true)
				clean.erase("plain")
				GameState.add_part(clean)
			else:
				GameState.add_part(String(got["id"]), randf_range(GameState.SALVAGE_CONDITION.x, GameState.SALVAGE_CONDITION.y))
		"item":
			LootVault.add_item(String(got["id"]), int(got.get("count", 1)))
			LootVault.save_game()
		"attachment":
			GameState.add_attachment(got["ref"])
	GameState.save_game()
	return nm


# ------------------------------------------------------------ channel
## Starts the channel at terminal t (called by RaidEvents after a won hack).
func begin(dir: Node, t: HackTerminal, p: PlayerRobot) -> bool:
	director = dir
	terminal = t
	info = cfg()
	var e := pick(p)
	if e.is_empty():
		return false
	pick_key = String(e["key"])
	pick_name = entry_name(e)
	pick_value = int(e.get("value", 0))
	p.cargo_scrap = maxi(0, p.cargo_scrap - int(info.get("scrap_cost", 15)))
	_alert(float(info.get("start_alert", 20.0)), "courier uplink")
	_noise()
	var col := t.color
	_beam = EventFx.beam(t, col, 70.0, 0.35, 0.3)
	_ring = EventFx.ground_ring(t, radius(), col, 0.35)
	_ring.top_level = true
	_ring.global_position = Vector3(t.global_position.x, 0.12, t.global_position.z)
	t.set_channel(0.0, pick_name)
	return true


func radius() -> float:
	return float(info.get("radius", 9.0))


func seconds() -> float:
	return maxf(0.5, float(info.get("channel_seconds", 14.0)))


func fraction() -> float:
	return clampf(progress / seconds(), 0.0, 1.0)


func in_range(p: Node3D) -> bool:
	if p == null or terminal == null:
		return false
	var a := p.global_position
	var b := terminal.global_position
	return Vector2(a.x - b.x, a.z - b.z).length() <= radius()


func _process(delta: float) -> void:
	if state != "channel" or director == null:
		return
	if bool(director.call("_run_over")):
		_drop("run over")
		return
	var p := director.call("_player") as PlayerRobot
	if p == null or p.dead or not is_instance_valid(terminal):
		_drop("link lost")
		return
	var rc: Variant = director.get("world").get("raid_clock") if director.get("world") else null
	if rc is RaidClock and (rc as RaidClock).outer_open_count() <= 0:
		_drop("the Outer Yard went dark")
		return
	var dt := delta * time_scale
	if in_range(p):
		out_time = 0.0
		progress += dt
	else:
		out_time += dt
		if out_time >= float(info.get("abandon_seconds", 8.0)):
			_drop("left the uplink")
			return
	_alert(float(info.get("alert_per_second", 1.0)) * dt, "")
	_noise_t += dt
	if _noise_t >= float(info.get("noise_every", 4.0)):
		_noise_t = 0.0
		_noise()
	if _beam:
		_beam.scale = Vector3.ONE * (0.8 + 0.4 * absf(sin(progress * 5.0)))
	terminal.set_channel(fraction(), pick_name, out_time > 0.0)
	if progress >= seconds():
		_complete(p)


func _complete(p: PlayerRobot) -> void:
	var nm := ship(p, pick_key)
	if nm == "":
		# The pick left the bag mid-channel (dropped, stowed in a hold): ship
		# whatever is best now.
		var e := pick(p)
		if not e.is_empty():
			nm = ship(p, String(e["key"]))
	if nm == "":
		_drop("nothing left to ship")
		return
	pick_name = nm
	state = "shipped"
	_cleanup()
	terminal.set_state("done")
	finished.emit(true, nm)


func _drop(why: String) -> void:
	if state != "channel":
		return
	state = "dropped"
	_cleanup()
	if is_instance_valid(terminal):
		var lock := float(RaidEventDB.hack_cfg().get("lockout_seconds", 25.0))
		terminal.set_state("locked", lock)
	finished.emit(false, why)


func _cleanup() -> void:
	if _beam and is_instance_valid(_beam):
		_beam.queue_free()
	if _ring and is_instance_valid(_ring):
		_ring.queue_free()
	_beam = null
	_ring = null
	if is_instance_valid(terminal):
		terminal.set_channel(-1.0, "")


func _alert(amount: float, reason: String) -> void:
	var w: Node = director.get("world") if director else null
	if w and w.has_method("add_alert") and amount > 0.0:
		w.call("add_alert", amount, reason)


func _noise() -> void:
	var w: Node = director.get("world") if director else null
	if w and w.has_method("on_loot_noise") and is_instance_valid(terminal):
		w.call("on_loot_noise", terminal.global_position, float(info.get("noise", 0.7)))


## Map marker extras: the channel ring on both maps.
func markers() -> Array:
	if state != "channel" or not is_instance_valid(terminal):
		return []
	var p := Vector2(terminal.global_position.x, terminal.global_position.z)
	return [{"pos": p, "kind": "uplink", "color": terminal.color, "radius": radius(),
		"label": "UPLINK %d%%" % int(fraction() * 100.0), "pin": true}]


func objective() -> String:
	if state != "channel":
		return ""
	if out_time > 0.0:
		return "UPLINK PAUSED: get back to the dish (%ds)" % ceili(float(info.get("abandon_seconds", 8.0)) - out_time)
	return "UPLINK %d%%: shipping %s home. Hold the dish." % [int(fraction() * 100.0), pick_name]
