class_name RunEndScreen
extends Control
## C27: one debrief screen at the end of a deployment, shown over the yard
## before the cut to the mech bay (N5, RUST-8, RUST-10).
##   Extract: the haul reveals tile by tile and its Credit value counts up.
##   Death:   what killed you (bot or rival + weapon, or the hazard), where it
##            happened (district, zone and a map with the spot marked), the
##            haul lost, the gadget belt lost, equipped parts lost or worn,
##            and what the Recall Tags saved.
## The pilot XP tally (RunDebrief, embedded) sits on the right, so the mech
## bay doesn't show a second debrief. The screen stays until a key, click or
## pad button (the first press skips the animation). Headless runs (tests,
## CI) continue on their own after END_DELAY unless hold_in_headless is set.
##
## DeployWorld hooks (marked "# C27"):
##   RunEndScreen.track(player)                after the player spawns
##   RunEndScreen.collect(world, ...)          in end_run, before finish_run
##   RunEndScreen.open_over(world, info)       a beat after end_run

signal continued

const PilotStyle := preload("res://scripts/progression/pilot_style.gd")
const CAUSE_META := "run_end_cause"      # hazards set this on the player just before take_hit
const HIT_META := "run_end_last_hit"     # {name, weapon, t, cause}
const ATTACKER_META := "run_end_attacker" # last robot that hit the player: {name, weapon, t}
const OPEN_DELAY := 1.2       # the beam-out / sever beat before the screen
const END_DELAY := 2.3        # headless only: auto-continue (OPEN_DELAY + this = old 3.5 s)
const MIN_HOLD := 0.8         # presses before this are ignored (still firing when it ended)
const KILLER_WINDOW := 20.0   # seconds: older hits don't count as the killer
const TILE_TIME := 0.22

static var hold_in_headless: bool = false  # tests: keep the screen up without a display

var info: Dictionary = {}
var world: Node = null
var xp: RunDebrief = null
var value_label: Label
var scrap_label: Label
var hint: Label
var tiles: Array[Control] = []
var revealed: bool = false
var _age: float = 0.0
var _tw: Tween
var _done: bool = false
var _map: Control = null
var _can_continue: bool = false


# ------------------------------------------------------------- tracking
## Remembers who hit the player last, with what (for "killed by").
static func track(p: Robot) -> void:
	if p == null:
		return
	p.damaged.connect(func(_slot: String, att: Robot) -> void:
		var now := Time.get_ticks_msec() / 1000.0
		var hit := {"t": now, "cause": String(p.get_meta(CAUSE_META, "")), "name": "", "weapon": ""}
		if p.has_meta(CAUSE_META):
			p.remove_meta(CAUSE_META)
		if att != null and is_instance_valid(att):
			hit["name"] = attacker_name(att, p)
			hit["weapon"] = weapon_name(att)
			p.set_meta(ATTACKER_META, {"name": hit["name"], "weapon": hit["weapon"], "t": now})
		p.set_meta(HIT_META, hit))


static func attacker_name(att: Robot, p: Robot) -> String:
	if att == p:
		return "Your own blast"
	if att is RivalRobot:
		return "Rival pilot %s" % att.display_name
	if att.has_meta("boss"):
		return "Boss %s" % att.display_name
	return att.display_name


## "Tack Spitter (Left arm)": the weapon landing this hit (hitscan, beams,
## melee), else the one it fired last (projectiles land later), else its
## first weapon.
static func weapon_name(att: Robot) -> String:
	var slot := att.hit_weapon_slot if att.hit_weapon_slot != "" else att.last_fired_slot
	if slot == "" or not att.parts.has(slot):
		for s in ["weapon_l", "weapon_r"]:
			if att.parts.has(s):
				slot = s
				break
	if slot == "" or not att.parts.has(slot):
		return ""
	return "%s (%s)" % [PartDB.part_name(String(att.parts[slot]["id"])), String(PartDB.SLOT_LABELS.get(slot, slot))]


