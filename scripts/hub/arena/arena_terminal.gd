class_name ArenaTerminal
extends Node3D
## The Ranked Ring terminal: a physical console with a 3D screen (Label3D
## layout) showing your build against the rival you drew, two spinning holo
## models of both robots, four lit push buttons and a slip printer. Walk up
## and press E: the camera settles on the screen and the buttons are clicked
## in the world (keys 1-4 too).
##
## You pick how the bout is fought BEFORE the rival is drawn (one of the 3
## closest-rated in your class), so the mode can't be chosen per matchup:
##   SIM BOUT  25 Cr   pays and seals a sim fight (the rival rolls in), then
##     WATCH LIVE      plays it in the ring, watched from the stands
##     QUICK RESULT    settles it now; the result shows on the big screen
##   PILOT  25 Cr      pays, draws the rival and links you into real combat
##                     (RingFight scene); your skill decides, not the sim
##   TITLE SHOT        once you've earned it (RingTitles), arms the next
##                     SIM / PILOT entry as a title bout vs the champion. A
##                     due title defense is your next entry, no button needed.
##   BACK YOURSELF     (C97) a Chips stake on your own bout, armed BEFORE you
##                     pay (key 6 steps it); it is taken when the bout is
##                     sealed, at odds fixed from the line vs the drawn rival.
##                     The armed chips sit on the felt pad by the screen.
##
## After every ranked fight the terminal prints a result slip.
## Local frame: the customer stands at +Z looking -Z.

const TOP := 1.02
const SCREEN_POS := Vector3(0, 1.62, -0.12)
const SLOT_Z := 0.39

var arena: Node3D
var hub: Hub
var interactable: HubInteractable
var btn_enter: HubClickable
var btn_watch: HubClickable
var btn_quick: HubClickable
var btn_pilot: HubClickable
var btn_title: HubClickable
var btn_stake: HubClickable
var _stake_pad: Node3D
var _stake_stack: Node3D
var _stake_shown: int = -1
var slip: Node3D
var _screen: Dictionary = {}
var _minis: Array = []
var _shown_key: String = ""
var _t: float = 0.0
var _refresh_timer: float = 0.0
var _warming := false   # the sim lines behind the screen are still being worked out
const WARM_BUDGET_USEC := 5000
const WARM_NEAR := 40.0   # the sims start once the pilot is this close (m) ...
const WARM_EVERY := 3     # ... one sim per this many frames (every frame while focused)
var _warm_frame := 0


func setup(p_arena: Node3D) -> void:
	arena = p_arena
	hub = arena.hub
	_build()
	interactable = HubInteractable.make("Ranked Ring terminal: enter your build (%s)" % HubUI.money(arena.ENTRY_FEE), focus, 2.2)
	interactable.position = Vector3(0, 0, 1.0)
	add_child(interactable)
	# The bookmakers' sims (seconds of work) don't run inside the hub load: the
	# first draw shows a placeholder line, then _process fills the lines in a
	# few ms a frame (a rebuilt hub finds them cached and skips all of this).
	_warming = true
	refresh()


## Whether this frame should run the next bookmaker sim: only near the
## terminal (nobody reads its screen from the far side of the hub), and one
## sim (~50 ms) every few frames so it is a flicker, not a freeze.
func _warm_due() -> bool:
	_warm_frame += 1
	if is_focused():
		return true
	var pilot: Node3D = arena.hub.pilot if arena.hub != null else null
	if pilot == null or pilot.global_position.distance_to(global_position) > WARM_NEAR:
		return false
	return _warm_frame % WARM_EVERY == 0


## Works out every bookmaker line right now (a second or two) instead of over
## the next frames. For tests and anything that needs the real numbers.
func warm_now() -> void:
	if _warming:
		_warming = false
		refresh()


func view() -> Transform3D:
	return Hub.view(to_global(Vector3(0, 1.78, 1.25)), to_global(Vector3(0, 1.36, -0.05)))


func slip_view() -> Transform3D:
	return Hub.view(to_global(Vector3(0.45, 1.5, 1.05)), to_global(Vector3(0.45, TOP - 0.2, SLOT_Z)))


func focus() -> void:
	refresh()
	hub.focus_view(self, view(), _hint(), Callable(), 0.8)
	hub.move_focus(view(), 0.8, 62.0)


