extends TabContainer
## Workshop tabs: Repair, Fuse, Refine, Affixes (C77 reroll), Break down, Fabricate, Research and
## the Companion bay. All rules live in Workshop (scripts/builder/workshop.gd);
## this panel lists what is possible, shows costs and calls the actions.
## Emits action_done(message, ok) after every action so the garage can
## refresh Scrap, the stash and the build.

signal action_done(message: String, ok: bool)
signal part_focused(uid: String)

const Style := preload("res://scripts/garage/garage_style.gd")
const PartCard := preload("res://scripts/garage/part_card.gd")
const COMPANION_PANEL := "res://scripts/companion/companion_panel.gd"

const SalvageIcon := preload("res://scripts/garage/salvage_icon.gd")

const TAB_KEYS: Array[String] = ["repair", "fuse", "refine", "affixes", "breakdown", "fabricate", "salvage", "research", "companion"]
const TAB_TITLES := {
	"repair": "Repair", "fuse": "Fuse", "refine": "Refine", "affixes": "Affixes", "breakdown": "Break down",
	"fabricate": "Fabricate", "salvage": "Salvage", "research": "Research", "companion": "Companion",
}
const TAB_HELP := {
	"repair": "Worn parts lose health and damage. Repairs restore them to 100%. Scrap-tier parts cost only Scrap; better parts also cost Credits.",
	"fuse": "Fuse a part with 2 fodder points at the same star level: the kept part gains a star (+6% stats) and is fully repaired; the fodder is destroyed. An exact copy is worth 1 point. Any other part of the same slot and the same or higher tier also works: 1 point for the first star, ½ after that (1 if it shares the part's family). Costs Scrap and Credits, more for higher tiers and stars.",
	"refine": "Refining raises a part one tier (+10% stats). Up to +2. The part must be above 50% condition. Reaching Refined or higher rolls a new affix (or upgrades the weakest one). Costs Scrap and Credits, priced by the tier it becomes.",
	"affixes": "Reroll one affix of a part into a fresh one; the others stay locked in. Costs Scrap and Credits by tier, and each reroll of the same copy costs 50% more.",
	"breakdown": "Break unequipped parts down into Scrap. Value depends on tier, refine, stars and condition. Junk parts are worthless. Family parts also give their family's salvage (Ion Coils, Piston Rods...) for Salvage recipes.",
	"fabricate": "Build fresh, perfect-condition parts from Scrap, or mods (attachments) for their sockets. Some recipes need research first.",
	"salvage": "Typed salvage comes from breaking down family parts: more for higher tiers, refines and stars. Spend a family's salvage plus Scrap to build one of its parts here. No research needed.",
	"research": "Research projects unlock fabricator recipes. Finish prerequisites to open new branches.",
}

var focus_uid: String = ""
var _confirm_uid: String = ""
var fab_mode: String = "parts"   # Fabricate tab view: "parts" | "mods" (C82)
var _lists: Dictionary = {}    # key -> VBoxContainer holding rows
var _tops: Dictionary = {}     # key -> VBoxContainer above the list
var companion_panel: Control = null


func _init() -> void:
	tab_alignment = TabBar.ALIGNMENT_LEFT
	add_theme_font_size_override("font_size", 14)
	for key in TAB_KEYS:
		var page: Control
		if key == "companion":
			page = _make_companion_page()
		else:
			page = _make_page(key)
		page.name = String(TAB_TITLES[key])
		add_child(page)
	tab_changed.connect(func(_i: int) -> void: refresh())


func _make_page(key: String) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	var help := Style.label(String(TAB_HELP[key]), 13, Style.TEXT_DIM)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(help)
	var top := VBoxContainer.new()
	v.add_child(top)
	_tops[key] = top
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 5)
	sc.add_child(list)
	_lists[key] = list
	return v


func _make_companion_page() -> Control:
	if ResourceLoader.exists(COMPANION_PANEL):
		var script: Script = load(COMPANION_PANEL)
		if script and script.can_instantiate():
			var inst: Object = script.new()
			if inst is Control:
				companion_panel = inst
				var sc := ScrollContainer.new()
				companion_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				companion_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
				sc.add_child(companion_panel)
				return sc
			elif inst is Node:
				(inst as Node).queue_free()
	var c := CenterContainer.new()
	var v := VBoxContainer.new()
	c.add_child(v)
	var t := Style.label("COMPANION BAY OFFLINE", 22, Style.TEXT_FAINT)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var s := Style.label("The companion drone rig hasn't been installed in this build yet.", 13, Style.TEXT_FAINT)
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(s)
	return c


func current_key() -> String:
	return TAB_KEYS[current_tab]


func show_tab(key: String) -> void:
	var i := TAB_KEYS.find(key)
	if i >= 0:
		current_tab = i
		refresh()


func set_focus(uid: String) -> void:
	focus_uid = uid
	refresh()