## Killer summary for a death: {line, sub}. line is the headline ("Rival
## pilot Vex", "Lightning strike"); sub the weapon or extra context.
static func killer_of(p: Robot, quit: bool, sever_reason: String) -> Dictionary:
	if quit:
		return {"line": "Pilot disconnected", "sub": "Quit mid-run: counts as a severed link"}
	if sever_reason.find("RAID TIMER") >= 0:
		return {"line": "Raid timer expired", "sub": "The uplink closed before you reached an exit"}
	var now := Time.get_ticks_msec() / 1000.0
	var hit: Dictionary = p.get_meta(HIT_META, {}) if p else {}
	var att: Dictionary = p.get_meta(ATTACKER_META, {}) if p else {}
	var att_recent := not att.is_empty() and now - float(att.get("t", -999.0)) < KILLER_WINDOW
	if String(hit.get("cause", "")) != "":
		var sub := ("after taking fire from %s" % String(att["name"])) if att_recent else ""
		return {"line": String(hit["cause"]), "sub": sub}
	if att_recent:
		return {"line": String(att["name"]), "sub": String(att.get("weapon", ""))}
	return {"line": "Unknown", "sub": "No hostile hit logged: hazard, overheat or a stray round"}


# ------------------------------------------------------------- collect
## Name of the locked crate the bot is hauling, "" if none. Read it before
## LootInteract.on_run_end clears player.carried_crate (a death drops it).
static func carried_crate_name(p: Node) -> String:
	if p == null:
		return ""
	var c: Variant = p.get("carried_crate")
	if not is_instance_valid(c):
		return ""
	return String((c as Node).get("display_name"))


## Everything the screen shows, read before GameState.finish_run banks or
## clears it. parts: haul (part ids or instances, LootInteract.haul_for_finish).
## `carried`: carried_crate_name() snapshot. On extract the crate is already in
## LootVault.run_crates; on a death it was dropped, so it is listed from here.
static func collect(w: Node, extracted: bool, parts: Array, scrap: int, lost: Array, zone: String, zname: String, carried: String = "") -> Dictionary:
	var p: Robot = w.get("player")
	var d := {
		"extracted": extracted, "junk": bool(w.get("junk_run")), "zone": zone, "zone_name": zname,
		"sever_reason": String(w.get("sever_reason")).trim_prefix(" · "), "scrap": scrap,
		"parts": [], "items": [], "crates": [], "belt": [], "lost": [], "saved": [], "value": 0,
		"pos": p.global_position if p else Vector3.ZERO, "place": "", "wear_pct": 0,
	}
	var total := 0
	for part in parts:
		var inst: Dictionary = part if part is Dictionary else {"id": String(part)}
		var id := String(inst.get("id", ""))
		var v := VendorLogic.instance_price(inst) if part is Dictionary else VendorLogic.sell_price(id)
		total += v
		d["parts"].append({"name": PartDB.part_name(id), "tier": Loot.effective_tier(inst), "value": v})
	var lv := w.get_node_or_null("/root/LootVault")
	if lv:
		var ri: Dictionary = lv.get("run_items")
		for id in ri:
			var v := Loot.item_sell_value(String(id)) * int(ri[id])
			total += v
			d["items"].append({"name": Loot.item_name(String(id)), "n": int(ri[id]), "value": v})
		for t in lv.get("run_crates"):
			d["crates"].append(String(Loot.crate_info(int(t)).get("name", "Crate")))
		var rg: Dictionary = lv.get("run_gadgets")
		for id in rg:
			d["items"].append({"name": GadgetDB.gadget_name(String(id)), "n": int(rg[id]), "value": 0})
	var lifted: Variant = w.get("lifted_crates")  # Tyler 12/16: crates sent home from a crate-only pad
	d["lifted"] = (lifted as Array).duplicate() if lifted is Array else []
	if not extracted and carried != "":
		d["crates"].append(carried)  # C27: the crate on a dead bot is part of the haul lost
	d["value"] = total
	var wi: Variant = w.get("world_info")
	var district := RaidEventDB.district_name_at(wi, d["pos"]) if wi is Dictionary else ""
	d["place"] = district
	if not extracted:
		if p:
			d["killer"] = killer_of(p, bool(w.get("quit_severed")), String(w.get("sever_reason")))
		if not d["junk"]:
			for s in GadgetStock.belt():
				if int(s.get("count", 0)) > 0:
					d["belt"].append("%dx %s" % [int(s["count"]), GadgetDB.gadget_name(String(s["id"]))])
			for e in lost:
				d["lost"].append("%s (%s)" % [PartDB.part_name(String(e.get("id", ""))), String(PartDB.SLOT_LABELS.get(String(e.get("slot", "")), ""))])
			if not lost.is_empty() and p:
				d["saved"] = RunGuard.saved_names((p as PlayerRobot).loadout, lost)
			else:
				d["wear_pct"] = int(round(GameState.WEAR_SEVERED * Perks.mult("wear") * 100.0))
	return d


