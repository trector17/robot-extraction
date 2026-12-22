class_name FieldTips
extends Node
## First-time tips (C25, review N3). The first time a pilot meets a mechanic
## in a run (raid clock, gadgets, heat, locked crates, chassis holds, dig
## sites, sealed rooms, a Red Yard gate) a short card slides in on the HUD.
## Each tip shows once per pilot: the seen flags live in the raid save
## (GameState "tips_seen"), and a new pilot (Reset save) starts over. The
## pause menu's Field Manual (field_manual.gd) has the long answers and a
## button to show the tips again.
##
## In the hub the same flags drive diegetic lines instead of cards: the
## Pilot Bay PA and venue tannoys (scripts/hub/modules/field_tips.gd).
##
## Run side: Hud.bind() calls FieldTips.attach(hud). The node polls the
## world a few times a second; it never changes game state.

const POLL := 0.4
const SHOW_SECONDS := 7.0
const GAP_SECONDS := 3.0
const NEAR := 9.0            # m: how close a crate / dig site / room counts as "met"
const HEAT_AT := 55.0        # heat that triggers the heat tip (overheat is 100)
const START_DELAY := 2.5     # after the HUD boot sweep
const MIN_SEEN := 3.0        # s a card must be on screen, uncovered, before it counts as seen

## id -> [title, body]. Kept short: the Field Manual has the long answers.
const RUN_TIPS := {
	"raid_clock": ["RAID CLOCK",
		"Press {raid_info} to see the time left. Extract before 0:00. If the Outer Yard exits close, use a Red Yard lift."],
	"gadgets": ["GADGET BELT",
		"Hold a gadget key to aim. Release to throw."],
	"heat": ["HEAT",
		"At 100% heat, you shut down. Vent to cool off sooner."],
	"crate": ["LOCKED CRATE",
		"Carry the crate to an exit. Open it at the Pilot Bay crate counter."],
	"hold": ["CHASSIS HOLD",
		"Open a chassis in Cargo to store loot inside it."],
	"dig": ["DIG SITE",
		"Dig at the mound with a digging arm or Spade Edge mod."],
	"room": ["SEALED ROOM",
		"Bring the key of the door's exact tier: higher keys don't fit. Quest doors use their named key."],
	"red_gate": ["RED YARD GATE",
		"One-way gate. Stand on a Red Yard lift pad to call your exit."],
}
## Display order when several are due at once.
const RUN_ORDER := ["raid_clock", "gadgets", "red_gate", "crate", "heat", "hold", "dig", "room"]

static var seen: Dictionary = {}       # tip id -> true

var hud: Hud
var _poll_t: float = 0.0
var _gap_t: float = START_DELAY
var _queue: Array[String] = []
var _card: PanelContainer
var _title: Label
var _body: Label
var _show_t: float = 0.0
var _seen_t: float = 0.0               # uncovered on-screen time of the current card
var showing: String = ""               # tip id on screen now ("" = none)
var shown: Array[String] = []          # tips shown this run, in order (tests)


# ------------------------------------------------------------- seen flags
static func is_seen(id: String) -> bool:
	return seen.has(id)


## Marks a tip seen. Returns true the first time (the caller shows it).
static func mark(id: String) -> bool:
	if seen.has(id):
		return false
	seen[id] = true
	return true


static func reset() -> void:
	seen = {}


static func to_list() -> Array:
	var out := seen.keys()
	out.sort()
	return out


static func load_from(v: Variant) -> void:
	seen = {}
	if v is Array:
		for id in v:
			seen[String(id)] = true


# ------------------------------------------------------------------ run
static func attach(h: Hud) -> FieldTips:
	var t := FieldTips.new()
	t.name = "FieldTips"
	t.hud = h
	h.add_child(t)
	return t


func _ready() -> void:
	_build_card()