# ----------------------------------------------------------------- refresh
func refresh() -> void:
	_update_titles()
	var key := current_key()
	if not _lists.has(key):
		return
	var list: VBoxContainer = _lists[key]
	var top: VBoxContainer = _tops[key]
	for box in [list, top]:
		for c in (box as Node).get_children():
			box.remove_child(c)
			c.queue_free()
	match key:
		"repair":
			_fill_repair(top, list)
		"fuse":
			_fill_fuse(top, list)
		"refine":
			_fill_refine(top, list)
		"affixes":
			_fill_affixes(top, list)
		"breakdown":
			_fill_breakdown(top, list)
		"fabricate":
			_fill_fab_extras(list)  # C83: boss recipes + blueprints first
			_fill_fabricate(top, list)
		"salvage":
			_fill_salvage(top, list)
		"research":
			_fill_research(top, list)
	if list.get_child_count() == 0:
		var l := Style.label(_empty_text(key), 13, Style.TEXT_FAINT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list.add_child(l)


func _empty_text(key: String) -> String:
	match key:
		"repair":
			return "Everything is in perfect condition."
		"fuse":
			return "No duplicates yet. Collect 3 copies of a part at the same star level."
		"refine":
			return "No refinable parts. Junk and Mystic parts can't be refined."
		"affixes":
			return "No parts with affixes yet. Refined, Elite, Legendary and Mystic parts carry them, and refining a part to Refined adds one."
		"breakdown":
			return "No spare parts to break down (equipped and junk parts are kept)."
		"fabricate":
			return "No fabricator recipes known."
		"salvage":
			return "No salvage recipes known."
		"research":
			return "No research projects available."
	return ""


func _update_titles() -> void:
	var damaged := _damaged().size()
	var fusable := 0
	for g in _fuse_groups():
		if bool(g["ready"]):
			fusable += 1
	var avail := 0
	for rid in PartDB.research_order:
		if Workshop.research_state(rid) == "available":
			avail += 1
	var craftable := 0
	for r in Salvage.recipes():
		if Salvage.craft_block(String(r["id"])) == "":
			craftable += 1
	var counts := {"repair": damaged, "fuse": fusable, "salvage": craftable, "research": avail}
	for i in TAB_KEYS.size():
		var key := TAB_KEYS[i]
		var t := String(TAB_TITLES[key])
		if int(counts.get(key, 0)) > 0:
			t += " (%d)" % int(counts[key])
		set_tab_title(i, t)


# -------------------------------------------------------------- row helpers
const ICON_PX := 72

## Framed picture of a part (cached ItemIcons render, rarity-styled). Pass
## the instance so refined parts show their raised tier's look.
func _part_icon(id: String, inst: Dictionary = {}, px: int = ICON_PX) -> Control:
	var own := int(PartDB.get_part(id).get("tier", 0))
	var shown := Style.part_tier(id, inst)
	var frame := PanelContainer.new()
	frame.name = "PartIcon"
	frame.add_theme_stylebox_override("panel", Style.box(Color(0.06, 0.07, 0.09), Style.tier_color(shown).darkened(0.25), 1, 5, 3))
	frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(ItemIconRect.make("part", id, Vector2(px, px), InvItems.part_size(id), shown if shown != own else -1))
	return frame


func _row(list: Control, uid: String, info: String, btn_text: String, enabled: bool, action: Callable, info_color: Color = Style.TEXT_DIM) -> Button:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	list.add_child(row)
	var inst := GameState.get_instance(uid)
	row.add_child(_part_icon(String(inst.get("id", "")), inst))
	var card: Control = PartCard.new(uid, "", true)
	card.custom_minimum_size = Vector2(230, 0)
	card.call("set_selected", uid == focus_uid)
	card.connect("clicked", func(u: String) -> void: set_focus(u); part_focused.emit(u))
	row.add_child(card)
	var il := Style.label(info, 13, info_color)
	il.custom_minimum_size = Vector2(170, 0)
	il.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	il.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	il.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(il)
	var b := Style.button(btn_text, 13)
	b.custom_minimum_size = Vector2(150, 34)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.disabled = not enabled
	b.pressed.connect(action)
	row.add_child(b)
	return b


func _cost_color(cost: int, cr: int = 0) -> Color:
	return Style.SCRAP if Workshop.can_pay(cost, cr) else Style.BAD


## C76: put the Scrap + Credits price on an action button. When the pilot is
## short the button stays pressable (the press explains what's missing), but
## turns red and its tooltip says how much is short.
func _price_button(b: Button, verb: String, scrap: int, cr: int) -> void:
	b.text = "%s  ·  %s" % [b.text, Workshop.cost_text(scrap, cr)]
	b.custom_minimum_size.x = maxf(b.custom_minimum_size.x, 200.0 if cr > 0 else 150.0)
	var why := Workshop.short_message(verb, scrap, cr)
	if why != "":
		b.add_theme_color_override("font_color", Style.BAD)
		b.add_theme_color_override("font_hover_color", Style.BAD)
		b.tooltip_text = why
	Currency.on_button(b, "credits" if cr > 0 else "scrap", 16)


func _focus_note(top: Control, text: String) -> void:
	var l := Style.label(text, 13, Style.ACCENT)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	top.add_child(l)


func _done(err: String, ok_text: String) -> void:
	if err == "":
		SoundKit.cue("workshop_fab", -6.0, 1.0, 0.3)
		action_done.emit(ok_text + Blueprints.learned_note(Blueprints.take_pending()), true)  # C83
	else:
		action_done.emit(err, false)


func _sorted_equipped_first(list: Array) -> Array:
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ea := GameState.is_equipped(String(a["uid"]))
		var eb := GameState.is_equipped(String(b["uid"]))
		if ea != eb:
			return ea
		if String(a["uid"]) == focus_uid or String(b["uid"]) == focus_uid:
			return String(a["uid"]) == focus_uid
		return PartDB.part_name(String(a["id"])) < PartDB.part_name(String(b["id"])))
	return list


# ------------------------------------------------------------------ repair
func _damaged() -> Array:
	return GameState.inventory.filter(func(i: Dictionary) -> bool: return float(i["condition"]) < 0.999 and Workshop.repair_cost(String(i["uid"])) > 0)


func _fill_repair(top: Control, list: Control) -> void:
	var total := Workshop.equipped_repair_total()
	var total_cr := Workshop.equipped_repair_credits()
	var hb := HBoxContainer.new()
	top.add_child(hb)
	var b := Style.accent_button("Repair all equipped  (%s)" % Workshop.cost_text(total, total_cr) if total > 0 else "Equipped parts are pristine", 15)
	b.name = "RepairAll"
	b.disabled = total <= 0 or GameState.scrap <= 0
	b.pressed.connect(repair_all)
	if total_cr > 0:
		Currency.on_button(b, "credits", 16)
	hb.add_child(b)
	if not Workshop.can_pay(total, total_cr):
		hb.add_child(Style.label("Not enough for everything: cheapest repairs first.", 12, Style.WARN))
	# Free field patch (NEWBIE-1): only when you can't pay and parts are below 50%.
	if Workshop.field_patch_block() == "":
		var fp := Style.button("FREE FIELD PATCH: %d part%s → %d%%" % [Workshop.field_patch_targets().size(), "" if Workshop.field_patch_targets().size() == 1 else "s", int(Workshop.FIELD_PATCH_LEVEL * 100.0)], 15)
		fp.name = "FieldPatch"
		fp.tooltip_text = "Short on Scrap? The bay crew patches every fitted part below %d%% back up to %d%% for free.\nA full repair to 100%% still costs Scrap (and Credits above Scrap tier). Sell Scrap-worthy loot or run the free Junkyard Bot to earn it." % [int(Workshop.FIELD_PATCH_LEVEL * 100.0), int(Workshop.FIELD_PATCH_LEVEL * 100.0)]
		fp.add_theme_color_override("font_color", Style.GOOD)
		fp.pressed.connect(field_patch)
		hb.add_child(fp)
	var items := _sorted_equipped_first(_damaged())
	for inst in items:
		var uid := String(inst["uid"])
		var c := Workshop.repair_cost(uid)
		var cr := Workshop.repair_credits(uid)
		var rb := _row(list, uid, "%d%% → 100%%" % int(floor(float(inst["condition"]) * 100.0 + 0.001)),
			"Repair", true, repair_part.bind(uid), _cost_color(c, cr))
		_price_button(rb, "repair", c, cr)