## "Crates lifted to base mid-raid: 1 (Steel Crate)", or "" when none were.
static func lifted_line(d: Dictionary) -> String:
	var names: Array = d.get("lifted", [])
	if names.is_empty():
		return ""
	return "Crates lifted to base mid-raid: %d (%s)" % [names.size(), ", ".join(names)]


## One line for the LAST RUN board: "Killed by Rival pilot Vex (Tack
## Spitter (Left arm)) in Rust Town."
static func report_line(d: Dictionary) -> String:
	var k: Dictionary = d.get("killer", {})
	if k.is_empty():
		return ""
	var where := String(d.get("place", ""))
	var s := "Killed by %s" % String(k["line"]) if String(k["line"]) != "Unknown" else "Cause unknown"
	if String(k.get("sub", "")) != "" and String(k["line"]) != "Unknown":
		s += " (%s)" % String(k["sub"])
	if where != "":
		s += " in %s" % where
	return s + "."


# ------------------------------------------------------------------ open
static func open_over(w: Node, d: Dictionary) -> RunEndScreen:
	var layer := CanvasLayer.new()
	layer.layer = 12
	layer.name = "RunEndLayer"
	w.add_child(layer)
	var s := RunEndScreen.new()
	s.name = "RunEndScreen"
	s.info = d
	s.world = w
	layer.add_child(s)
	return s


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = PilotStyle.theme()
	var ok := bool(info.get("extracted", false))
	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.03, 0.02, 0.72) if ok else Color(0.06, 0.0, 0.0, 0.78)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", PilotStyle.box(Color(0.07, 0.075, 0.09, 0.97), PilotStyle.GOOD.darkened(0.4) if ok else PilotStyle.BAD.darkened(0.3), 2, 8, 22))
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)

	var head := HBoxContainer.new()
	v.add_child(head)
	var title := PilotStyle.label("EXTRACTED" if ok else "LINK SEVERED", 34, PilotStyle.GOOD if ok else PilotStyle.BAD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var tag := String(info.get("zone_name", ""))
	if bool(info.get("junk", false)):
		tag += "  ·  JUNKYARD BOT"
	if not ok and String(info.get("sever_reason", "")) != "":
		tag = String(info["sever_reason"]) + "  ·  " + tag
	head.add_child(PilotStyle.label(tag, 14, PilotStyle.TEXT_DIM))
	v.add_child(HSeparator.new())

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 18)
	v.add_child(cols)
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(560, 0)
	left.add_theme_constant_override("separation", 6)
	cols.add_child(left)
	if not ok:
		_build_death(left)
	_build_haul(left, ok)

	var d := Progression.last_debrief
	if not d.is_empty():
		xp = RunDebrief.new()
		xp.embedded = true
		xp.debrief = d
		xp.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		cols.add_child(xp)
		d["seen"] = true  # one debrief: the mech bay won't show the XP tally again
		Progression._save()

	var sline := ExtractStreak.result_line(info.get("streak", {}))  # C58
	if sline != "":
		var sd: Dictionary = info.get("streak", {})
		var scol := PilotStyle.BAD if int(sd.get("lost", 0)) > 0 else (PilotStyle.TEXT_DIM if bool(sd.get("junk", false)) else PilotStyle.GOOD)
		if int(info.get("streak_scrap", 0)) > 0:
			sline += "  ·  +%d Scrap streak bonus" % int(info["streak_scrap"])
		var sl := PilotStyle.label(sline, 15, scol)
		sl.name = "StreakLine"
		v.add_child(sl)
	var fame := int(world.get("raid_fame_paid")) if world else 0
	if fame > 0:
		v.add_child(PilotStyle.label("Fame +%d" % fame, 15, PilotStyle.CREDITS))
	hint = PilotStyle.label("Press any key to skip", 14, PilotStyle.TEXT_FAINT)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(hint)
	_animate()