func is_focused() -> bool:
	return hub.is_focused() and hub.focus_owner == self


func _hint() -> String:
	if not (arena.pending as Dictionary).is_empty():
		return "Sim fight sealed: WATCH LIVE [2] or QUICK RESULT [3] (same result either way)   Esc: leave (the sealed fight waits)"
	match String(arena.title_kind()):
		"title":
			return "TITLE SHOT armed: pay %s and SIM BOUT [1] or PILOT [4] against the champion. [5] stands it down   Esc: leave" % HubUI.money(arena.ENTRY_FEE)
		"defense":
			return "Title defense due: pay %s and SIM BOUT [1] or PILOT [4] against the top contender   Esc: leave" % HubUI.money(arena.ENTRY_FEE)
	var extra := "   TITLE SHOT [5]" if RingTitles.shot_ready(arena.state()) else ""
	return "Pay %s: SIM BOUT [1] (the sim decides) or PILOT [4] (you fly it). The rival is drawn after you pay%s   Esc: leave" % [HubUI.money(arena.ENTRY_FEE), extra]


func _unhandled_input(event: InputEvent) -> void:
	if not is_focused():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).physical_keycode
		var c: HubClickable = null
		match k:
			KEY_1: c = btn_enter
			KEY_2: c = btn_watch
			KEY_3: c = btn_quick
			KEY_4: c = btn_pilot
			KEY_5: c = btn_title
			KEY_6: c = btn_stake
		if c:
			get_viewport().set_input_as_handled()
			if c.enabled:
				c.click()


# ================================================================ actions
func press_enter() -> void:
	_press_anim(btn_enter)
	var out: Dictionary = arena.submit_ranked()
	if not bool(out["ok"]):
		_flash(String(out["error"]), HubUI.BAD)
		return
	_beep("FIGHT SEALED", HubUI.ACCENT)
	refresh()
	arena.rival_roll_in()
	if is_focused():
		hub.set_hint(_hint())


func press_watch() -> void:
	_press_anim(btn_watch)
	if (arena.pending as Dictionary).is_empty():
		return
	arena.watch_ranked_live()
	refresh()


func press_quick() -> void:
	_press_anim(btn_quick)
	if (arena.pending as Dictionary).is_empty():
		return
	arena.reveal_ranked_quick()
	refresh()
	if is_focused():
		hub.set_hint(_hint())


func press_pilot() -> void:
	_press_anim(btn_pilot)
	var out: Dictionary = arena.pilot_ranked(-1, false)
	if not bool(out["ok"]):
		_flash(String(out["error"]), HubUI.BAD)
		return
	var r: Dictionary = arena.pool[int(out["opp"])]
	_beep("DRAWN: %s   LINKING UP..." % String(r["name"]).to_upper(), HubUI.GOOD)
	hub.end_focus(0.0)
	GameState.request_scene("ring")


func press_title() -> void:
	_press_anim(btn_title)
	var err: String = arena.toggle_title_shot()
	if err != "":
		_flash(err, HubUI.BAD)
		return
	_beep("TITLE SHOT ARMED" if arena.title_armed else "TITLE SHOT STOOD DOWN", RingTitleCase.GOLD)
	refresh()
	if is_focused():
		hub.set_hint(_hint())


func press_stake() -> void:
	_press_anim(btn_stake)
	var err: String = arena.cycle_self_stake()
	if err != "":
		_flash(err, HubUI.BAD)
		return
	var st := int(arena.self_stake)
	_beep("SIDE BET: %s ON YOURSELF" % HubUI.money(st, "chips") if st > 0 else "SIDE BET OFF", HubUI.GOOD if st > 0 else HubUI.DIM)
	refresh()