func repair_part(uid: String) -> String:
	var name := PartDB.part_name(String(GameState.get_instance(uid).get("id", "")))
	var c := Workshop.repair_cost(uid)
	var cr := Workshop.repair_credits(uid)
	var err := Workshop.repair(uid)
	_done(err, "Repaired %s for %s." % [name, Workshop.cost_text(c, cr)])
	return err


func field_patch() -> String:
	var n := Workshop.field_patch_targets().size()
	var err := Workshop.field_patch()
	_done(err, "Field patch: %d part%s brought up to %d%% for free. A full repair still costs Scrap." % [n, "" if n == 1 else "s", int(Workshop.FIELD_PATCH_LEVEL * 100.0)])
	return err


func repair_all() -> int:
	var spent := Workshop.repair_all_equipped()
	if spent > 0:
		_done("", "Repaired equipped parts for %s." % Workshop.cost_text(spent, Workshop.last_repair_all_credits))
	else:
		_done("Nothing repaired (not enough Scrap or Credits, or nothing damaged).", "")
	return spent


# -------------------------------------------------------------------- fuse
## One entry per (part id, stars) group that can be fused now, has a spare
## exact copy, or holds the focused part. C78: fodder may be other parts of
## the same slot (Workshop.fuse_plan), so a lone part can be ready too.
func _fuse_groups() -> Array:
	var groups := {}
	for inst in GameState.inventory:
		var id := String(inst["id"])
		if not Workshop.is_upgradable(inst) or int(inst["stars"]) >= Workshop.MAX_STARS or GameState.is_stored(String(inst["uid"])):
			continue
		var key := "%s|%d" % [id, int(inst["stars"])]
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(inst)
	var out: Array = []
	for key in groups:
		var members: Array = groups[key]
		# Target: the focused part, else the equipped copy, else the best copy.
		var target: Dictionary = {}
		for m in members:
			if String(m["uid"]) == focus_uid:
				target = m
		if target.is_empty():
			for m in members:
				if GameState.is_equipped(String(m["uid"])):
					target = m
		if target.is_empty():
			members.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return (a["affixes"] as Array).size() + float(a["condition"]) + int(a["refine"]) > (b["affixes"] as Array).size() + float(b["condition"]) + int(b["refine"]))
			target = members[0]
		var tu := String(target["uid"])
		var plan := Workshop.fuse_plan(tu)
		if members.size() < 2 and not bool(plan["ready"]) and tu != focus_uid:
			continue
		out.append({"uid": tu, "partners": Workshop.fuse_partners(tu).size(), "id": String(target["id"]),
			"ready": bool(plan["ready"]), "plan": plan, "equipped": GameState.is_equipped(tu)})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if (String(a["uid"]) == focus_uid) != (String(b["uid"]) == focus_uid):
			return String(a["uid"]) == focus_uid
		if bool(a["ready"]) != bool(b["ready"]):
			return bool(a["ready"])
		if bool(a["equipped"]) != bool(b["equipped"]):
			return bool(a["equipped"])
		if int(a["partners"]) != int(b["partners"]):
			return int(a["partners"]) > int(b["partners"])
		return PartDB.part_name(String(a["id"])) < PartDB.part_name(String(b["id"])))
	return out


## "uses: 2 copies" / "uses: 1 copy + Rust Rifle (½)" for a fuse plan.
func _fodder_text(uid: String, plan: Dictionary) -> String:
	var inst := GameState.get_instance(uid)
	var copies := 0
	var others: Array[String] = []
	for f in plan["uids"]:
		var o := GameState.get_instance(String(f))
		if String(o["id"]) == String(inst["id"]):
			copies += 1
		else:
			var v := Workshop.fodder_value(uid, String(f))
			others.append("%s (%s)" % [PartDB.part_name(String(o["id"])), Workshop.points_text(v)])
	var bits: Array[String] = []
	if copies > 0:
		bits.append("%d cop%s" % [copies, "y" if copies == 1 else "ies"])
	bits.append_array(others)
	return "none yet" if bits.is_empty() else " + ".join(bits)


## True when the plan would burn a part of a higher base tier than `uid`.
func _uses_better_tier(uid: String, plan: Dictionary) -> bool:
	var t := int(PartDB.get_part(String(GameState.get_instance(uid)["id"])).get("tier", 0))
	for f in plan["uids"]:
		if int(PartDB.get_part(String(GameState.get_instance(String(f))["id"])).get("tier", 0)) > t:
			return true
	return false


func _fill_fuse(top: Control, list: Control) -> void:
	if focus_uid != "" and not GameState.get_instance(focus_uid).is_empty():
		var fi := GameState.get_instance(focus_uid)
		var n := Workshop.fuse_partners(focus_uid).size()
		var fp := Workshop.fuse_plan(focus_uid)
		_focus_note(top, "Selected: %s %s  —  %d spare cop%s, %s fodder point%s ready of %s." % [
			PartDB.part_name(String(fi["id"])), Style.stars_text(int(fi["stars"])), n, "y" if n == 1 else "ies",
			Workshop.points_text(float(fp["points"])), "" if absf(float(fp["points"]) - 1.0) < 0.01 else "s", Workshop.points_text(float(fp["need"]))])
	var rule := Style.label("Fodder: exact copy = 1 point  ·  same slot, same or higher tier = 1 point for the first star, ½ after  ·  same family = 1. Equipped and locked parts are never used.", 12, Style.TEXT_FAINT)
	rule.name = "FodderRule"
	rule.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	top.add_child(rule)
	for g in _fuse_groups():
		var uid := String(g["uid"])
		var inst := GameState.get_instance(uid)
		var stars := int(inst["stars"])
		var plan: Dictionary = g["plan"]
		var ready := bool(g["ready"])
		var c := Workshop.fuse_cost(uid)
		var cr := Workshop.fuse_credits(uid)
		var from_s := Style.stars_text(stars) if stars > 0 else "0★"
		var info := "%s → %s   ·   uses %s" % [from_s, Style.stars_text(stars + 1), _fodder_text(uid, plan)]
		if not ready:
			info += "   ·   need %s more point%s" % [Workshop.points_text(float(plan["need"]) - float(plan["points"])),
				"" if float(plan["need"]) - float(plan["points"]) <= 1.0 else "s"]
		var better := _uses_better_tier(uid, plan)
		if better:
			info += "   ·   uses a higher-tier part!"
		var col := Style.TEXT_FAINT
		if ready:
			col = Style.WARN if better and Workshop.can_pay(c, cr) else _cost_color(c, cr)
		var fb := _row(list, uid, info, "Fuse", ready, fuse_part.bind(uid), col)
		var tip: Array[String] = []
		for f in plan["uids"]:
			var o := GameState.get_instance(String(f))
			tip.append("• %s %s  (%s pt)" % [PartDB.part_name(String(o["id"])), PartDB.tier_name(String(o["id"])), Workshop.points_text(Workshop.fodder_value(uid, String(f)))])
		_price_button(fb, "fuse", c, cr)
		if not tip.is_empty():
			var t := "Destroys:\n" + "\n".join(tip)
			fb.tooltip_text = t if fb.tooltip_text == "" else fb.tooltip_text + "\n\n" + t


