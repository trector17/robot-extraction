class_name FameCrowd
extends Node
## C95 (H39): Fame changes the hub. The higher your Fame rank, the more the
## plaza crowd notices you: from Regular they turn to look and wave, from
## Contender they point and the chat groups lean in to whisper about you,
## from Headliner they cheer and fans walk up and ask for an autograph
## (sign it with E; the fan tips a few Credits). Newcomers walk by unseen.
## Tuning: "hub" in data/hub/fame_ranks.json. Runs after PlazaCrowd each
## frame (process_priority) so its poses win over the walk cycle.

const AUTOGRAPH_REACH := 2.3     # fan stops and asks this close to you
const AUTOGRAPH_GIVE_UP := 7.0   # you walked this far away: the fan gives up
const AUTOGRAPH_WAIT := 16.0     # seconds a fan waits for your signature
const APPROACH_TIMEOUT := 14.0

class Reaction:
	var node: Node3D
	var parts: Dictionary
	var kind := "look"
	var t := 0.0
	var walker := false
	var carry := false
	var w := 0.0      # pose blend: eases in, and out over the last 0.3 s

var hub: Hub
var crowd: PlazaCrowd
var rng := RandomNumberGenerator.new()
var reactions: Array[Reaction] = []
var _pad_w := 0.0      # how far the fan has raised the autograph pad
## Reactions started this session, by kind (tests and tuning).
var counts: Dictionary = {}
var fan: Node3D                  # autograph seeker, or null
var fan_state := ""              # "" | approach | ask | thanks
var signed: int = 0
var _fan_t := 0.0
var _fan_it: HubInteractable
var _check_t := 0.0
var _auto_cd := 12.0          # first fan comes a little after you arrive
var _time := 0.0
var _last_line := ""
var _last: Dictionary = {}       # node instance id -> time of its last reaction


func _init() -> void:
	name = "FameCrowd"
	process_priority = 100
	rng.seed = 9539


# ------------------------------------------------------------------ data
static func cfg() -> Dictionary:
	return FameRank.data().get("hub", {})


static func _per_rank(key: String, r: int, fallback: float) -> float:
	var arr: Array = cfg().get(key, [])
	if arr.is_empty():
		return fallback
	return float(arr[clampi(r, 0, arr.size() - 1)])


## Metres within which plaza NPCs notice a pilot of rank r (0 = nobody).
static func react_dist(r: int = -1) -> float:
	return _per_rank("react_dist", FameRank.rank() if r < 0 else r, 0.0)


static func react_chance(r: int = -1) -> float:
	return _per_rank("react_chance", FameRank.rank() if r < 0 else r, 0.0)


## Lowest rank for a reaction kind (look, wave, point, whisper, cheer).
static func gesture_rank(kind: String) -> int:
	return int((cfg().get("gesture_rank", {}) as Dictionary).get(kind, 99))


static func gestures(r: int = -1) -> Array[String]:
	if r < 0:
		r = FameRank.rank()
	var out: Array[String] = []
	for k in (cfg().get("gesture_rank", {}) as Dictionary):
		if r >= gesture_rank(String(k)):
			out.append(String(k))
	return out


static func autograph_open(r: int = -1) -> bool:
	return (FameRank.rank() if r < 0 else r) >= int(cfg().get("autograph_rank", 99))


static func callsign() -> String:
	return String(HubState.profile.get("callsign", "pilot"))


static func _fill(line: String) -> String:
	return line % callsign() if line.contains("%s") else line


## A fan line for rank r (the highest rank that has lines, up to r).
static func line_for(r: int, rng_v: RandomNumberGenerator = null) -> String:
	var lines: Dictionary = cfg().get("lines", {})
	for k in range(r, 0, -1):
		var arr: Array = lines.get(str(k), [])
		if not arr.is_empty():
			var i := rng_v.randi_range(0, arr.size() - 1) if rng_v else 0
			return _fill(String(arr[i]))
	return ""


static func _pick(key: String, rng_v: RandomNumberGenerator) -> String:
	var arr: Array = cfg().get(key, [])
	return "" if arr.is_empty() else _fill(String(arr[rng_v.randi_range(0, arr.size() - 1)]))


# --------------------------------------------------------------- helpers
func _pilot_pos() -> Vector3:
	return hub.pilot.global_position if hub and hub.pilot else Vector3(9999, 0, 9999)


func _walker(node: Node3D) -> PlazaCrowd.Walker:
	for w in crowd.walkers:
		if w.node == node:
			return w
	return null


