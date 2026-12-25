class_name ArenaBooth
extends Node3D
## The Ring's bookie booth: an in-world betting counter for the exhibition
## card (no popup window).
##
##  - a bookie NPC behind the counter, NPC bettors queueing beside it
##  - a big lit odds board hanging above the window: both robots, live pool
##    odds (they move as NPC money comes in), a countdown to the bell, the
##    seed commit scrolling as a ticker and, after a fight, the seed reveal
##  - two trays on the counter, one per robot, each with a spinning mini
##    model of its robot; click a tray to stack the selected chip on it
##    (right-click takes the last chip back while bets are open)
##  - your chip rack (click a column or use the mouse wheel / 1-4 to pick
##    the chip size), a bell to start the fight now, and a tent card that
##    takes you to the stands (E)
##  - when bets lock the bookie prints you a paper ticket; winning tickets
##    are paid with a chip stack slid across the counter
##
## Local frame: the customer stands at +Z looking -Z (screen-right is +X).
## The booth calls back into the arena module for all bet logic.

const RACK: Array[int] = [5, 25, 100, 500]
const TOP := 1.16                 # counter surface height
const SIDE_X: Array[float] = [-0.72, 0.72]
const TRAY_Z := 2.12
const CHIP_SCALE := 2.6
const MAGENTA := Color(1.0, 0.2, 0.75)

var arena: Node3D                 # the arena module (scripts/hub/modules/arena.gd)
var hub: Hub
var selected: int = 1
var trays: Array = []             # HubClickable per side
var rack_cols: Array = []         # HubClickable per chip size
var bell: HubClickable
var stands_card: HubClickable
var interactable: HubInteractable
var bookie: Node3D
var bookie_parts: Dictionary = {}
var queue: Array = []             # [{node, parts}]
var ticket: Node3D
var ticket_info: Dictionary = {}
var placed: Dictionary = {}       # fight index -> [[side, denom], ...]
var shown_index: int = -1
var last_reveal: String = ""

var _tray_stacks: Array = [null, null]
var _pool_stacks: Array = [null, null]
var _pool_shown: Array = [-1, -1]
var _minis: Array = []
var _tray_labels: Array = []
var _rack_root: Node3D
var _rack_label: Label3D
var _board: Dictionary = {}
var _t: float = 0.0
var _board_timer: float = 0.0
var _queue_timer: float = 0.0
var _bets_since_shuffle: int = 0


func setup(p_arena: Node3D) -> void:
	arena = p_arena
	hub = arena.hub
	var t := Time.get_ticks_usec()
	_build_shell()
	hub._tick("booth:shell", t); t = Time.get_ticks_usec()
	_build_board()
	hub._tick("booth:board", t); t = Time.get_ticks_usec()
	_build_bookie()
	hub._tick("booth:bookie", t); t = Time.get_ticks_usec()
	_build_counter()
	hub._tick("booth:counter", t); t = Time.get_ticks_usec()
	_build_queue()
	hub._tick("booth:queue", t); t = Time.get_ticks_usec()
	interactable = HubInteractable.make("Bookie's booth: bet Chips on the exhibition card", focus, 2.4)
	interactable.position = Vector3(0, 0, 3.0)
	add_child(interactable)
	hub.focus_wheel.connect(_on_wheel)
	refresh()
	hub._tick("booth:refresh", t)


# ============================================================ focus
func view() -> Transform3D:
	return Hub.view(to_global(Vector3(0, 2.15, 4.1)), to_global(Vector3(0, 1.95, 1.6)))


func focus() -> void:
	hub.focus_view(self, view(), _hint(), Callable(), 0.8)
	hub.move_focus(view(), 0.8, 64.0)
	refresh()
	_claim_paid_ticket()
	var cf := _current()
	if not cf.is_empty() and not bool(cf.get("live", false)):
		_bookie_say(_greeting(cf), 3.5)


## The bookie talks: a compact bubble beside his head (screen right), so it
## never covers the odds board or the trays.
func _bookie_say(text: String, seconds: float = 3.0, color: Color = Color.WHITE) -> void:
	var l := HubFX.say(bookie, text, seconds, 1.95, color)
	if l:
		l.pixel_size = 0.0026
		l.position = Vector3(-1.05, 1.62, 0.0)


func is_focused() -> bool:
	return hub.is_focused() and hub.focus_owner == self