func fuse_part(uid: String) -> String:
	var inst := GameState.get_instance(uid)
	var name := PartDB.part_name(String(inst.get("id", "")))
	var cost := Workshop.cost_text(Workshop.fuse_cost(uid), Workshop.fuse_credits(uid))
	var used := _fodder_text(uid, Workshop.fuse_plan(uid))
	var err := Workshop.fuse(uid)
	_done(err, "Fused %s: now %s, for %s (used %s)." % [name, Style.stars_text(int(GameState.get_instance(uid).get("stars", 0))), cost, used])
	return err


# ------------------------------------------------------------------ refine
func _fill_refine(top: Control, list: Control) -> void:
	var items := _sorted_equipped_first(GameState.inventory.filter(func(i: Dictionary) -> bool: return Workshop.can_refine(String(i["uid"]))))
	if focus_uid != "" and not GameState.get_instance(focus_uid).is_empty() and not Workshop.can_refine(focus_uid):
		_focus_note(top, "%s can't be refined further." % PartDB.part_name(String(GameState.get_instance(focus_uid)["id"])))
	for inst in items:
		var uid := String(inst["uid"])
		var c := Workshop.refine_cost(uid)
		var cr := Workshop.refine_credits(uid)
		var t := Style.part_tier(String(inst["id"]), inst)
		var info := "+%d → +%d  (%s → %s)" % [int(inst["refine"]), int(inst["refine"]) + 1, PartDB.TIER_NAMES[t], PartDB.TIER_NAMES[mini(t + 1, PartDB.TIER_NAMES.size() - 1)]]
		var next: Dictionary = inst.duplicate()
		next["refine"] = int(inst["refine"]) + 1
		var tgt := Workshop.affix_target(next)
		if tgt > (inst.get("affixes", []) as Array).size():
			info += "\n+ rolls a new affix"
		elif tgt > 0:
			info += "\n+ upgrades its weakest affix"
		var ok := true
		var col := _cost_color(c, cr)
		if float(inst["condition"]) < 0.5:
			info += "\nRepair above 50% first"
			ok = false
			col = Style.WARN
		var b := _row(list, uid, info, "Refine", ok, refine_part.bind(uid), col)
		_price_button(b, "refine", c, cr)


func refine_part(uid: String) -> String:
	var name := PartDB.part_name(String(GameState.get_instance(uid).get("id", "")))
	var cost := Workshop.cost_text(Workshop.refine_cost(uid), Workshop.refine_credits(uid))
	var err := Workshop.refine(uid)
	var note := (" " + Workshop.last_affix_note) if Workshop.last_affix_note != "" else ""
	_done(err, "Refined %s to +%d for %s.%s" % [name, int(GameState.get_instance(uid).get("refine", 0)), cost, note])
	return err


# ----------------------------------------------------------------- affixes
## C77: one row per part with affixes; one priced Reroll button per affix.
func _fill_affixes(top: Control, list: Control) -> void:
	var items := _sorted_equipped_first(GameState.inventory.filter(func(i: Dictionary) -> bool: return Workshop.can_reroll(String(i["uid"]))))
	if focus_uid != "" and not GameState.get_instance(focus_uid).is_empty() and not Workshop.can_reroll(focus_uid):
		_focus_note(top, "%s has no affixes to reroll." % PartDB.part_name(String(GameState.get_instance(focus_uid)["id"])))
	for inst in items:
		var uid := String(inst["uid"])
		var c := Workshop.reroll_cost(uid)
		var cr := Workshop.reroll_credits(uid)
		var afx: Array = inst["affixes"]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		list.add_child(row)
		var card: Control = PartCard.new(uid, "", true)
		card.custom_minimum_size = Vector2(230, 0)
		card.call("set_selected", uid == focus_uid)
		card.connect("clicked", func(u: String) -> void: set_focus(u); part_focused.emit(u))
		row.add_child(card)
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_child(col)
		var n := int(inst.get("rerolls", 0))
		if n > 0:
			col.add_child(Style.label("Rerolled %d×" % n, 11, Style.TEXT_FAINT))
		for i in afx.size():
			var line := HBoxContainer.new()
			line.add_theme_constant_override("separation", 8)
			col.add_child(line)
			var q := Loot.affix_quality(afx[i])
			var l := Style.label("%s  %s" % [Loot.describe_affix(afx[i]), _quality_pips(q)], 13, Style.GOOD if q >= 0.8 else Style.TEXT_DIM)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.tooltip_text = "Roll quality %d%% of the best possible." % int(round(q * 100.0))
			line.add_child(l)
			var b := Style.button("Reroll", 13)
			b.name = "Reroll%d" % i
			b.custom_minimum_size = Vector2(150, 30)
			b.pressed.connect(reroll_affix.bind(uid, i))
			line.add_child(b)
			_price_button(b, "reroll", c, cr)


## Five pips showing how close a roll is to its best.
func _quality_pips(q: float) -> String:
	var n := clampi(int(round(q * 5.0)), 0, 5)
	return "●".repeat(n) + "○".repeat(5 - n)