## Prints a paper result slip from the console (after a ranked fight).
func print_slip(summary: Dictionary) -> void:
	if slip and is_instance_valid(slip):
		slip.queue_free()
	var won := bool(summary.get("won", false))
	var lines: Array = summary.get("lines", [])
	var txt := "RANKED RING  -  RESULT SLIP\n%s\n" % ("VICTORY" if won else "DEFEAT")
	if summary.has("season_end") and not summary.has("names"):
		txt = "RANKED RING  -  SEASON REPORT\n"
	for l in lines:
		txt += String(l) + "\n"
	# a receipt that feeds out of the slot in the console's front face; a
	# title or season line makes it a longer slip
	var extra := maxi(0, lines.size() - 5)
	slip = ArenaProps.paper(self, Vector2(0.34, 0.36 + extra * 0.05), Vector3(0.45, TOP - 0.02, SLOT_Z), txt.strip_edges(), 22,
		Color(0.03, 0.3, 0.1) if won else Color(0.35, 0.05, 0.05))
	slip.rotation.x = PI / 2
	slip.scale = Vector3(1, 1, 0.05)
	var tw := slip.create_tween()
	tw.tween_property(slip, "scale", Vector3.ONE, 1.0)
	tw.parallel().tween_property(slip, "position:y", TOP - 0.2, 1.0)
	refresh()
	if is_focused():
		# look down at the slip as it prints, then back up at the screen
		hub.move_focus(slip_view(), 0.7, 55.0)
		var me: WeakRef = weakref(self)
		get_tree().create_timer(4.0).timeout.connect(func() -> void:
			var t: ArenaTerminal = me.get_ref()
			if t and t.is_focused():
				t.hub.move_focus(t.view(), 0.7, 62.0))


func _press_anim(c: HubClickable) -> void:
	if c == null:
		return
	var root: Node3D = c.get_meta("root")
	var y := root.position.y
	var tw := root.create_tween()
	tw.tween_property(root, "position:y", y - 0.015, 0.05)
	tw.tween_property(root, "position:y", y, 0.1)


func _flash(text: String, col: Color) -> void:
	var l: Label3D = _screen["status"]
	l.text = text
	l.modulate = col
	HubFX.float_text(self, SCREEN_POS + Vector3(0, 0.5, 0.1), text, col, 34, 0.2, 2.2)


func _beep(text: String, col: Color) -> void:
	HubFX.float_text(self, SCREEN_POS + Vector3(0, 0.48, 0.1), text, col, 44, 0.25, 1.6)


# ================================================================ refresh
## Redraws the screen. While the bookmaker sims are still being worked out
## (_warming) lines that aren't cached yet show a placeholder.
func refresh() -> void:
	arena.odds_defer = _warming
	arena.odds_missed = false
	_refresh_now()
	arena.odds_defer = false
	if _warming and not arena.odds_missed:
		_warming = false   # every line was cached already (a rebuilt hub)