func _build_card() -> void:
	const Style := preload("res://scripts/garage/garage_style.gd")
	_card = PanelContainer.new()
	_card.name = "TipCard"
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_theme_stylebox_override("panel", Style.box(Color(0.05, 0.08, 0.1, 0.9), Color(0.35, 0.85, 1.0, 0.85), 2, 6, 12))
	_card.anchor_top = 0.5
	_card.anchor_bottom = 0.5
	_card.offset_left = 16.0
	_card.offset_right = 16.0 + 400.0
	_card.offset_top = -24.0
	_card.custom_minimum_size = Vector2(400, 0)
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 4)
	_card.add_child(v)
	var head := Style.label("FIELD TIP", 11, Color(0.35, 0.85, 1.0))
	v.add_child(head)
	_title = Style.label("", 18, Style.ACCENT)
	v.add_child(_title)
	_body = Style.label("", 14, Style.TEXT)
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.custom_minimum_size = Vector2(376, 0)
	v.add_child(_body)
	var foot := Style.label("Esc > Field Manual for more", 11, Style.TEXT_FAINT)
	v.add_child(foot)
	for c in v.get_children():
		(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.visible = false
	hud.add_child(_card)


func _process(delta: float) -> void:
	if hud == null or hud.player == null:
		return
	# Tab / the loot window cover the card: freeze its clock so the pilot
	# still gets the full read once they close it.
	if _show_t > 0.0 and not hud.modal_open():
		_show_t -= delta
		_seen_t += delta
		if showing != "" and _seen_t >= MIN_SEEN:
			mark(showing)
		if _show_t <= 0.0:
			_hide()
			return
	_poll_t -= delta
	if _poll_t <= 0.0:
		_poll_t = POLL
		_poll()
	if showing == "":
		_gap_t -= delta
		if _gap_t <= 0.0 and not _queue.is_empty() and _can_show():
			show_tip(_queue.pop_front())


func _can_show() -> bool:
	var p := hud.player
	return not p.dead and not hud.modal_open() and hud.boot_t <= 0.0


## Puts a run tip on the card now. False if unknown. The tip is marked seen
## only after MIN_SEEN s on screen with no inventory / loot window over it;
## one cut short (run ends first) comes back later.
func show_tip(id: String) -> bool:
	if not RUN_TIPS.has(id):
		return false
	_seen_t = 0.0
	var t: Array = RUN_TIPS[id]
	_title.text = String(t[0])
	_body.text = String(t[1]).format({"raid_info": ControlHints.key_for("log_history", true) if ControlHints.PadInputScript.using_gamepad else ControlHints.key_for("raid_info", false)})
	_card.visible = true
	_card.modulate.a = 0.0
	create_tween().tween_property(_card, "modulate:a", 1.0, 0.25)
	showing = id
	shown.append(id)
	_show_t = SHOW_SECONDS
	return true


func _hide() -> void:
	showing = ""
	_gap_t = GAP_SECONDS
	if _card:
		var tw := create_tween()
		tw.tween_property(_card, "modulate:a", 0.0, 0.3)
		tw.tween_callback(func() -> void: _card.visible = showing != "")


func card_visible() -> bool:
	return _card != null and _card.visible


func _poll() -> void:
	var p := hud.player
	if p == null or p.dead:
		return
	var world := hud.get_parent()
	# Ranked Ring bouts are not raids: no field tips there.
	if world != null and world.has_method("concede"):
		return
	for id in RUN_ORDER:
		if is_seen(id) or _queue.has(id) or showing == id:
			continue
		if _due(String(id), p, world):
			_queue.append(String(id))


func _due(id: String, p: PlayerRobot, world: Node) -> bool:
	match id:
		"raid_clock":
			return world != null and world.get("raid_clock") != null
		"gadgets":
			if hud.minimal:   # the belt is not on screen in a new pilot's first raid
				return false
			if p.get_node_or_null("GadgetBelt") == null:
				return false
			return GadgetStock.belt_count() > 0
		"heat":
			return p.heat >= HEAT_AT
		"crate":
			return p.carried_crate != null or _near_group(p, LockedCrate.GROUP)
		"hold":
			for id2 in p.cargo_parts:
				if Holds.is_container_id(String(id2)):
					return true
			return false
		"dig":
			return _near_group(p, DigSite.GROUP, func(n: Node) -> bool: return not bool(n.get("is_dug")))
		"room":
			return _near_group(p, LockedRoom.GROUP, func(n: Node) -> bool: return not bool(n.get("is_open")), 14.0)
		"red_gate":
			if world == null or str(world.get("player_zone")) != "outer":
				return false
			var gates: Variant = world.get("red_gates")
			if not (gates is Array):
				return false
			for g in gates:
				var gate := g as Node3D
				if gate and (gate.call("in_approach", p.global_position) or _flat(gate.global_position, p.global_position) < 22.0):
					return true
			return false
	return false


func _near_group(p: PlayerRobot, group: String, ok: Callable = Callable(), dist: float = NEAR) -> bool:
	for n in p.get_tree().get_nodes_in_group(group):
		var n3 := n as Node3D
		if n3 == null or not n3.is_inside_tree():
			continue
		if _flat(n3.global_position, p.global_position) > dist:
			continue
		if ok.is_valid() and not bool(ok.call(n3)):
			continue
		return true
	return false


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