# ----------------------------------------------------------------- death
func _build_death(v: VBoxContainer) -> void:
	var k: Dictionary = info.get("killer", {"line": "Unknown", "sub": ""})
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	v.add_child(row)
	var txt := VBoxContainer.new()
	txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	txt.add_theme_constant_override("separation", 2)
	row.add_child(txt)
	txt.add_child(PilotStyle.header("Killed by"))
	var kl := PilotStyle.label(String(k.get("line", "Unknown")), 22, PilotStyle.BAD.lightened(0.2))
	kl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	txt.add_child(kl)
	if String(k.get("sub", "")) != "":
		var ks := PilotStyle.label(String(k["sub"]), 14, PilotStyle.TEXT)
		ks.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		txt.add_child(ks)
	txt.add_child(_gap(6))
	txt.add_child(PilotStyle.header("Where"))
	var place := String(info.get("place", ""))
	var zname := String(info.get("zone_name", ""))
	txt.add_child(PilotStyle.label(place + ("  ·  " if place != "" and zname != "" else "") + zname, 16, PilotStyle.TEXT))
	var pos: Vector3 = info.get("pos", Vector3.ZERO)
	txt.add_child(PilotStyle.label("x %d, z %d" % [int(pos.x), int(pos.z)], 12, PilotStyle.TEXT_FAINT))
	_map = _death_map(pos)
	if _map:
		row.add_child(_map)

	var lost: Array = info.get("lost", [])
	var saved: Array = info.get("saved", [])
	var belt: Array = info.get("belt", [])
	if not lost.is_empty():
		_kv(v, "Equipped parts lost", ", ".join(lost), PilotStyle.BAD)
		if not saved.is_empty():
			_kv(v, "Recall Tag saved", ", ".join(saved), PilotStyle.GOOD)
	elif int(info.get("wear_pct", 0)) > 0:
		_kv(v, "Equipped parts", "recovered, worn -%d%% (%s rule)" % [int(info["wear_pct"]), zname], PilotStyle.CREDITS)
	if not belt.is_empty():
		_kv(v, "Gadget belt lost", ", ".join(belt) + "  ·  restock in the mech bay GADGETS tab", PilotStyle.BAD)
	elif not bool(info.get("junk", false)):
		_kv(v, "Gadget belt", "was empty", PilotStyle.TEXT_DIM)


func _kv(v: VBoxContainer, k: String, val: String, col: Color) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	var kl := PilotStyle.label(k, 14, PilotStyle.TEXT_DIM)
	kl.custom_minimum_size = Vector2(170, 0)
	h.add_child(kl)
	var vl := PilotStyle.label(val, 14, col)
	vl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	h.add_child(vl)
	v.add_child(h)


func _gap(px: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, px)
	return c


## The deployment map (the minimap's static texture) with the death spot
## marked. null when there is no minimap (unit tests).
func _death_map(pos: Vector3) -> Control:
	var mm: Node = world.get("minimap") if world else null
	var tex: Variant = mm.get("_tex") if mm else null
	if not (tex is Texture2D):
		return null
	var c := Control.new()
	c.custom_minimum_size = Vector2(170, 170)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t: Texture2D = tex
	var tp: Vector2 = mm.call("_w2t", Vector2(pos.x, pos.z))
	var self_ref := self
	c.draw.connect(func() -> void:
		var r := Rect2(Vector2.ZERO, c.size)
		c.draw_texture_rect(t, r, false)
		c.draw_rect(r, PilotStyle.BORDER, false, 1.0)
		var at := tp / Vector2(t.get_size()) * c.size
		var pulse := 0.6 + 0.4 * sin(self_ref._age * 6.0)
		c.draw_circle(at, 9.0, Color(1, 0.3, 0.25, 0.25 * pulse))
		var a := 6.0
		c.draw_line(at + Vector2(-a, -a), at + Vector2(a, a), PilotStyle.BAD, 3.0)
		c.draw_line(at + Vector2(-a, a), at + Vector2(a, -a), PilotStyle.BAD, 3.0))
	return c


# ------------------------------------------------------------------ haul
func _build_haul(v: VBoxContainer, ok: bool) -> void:
	var col := PilotStyle.GOOD if ok else PilotStyle.BAD
	var hh := HBoxContainer.new()
	v.add_child(hh)
	var hl := PilotStyle.header("Haul banked" if ok else "Haul lost")
	hl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hh.add_child(hl)
	scrap_label = PilotStyle.label("0 Scrap", 16, PilotStyle.TEXT)
	hh.add_child(scrap_label)
	hh.add_child(PilotStyle.label("  ·  ", 16, PilotStyle.TEXT_FAINT))
	value_label = PilotStyle.label("0 Cr", 20, PilotStyle.CREDITS if ok else PilotStyle.BAD)
	hh.add_child(value_label)
	var grid := HFlowContainer.new()
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	v.add_child(grid)
	for p in info.get("parts", []):
		var tc := Loot.tier_color(int(p["tier"]))
		grid.add_child(_tile(String(p["name"]), "%d Cr" % int(p["value"]), tc, ok))
	for it in info.get("items", []):
		grid.add_child(_tile("%dx %s" % [int(it["n"]), String(it["name"])], ("%d Cr" % int(it["value"])) if int(it["value"]) > 0 else "", PilotStyle.TEXT_DIM, ok))
	for cname in info.get("crates", []):
		grid.add_child(_tile(String(cname), "locked crate", PilotStyle.ACCENT, ok))
	if tiles.is_empty():
		v.add_child(PilotStyle.label("Nothing in the bag.", 14, PilotStyle.TEXT_DIM))
	elif not ok:
		v.add_child(PilotStyle.label("Unbanked: lost with the link.", 12, col.darkened(0.1)))
	var ll := lifted_line(info)
	if ll != "":
		v.add_child(PilotStyle.label(ll + " (safe in storage)", 13, PilotStyle.GOOD))