func reroll_affix(uid: String, index: int) -> String:
	var name := PartDB.part_name(String(GameState.get_instance(uid).get("id", "")))
	var cost := Workshop.cost_text(Workshop.reroll_cost(uid), Workshop.reroll_credits(uid))
	var err := Workshop.reroll_affix(uid, index)
	_done(err, "Rerolled %s for %s: %s" % [name, cost, Workshop.last_affix_note])
	return err


# --------------------------------------------------------------- breakdown
func _fill_breakdown(top: Control, list: Control) -> void:
	var items := GameState.inventory.filter(func(i: Dictionary) -> bool:
		return not GameState.is_in_use(String(i["uid"])) and not PartDB.is_junk(String(i["id"])))
	items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var va := Workshop.breakdown_value(String(a["uid"]))
		var vb := Workshop.breakdown_value(String(b["uid"]))
		return va < vb if va != vb else String(a["uid"]) < String(b["uid"]))
	if focus_uid != "" and GameState.is_equipped(focus_uid):
		_focus_note(top, "The selected part is equipped. Unequip it before breaking it down.")
	var total := 0
	for inst in items:
		total += Workshop.breakdown_value(String(inst["uid"]))
	if not items.is_empty():
		top.add_child(Style.label("%d spare parts worth %d Scrap in total." % [items.size(), total], 12, Style.TEXT_FAINT))
	top.add_child(Style.label("LOCK keeps a copy safe: it can't be sold, fenced, broken down, recycled or fused away.", 12, Style.TEXT_FAINT))
	_bulk_breakdown_row(top)
	for inst in items:
		var uid := String(inst["uid"])
		var v := Workshop.breakdown_value(uid)
		var confirming := uid == _confirm_uid
		var locked := GameState.is_locked(uid)
		var info := ("LOCKED  (+%d Scrap)" if locked else "+%d Scrap") % v
		var sv := Salvage.yield_for(inst)
		if not sv.is_empty():
			info += "\n" + Salvage.yield_text(sv)
		var b := _row(list, uid, info, "Confirm +%d?" % v if confirming else "Break down", not locked,
			breakdown_part.bind(uid, false), Style.TEXT_FAINT if locked else Style.SCRAP)
		var lk := Style.button("Unlock" if locked else "Lock", 13)
		lk.custom_minimum_size = Vector2(80, 34)
		lk.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		lk.tooltip_text = "Locked copies can't be sold, fenced, broken down, recycled or fused away"
		lk.pressed.connect(toggle_lock.bind(uid))
		b.get_parent().add_child(lk)
		if confirming:
			b.add_theme_color_override("font_color", Style.BAD)
			b.add_theme_color_override("font_hover_color", Style.BAD)


## C81: one button breaks down every extra copy (your best copy of each
## part stays, and so does anything fitted, locked or in a stored build).
## First press shows the total and any warning, the second does it.
const BULK_KEY := "bulk:extras"


static func bulk_extras() -> Array[String]:
	return BulkPick.extras(func(uid: String) -> bool: return Workshop.breakdown_value(uid) > 0)


func _bulk_breakdown_row(top: Control) -> void:
	var u := bulk_extras()
	if u.is_empty():
		return
	var v := BulkPick.total(u, func(inst: Dictionary) -> int: return Workshop.breakdown_value(String(inst["uid"])))
	var confirming := _confirm_uid == BULK_KEY
	var w := BulkPick.warnings(u)
	var txt := "Break down %d extra copies for +%d Scrap" % [u.size(), v]
	if confirming:
		txt = "Confirm: break down %d parts for +%d Scrap?" % [u.size(), v]
	var b := Style.button(txt, 13)
	b.tooltip_text = "Keeps your best copy of each part, and anything fitted, locked or in a stored build"
	b.pressed.connect(func() -> void: breakdown_extras())
	if confirming:
		b.add_theme_color_override("font_color", Style.BAD)
	top.add_child(b)
	if confirming and not w.is_empty():
		var l := Style.label("Careful: " + BulkPick.warning_line(w, 3) + ".", 12, Style.WARN)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		top.add_child(l)


## First call arms, the second breaks every extra copy down. Returns the
## Scrap gained (0 = armed or nothing to do).
func breakdown_extras() -> int:
	var u := bulk_extras()
	if u.is_empty():
		return 0
	if _confirm_uid != BULK_KEY:
		_confirm_uid = BULK_KEY
		refresh()
		action_done.emit("Click again to break down %d extra copies." % u.size(), true)
		return 0
	_confirm_uid = ""
	var n := 0
	var total := 0
	var sv := {}
	for uid in u:
		var v := Workshop.breakdown_value(uid)
		if Workshop.breakdown(uid) == "":
			n += 1
			total += v
			Salvage.add_into(sv, Workshop.last_salvage)
	if focus_uid != "" and GameState.get_instance(focus_uid).is_empty():
		focus_uid = ""
	_done("", "Broke down %d extra copies for %d Scrap%s." % [n, total, _salvage_suffix(sv)])
	return total


func toggle_lock(uid: String) -> void:
	var on := GameState.toggle_lock(uid)
	_confirm_uid = ""
	refresh()
	action_done.emit(("Locked %s: it can't be sold or broken down." if on else "Unlocked %s.") % PartDB.part_name(String(GameState.get_instance(uid).get("id", ""))), true)


## First call arms the confirmation, the second (or confirmed=true) destroys the part.
func breakdown_part(uid: String, confirmed: bool = false) -> String:
	if not confirmed and _confirm_uid != uid:
		_confirm_uid = uid
		refresh()
		var n := PartDB.part_name(String(GameState.get_instance(uid).get("id", "")))
		var bp := Blueprints.learn_chance(GameState.get_instance(uid))  # C83
		var msg := "Click again to break down %s for %d Scrap%s." % [n, Workshop.breakdown_value(uid), " (%d%% blueprint chance)" % roundi(bp * 100.0) if bp > 0.0 else ""]
		var bay := HomeRecycler.stored_in_bay(uid)
		if bay >= 0:
			# SELL-12: the build saved in that Robot Storage bay loses this copy.
			msg += " Careful: it's in the build stored in bay %d." % (bay + 1)
		action_done.emit(msg, bay < 0)
		return "confirm"
	_confirm_uid = ""
	var name := PartDB.part_name(String(GameState.get_instance(uid).get("id", "")))
	var v := Workshop.breakdown_value(uid)
	var err := Workshop.breakdown(uid)
	if err == "" and uid == focus_uid:
		focus_uid = ""
	_done(err, "Broke down %s for %d Scrap%s." % [name, v, _salvage_suffix(Workshop.last_salvage if err == "" else {})])
	return err