func _refresh_now() -> void:
	if _screen.is_empty():
		return
	var sealed := not (arena.pending as Dictionary).is_empty()
	var lo: Dictionary = GameState.loadout
	var st := GameState.compute_stats(lo)
	# a title bout's opponent is known before you pay (the champion, or the
	# top contender for your belt)
	var kind: String = String(arena.pending.get("bout", "")) if sealed else String(arena.title_kind())
	var opp: int = int(arena.pending["opp"]) if sealed else int(arena.title_opponent(kind))
	var known := sealed or opp >= 0
	var key := "%s|%d|%d" % [JSON.stringify(lo), opp, int(arena.state()["fights"])]
	if key != _shown_key:
		_shown_key = key
		ArenaProps.set_mini_robot(_minis[0], lo, "player")
		if known:
			ArenaProps.set_mini_robot(_minis[1], arena.pool[opp]["loadout"], "enemy")
	_minis[1].visible = known  # the rival is a secret until you pay
	var div := FameRank.division().to_upper()
	var cls := ArenaRivals.weight_class(lo).to_upper()
	var bout_tag := RingTitles.bout_title(kind, FameRank.division())
	if bout_tag != "":
		(_screen["head"] as Label3D).text = bout_tag
	else:
		(_screen["head"] as Label3D).text = "%s   -   %s CLASS" % [div, cls] if sealed else "%s   -   %s CLASS   -   CHOOSE HOW TO FIGHT" % [div, cls]
	(_screen["you"] as Label3D).text = "%s   RATING %d  %s\n%s %d KG   %s RANK\n%s" % [
		String(arena.player_name()).to_upper().left(12), int(arena.player_elo()), arena.player_record(),
		cls, int(st["weight"]), FameRank.rank_name().to_upper(), build_lines()]
	(_screen["rival_tag"] as Label3D).text = "DRAWN RIVAL" if sealed else "RIVAL: DRAWN WHEN YOU PAY"
	if kind == "title":
		(_screen["rival_tag"] as Label3D).text = "CHAMPION"
	elif kind == "defense":
		(_screen["rival_tag"] as Label3D).text = "CHALLENGER"
	if known:
		var r: Dictionary = arena.pool[opp]
		# Two header lines like YOUR BUILD (the class is on the head line), so
		# the full build (head and chip too, RING-16) fits above the status.
		(_screen["rival"] as Label3D).text = "%s  SIM %d  %d-%d\n%s\n%s" % [
			String(r["name"]).to_upper(), int(r["elo"]), int(r["wins"]), int(r["losses"]),
			String(r["team"]).to_upper(), rival_lines(r)]
	else:
		var b: Array = arena.ranked_bracket()
		(_screen["rival"] as Label3D).text = "? ? ?\n\nONE OF THE %d CLOSEST-RATED\n%s CLASS RIVALS\n%s: %s\n\nPICK SIM OR PILOT FIRST:\nYOU CAN'T SWITCH AFTER" % [b.size(), cls, FameRank.division().to_upper(), FameRank.rival_parts_text().to_upper()]
	var err: String = arena.ranked_check()
	var status := ""
	var col := HubUI.ACCENT
	if sealed:
		status = "SIM LINE %d%%   WIN PAYS +%s   KO REPAIR UP TO %s   seed hash %s...   WATCH LIVE or QUICK RESULT: the same sealed result" % [
			int(round(arena.ranked_odds() * 100.0)), HubUI.money(int(arena.pending.get("purse", arena.WIN_CREDITS))), HubUI.money(arena.REPAIR_FULL),
			str(arena.pending["seed"]).sha256_text().substr(0, 12)]
	elif err != "":
		status = err.to_upper()
		col = HubUI.BAD
	elif kind != "":
		var tp: float = arena.ranked_odds(opp)
		var terms := RingTitles.bout_terms(kind)
		status = "%s: BOOKMAKERS GIVE YOU ~%d%%   WIN +%s PURSE +%s BONUS +%d FAME%s   KO REPAIR UP TO %s" % [
			"TITLE SHOT" if kind == "title" else "TITLE DEFENSE", int(round(tp * 100.0)), HubUI.money(int(arena.bout_purse(opp, kind))),
			HubUI.money(int(terms["bonus"])), arena.WIN_FAME + int(terms["fame"]),
			" AND THE BELT" if kind == "title" else "   LOSE AND THE BELT GOES", HubUI.money(arena.REPAIR_FULL)]
		col = RingTitleCase.GOLD
	else:
		var p: float = arena.bracket_odds()  # sims of your real build vs each rival you can draw
		var pr: Array = arena.bracket_purses()  # purse scales with the line vs the rival drawn
		var pay := HubUI.money(int(pr[0])) if int(pr[0]) == int(pr[1]) else "%d TO %s" % [int(pr[0]), HubUI.money(int(pr[1]))]
		status = "SIM BOUT: BOOKMAKERS GIVE YOU ~%d%%   PILOT: UP TO YOU   WIN +%s +%d FAME (TOUGHER RIVAL PAYS MORE)   KO REPAIR UP TO %s   PARTS ARE NEVER LOST" % [int(round(p * 100.0)), pay, arena.WIN_FAME, HubUI.money(arena.REPAIR_FULL)]
		var w := worn_info()
		if int(w["worn"]) > 0:
			# Playtest 2 ECON-2: say why the line is bad before you pay.
			status = "%s  -  SIM BOUT ~%d%%   REPAIR AT THE MECH BAY WORKSHOP FIRST" % [worn_warning(w), int(round(p * 100.0))]
			col = WORN_COL
	(_screen["side_bet"] as Label3D).text = side_bet_text(sealed, kind, opp) if err == "" else ""
	if arena.odds_defer and arena.odds_missed and err == "":
		status = "THE BOOKMAKERS ARE WORKING OUT YOUR LINE..."
		col = HubUI.DIM
	(_screen["status"] as Label3D).text = status
	(_screen["status"] as Label3D).modulate = col
	_refresh_stake(sealed)
	var live: bool = arena.is_live()
	var can_enter := not sealed and err == "" and not live
	ArenaProps.set_button(btn_enter, can_enter)
	ArenaProps.set_button(btn_watch, sealed)
	ArenaProps.set_button(btn_quick, sealed)
	ArenaProps.set_button(btn_pilot, can_enter)
	var ts: Dictionary = arena.state()
	var title_txt := "TITLE SHOT"
	if RingTitles.holds_belt(ts):
		title_txt = "DEFENSE DUE" if RingTitles.defense_due(ts) else "CHAMPION"
	elif arena.title_armed:
		title_txt = "TITLE: ARMED"
	elif not RingTitles.shot_ready(ts):
		title_txt = "TITLE %d/%d" % [RingTitles.contender_wins(ts), RingTitles.shot_wins_needed()]
	ArenaProps.set_button(btn_title, not sealed and not live and RingTitles.shot_ready(ts), title_txt)
	btn_title.tooltip = RingTitles.title_line(ts).capitalize() if not RingTitles.shot_ready(ts) else ("Stand the title shot down" if arena.title_armed else "Arm a title shot: your next SIM or PILOT entry fights the %s champion" % FameRank.division())
	btn_enter.tooltip = ("Pay %s and seal a sim fight vs a rival drawn from your bracket" % HubUI.money(arena.ENTRY_FEE)) if err == "" else err
	btn_pilot.tooltip = ("Pay %s, draw a rival and fly the bout yourself" % HubUI.money(arena.ENTRY_FEE)) if err == "" else err
	var wi := worn_info()
	if err == "" and int(wi["worn"]) > 0:
		var tip := ". %d worn part%s (lowest %d%%) cut your odds: repair at the mech bay Workshop first" % [int(wi["worn"]), "" if int(wi["worn"]) == 1 else "s", int(floor(float(wi["lowest"]) * 100.0 + 0.001))]
		btn_enter.tooltip += tip
		btn_pilot.tooltip += tip
	if live and not sealed:
		btn_enter.tooltip = "Wait for the current fight to finish"
		btn_pilot.tooltip = btn_enter.tooltip