func _chatter(node: Node3D) -> PlazaCrowd.Chatter:
	for c in crowd.chatters:
		if c.node == node:
			return c
	return null


func _busy(node: Node3D) -> bool:
	if node == fan:
		return true
	for r in reactions:
		if r.node == node:
			return true
	return false


func _bubble(node: Node3D, text: String, seconds: float = 2.6, color: Color = Color.WHITE, size: int = 36) -> Label3D:
	if text == "":
		return null
	var l := HubFX.say(node, text, seconds, 2.1, color)
	if l:
		l.font_size = size
		l.width = 440
	return l


func is_reacting(node: Node3D) -> bool:
	for r in reactions:
		if r.node == node:
			return true
	return false


# ------------------------------------------------------------- reactions
## One more crowd member reacts to the pilot. kind "" picks one the rank
## allows; node null picks the nearest free NPC in reach. force skips the
## reach and cooldown checks (tests, screenshots). Returns the kind, or "".
func react(kind: String = "", node: Node3D = null, force: bool = false) -> String:
	if crowd == null:
		return ""
	var r := FameRank.rank()
	var pp := _pilot_pos()
	var reach := react_dist(r)
	if not force and reach <= 0.0:
		return ""
	if node == null:
		var best_d := 9999.0 if force else reach
		for n in crowd.npc_nodes():
			if _busy(n):
				continue
			if not force and _time - float(_last.get(n.get_instance_id(), -999.0)) < float(cfg().get("react_cooldown", 14.0)):
				continue
			var d := Vector2(n.global_position.x - pp.x, n.global_position.z - pp.z).length()
			if d < best_d:
				best_d = d
				node = n
	if node == null:
		return ""
	var w := _walker(node)
	var ch := _chatter(node)
	if w == null and ch == null:
		return ""
	if kind == "":
		var opts := gestures(r)
		if ch == null:
			opts.erase("whisper")
		if opts.is_empty():
			return ""
		kind = opts[rng.randi_range(0, opts.size() - 1)]
	var re := Reaction.new()
	re.node = node
	re.parts = w.parts if w else ch.parts
	re.kind = kind
	re.walker = w != null
	re.carry = w != null and w.carry != ""
	re.t = {"look": 2.6, "wave": 2.4, "point": 2.2, "whisper": 2.8, "cheer": 2.6}.get(kind, 2.4)
	reactions.append(re)
	counts[kind] = int(counts.get(kind, 0)) + 1
	_last[node.get_instance_id()] = _time
	crowd.glance(node, pp, re.t)
	match kind:
		"whisper":
			_bubble(node, _pick("whispers", rng), 2.6, Color(0.78, 0.78, 0.9), 28)
		"look":
			pass   # just a long stare
		_:
			var line := line_for(r, rng)
			if line == _last_line:   # two fans side by side don't say the same thing
				line = line_for(r, rng)
			_last_line = line
			_bubble(node, line, 2.4, FameRank.color(r).lerp(Color.WHITE, 0.55))
	return kind


func _pose(re: Reaction, delta: float) -> void:
	var t := _time * 9.0
	var arm_r := re.parts.get("arm_r") as Node3D
	var arm_l := re.parts.get("arm_l") as Node3D
	var torso := re.parts.get("torso") as Node3D
	var wave_arm := arm_l if re.carry else arm_r
	# The crowd re-poses its arms every frame (walk cycle), so blend from
	# its pose by our own weight rather than easing toward a target.
	re.w = minf(1.0, re.w + delta * 6.0)
	var k := minf(re.w, clampf(re.t / 0.3, 0.0, 1.0))
	match re.kind:
		"wave":
			if wave_arm:
				wave_arm.rotation.x = lerpf(wave_arm.rotation.x, 2.6, k)
				wave_arm.rotation.z = sin(t) * 0.35 * (-1.0 if wave_arm == arm_l else 1.0)
		"point":
			if wave_arm:
				wave_arm.rotation.x = lerpf(wave_arm.rotation.x, 1.25, k)
				wave_arm.rotation.z = 0.0
		"cheer":
			for a in [arm_l, arm_r]:
				if a and not (re.carry and a == arm_r):
					(a as Node3D).rotation.x = lerpf((a as Node3D).rotation.x, 2.7 + sin(t) * 0.25, k)
			re.node.position.y = absf(sin(t * 0.5)) * 0.09
		"whisper":
			if torso:
				torso.rotation.x = lerpf(torso.rotation.x, 0.18, k)
			if arm_r:
				arm_r.rotation.x = lerpf(arm_r.rotation.x, 0.75, k)   # hand up by the mouth
				var elbow := re.parts.get("elbow_r") as Node3D
				if elbow:
					elbow.rotation.x = lerpf(elbow.rotation.x, 2.45, k)
					elbow.rotation.z = -0.3 * k