## " and 2 Ion Coil" for a break-down message ("" when no salvage).
static func _salvage_suffix(sv: Dictionary) -> String:
	return "" if sv.is_empty() else " and " + Salvage.yield_text(sv).replace("+", "")


# --------------------------------------------------------------- fabricate
func show_fab_mode(mode: String) -> void:
	fab_mode = mode
	refresh()


func _fill_fabricate(top: Control, list: Control) -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	top.add_child(bar)
	for m: Array in [["parts", "Parts"], ["mods", "Mods (%d)" % Workshop.mod_recipes().size()]]:
		var tb := Style.button(String(m[1]), 13)
		tb.toggle_mode = true
		tb.button_pressed = fab_mode == String(m[0])
		tb.custom_minimum_size = Vector2(110, 30)
		tb.pressed.connect(show_fab_mode.bind(String(m[0])))
		bar.add_child(tb)
	if fab_mode == "mods":
		_fill_fabricate_mods(list)
		return
	for id in Workshop.recipes(true):
		var p := PartDB.get_part(id)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		list.add_child(row)
		row.add_child(_part_icon(id))
		var pc := PanelContainer.new()
		pc.add_theme_stylebox_override("panel", Style.box(Style.PANEL_LIGHT, Style.BORDER, 1, 5, 7))
		pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pc.custom_minimum_size = Vector2(230, 0)
		pc.tooltip_text = PartDB.describe(id) + ("\n" + String(p["desc"]) if p.has("desc") else "")
		row.add_child(pc)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 0)
		pc.add_child(v)
		v.add_child(Style.label(PartDB.part_name(id), 15, Style.tier_color(int(p.get("tier", 0)))))
		var sub := "%s %s" % [PartDB.tier_name(id), Style.type_label(String(p.get("slot", "")))]
		if p.has("family"):
			sub += "  ·  " + PartDB.family_name(String(p["family"]))
		sub += "  ·  owned %d" % GameState.owned(id)
		v.add_child(Style.label(sub, 12, Style.TEXT_DIM))
		var c := Workshop.fab_cost(id)
		var unlocked := Workshop.is_recipe_unlocked(id)
		var info := "%d Scrap" % c
		var col := _cost_color(c)
		if not unlocked:
			var req := String(p.get("fab_research", ""))
			info = "LOCKED: needs research\n%s" % String((PartDB.research.get(req, {}) as Dictionary).get("name", req))
			col = Style.TEXT_FAINT
		var il := Style.label(info, 13, col)
		il.custom_minimum_size = Vector2(170, 0)
		il.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		il.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(il)
		var b := Style.button("Fabricate" if unlocked else "Locked", 13)
		b.custom_minimum_size = Vector2(150, 34)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.disabled = not unlocked or GameState.scrap < c
		b.pressed.connect(fabricate_part.bind(id))
		row.add_child(b)


## C82: attachment recipes (Workshop.mod_recipes). Built into the stash.
func _fill_fabricate_mods(list: Control) -> void:
	for id in Workshop.mod_recipes():
		var a := Attachments.info(id)
		var t := Attachments.tier(id)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		list.add_child(row)
		var pc := PanelContainer.new()
		pc.add_theme_stylebox_override("panel", Style.box(Style.PANEL_LIGHT, Style.tier_color(t).darkened(0.35), 1, 5, 7))
		pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pc.custom_minimum_size = Vector2(230, 0)
		pc.tooltip_text = String(a.get("desc", ""))
		row.add_child(pc)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 0)
		pc.add_child(v)
		v.add_child(Style.label(Attachments.att_name(id), 15, Style.tier_color(t)))
		v.add_child(Style.label("%s %s mod  ·  owned %d" % [Loot.tier_name(t), Attachments.socket_label(String(a.get("socket", ""))), Workshop.mods_owned(id)], 12, Style.TEXT_DIM))
		v.add_child(Style.label(Attachments.describe(id), 12, Style.COOL))
		var unlocked := Workshop.is_mod_unlocked(id)
		var sc := Workshop.mod_fab_scrap(id)
		var cr := Workshop.mod_fab_credits(id)
		var info := "Built straight into your mod stash."
		var col := Style.TEXT_DIM
		if not unlocked:
			var req := Workshop.mod_research(id)
			info = "LOCKED: needs research\n%s" % String((PartDB.research.get(req, {}) as Dictionary).get("name", req))
			col = Style.TEXT_FAINT
		var il := Style.label(info, 13, col)
		il.custom_minimum_size = Vector2(170, 0)
		il.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		il.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		il.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(il)
		var b := Style.button("Fabricate" if unlocked else "Locked", 13)
		b.custom_minimum_size = Vector2(150, 34)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.disabled = not unlocked
		if unlocked:
			_price_button(b, "fabricate", sc, cr)
		b.pressed.connect(fabricate_mod.bind(id))
		row.add_child(b)


func fabricate_mod(id: String) -> String:
	var sc := Workshop.mod_fab_scrap(id)
	var cr := Workshop.mod_fab_credits(id)
	var err := Workshop.fabricate_mod(id)
	_done(err, "Fabricated a %s for %s." % [Attachments.att_name(id), Workshop.cost_text(sc, cr)])
	return err


func fabricate_part(id: String) -> String:
	var c := Workshop.fab_cost(id)
	var err := Workshop.fabricate(id)
	_done(err, "Fabricated a new %s for %d Scrap." % [PartDB.part_name(id), c])
	return err