## The side-bet line on the screen (C97): the armed stake and its odds
## before you pay, the locked bet once the bout is sealed.
func side_bet_text(sealed: bool, kind: String, opp: int) -> String:
	var bet: Dictionary = arena.state().get("self_bet", {})
	if sealed and not bet.is_empty():
		return "SIDE BET LOCKED: %s ON YOU AT x%.2f  -  A WIN PAYS %s" % [HubUI.money(int(bet["stake"]), "chips"), float(bet["odds"]),
			HubUI.money(RingBets.self_payout(int(bet["stake"]), float(bet["odds"]), true), "chips")]
	if sealed:
		return ""
	var st := int(arena.self_stake)
	if st <= 0:
		return "BACK YOURSELF [6]: CHIPS ON YOUR OWN BOUT BEFORE YOU PAY, ODDS FROM THE LINE"
	var p: float = arena.ranked_odds(opp) if kind != "" and opp >= 0 else arena.bracket_odds()
	if arena.odds_defer and arena.odds_missed:
		return ""   # the line isn't worked out yet: the next redraw has it
	var o := RingBets.self_odds(p)
	var o_pilot := RingBets.self_odds(p, "pilot")
	return "SIDE BET ARMED: %s ON YOU  ~x%.2f SIM / x%.2f PILOT  -  LOCKED VS THE RIVAL YOU DRAW" % [HubUI.money(st, "chips"), o, o_pilot]


## The armed / locked stake as real chips on the felt pad, and the button.
func _refresh_stake(sealed: bool) -> void:
	if btn_stake == null:
		return
	var bet: Dictionary = arena.state().get("self_bet", {})
	var amt := int(bet.get("stake", 0)) if sealed else int(arena.self_stake)
	if amt != _stake_shown:
		_stake_shown = amt
		if _stake_stack and is_instance_valid(_stake_stack):
			_stake_stack.queue_free()
		_stake_stack = HubChips.build_stack(_stake_pad, amt, Vector3(-0.06, 0.012, -0.01), 2.0) if amt > 0 else null
	(_stake_pad.get_meta("label") as Label3D).text = ("LOCKED  %d" % amt) if sealed and amt > 0 else ("ON YOU  %d" % amt if amt > 0 else "SIDE BET")
	var txt := "BACK ME: " + ("%d" % int(arena.self_stake) if int(arena.self_stake) > 0 else "OFF")
	if sealed:
		txt = "BET LOCKED" if not bet.is_empty() else "BACK ME"
	ArenaProps.set_button(btn_stake, not sealed and not (arena.is_live() and int(arena._live_card_index) < 0), txt)
	btn_stake.tooltip = "Step your side bet on yourself (Chips): %s. Taken when you pay and the bout is sealed; odds fixed from the line vs the rival you draw" % " / ".join(RingBets.stake_steps().map(func(v: int) -> String: return str(v)))