func _tile(text: String, sub: String, tier_col: Color, ok: bool) -> Control:
	var p := PanelContainer.new()
	var bg := Color(0.1, 0.11, 0.13) if ok else Color(0.13, 0.07, 0.07)
	p.add_theme_stylebox_override("panel", PilotStyle.box(bg, tier_col, 2, 4, 8))
	p.custom_minimum_size = Vector2(132, 0)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 0)
	p.add_child(vb)
	var l := PilotStyle.label(text, 13, tier_col.lightened(0.25) if ok else PilotStyle.TEXT_DIM)
	vb.add_child(l)
	if sub != "":
		vb.add_child(PilotStyle.label(sub, 11, PilotStyle.CREDITS if ok else PilotStyle.BAD.darkened(0.1)))
	p.modulate.a = 0.0
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tiles.append(p)
	return p


# ------------------------------------------------------------- animation
func _animate() -> void:
	_tw = create_tween()
	_tw.tween_interval(0.25)
	for t in tiles:
		_tw.tween_property(t, "modulate:a", 1.0, TILE_TIME * 0.6)
		_tw.parallel().tween_property(t, "scale", Vector2.ONE, TILE_TIME).from(Vector2(1.25, 1.25)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_tw.tween_interval(0.06)
	var ok := bool(info.get("extracted", false))
	_tw.tween_method(_set_value, 0.0, float(info.get("value", 0)), 0.9 if ok else 0.5).set_ease(Tween.EASE_OUT)
	_tw.parallel().tween_method(_set_scrap, 0.0, float(info.get("scrap", 0)), 0.9 if ok else 0.5)
	_tw.tween_callback(func() -> void: revealed = true)


func _set_value(n: float) -> void:
	value_label.text = "%s Cr" % PilotScreen._num(int(n))


func _set_scrap(n: float) -> void:
	scrap_label.text = "%d Scrap" % int(n)


## Jumps to the end of every count-up (first key press, tests, shots).
func finish_now() -> void:
	if _tw and _tw.is_valid():
		_tw.kill()
	for t in tiles:
		t.modulate.a = 1.0
		t.scale = Vector2.ONE
	_set_value(float(info.get("value", 0)))
	_set_scrap(float(info.get("scrap", 0)))
	revealed = true
	if xp and not xp.done:
		xp.finish_now()
	_ready_to_continue()


func _ready_to_continue() -> void:
	if hint and not _can_continue:
		_can_continue = true
		hint.text = "Press any key to return to the mech bay"
		hint.add_theme_color_override("font_color", PilotStyle.TEXT)


func _process(delta: float) -> void:
	_age += delta
	if _map:
		_map.queue_redraw()  # pulsing death marker
	if revealed and (xp == null or xp.done):
		_ready_to_continue()
	if DisplayServer.get_name() == "headless" and not hold_in_headless and _age >= END_DELAY:
		continue_to_garage()


func _input(event: InputEvent) -> void:
	var pressed: bool = (event is InputEventKey and event.pressed and not event.echo) \
		or (event is InputEventMouseButton and event.pressed) \
		or (event is InputEventJoypadButton and event.pressed)
	if not pressed:
		return
	get_viewport().set_input_as_handled()  # never opens the pause menu or fires
	if _age < MIN_HOLD:
		return
	press()


## Same as a key press: skip the reveal first, then continue.
func press() -> void:
	if not revealed or (xp and not xp.done):
		finish_now()
		return
	continue_to_garage()


func continue_to_garage() -> void:
	if _done:
		return
	_done = true
	# Levels gained this run get their own screen before the mech bay.
	var up := LevelUpScreen.open_if_leveled(get_parent(), Progression.last_debrief)
	if up == null:
		_leave()
		return
	visible = false
	set_process(false)
	set_process_input(false)
	up.continued.connect(_leave)


func _leave() -> void:
	continued.emit()
	GameState.request_scene("garage")