# ------------------------------------------------- C83 blueprints + boss
## Boss recipes and known blueprints, above the regular part recipes.
func _fill_fab_extras(list: Control) -> void:
	if str(get("fab_mode")) == "mods":  # C82's Mods view has its own list
		return
	var recipes := Blueprints.boss_recipes()
	if not recipes.is_empty():
		list.add_child(Style.header("Boss recipes"))
		for r: Dictionary in recipes:
			var id := String(r["id"])
			var block := Blueprints.boss_block(id)
			var have_comps := block == "" or not block.contains("Bosses drop")
			var b := _fab_extra_row(list, id, "boss part", Blueprints.components_text(r),
				Style.GOOD if have_comps else Style.TEXT_FAINT, "Build", have_comps, build_boss_part.bind(id))
			if have_comps:
				_price_button(b, "build", int(r.get("scrap", 0)), int(r.get("credits", 0)))
			else:
				b.tooltip_text = block
	var known := Blueprints.list()
	list.add_child(Style.header("Blueprints (%d)" % known.size()))
	var hint := Style.label(_blueprint_hint(), 12, Style.TEXT_FAINT if not known.is_empty() else Style.TEXT_DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	list.add_child(hint)
	for id in known:
		var sc := Blueprints.fab_scrap(id)
		var cr := Blueprints.fab_credits(id)
		var b := _fab_extra_row(list, id, "blueprint", "Fresh copy, perfect condition.", Style.TEXT_DIM, "Fabricate", true, fabricate_blueprint.bind(id))
		_price_button(b, "fabricate", sc, cr)
	list.add_child(Style.header("Part recipes"))


## "Break a part down for a chance at its blueprint: Scrap 20%, ..."
func _blueprint_hint() -> String:
	var bits: Array[String] = []
	var tab: Dictionary = Blueprints.data().get("learn_chance", {})
	for t in range(1, PartDB.TIER_NAMES.size()):
		var c := float(tab.get(PartDB.TIER_NAMES[t], 0.0))
		if c > 0.0:
			bits.append("%s %d%%" % [PartDB.TIER_NAMES[t], roundi(c * 100.0)])
	var s := "Breaking a part down can teach its blueprint (%s). Known blueprints build fresh copies here." % ", ".join(bits)
	if Blueprints.list().is_empty():
		s = "None yet. " + s
	return s


func _fab_extra_row(list: Control, id: String, kind: String, info: String, info_col: Color, btn_text: String, enabled: bool, action: Callable) -> Button:
	var p := PartDB.get_part(id)
	var t := int(p.get("tier", 0))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	list.add_child(row)
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", Style.box(Style.PANEL_LIGHT, Style.tier_color(t).darkened(0.35), 2 if kind == "boss part" else 1, 5, 7))
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pc.custom_minimum_size = Vector2(230, 0)
	pc.tooltip_text = PartDB.describe(id) + ("\n" + String(p["desc"]) if p.has("desc") else "")
	row.add_child(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	pc.add_child(v)
	v.add_child(Style.label(PartDB.part_name(id), 15, Style.tier_color(t)))
	v.add_child(Style.label("%s %s  ·  %s  ·  owned %d" % [PartDB.tier_name(id), Style.type_label(String(p.get("slot", ""))), kind, GameState.owned(id)], 12, Style.TEXT_DIM))
	var il := Style.label(info, 13, info_col)
	il.custom_minimum_size = Vector2(170, 0)
	il.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	il.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	il.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(il)
	var b := Style.button(btn_text, 13)
	b.custom_minimum_size = Vector2(150, 34)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.disabled = not enabled
	b.pressed.connect(action)
	row.add_child(b)
	return b


func fabricate_blueprint(id: String) -> String:
	var cost := Workshop.cost_text(Blueprints.fab_scrap(id), Blueprints.fab_credits(id))
	var err := Blueprints.fabricate(id)
	_done(err, "Fabricated a new %s from its blueprint for %s." % [PartDB.part_name(id), cost])
	return err


func build_boss_part(id: String) -> String:
	var r := Blueprints.boss_recipe(id)
	var cost := Workshop.cost_text(int(r.get("scrap", 0)), int(r.get("credits", 0)))
	var err := Blueprints.build_boss(id)
	_done(err, "Built %s from boss components and %s." % [PartDB.part_name(id), cost])
	return err


# ----------------------------------------------------------------- salvage
## C80: your typed salvage (one chip per family) and the salvage recipes.
func _fill_salvage(top: Control, list: Control) -> void:
	top.add_child(Style.header("Salvage on hand"))
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 8)
	flow.add_theme_constant_override("v_separation", 6)
	top.add_child(flow)
	for sid in Salvage.ids():
		var n := Salvage.count(sid)
		var chip := PanelContainer.new()
		chip.add_theme_stylebox_override("panel", Style.box(Style.PANEL_LIGHT, Salvage.item_color(sid).darkened(0.5) if n > 0 else Style.BORDER, 1, 5, 4))
		chip.tooltip_text = "%s (%s family)\n%s" % [Salvage.item_name(sid), PartDB.family_name(String(Loot.item_info(sid).get("family", ""))), String(Loot.item_info(sid).get("desc", ""))]
		chip.name = "Salvage_" + sid
		flow.add_child(chip)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 6)
		chip.add_child(h)
		h.add_child(SalvageIcon.new(sid, n <= 0, 30.0))
		var col := Style.TEXT if n > 0 else Style.TEXT_FAINT
		var l := Style.label("%s  ×%d" % [Salvage.item_name(sid), n], 13, col)
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		h.add_child(l)
	top.add_child(Style.header("Salvage recipes"))
	for r in Salvage.recipes():
		var rid := String(r["id"])
		var id := String(r["part"])
		var p := PartDB.get_part(id)
		var row := HBoxContainer.new()
		row.name = "Recipe_" + rid
		row.add_theme_constant_override("separation", 10)
		list.add_child(row)
		var pc := PanelContainer.new()
		pc.add_theme_stylebox_override("panel", Style.box(Style.PANEL_LIGHT, Style.BORDER, 1, 5, 7))
		pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pc.custom_minimum_size = Vector2(230, 0)
		pc.tooltip_text = PartDB.describe(id) + ("\n" + String(p["desc"]) if p.has("desc") else "")
		row.add_child(pc)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 0)
		pc.add_child(v)
		v.add_child(Style.label(PartDB.part_name(id), 15, Style.tier_color(int(p.get("tier", 0)))))
		var sub := "%s %s  ·  %s  ·  owned %d" % [PartDB.tier_name(id), Style.type_label(String(p.get("slot", ""))), PartDB.family_name(Salvage.recipe_family(r)), GameState.owned(id)]
		v.add_child(Style.label(sub, 12, Style.TEXT_DIM))
		var cost := HBoxContainer.new()
		cost.add_theme_constant_override("separation", 6)
		cost.custom_minimum_size = Vector2(200, 0)
		cost.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(cost)
		var why := Salvage.craft_block(rid)
		var sv: Dictionary = r.get("salvage", {})
		for sid in sv:
			var have := Salvage.count(String(sid))
			var need := int(sv[sid])
			var ic: Control = SalvageIcon.new(String(sid), have < need, 26.0)
			ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			cost.add_child(ic)
			var sl := Style.label("%d/%d %s" % [have, need, Salvage.item_name(String(sid))], 13, Style.GOOD if have >= need else Style.BAD)
			sl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			cost.add_child(sl)
		var sc := int(r.get("scrap", 0))
		if sc > 0:
			var scl := Style.label("+ %d Scrap" % sc, 13, _cost_color(sc))
			scl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			cost.add_child(scl)
		var b := Style.button("Build", 13)
		b.custom_minimum_size = Vector2(110, 34)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.disabled = why != ""
		b.tooltip_text = why if why != "" else "Build %s for %s" % [PartDB.part_name(id), Salvage.cost_text(r)]
		b.pressed.connect(craft_salvage.bind(rid))
		row.add_child(b)