## Condition below this shows on the terminal: the sim reads condition, and a
## part at 90% already costs a lot of win chance (playtest 2 ring.md, C14).
const WORN_SHOW := 0.9
const WORN_COL := Color(1.0, 0.82, 0.2)


## Your fitted parts, one per line (long names cut to fit the column), with
## stars and refine; a worn part shows its condition with "!", then one
## condition line (ECON-2, RING-16).
const NAME_MAX := 20


static func build_lines() -> String:
	return part_lines(GameState.loadout, GameState.equipped_instances())


## The drawn rival's parts in the same format, head and AI chip included,
## from its own instances (playtest 2 RING-16: the sim reads all of them).
static func rival_lines(r: Dictionary) -> String:
	return part_lines(r.get("loadout", {}), r.get("insts", {}))


static func part_lines(lo: Dictionary, insts: Dictionary) -> String:
	var rows: Array[String] = []
	var lowest := 1.0
	for slot in ["chassis", "head", "legs", "weapon_l", "weapon_r", "core", "chip"]:
		var id := String(lo.get(slot, ""))
		if id == "":
			continue
		var line := PartDB.part_name(id)
		if line.length() > NAME_MAX:
			line = line.left(NAME_MAX - 1).strip_edges() + "."
		var inst: Dictionary = insts.get(slot, {})
		if int(inst.get("stars", 0)) > 0:
			line += " " + "*".repeat(int(inst["stars"]))
		if int(inst.get("refine", 0)) > 0:
			line += " +%d" % int(inst["refine"])
		if not inst.is_empty() and Workshop.is_upgradable(inst):
			var c := float(inst.get("condition", 1.0))
			lowest = minf(lowest, c)
			if c < WORN_SHOW:
				line += "  %d%%!" % int(floor(c * 100.0 + 0.001))
		rows.append(line)
	rows.append("CONDITION %s %d%%" % ["LOWEST" if lowest < 1.0 else "ALL", int(floor(lowest * 100.0 + 0.001))])
	return "\n".join(rows)


## {worn, lowest}: fitted parts below WORN_SHOW.
static func worn_info() -> Dictionary:
	var worn := 0
	var lowest := 1.0
	for inst in GameState.equipped_instances().values():
		if not Workshop.is_upgradable(inst):
			continue
		var c := float(inst.get("condition", 1.0))
		if c < WORN_SHOW:
			worn += 1
			lowest = minf(lowest, c)
	return {"worn": worn, "lowest": lowest}


static func worn_warning(w: Dictionary) -> String:
	var n := int(w["worn"])
	return "%d WORN PART%s (LOWEST %d%%) CUT YOUR ODDS" % [n, "" if n == 1 else "S", int(floor(float(w["lowest"]) * 100.0 + 0.001))]


func _process(delta: float) -> void:
	_t += delta
	for m in _minis:
		ArenaProps.spin(m, delta, 0.7)
	if _warming and _warm_due():
		if arena.warm_odds(WARM_BUDGET_USEC):
			_warming = false
			refresh()
	_refresh_timer -= delta
	if _refresh_timer <= 0.0 and not _warming:
		_refresh_timer = 0.5 if is_focused() else 2.0
		refresh()
	if _screen.has("cursor"):
		(_screen["cursor"] as Label3D).visible = fmod(_t, 1.0) < 0.55