func _hint() -> String:
	return "Click a tray: stack %s   Right-click: take back   Wheel / 1-4: chip size   B: bell   E: watch from the stands   Esc: leave" % HubUI.money(RACK[selected], "chips")


func _greeting(cf: Dictionary) -> String:
	var names := names_of(cf)
	if RingBets.is_grudge(cf):
		var g: Dictionary = cf["grudge"]
		return ["Grudge card! Your old friend %s is on it. Back 'em or bury 'em?" % names[0],
			"%s, %s, against %s. I hear it's personal." % [names[0], String(g.get("title", "")), names[1]]][randi() % 2]
	var lines := [
		"Fight %d: %s or %s. What'll it be?" % [int(cf["index"]), names[0], names[1]],
		"Chips on the trays, friend. Bell's in %s." % ArenaSim.clock(maxf(0.0, float(arena.card_countdown))),
		"%s's the favourite. Money says so, anyway." % (names[0] if float(cf.get("p_a", 0.5)) >= 0.5 else names[1]),
	]
	return String(lines[randi() % lines.size()])


func _unhandled_input(event: InputEvent) -> void:
	if not is_focused():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).physical_keycode
		var handled := true
		match k:
			KEY_1, KEY_2, KEY_3, KEY_4:
				select(k - KEY_1)
			KEY_B:
				ring_bell()
			KEY_E:
				arena.watch_from_stands()
			KEY_LEFT, KEY_A:
				bet(0)
			KEY_RIGHT, KEY_D:
				bet(1)
			_:
				handled = false
		if handled:
			get_viewport().set_input_as_handled()


func _on_wheel(step: int) -> void:
	if is_focused():
		select(clampi(selected + step, 0, RACK.size() - 1))


# ============================================================ actions
func _current() -> Dictionary:
	var c: Array = arena.card()
	return c[0] if c.size() > 0 else {}


func names_of(cf: Dictionary) -> Array:
	return [String(arena.card_fighter(cf, 0)["name"]), String(arena.card_fighter(cf, 1)["name"])]


func select(i: int) -> void:
	selected = clampi(i, 0, RACK.size() - 1)
	_layout_rack()
	if is_focused():
		hub.set_hint(_hint())


## Stacks the selected chip on a robot's tray. Returns "" or the reason.
func bet(side: int) -> String:
	var cf := _current()
	if cf.is_empty():
		return "No fight."
	var amt: int = RACK[selected]
	var idx := int(cf["index"])
	var err: String = arena.place_bet(0, side, amt, idx)
	if err != "":
		_bookie_say(err, 3.0, HubUI.BAD)
		return err
	if not placed.has(idx):
		placed[idx] = []
	(placed[idx] as Array).append([side, amt])
	_fly_chip(amt, _rack_pos(selected), _tray_top(side))
	_refresh_trays(cf)
	if randf() < 0.35:
		_bookie_say("%s on %s. Noted." % [HubUI.money(int(cf["bet"]), "chips"), names_of(cf)[side]], 2.2)
	return ""


## Takes the last chip back off a tray (bets still open). Returns "" or why not.
func take_back(side: int) -> String:
	var cf := _current()
	if cf.is_empty():
		return "No fight."
	var idx := int(cf["index"])
	if bool(cf.get("live", false)):
		_bookie_say("Bets are locked, friend.", 2.5, HubUI.BAD)
		return "Bets are locked."
	var mine := int(cf["bet"]) if int(cf["bet_side"]) == side else 0
	if mine <= 0:
		return "Nothing on that tray."
	var list: Array = placed.get(idx, [])
	var amt := mini(mine, RACK[selected])
	var pos := -1
	for i in range(list.size() - 1, -1, -1):
		if int(list[i][0]) == side:
			pos = i
			break
	if pos >= 0:
		amt = mini(mine, int(list[pos][1]))
	var err: String = arena.remove_bet(0, side, amt, idx)
	if err != "":
		return err
	if pos >= 0:
		list.remove_at(pos)
	_fly_chip(amt, _tray_top(side), _rack_pos(selected))
	_refresh_trays(cf)
	return ""


func click_tray(side: int, button: int) -> void:
	if button == MOUSE_BUTTON_RIGHT:
		take_back(side)
	elif button == MOUSE_BUTTON_LEFT:
		bet(side)