func _unpose(re: Reaction) -> void:
	for key in ["arm_l", "arm_r"]:
		var a := re.parts.get(key) as Node3D
		if a:
			a.rotation.z = 0.0
	var elbow := re.parts.get("elbow_r") as Node3D
	if elbow:
		elbow.rotation.z = 0.0
	var torso := re.parts.get("torso") as Node3D
	if torso:
		torso.rotation.x = 0.0
	if is_instance_valid(re.node):
		re.node.position.y = 0.0


# ------------------------------------------------------------- autograph
## Sends the nearest walker over to ask for an autograph. Returns the fan.
func start_autograph(force: bool = false) -> Node3D:
	if crowd == null or fan != null:
		return null
	if not force and not autograph_open():
		return null
	var pp := _pilot_pos()
	var best: PlazaCrowd.Walker = null
	var best_d := 9999.0 if force else 16.0
	for w in crowd.walkers:
		if is_reacting(w.node):
			continue
		var d := Vector2(w.node.global_position.x - pp.x, w.node.global_position.z - pp.z).length()
		if d < best_d:
			best_d = d
			best = w
	if best == null:
		return null
	fan = best.node
	fan_state = "approach"
	_fan_t = APPROACH_TIMEOUT
	best.pause = 0.0
	best.glance = 0.0
	_fan_target(best, pp)
	_bubble(fan, "%s!" % callsign(), 1.6, FameRank.color().lerp(Color.WHITE, 0.5))
	return fan


func _fan_target(w: PlazaCrowd.Walker, pp: Vector3) -> void:
	var dir := w.node.global_position - pp
	dir.y = 0.0
	dir = dir.normalized() if dir.length() > 0.01 else Vector3(0, 0, 1)
	w.target = Vector3(pp.x, 0, pp.z) + dir * 1.6


func _fan_ask() -> void:
	fan_state = "ask"
	_fan_t = AUTOGRAPH_WAIT
	var w := _walker(fan)
	if w:
		w.pause = AUTOGRAPH_WAIT + 2.0
	crowd.glance(fan, _pilot_pos(), AUTOGRAPH_WAIT)
	_bubble(fan, _pick("autograph_lines", rng), AUTOGRAPH_WAIT * 0.6, Color(1.0, 0.92, 0.6))
	_hold_pad(true)
	_fan_it = HubInteractable.make("Sign an autograph", sign_autograph, 2.6)
	_fan_it.name = "AutographPrompt"
	fan.add_child(_fan_it)


## Fan holds out a little notepad and pen while asking.
func _hold_pad(on: bool) -> void:
	if fan == null:
		return
	var w := _walker(fan)
	if not on:
		var old := fan.find_child("AutographPad", true, false)
		if old:
			old.queue_free()
		fan.remove_meta("pad_arm")
		fan.remove_meta("pad_elbow")
		if w:
			NpcPilot.set_grip(w.parts, "l" if w.carry != "" else "r", 0.0)
		return
	var parts: Dictionary = w.parts if w else {}
	var side := "_l" if (w and w.carry != "") else "_r"
	var elbow := parts.get("elbow" + side) as Node3D
	if elbow == null:
		return
	fan.set_meta("pad_arm", parts["arm" + side])
	fan.set_meta("pad_elbow", elbow)
	_pad_w = 0.0
	var pad := Node3D.new()
	pad.name = "AutographPad"
	# Lies on the open hand once the forearm points forward.
	pad.position = Vector3(0, -PilotModel.HAND_REACH - 0.06, -0.05)
	pad.rotation.x = -1.3
	elbow.add_child(pad)
	NpcPilot.set_grip(parts, side.right(1), 1.0)
	var paper := RobotBuilder.add_box(pad, Vector3(0.14, 0.012, 0.19), Vector3.ZERO, Color(0.95, 0.93, 0.86))
	paper.material_override = CasinoArt.plastic(Color(0.95, 0.93, 0.86), 0.8)
	CasinoArt.bbox(pad, Vector3(0.15, 0.008, 0.2), Vector3(0, -0.01, 0), CasinoArt.wood(Color(0.42, 0.26, 0.12), false), 0.003)
	CasinoArt.bbox(pad, Vector3(0.06, 0.012, 0.03), Vector3(0, 0.008, -0.095), CasinoArt.chrome(), 0.003)   # clip
	CasinoArt.add(pad, CasinoArt.cyl_mesh(0.006, 0.006, 0.15, 8), CasinoArt.plastic(FameRank.color(), 0.25), Vector3(0.05, 0.02, 0.02), Vector3(PI / 2, 0.4, 0))