func craft_salvage(rid: String) -> String:
	var r := Salvage.recipe(rid)
	var err := Salvage.craft(rid)
	_done(err, "Built a new %s from %s." % [PartDB.part_name(String(r.get("part", ""))), Salvage.cost_text(r)])
	return err


# ---------------------------------------------------------------- research
func _depth(rid: String, seen: Dictionary = {}) -> int:
	if seen.has(rid):
		return 0
	seen[rid] = true
	var d := 0
	for req in (PartDB.research.get(rid, {}) as Dictionary).get("requires", []):
		d = maxi(d, 1 + _depth(String(req), seen))
	return d


func _unlocks_of(rid: String) -> Array[String]:
	var out: Array[String] = []
	for u in (PartDB.research.get(rid, {}) as Dictionary).get("unlocks", []):
		if PartDB.parts.has(String(u)) and not out.has(String(u)):
			out.append(String(u))
	for id in PartDB.parts:
		if String(PartDB.parts[id].get("fab_research", "")) == rid and not out.has(String(id)):
			out.append(String(id))
	return out


## Research in tree order: each project after its prerequisites (depth-first).
func _tree_order() -> Array[String]:
	var out: Array[String] = []
	var children := {}
	var roots: Array[String] = []
	for rid in PartDB.research_order:
		var reqs: Array = (PartDB.research[rid] as Dictionary).get("requires", [])
		var parent := ""
		for r in reqs:
			if PartDB.research.has(String(r)):
				parent = String(r)
		if parent == "":
			roots.append(rid)
		else:
			if not children.has(parent):
				children[parent] = []
			(children[parent] as Array).append(rid)
	var visit := func(rid: String, f: Callable) -> void:
		if out.has(rid):
			return
		out.append(rid)
		for ch in children.get(rid, []):
			f.call(String(ch), f)
	for r in roots:
		visit.call(r, visit)
	for rid in PartDB.research_order:
		if not out.has(rid):
			out.append(rid)
	return out


func _fill_research(top: Control, list: Control) -> void:
	var done := GameState.research_done.size()
	top.add_child(Style.label("%d / %d projects complete" % [done, PartDB.research_order.size()], 12, Style.TEXT_FAINT))
	for rid in _tree_order():
		var r: Dictionary = PartDB.research[rid]
		var state := Workshop.research_state(rid)
		var depth := _depth(rid)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		list.add_child(row)
		if depth > 0:
			var ind := Style.label("└", 16, Style.TEXT_FAINT)
			ind.custom_minimum_size = Vector2(22 * depth, 0)
			ind.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			row.add_child(ind)
		var pc := PanelContainer.new()
		var border := Style.BORDER
		var bg := Style.PANEL_LIGHT
		match state:
			"done":
				border = Style.GOOD.darkened(0.4)
				bg = Color(0.08, 0.13, 0.09)
			"available":
				border = Style.ACCENT_DIM
		pc.add_theme_stylebox_override("panel", Style.box(bg, border, 1, 5, 8))
		pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(pc)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 1)
		pc.add_child(v)
		var hb := HBoxContainer.new()
		v.add_child(hb)
		var badge_col: Color = {"done": Style.GOOD, "available": Style.ACCENT, "locked": Style.TEXT_FAINT}[state]
		hb.add_child(Style.label(String({"done": "✔ DONE", "available": "● AVAILABLE", "locked": "LOCKED"}[state]), 11, badge_col))
		var nl := Style.label(String(r.get("name", rid)), 15, Style.TEXT if state != "locked" else Style.TEXT_DIM)
		hb.add_child(nl)
		if r.has("desc"):
			var dl := Style.label(String(r["desc"]), 12, Style.TEXT_DIM)
			dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			v.add_child(dl)
		var unl := _unlocks_of(rid)
		if not unl.is_empty():
			var names: Array[String] = []
			for id in unl:
				names.append(PartDB.part_name(id))
			var ul := Style.label("Unlocks: " + ", ".join(names), 12, Style.COOL)
			ul.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			v.add_child(ul)
			var pics := HBoxContainer.new()
			pics.name = "UnlockIcons"
			pics.add_theme_constant_override("separation", 6)
			for id in unl:
				var pic := _part_icon(id, {}, 52)
				pic.tooltip_text = PartDB.part_name(id)
				pic.mouse_filter = Control.MOUSE_FILTER_PASS
				pics.add_child(pic)
			v.add_child(pics)
		var mod_names: Array[String] = []
		for mid in Workshop.mod_recipes():
			if Workshop.mod_research(mid) == rid:
				mod_names.append(Attachments.att_name(mid))
		if not mod_names.is_empty():
			var ml := Style.label("Mod recipes: " + ", ".join(mod_names), 12, Style.COOL)
			ml.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			v.add_child(ml)
		if state == "locked":
			var reqs: Array[String] = []
			for q in r.get("requires", []):
				if not GameState.research_done.has(String(q)):
					reqs.append(String((PartDB.research.get(String(q), {}) as Dictionary).get("name", q)))
			v.add_child(Style.label("Requires: " + ", ".join(reqs), 12, Style.WARN))
		var c := int(r.get("cost", 0))
		var b := Style.button("Researched" if state == "done" else "Research  (%d)" % c, 13)
		b.custom_minimum_size = Vector2(150, 34)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.disabled = state != "available" or GameState.scrap < c
		if state == "available" and GameState.scrap < c:
			b.tooltip_text = "Need %d Scrap" % c
		b.pressed.connect(research_project.bind(rid))
		if state != "done":
			Currency.on_button(b, "scrap", 16)  # C26: the cost is Scrap
		row.add_child(b)


func research_project(rid: String) -> String:
	var err := Workshop.do_research(rid)
	_done(err, "Research complete: %s." % String((PartDB.research.get(rid, {}) as Dictionary).get("name", rid)))
	return err