func ring_bell() -> void:
	if arena.is_live():
		_bookie_say("Fight's already on!", 2.0)
		return
	if not (arena.pending as Dictionary).is_empty():
		_bookie_say("Ranked bout's sealed. Card waits for it.", 2.5)
		return
	var bell_root: Node3D = bell.get_meta("root")
	var tw := bell_root.create_tween()
	for i in 3:
		tw.tween_property(bell_root, "rotation:z", 0.25, 0.05)
		tw.tween_property(bell_root, "rotation:z", -0.25, 0.05)
	tw.tween_property(bell_root, "rotation:z", 0.0, 0.05)
	HubFX.float_text(self, to_local(bell_root.global_position) + Vector3(0, 0.25, 0), "DING!", HubUI.ACCENT, 48, 0.3, 1.0)
	arena.start_card_fight("ambient")


# ============================================================ arena hooks
## Bets just locked on a card fight (it is starting). Prints the ticket.
func on_fight_locked(cf: Dictionary) -> void:
	_refresh_board()
	if int(cf["bet"]) <= 0:
		return
	var names := names_of(cf)
	var side := int(cf["bet_side"])
	if ticket and is_instance_valid(ticket):
		ticket.queue_free()
	var txt := "THE RING  -  TICKET\nFIGHT #%d\n%s\n%d CHIPS @ %.2f\nseed %s" % [
		int(cf["index"]), names[side].to_upper(), int(cf["bet"]),
		ArenaBetting.pool_odds(cf["pools"], side, ArenaBetting.card_fee(cf)), String(cf["commit"]).substr(0, 10)]
	ticket = ArenaProps.paper(self, Vector2(0.4, 0.28), Vector3(0.45, TOP + 0.05, 1.75), txt, 40)
	ticket.rotation.y = 0.1
	ticket_info = {"index": int(cf["index"]), "side": side, "bet": int(cf["bet"]), "names": names, "paid": -1, "claimed": false}
	var tw := ticket.create_tween()
	tw.tween_property(ticket, "position", Vector3(0.0, TOP + 0.006, 2.32), 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_bookie_say("Bets are closed. Your ticket: %d on %s." % [int(cf["bet"]), names[side]], 3.5)


## A card fight was settled (summary from arena._settle_card).
func on_fight_settled(cf: Dictionary, summary: Dictionary) -> void:
	var idx := int(cf["index"])
	var names: Array = summary["names"]
	var res: Dictionary = summary["result"]
	var winner := int(res["winner"])
	var ok := ArenaBetting.verify(String(cf["seed_str"]), String(cf["commit"]))
	last_reveal = "FIGHT #%d: %s WINS (%s)   SEED %d  -  HASH %s" % [idx, String(names[winner]).to_upper(), res["method"], int(cf["seed"]), "MATCHES" if ok else "DOES NOT MATCH"]
	# sweep the trays: the winning tray's chips come back to you, the rest go to the bookie
	for side in 2:
		var st: Node3D = _tray_stacks[side]
		if st and is_instance_valid(st):
			_tray_stacks[side] = null
			var to := Vector3(SIDE_X[side], TOP, 2.42) if side == winner and int(summary.get("payout", 0)) > 0 else Vector3(0, TOP, 1.45)
			HubChips.slide(st, to, 0.7, true)
	placed.erase(idx)
	if not ticket_info.is_empty() and int(ticket_info["index"]) == idx:
		var payout := int(summary.get("payout", 0))
		var bet_amt := int(ticket_info["bet"])
		ticket_info["paid"] = payout
		var l: Label3D = ticket.get_meta("label") if ticket and is_instance_valid(ticket) else null
		if l:
			l.text += "\n" + ("PAID %d CHIPS" % payout if payout > 0 else "NOT A WINNER")
			l.modulate = Color(0.05, 0.4, 0.1) if payout > 0 else Color(0.5, 0.1, 0.1)
		if payout > 0 and is_focused():
			_claim_paid_ticket()
		elif payout > 0:
			hub.toast("THE RING: winning ticket #%d paid %s." % [idx, HubUI.money(payout, "chips")], 5.0)
		else:
			_bookie_say("Better luck next fight.", 2.5)
			ticket_info["claimed"] = true
			_discard_ticket(3.0)
	get_tree().create_timer(0.9).timeout.connect(refresh)


## Slides the payout stack to the customer (the Chips were already credited
## when the fight settled; this is the hand-over at the counter).
func _claim_paid_ticket() -> void:
	if ticket_info.is_empty() or bool(ticket_info["claimed"]) or int(ticket_info["paid"]) <= 0:
		return
	ticket_info["claimed"] = true
	var payout := int(ticket_info["paid"])
	var st := HubChips.build_stack(self, payout, Vector3(-0.2, TOP, 1.5), CHIP_SCALE)
	HubChips.slide(st, Vector3(-0.3, TOP, 2.3), 0.8)
	HubFX.float_text(self, Vector3(-0.3, TOP + 0.25, 2.3), "+%d" % payout, HubUI.GOOD, 56, 0.35, 2.0)
	_bookie_say("Winner! %d Chips. Don't spend it all at once." % payout, 3.0, HubUI.GOOD)
	var st_ref: WeakRef = weakref(st)
	get_tree().create_timer(4.0).timeout.connect(func() -> void:
		var s: Node3D = st_ref.get_ref()
		if s:
			HubChips.slide(s, Vector3(-0.3, TOP, 3.2), 0.4, true))
	_discard_ticket(4.0)


func _discard_ticket(after: float) -> void:
	var tk := ticket
	if tk == null or not is_instance_valid(tk):
		return
	var tk_ref: WeakRef = weakref(tk)
	get_tree().create_timer(after).timeout.connect(func() -> void:
		var node: Node3D = tk_ref.get_ref()
		if node:
			var tw := node.create_tween()
			tw.tween_property(node, "position:y", TOP - 0.3, 0.3)
			tw.tween_callback(node.queue_free)
			if node == ticket:
				ticket = null)


## NPC bettors placed money (from ArenaBetting.npc_add).
func on_npc_bets(cf: Dictionary, added: Array) -> void:
	if added.is_empty() or queue.is_empty():
		return
	var b: Array = added[0]
	var front: Dictionary = queue[0]
	var who: Node3D = front["node"]
	var names := names_of(cf)
	HubFX.say(who, "%d on %s!" % [int(b[1]), names[int(b[0])]], 2.0, 2.05, ArenaPlayback.SIDE_COLORS[int(b[0])])
	var tw := who.create_tween()
	tw.tween_property(who, "position:y", 0.08, 0.1)
	tw.tween_property(who, "position:y", 0.0, 0.12)
	var arm: Node3D = (front["parts"] as Dictionary).get("arm_r")
	if arm:
		var ta := arm.create_tween()
		ta.tween_property(arm, "rotation:x", 1.4, 0.15)
		ta.tween_property(arm, "rotation:x", 0.0, 0.3).set_delay(0.4)
	_bets_since_shuffle += 1
	if _bets_since_shuffle >= 2:
		_bets_since_shuffle = 0
		_shuffle_queue()


# ============================================================ refresh
func refresh() -> void:
	var cf := _current()
	if cf.is_empty():
		return
	if int(cf["index"]) != shown_index:
		shown_index = int(cf["index"])
		var los: Array = arena.card_loadouts(cf)
		for side in 2:
			# a grudge card's nemesis rolls out in enemy colours (C97)
			ArenaProps.set_mini_robot(_minis[side], los[side], "player" if side == 0 and not RingBets.is_grudge(cf) else "enemy")
	_refresh_trays(cf)
	_refresh_board()
	_layout_rack()


func _tray_top(side: int) -> Vector3:
	return Vector3(SIDE_X[side], TOP + 0.03, TRAY_Z + 0.08)


func _refresh_trays(cf: Dictionary) -> void:
	var names := names_of(cf)
	var mine_side := int(cf["bet_side"])
	var pools: Array = cf["pools"]
	for side in 2:
		var amt := int(cf["bet"]) if mine_side == side else 0
		var old: Node3D = _tray_stacks[side]
		if old and is_instance_valid(old):
			if HubChips.stack_amount(old) == amt:
				pass
			else:
				old.queue_free()
				old = null
				_tray_stacks[side] = null
		if amt > 0 and (old == null or not is_instance_valid(old)):
			_tray_stacks[side] = HubChips.build_stack(self, amt, _tray_top(side), CHIP_SCALE)
		# the NPC money on each side, as a heap behind your stack
		var pool_amt := int(pools[side])
		var shown_pool := int(pool_amt / 50) * 50
		if shown_pool != int(_pool_shown[side]):
			_pool_shown[side] = shown_pool
			var ps: Node3D = _pool_stacks[side]
			if ps and is_instance_valid(ps):
				ps.queue_free()
			_pool_stacks[side] = HubChips.build_stack(self, mini(shown_pool, 6000), Vector3(SIDE_X[side] + 0.2, TOP + 0.03, TRAY_Z - 0.12), 1.8)
		var l: Label3D = _tray_labels[side]
		var mine_txt := ("   YOU: %d" % amt) if amt > 0 else ""
		l.text = "%s   x%.2f\nPOOL %d%s" % [names[side], ArenaBetting.pool_odds(pools, side, ArenaBetting.card_fee(cf)), pool_amt, mine_txt]
		var tr: HubClickable = trays[side]
		tr.tooltip = ("Bets locked" if bool(cf.get("live", false)) else "Back %s: stack %s (right-click takes one back)" % [names[side], HubUI.money(RACK[selected], "chips")])
	_rack_label.text = "YOUR CHIPS  %d" % HubState.chips


func _refresh_board() -> void:
	var cf := _current()
	if cf.is_empty() or _board.is_empty():
		return
	var names := names_of(cf)
	var pools: Array = cf["pools"]
	var live := bool(cf.get("live", false))
	var head := ("GRUDGE CARD #%d   " if RingBets.is_grudge(cf) else "FIGHT #%d   ") % int(cf["index"])
	if live:
		head += "LIVE NOW  -  BETS LOCKED"
	elif not (arena.pending as Dictionary).is_empty():
		head += "AFTER THE RANKED BOUT"
	elif bool(arena.auto_card):
		head += "BELL IN %s" % ArenaSim.clock(maxf(0.0, float(arena.card_countdown)))
	else:
		head += "BETS OPEN"
	(_board["head"] as Label3D).text = head
	for side in 2:
		(_board["name%d" % side] as Label3D).text = String(names[side]).to_upper()
		(_board["odds%d" % side] as Label3D).text = "%.2f" % ArenaBetting.pool_odds(pools, side, ArenaBetting.card_fee(cf))
		(_board["pool%d" % side] as Label3D).text = "POOL %d CHIPS" % int(pools[side])
	var tick := "SEED COMMIT  sha256 %s   ///   " % String(cf["commit"])
	if last_reveal != "":
		tick += last_reveal + "   ///   "
	var n := tick.length()
	var off := int(_t * 9.0) % n
	(_board["ticker"] as Label3D).text = (tick + tick).substr(off, 62)


# ============================================================ per frame
func _process(delta: float) -> void:
	_t += delta
	for m in _minis:
		ArenaProps.spin(m, delta, 0.8)
	_board_timer -= delta
	if _board_timer <= 0.0:
		_board_timer = 0.12
		_refresh_board()
		if is_focused():
			var cf := _current()
			if not cf.is_empty():
				_refresh_trays(cf)
	# bookie idles: looks around, counts chips
	if bookie_parts.has("head"):
		(bookie_parts["head"] as Node3D).rotation.y = sin(_t * 0.7) * 0.35
		(bookie_parts["arm_r"] as Node3D).rotation.x = 0.9 + sin(_t * 5.0) * 0.12
		(bookie_parts["arm_l"] as Node3D).rotation.x = 0.7
	_queue_timer += delta
	for i in queue.size():
		var q: Dictionary = queue[i]
		var parts: Dictionary = q["parts"]
		if parts.has("head"):
			(parts["head"] as Node3D).rotation.y = sin(_t * 0.5 + i * 2.0) * 0.3


# ============================================================ building
func _build_shell() -> void:
	var wood := Color(0.16, 0.1, 0.14)
	var dark := Color(0.08, 0.06, 0.09)
	RobotBuilder.add_box(self, Vector3(4.4, 4.0, 0.2), Vector3(0, 2.0, 0.35), dark)
	for sx in [-1.0, 1.0]:
		Hub.solid_box(self, Vector3(0.2, 4.0, 2.3), Vector3(sx * 2.2, 2.0, 1.35), wood)
		arena._neon(self, Vector3(0.06, 3.9, 0.06), Vector3(sx * 2.2, 2.0, 2.52), MAGENTA)
	RobotBuilder.add_box(self, Vector3(4.8, 0.15, 2.7), Vector3(0, 4.05, 1.3), wood.darkened(0.3))
	arena._neon(self, Vector3(4.8, 0.08, 0.08), Vector3(0, 3.96, 2.65), MAGENTA)
	hub.add_sign("BOOKIE", Vector3(0, 4.55, 2.6), MAGENTA, 120, self)
	# back wall shelf with ledgers and a cash box (set dressing)
	RobotBuilder.add_box(self, Vector3(3.0, 0.05, 0.3), Vector3(0, 1.75, 0.55), wood)
	for i in 7:
		RobotBuilder.add_box(self, Vector3(0.08, 0.28, 0.22), Vector3(-1.2 + i * 0.13, 1.92, 0.55), Color.from_hsv(0.05 * i, 0.5, 0.5))
	RobotBuilder.add_box(self, Vector3(0.5, 0.25, 0.3), Vector3(0.9, 1.9, 0.55), Color(0.3, 0.3, 0.32))


func _build_board() -> void:
	var b := Node3D.new()
	b.position = Vector3(0, 3.05, 0.62)
	add_child(b)
	RobotBuilder.add_box(b, Vector3(4.2, 1.28, 0.12), Vector3.ZERO, Color(0.02, 0.02, 0.035))
	arena._neon(b, Vector3(4.24, 0.04, 0.04), Vector3(0, 0.66, 0.07), MAGENTA)
	arena._neon(b, Vector3(4.24, 0.04, 0.04), Vector3(0, -0.66, 0.07), MAGENTA)
	arena._neon(b, Vector3(0.03, 0.62, 0.03), Vector3(0, 0.05, 0.07), HubUI.CYAN.darkened(0.5))
	RobotBuilder.add_box(b, Vector3(4.1, 0.16, 0.02), Vector3(0, -0.52, 0.065), Color(0.12, 0.02, 0.08))
	_board["head"] = _board_label(b, Vector3(0, 0.5, 0.08), 40, HubUI.ACCENT)
	for side in 2:
		var x := -1.05 if side == 0 else 1.05
		var col: Color = ArenaPlayback.SIDE_COLORS[side]
		_board["name%d" % side] = _board_label(b, Vector3(x, 0.3, 0.08), 38, col)
		_board["odds%d" % side] = _board_label(b, Vector3(x, 0.02, 0.08), 96, Color(1.0, 0.95, 0.75))
		_board["pool%d" % side] = _board_label(b, Vector3(x, -0.27, 0.08), 26, HubUI.DIM)
	var tk := _board_label(b, Vector3(0, -0.52, 0.085), 24, Color(1.0, 0.55, 0.85))
	_board["ticker"] = tk
	# struts up to the roof
	for sx in [-1.6, 1.6]:
		RobotBuilder.add_box(b, Vector3(0.04, 0.4, 0.04), Vector3(sx, 0.84, 0), Color(0.2, 0.2, 0.22))


func _board_label(parent: Node3D, pos: Vector3, size: int, col: Color) -> Label3D:
	var l := Label3D.new()
	l.font_size = size
	l.pixel_size = 0.0042
	l.modulate = col
	l.outline_size = 6
	l.outline_modulate = Color(0, 0, 0, 0.9)
	l.position = pos
	parent.add_child(l)
	return l


func _build_bookie() -> void:
	bookie = Node3D.new()
	bookie.name = "Bookie"
	bookie.position = Vector3(0, 0, 1.12)
	bookie.rotation.y = PI
	add_child(bookie)
	var look := PilotModel.random_look(4242)
	look["jacket"] = Color(0.32, 0.12, 0.3)
	look["headset"] = -1
	bookie_parts = PilotModel.build(bookie, look)
	# green eyeshade and a pencil behind the ear
	var head: Node3D = bookie_parts["head"]
	var shade := RobotBuilder.add_box(head, Vector3(0.18, 0.008, 0.11), Vector3(0, 0.168, -0.155), Color(0.12, 0.5, 0.26))
	shade.rotation.x = -0.3
	RobotBuilder.add_cylinder(head, 0.122, 0.022, Vector3(0, 0.178, -0.005), Vector3.ZERO, Color(0.1, 0.16, 0.12)).scale.x = 0.82
	RobotBuilder.add_box(head, Vector3(0.009, 0.009, 0.13), Vector3(0.094, 0.15, 0.0), Color(0.95, 0.8, 0.2))
	# ticket printer and cash drawer beside the bookie
	RobotBuilder.add_box(self, Vector3(0.28, 0.14, 0.22), Vector3(0.45, TOP + 0.07, 1.68), Color(0.18, 0.18, 0.2))
	RobotBuilder.add_box(self, Vector3(0.18, 0.01, 0.02), Vector3(0.45, TOP + 0.1, 1.8), Color(0.05, 0.05, 0.05))
	RobotBuilder.add_box(self, Vector3(0.04, 0.02, 0.01), Vector3(0.38, TOP + 0.13, 1.795), HubUI.GOOD, true)


func _build_counter() -> void:
	var wood := Color(0.16, 0.1, 0.14)
	Hub.solid_box(self, Vector3(4.4, 1.1, 0.9), Vector3(0, 0.55, 2.0), wood)
	RobotBuilder.add_box(self, Vector3(4.5, 0.06, 1.0), Vector3(0, 1.13, 2.0), Color(0.28, 0.22, 0.27))
	arena._neon(self, Vector3(4.5, 0.04, 0.04), Vector3(0, 1.0, 2.5), MAGENTA)
	# felt runner where the action happens
	RobotBuilder.add_box(self, Vector3(3.0, 0.004, 0.86), Vector3(0, TOP + 0.002, 2.0), Color(0.08, 0.2, 0.14))
	for side in 2:
		var x: float = SIDE_X[side]
		var col: Color = ArenaPlayback.SIDE_COLORS[side]
		var tray := Node3D.new()
		tray.position = Vector3(x, TOP, TRAY_Z)
		add_child(tray)
		var base := RobotBuilder.add_box(tray, Vector3(0.62, 0.025, 0.5), Vector3(0, 0.0125, 0), Color(0.07, 0.07, 0.09))
		for sz in [-1.0, 1.0]:
			arena._neon(tray, Vector3(0.62, 0.035, 0.015), Vector3(0, 0.02, sz * 0.25), col)
			arena._neon(tray, Vector3(0.015, 0.035, 0.5), Vector3(sz * 0.31, 0.02, 0), col)
		var c := HubClickable.make(tray, Vector3(0.66, 0.5, 0.9), Vector3(0, 0.22, -0.18), "Back this robot", func(btn: int, _p: Vector3) -> void: click_tray(side, btn))
		c.highlight = base
		c.highlight_color = col
		c.payload = side
		trays.append(c)
		var lab := Label3D.new()
		lab.font_size = 40
		lab.pixel_size = 0.0011
		lab.modulate = col
		lab.outline_size = 6
		lab.outline_modulate = Color(0, 0, 0, 0.9)
		lab.rotation.x = -1.25
		lab.font_size = 40
		lab.position = Vector3(x, TOP + 0.012, TRAY_Z + 0.42)
		add_child(lab)
		_tray_labels.append(lab)
		_minis.append(ArenaProps.mini_robot(self, {}, "player", Vector3(x - 0.1, TOP + 0.005, 1.74), 0.15, col))
	# chip rack (screen-right)
	_rack_root = Node3D.new()
	_rack_root.position = Vector3(1.62, TOP, 2.2)
	add_child(_rack_root)
	RobotBuilder.add_box(_rack_root, Vector3(0.6, 0.03, 0.26), Vector3(0, 0.015, 0), Color(0.12, 0.1, 0.12))
	for i in RACK.size():
		var col_root := Node3D.new()
		col_root.position = Vector3(-0.21 + i * 0.14, 0.03, 0)
		_rack_root.add_child(col_root)
		HubChips.build_stack(col_root, RACK[i] * 6, Vector3.ZERO, CHIP_SCALE)
		var di := i
		var c := HubClickable.make(col_root, Vector3(0.12, 0.2, 0.14), Vector3(0, 0.06, 0), "%s chips" % HubUI.money(RACK[i], "chips"), func(_b: int, _p: Vector3) -> void: select(di))
		c.set_meta("col", col_root)
		rack_cols.append(c)
	_rack_label = Label3D.new()
	_rack_label.font_size = 36
	_rack_label.pixel_size = 0.0011
	_rack_label.modulate = Color(1, 0.9, 0.6)
	_rack_label.outline_size = 6
	_rack_label.rotation.x = -1.25
	_rack_label.position = Vector3(0, 0.02, 0.2)
	_rack_root.add_child(_rack_label)
	var sel := HubFX.marker(_rack_root, Vector3.ZERO, HubUI.ACCENT, 0.03)
	sel.name = "Selector"
	# brass bell (screen-left)
	var bell_root := Node3D.new()
	bell_root.position = Vector3(-1.62, TOP, 2.2)
	add_child(bell_root)
	RobotBuilder.add_cylinder(bell_root, 0.09, 0.03, Vector3(0, 0.015, 0), Vector3.ZERO, Color(0.15, 0.1, 0.08))
	var dome := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.075
	sm.height = 0.15
	sm.is_hemisphere = true
	dome.mesh = sm
	dome.position.y = 0.03
	var brass := RobotBuilder.make_mat(Color(0.85, 0.65, 0.25))
	brass.metallic = 0.9
	brass.roughness = 0.25
	dome.material_override = brass
	bell_root.add_child(dome)
	RobotBuilder.add_cylinder(bell_root, 0.012, 0.04, Vector3(0, 0.12, 0), Vector3.ZERO, Color(0.85, 0.65, 0.25))
	bell = HubClickable.make(bell_root, Vector3(0.22, 0.2, 0.22), Vector3(0, 0.08, 0), "Ring the bell: start the fight now", func(_b: int, _p: Vector3) -> void: ring_bell())
	bell.highlight = dome
	bell.set_meta("root", bell_root)
	var bl := HubFX.text(self, Vector3(-1.62, TOP + 0.005, 2.42), "BELL  [B]", Color(1, 0.85, 0.5), 30, 0.0011)
	bl.rotation.x = -PI / 2
	# tent card: watch from the stands
	var tent := Node3D.new()
	tent.position = Vector3(1.62, TOP, 1.82)
	add_child(tent)
	var card_mesh := RobotBuilder.add_box(tent, Vector3(0.5, 0.2, 0.01), Vector3(0, 0.1, 0), Color(0.1, 0.05, 0.1))
	card_mesh.rotation.x = -0.25
	var tl := HubFX.text(tent, Vector3(0, 0.11, 0.03), "WATCH FROM\nTHE STANDS  [E]", HubUI.CYAN, 30, 0.0011)
	tl.rotation.x = -0.25
	stands_card = HubClickable.make(tent, Vector3(0.5, 0.24, 0.1), Vector3(0, 0.1, 0), "Watch the fights from the stands", func(_b: int, _p: Vector3) -> void: arena.watch_from_stands())
	stands_card.highlight = card_mesh
	_layout_rack()


func _rack_pos(i: int) -> Vector3:
	return _rack_root.position + Vector3(-0.21 + i * 0.14, 0.05, 0)


func _layout_rack() -> void:
	if _rack_root == null:
		return
	for i in rack_cols.size():
		var col: Node3D = (rack_cols[i] as HubClickable).get_meta("col")
		col.position.y = 0.03 + (0.025 if i == selected else 0.0)
	var sel: Node3D = _rack_root.get_node_or_null("Selector")
	if sel:
		sel.position = Vector3(-0.21 + selected * 0.14, 0.27, 0)


func _fly_chip(denom: int, from: Vector3, to: Vector3) -> void:
	var chip := HubChips.make_chip(HubChips.breakdown(denom)[0], CHIP_SCALE)
	chip.position = from
	add_child(chip)
	var mid := (from + to) * 0.5 + Vector3(0, 0.18, 0)
	var tw := chip.create_tween()
	tw.tween_property(chip, "position", mid, 0.12).set_ease(Tween.EASE_OUT)
	tw.tween_property(chip, "position", to + Vector3(0, 0.1, 0), 0.12).set_ease(Tween.EASE_IN)
	tw.tween_callback(chip.queue_free)


func _build_queue() -> void:
	var spots := _queue_spots()
	for i in spots.size():
		var n := Node3D.new()
		n.position = spots[i]
		add_child(n)
		n.rotation.y = 0.5
		var parts := PilotModel.build(n, PilotModel.random_look(6100 + i * 7))
		queue.append({"node": n, "parts": parts})


func _queue_spots() -> Array:
	return [Vector3(1.75, 0, 2.95), Vector3(2.45, 0, 3.55), Vector3(2.85, 0, 4.35)]


func _shuffle_queue() -> void:
	# the front bettor walks off and joins the back of the line
	var front: Dictionary = queue.pop_front()
	queue.append(front)
	var spots := _queue_spots()
	for i in queue.size():
		var n: Node3D = (queue[i] as Dictionary)["node"]
		var tw := n.create_tween()
		tw.tween_property(n, "position", spots[i], 0.9).set_trans(Tween.TRANS_SINE)