# =============================================================== building
func _build() -> void:
	var body := Color(0.1, 0.11, 0.14)
	var cyan := HubUI.CYAN
	Hub.solid_box(self, Vector3(1.6, TOP, 0.75), Vector3(0, TOP / 2, 0), body)
	# sloped console top
	var top := RobotBuilder.add_box(self, Vector3(1.66, 0.05, 0.62), Vector3(0, TOP + 0.04, 0.12), Color(0.16, 0.17, 0.2))
	top.rotation.x = 0.12
	arena._neon(self, Vector3(1.66, 0.03, 0.03), Vector3(0, TOP + 0.02, 0.44), cyan)
	arena._neon(self, Vector3(0.03, TOP - 0.1, 0.03), Vector3(-0.8, TOP / 2, 0.39), cyan.darkened(0.3))
	arena._neon(self, Vector3(0.03, TOP - 0.1, 0.03), Vector3(0.8, TOP / 2, 0.39), cyan.darkened(0.3))
	# screen housing on a neck
	RobotBuilder.add_box(self, Vector3(0.18, 0.4, 0.12), Vector3(0, TOP + 0.2, -0.22), Color(0.08, 0.08, 0.1))
	var screen := Node3D.new()
	screen.position = SCREEN_POS
	screen.rotation.x = -0.12
	add_child(screen)
	RobotBuilder.add_box(screen, Vector3(1.5, 0.9, 0.08), Vector3(0, 0, -0.05), Color(0.05, 0.05, 0.07))
	var glass := RobotBuilder.add_box(screen, Vector3(1.4, 0.8, 0.01), Vector3(0, 0, -0.005), Color(0.01, 0.03, 0.05), true)
	(glass.material_override as StandardMaterial3D).emission_energy_multiplier = 0.3
	arena._neon(screen, Vector3(1.52, 0.02, 0.02), Vector3(0, 0.46, 0), cyan)
	arena._neon(screen, Vector3(1.52, 0.02, 0.02), Vector3(0, -0.46, 0), cyan)
	RobotBuilder.add_box(screen, Vector3(0.006, 0.52, 0.004), Vector3(0, -0.02, 0.002), cyan.darkened(0.4), true)
	_screen["head"] = _label(screen, Vector3(0, 0.355, 0.004), 36, cyan, true)
	_screen["you_tag"] = _label(screen, Vector3(-0.36, 0.25, 0.004), 26, HubUI.GOOD, true)
	(_screen["you_tag"] as Label3D).text = "YOUR BUILD"
	_screen["rival_tag"] = _label(screen, Vector3(0.36, 0.25, 0.004), 26, HubUI.BAD, true)
	(_screen["rival_tag"] as Label3D).text = "MATCHED RIVAL"
	_screen["you"] = _label(screen, Vector3(-0.66, 0.19, 0.004), 30, Color(0.85, 1.0, 0.95), false)
	_screen["rival"] = _label(screen, Vector3(0.09, 0.19, 0.004), 30, Color(1.0, 0.88, 0.85), false)
	_screen["vs"] = _label(screen, Vector3(0, 0.06, 0.006), 40, HubUI.ACCENT, true)
	(_screen["vs"] as Label3D).text = "VS"
	_screen["status"] = _label(screen, Vector3(0, -0.31, 0.004), 24, HubUI.ACCENT, true)
	_screen["side_bet"] = _label(screen, Vector3(0, -0.375, 0.004), 22, HubChips.color_of(25).lightened(0.35), true)
	(_screen["side_bet"] as Label3D).width = 1.36 / 0.0011
	(_screen["side_bet"] as Label3D).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	(_screen["status"] as Label3D).width = 1.36 / 0.0011
	(_screen["status"] as Label3D).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var cur := _label(screen, Vector3(0.66, -0.4, 0.004), 22, cyan, true)
	cur.text = "_"
	_screen["cursor"] = cur
	# holo models of both robots, on pads either side of the screen
	_minis.append(ArenaProps.mini_robot(self, {}, "player", Vector3(-0.98, TOP + 0.02, -0.05), 0.2, HubUI.GOOD))
	_minis.append(ArenaProps.mini_robot(self, {}, "enemy", Vector3(0.98, TOP + 0.02, -0.05), 0.2, HubUI.BAD))
	for sx in [-0.98, 0.98]:
		Hub.solid_box(self, Vector3(0.36, TOP, 0.36), Vector3(sx, TOP / 2, -0.05), body)
	# buttons on the console (angled with the top)
	var panel := Node3D.new()
	panel.position = Vector3(0, TOP + 0.075, 0.16)
	panel.rotation.x = 0.12
	add_child(panel)
	var bsz := Vector3(0.26, 0.04, 0.16)
	btn_enter = ArenaProps.button(panel, bsz, Vector3(-0.6, 0, 0), "SIM BOUT  %d Cr" % arena.ENTRY_FEE, HubUI.GOOD.darkened(0.2), "Pay the entry and seal a sim fight", func(_b: int, _p: Vector3) -> void: press_enter(), 15)
	btn_watch = ArenaProps.button(panel, bsz, Vector3(-0.3, 0, 0), "WATCH LIVE", HubUI.CYAN.darkened(0.25), "Watch the sealed fight live from the stands", func(_b: int, _p: Vector3) -> void: press_watch(), 15)
	btn_quick = ArenaProps.button(panel, bsz, Vector3(0.0, 0, 0), "QUICK RESULT", MAGENTA_DARK, "Get the result now", func(_b: int, _p: Vector3) -> void: press_quick(), 15)
	btn_pilot = ArenaProps.button(panel, bsz, Vector3(0.3, 0, 0), "PILOT  %d Cr" % arena.ENTRY_FEE, Color(1.0, 0.6, 0.1).darkened(0.2), "Pay the entry and fly the bout yourself: real combat in the ring", func(_b: int, _p: Vector3) -> void: press_pilot(), 15)
	btn_title = ArenaProps.button(panel, bsz, Vector3(0.6, 0, 0), "TITLE SHOT", RingTitleCase.GOLD.darkened(0.25), "Challenge your division's champion once you've earned it", func(_b: int, _p: Vector3) -> void: press_title(), 15)
	for i in 5:
		var kl := HubFX.text(panel, Vector3(-0.6 + i * 0.3, 0.002, 0.12), "[%d]" % (i + 1), HubUI.DIM, 22, 0.0011)
		kl.rotation.x = -PI / 2
	# side bet (C97): a chip-coloured button and a green felt pad where the
	# armed stake sits, either side of the screen neck
	btn_stake = ArenaProps.button(panel, Vector3(0.36, 0.035, 0.11), Vector3(-0.38, 0, -0.17), "BACK ME: OFF", HubChips.color_of(25).darkened(0.15), "Side bet on yourself", func(_b: int, _p: Vector3) -> void: press_stake(), 14)
	var k6 := HubFX.text(panel, Vector3(-0.62, 0.002, -0.17), "[6]", HubUI.DIM, 22, 0.0011)
	k6.rotation.x = -PI / 2
	_stake_pad = Node3D.new()
	_stake_pad.position = Vector3(0.36, 0.0, -0.17)
	panel.add_child(_stake_pad)
	RobotBuilder.add_box(_stake_pad, Vector3(0.3, 0.012, 0.14), Vector3(0, 0.006, 0), Color(0.05, 0.3, 0.14))
	RobotBuilder.add_box(_stake_pad, Vector3(0.32, 0.008, 0.16), Vector3(0, 0.002, 0), Color(0.55, 0.42, 0.18))
	var pl6 := HubFX.text(_stake_pad, Vector3(0.0, 0.016, 0.055), "SIDE BET", Color(0.9, 0.85, 0.6), 18, 0.0011)
	pl6.rotation.x = -PI / 2
	_stake_pad.set_meta("label", pl6)
	# slip printer slot in the front face, with a little ready light
	RobotBuilder.add_box(self, Vector3(0.4, 0.035, 0.02), Vector3(0.45, TOP - 0.02, SLOT_Z - 0.005), Color(0.02, 0.02, 0.02))
	RobotBuilder.add_box(self, Vector3(0.03, 0.02, 0.01), Vector3(0.71, TOP - 0.02, SLOT_Z), HubUI.GOOD, true)
	var pl := HubFX.text(self, Vector3(0.45, TOP - 0.06, SLOT_Z + 0.002), "RESULT SLIPS", HubUI.DIM, 18, 0.0011)
	pl.outline_size = 2
	hub.add_sign("RANKED RING", Vector3(0, 2.55, -0.2), HubUI.CYAN, 72, self)


const MAGENTA_DARK := Color(0.8, 0.15, 0.6)


func _label(parent: Node3D, pos: Vector3, size: int, col: Color, centered: bool) -> Label3D:
	var l := Label3D.new()
	l.font_size = size
	l.pixel_size = 0.0011
	l.modulate = col
	l.outline_size = 4
	l.outline_modulate = Color(0, 0, 0, 0.8)
	l.position = pos
	if not centered:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	parent.add_child(l)
	return l