## The pilot signs: the fan cheers and tips (autograph_tip Credits).
func sign_autograph() -> bool:
	if fan == null or fan_state != "ask":
		return false
	var tip := int(cfg().get("autograph_tip", 0))
	if tip > 0:
		HubState.change("credits", tip, "Autograph tip")
		HubFX.float_text(fan, Vector3(0, 2.5, 0), "+%d Cr" % tip, Color(1, 0.85, 0.3), 44)
	HubState.bump_stat("autographs")
	signed += 1
	_clear_fan_prompt()
	_hold_pad(false)
	var f := fan
	_end_fan(1.0)
	react("cheer", f, true)
	_bubble(f, "Thank you!! I'm framing this!", 2.6, Color(1.0, 0.92, 0.6))
	if hub:
		hub.toast("You signed an autograph. The fan tipped %d Cr." % tip if tip > 0 else "You signed an autograph.")
	return true


func _clear_fan_prompt() -> void:
	if _fan_it and is_instance_valid(_fan_it):
		_fan_it.queue_free()
	_fan_it = null


func _end_fan(pause: float = 0.5) -> void:
	var w := _walker(fan) if fan else null
	if w:
		w.pause = pause
		w.glance = 0.0
	fan = null
	fan_state = ""
	_auto_cd = float(cfg().get("autograph_every", 45.0))


func _give_up() -> void:
	_clear_fan_prompt()
	_hold_pad(false)
	if fan_state == "ask":
		_bubble(fan, "Aw... next time, then.", 2.0, Color(0.8, 0.8, 0.85))
	_end_fan()


func _update_fan(delta: float) -> void:
	if fan == null:
		return
	if not is_instance_valid(fan):
		fan = null
		fan_state = ""
		return
	_fan_t -= delta
	var pp := _pilot_pos()
	var d := Vector2(fan.global_position.x - pp.x, fan.global_position.z - pp.z).length()
	var w := _walker(fan)
	match fan_state:
		"approach":
			if w:
				w.pause = 0.0
				_fan_target(w, pp)
			if d < AUTOGRAPH_REACH:
				_fan_ask()
			elif _fan_t <= 0.0:
				_give_up()
		"ask":
			# Hold the pad out toward the pilot.
			var arm := (fan.get_meta("pad_arm") if fan.has_meta("pad_arm") else null) as Node3D
			if arm:
				# The crowd re-poses the arm every frame, so blend by our own weight.
				_pad_w = minf(1.0, _pad_w + 4.0 * delta)
				arm.rotation.x = lerpf(arm.rotation.x, 0.5, _pad_w)
				var elbow := fan.get_meta("pad_elbow") as Node3D
				elbow.rotation.x = lerpf(elbow.rotation.x, PI / 2.0 - 0.5, _pad_w)
			if _fan_t <= 0.0 or d > AUTOGRAPH_GIVE_UP:
				_give_up()


# ----------------------------------------------------------------- frame
func _process(delta: float) -> void:
	delta = minf(delta, 0.1)
	_time += delta
	if crowd == null:
		return
	for i in range(reactions.size() - 1, -1, -1):
		var re := reactions[i]
		if not is_instance_valid(re.node):
			reactions.remove_at(i)
			continue
		re.t -= delta
		if re.t <= 0.0:
			_unpose(re)
			reactions.remove_at(i)
		else:
			_pose(re, delta)
	_update_fan(delta)
	_auto_cd = maxf(0.0, _auto_cd - delta)
	_check_t -= delta
	if _check_t > 0.0:
		return
	_check_t = float(cfg().get("react_every", 0.6))
	if hub == null or hub.pilot == null or hub.is_focused() or hub.is_panel_open():
		return
	var r := FameRank.rank()
	if rng.randf() < react_chance(r):
		react()
	if fan == null and _auto_cd <= 0.0 and autograph_open(r) and hub.zone_at(_pilot_pos()) == "plaza":
		if start_autograph() == null:
			_auto_cd = 5.0
